package bitmap

import "core:encoding/json"
import "core:strings"
import "core:os"
import "core:path/filepath"
import "core:time"

// v1 uses ordinary files and a standalone executable. Load once at startup.
// The descriptor and its strings live for the host session.
Image_Plugin :: struct {
	api: int,
	id, name, vendor, version, license: string,
	executable, output, determinism: string,
	input_bits: int, // 0 accepts either 8 or 16
	capabilities, dependencies: string,
}

image_plugin_load :: proc(path: string) -> (p: Image_Plugin, problem: string) {
	if path == "" do return
	if !filepath.is_abs(path) do return {}, "plugin path must be absolute"
	if !strings.has_suffix(path, ".json") {
		return {api=1, name=filepath.base(path), executable=path, output="png", determinism="unknown"}, ""
	}
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil || json.unmarshal(data, &p) != nil do return {}, "cannot read plugin manifest"
	if p.api != 1 || p.id == "" || p.name == "" || p.version == "" || !filepath.is_abs(p.executable) {
		return {}, "plugin needs API 1, id, name, version and absolute executable"
	}
	if p.output != "png" && p.output != "dds" && p.output != "ktx2" do return {}, "unsupported plugin output"
	if p.input_bits != 0 && p.input_bits != 8 && p.input_bits != 16 do return {}, "unsupported plugin precision"
	if p.determinism == "" do p.determinism = "unknown"
	return
}

// Check the container header before copying encoded output. The encoder
// remains responsible for its codec, mip chain and texture semantics.
encoded_header_ok :: proc(data: []byte, kind: string, w, h: int) -> bool {
	u32le :: proc(b: []byte) -> int { return int(b[0]) | int(b[1])<<8 | int(b[2])<<16 | int(b[3])<<24 }
	if kind == "dds" {
		return len(data) > 128 && string(data[:4]) == "DDS " && u32le(data[4:]) == 124 &&
		       u32le(data[12:]) == h && u32le(data[16:]) == w
	}
	return kind == "ktx2" && len(data) > 104 && string(data[:12]) == "\xabKTX 20\xbb\r\n\x1a\n" &&
	       u32le(data[20:]) == w && u32le(data[24:]) == h
}

image_save_filtered :: proc(img: Float_Image, path: string, plugin: Image_Plugin) -> string {
	executable := plugin.executable
	if executable == "" {
		if !image_save_png(img, path) do return "could not write PNG"
		return ""
	}
	if !filepath.is_abs(executable) do return "plugin path must be absolute"
	if plugin.input_bits != 0 && plugin.input_bits != (img.bits16 ? 16 : 8) do return "plugin does not accept this bit depth"
	if strings.trim_prefix(filepath.ext(path), ".") != plugin.output do return "output extension does not match plugin"
	dir, err := os.make_directory_temp("", "nailu-filter-*", context.temp_allocator)
	if err != nil do return "could not create plugin directory"
	defer os.remove(dir)
	src, _ := filepath.join({dir, "input.png"}, context.temp_allocator)
	dst, _ := filepath.join({dir, strings.concatenate({"output.", plugin.output}, context.temp_allocator)}, context.temp_allocator)
	defer os.remove(src)
	defer os.remove(dst)
	if !image_save_png(img, src) do return "could not write plugin input"
	child, start_err := os.process_start({command = {executable, src, dst}})
	if start_err != nil do return "could not launch plugin"
	state, wait_err := os.process_wait(child, 5 * time.Minute)
	if wait_err == os.General_Error.Timeout {
		_ = os.process_kill(child)
		_, _ = os.process_wait(child)
		return "plugin timed out"
	}
	if wait_err != nil || !state.success do return "plugin failed"
	if plugin.output != "png" {
		data, read_err := os.read_entire_file(dst, context.allocator)
		defer delete(data)
		if read_err != nil || !encoded_header_ok(data, plugin.output, img.w, img.h) do return "invalid encoded texture header or dimensions"
		if os.write_entire_file(path, data) != nil do return "could not write encoded texture"
		return ""
	}
	out, ok := image_load(dst)
	if !ok do return "plugin returned no readable image"
	defer image_destroy(&out)
	if out.w != img.w || out.h != img.h || out.bits16 != img.bits16 || out.channels != img.channels do return "plugin changed dimensions, channels or bit depth"
	if !image_save_png(out, path) do return "could not write filtered PNG"
	return ""
}
