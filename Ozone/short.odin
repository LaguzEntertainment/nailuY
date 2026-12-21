package ozone

import "core:fmt"
import "core:math"
import "core:os"
import "core:path/filepath"
import "core:strings"
import rl "vendor:raylib"
import "nailu:ui"

SHORT_W :: 1080
SHORT_H :: 1920
SHORT_FRAMES :: 144
short_rendering: bool

short_frame :: proc(app: ^App, target: rl.RenderTexture2D, angle: f32) -> rl.Image {
	// Use a shallow copy for the camera, with the live GPU buffers read-only.
	view := app^
	view.yaw += angle
	view.hover_edges, view.hover_ok = nil, false
	w, h := f32(max(1, view.uv_extent.x)), f32(max(1, view.uv_extent.y))
	view.uv_zoom = 1 / max(w, h)
	view.uv_pan = {w/2 - 0.5, h/2 - 0.5}
	rl.BeginTextureMode(target)
	rl.ClearBackground(ui.BLACK)
	short_rendering = true
	draw_view_3d(&view, {0, 0, SHORT_W, 864})
	draw_view_uv(&view, {96, 910, 888, 888})
	short_rendering = false
	r := &app.result
	draw_text_centred("OzoneUV", 540, 55, 44, ui.ACCENT)
	draw_text_centred(fmt.tprintf("%d triangles   /   %d charts   /   %d px", triangle_count(app.mesh), r.chart_count, app.last_params.resolution), 540, 888, 32, ui.ACCENT_BRIGHT)
	draw_text_centred(fmt.tprintf("%.1f%% packed   /   %.3f stretch   /   %.2f s", 100*r.utilization, r.stretch_l2, r.ms/1000), 540, 1844, 36, ui.ACCENT)
	rl.EndTextureMode()
	img := rl.LoadImageFromTexture(target.texture)
	if img.data != nil do rl.ImageFlipVertical(&img)
	return img
}

short_png :: proc(img: rl.Image, path: string) -> bool {
	return write_png_rgba(strings.clone_to_cstring(path, context.temp_allocator), ([^]u8)(img.data)[:SHORT_W*SHORT_H*4], SHORT_W, SHORT_H)
}

short_export :: proc(app: ^App, path: string) -> string {
	ext := strings.to_lower(filepath.ext(path), context.temp_allocator)
	if ext != ".png" && ext != ".mp4" do return "Choose .png or .mp4"
	target := rl.LoadRenderTexture(SHORT_W, SHORT_H)
	if target.id == 0 do return "Could not allocate Short render texture"
	defer rl.UnloadRenderTexture(target)
	if ext == ".png" {
		img := short_frame(app, target, 0)
		if img.data == nil do return "Cannot read Short frame"
		defer rl.UnloadImage(img)
		if !short_png(img, path) do return "Could not write Short PNG"
		return ""
	}
	// Stage beside the destination so a cancelled or failed render never
	// replaces an existing video and the final rename stays on one volume.
	dir, err := os.make_directory_temp(filepath.dir(path), "ozone-short-*", context.temp_allocator)
	if err != nil do return "Cannot create Short in this folder. Choose a writable location."
	defer os.remove(dir)
	out, _ := filepath.join({dir, "short.mp4"}, context.temp_allocator)
	defer os.remove(out)
	when ODIN_OS == .Darwin {
		msg: [512]u8
		message := raw_data(msg[:])
		writer := oz_video_open(strings.clone_to_cstring(out, context.temp_allocator), SHORT_W, SHORT_H, message)
		if writer == nil do return strings.clone(string(cstring(message)), context.temp_allocator)
		defer if writer != nil do oz_video_close(writer, 0, message)
	} else {
		frame_path :: proc(dir: string, i: int) -> string {
			p, _ := filepath.join({dir, fmt.tprintf("%03d.png", i)}, context.temp_allocator)
			return p
		}
		defer for i in 0 ..< SHORT_FRAMES do os.remove(frame_path(dir, i))
	}
	for i in 0 ..< SHORT_FRAMES {
		img := short_frame(app, target, 2 * math.PI * f32(i) / SHORT_FRAMES)
		if img.data == nil do return "Cannot read Short frame"
		defer rl.UnloadImage(img)
		when ODIN_OS == .Darwin {
			if oz_video_append(writer, img.data, i32(i), message) == 0 do return strings.clone(string(cstring(message)), context.temp_allocator)
		} else {
			if !short_png(img, frame_path(dir, i)) do return "Cannot write Short frame"
		}
		rl.BeginDrawing()
		rl.ClearBackground(ui.BLACK)
		draw_text_centred(fmt.tprintf("Rendering Short   %d / %d    Esc to cancel", i+1, SHORT_FRAMES), f32(rl.GetScreenWidth())/2, f32(rl.GetScreenHeight())/2, 24, ui.ACCENT)
		rl.EndDrawing()
		if rl.IsKeyPressed(.ESCAPE) || rl.WindowShouldClose() do return "Short cancelled"
	}
	when ODIN_OS == .Darwin {
		ok := oz_video_close(writer, SHORT_FRAMES, message)
		writer = nil
		if ok == 0 do return strings.clone(string(cstring(message)), context.temp_allocator)
	} else {
		state, _, errors, problem := os.process_exec({working_dir = dir, command = {"ffmpeg", "-loglevel", "error", "-y", "-framerate", "24", "-i", "%03d.png", "-pix_fmt", "yuv420p", "-q:v", "3", "-movflags", "+faststart", "short.mp4"}}, context.temp_allocator)
		if problem != nil do return "Cannot launch FFmpeg. Install it and check PATH."
		if !state.success do return fmt.tprintf("FFmpeg failed: %s", strings.trim_space(string(errors)))
	}
	file, open_err := os.open(out)
	if open_err != nil do return "Encoder produced no MP4"
	size, size_err := os.file_size(file)
	os.close(file)
	if size_err != nil || size <= 32 do return "Encoder produced an empty MP4"
	if os.rename(out, path) != nil do return "Cannot save MP4. Check folder permissions and whether the file is in use."
	return ""
}

short_dialog :: proc(app: ^App) {
	path, ok := save_file_dialog("Short.mp4", "Short video\x00*.mp4\x00Short still\x00*.png\x00", "mp4", "Export Short (.mp4 or .png)")
	if !ok { if why := dialog_unavailable(); why != "" do set_status(app, "%s", why); return }
	defer delete(path)
	if why := short_export(app, path); why != "" do set_status(app, "%s", why)
	else do set_status(app, "Saved %s", filepath.base(path))
}
