package ozone

import "core:encoding/json"
import "core:os"
import "core:path/filepath"
import "core:strings"

Artist_Preset :: struct {
	version: int,
	params: Unwrap_Params,
	images: Image_Format,
	auto, layout, lightmap, drop_copies: bool,
	strip_limit: f32,
}

DEFAULT_PRESET :: Artist_Preset{version = 1, params = DEFAULT_UNWRAP, auto = true, strip_limit = STRAIGHTEN_LIMIT}

artist_preset :: proc(app: ^App) -> Artist_Preset {
	return {1, app.params, image_format, app.auto_unwrap, app.save_png, app.save_lightmap, app.drop_copies, app.straighten_limit}
}

apply_preset :: proc(app: ^App, p: Artist_Preset) {
	turn := app.params.up != p.params.up
	target_memory_clear(app)
	app.params, image_format, app.auto_unwrap = p.params, p.images, p.auto
	app.save_png, app.save_lightmap, app.drop_copies = p.layout, p.lightmap, p.drop_copies
	app.straighten_limit = p.strip_limit
	if turn && app.has_mesh do build_gpu(app)
}

preset_read :: proc(path: string) -> (p: Artist_Preset, ok: bool) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil || len(data) > 65536 || json.unmarshal(data, &p) != nil || p.version != 1 do return
	q := p.params
	if q.resolution < 64 || q.resolution > 16384 || q.padding < 0 || q.padding > 16 ||
	   q.tile_count < 0 || q.tile_count > 100 || q.density < 0 || q.density > 65536 ||
	   p.strip_limit < 0.01 || p.strip_limit > 0.2 { return }
	for v in ([6]f32{q.quality, q.hide, q.texture_edges, q.feature_lines, q.follow_field, q.straighten}) do if !(v >= 0 && v <= 1) do return
	// Unknown enum numbers must never reach UI array indexing.
	if !valid_setting(p.images) || !valid_setting(q.mode) || !valid_setting(q.flatten) ||
	   !valid_setting(q.up) || !valid_setting(q.packer) || !valid_setting(q.material_squares) ||
	   !valid_setting(q.parts) || !valid_setting(q.hidden) || !valid_setting(q.pack_cuts) ||
	   !valid_setting(q.stack_tile) { return }
	return p, true
}

valid_setting :: proc(v: $T) -> bool {
	for x in T do if v == x do return true
	return false
}

preset_dialog :: proc(app: ^App, action: enum {Save, Load, Rename}) {
	history := preset_history_path()
	filter :: "OzoneUV preset\x00*.ozpreset\x00"
	src := ""
	defer delete(src)
	if action != .Save {
		ok: bool
		src, ok = pick_file_dialog("OzoneUV preset", {"ozpreset"}, "Select an OzoneUV preset")
		if !ok do return
		p, valid := preset_read(src)
		if !valid || filepath.ext(src) != ".ozpreset" { set_status(app, "Invalid preset"); return }
		if action == .Load {
			apply_preset(app, p)
			link := Preset_Link{preset = src}
			for saved in preset_history_read(history) do if saved.preset == src { link = saved; break }
			preset_activate(app, link)
			set_status(app, "Loaded %s", filepath.base(src))
			return
		}
	}
	path, chosen := save_file_dialog(action == .Save ? "Settings.ozpreset" : src, filter, "ozpreset", "Name your OzoneUV preset")
	if !chosen do return
	defer delete(path)
	if !strings.has_suffix(path, ".ozpreset") { set_status(app, "Use the .ozpreset extension"); return }
	if action == .Rename {
		if os.exists(path) || os.rename(src, path) != nil { set_status(app, "Choose an unused name in the same folder"); return }
		if app.active_preset.preset == src do preset_activate(app, {path, app.active_preset.model})
		if !preset_renamed(history, src, path) { set_status(app, "Renamed preset, but could not update history"); return }
	} else {
		data, err := json.marshal(artist_preset(app), {use_enum_names = true}, context.temp_allocator)
		if err != nil || os.write_entire_file(path, data) != nil { set_status(app, "Cannot save preset"); return }
		link := Preset_Link{preset = path}
		if app.has_mesh do link.model, _ = filepath.abs(app.mesh_path, context.temp_allocator)
		preset_activate(app, link)
		if !preset_remember(history, link) { set_status(app, "Saved preset, but could not remember it for startup"); return }
	}
	set_status(app, "Preset saved as %s", filepath.base(path))
}

artist_selftest :: proc(check: proc(failures: ^int, ok: bool, what: string, args: ..any), failures: ^int) {
	p := DEFAULT_PRESET
	p.params.parts, p.params.darts, p.params.tile_count, p.layout = .All, true, 3, true
	p.images = .EXR
	dir, err := os.make_directory_temp("", "ozone-preset-*", context.temp_allocator)
	if err != nil { check(failures, false, "preset test folder"); return }
	defer os.remove(dir)
	path, _ := filepath.join({dir, "test.ozpreset"}, context.temp_allocator)
	defer os.remove(path)
	data, enc := json.marshal(p, {use_enum_names = true}, context.temp_allocator)
	written := enc == nil && os.write_entire_file(path, data) == nil
	q, ok := preset_read(path)
	check(failures, written && ok && p == q, "artist preset round trip")
	history, _ := filepath.join({dir, "history.json"}, context.temp_allocator)
	defer os.remove(history)
	link := Preset_Link{path, "Model with spaces.glb"}
	remembered := preset_remember(history, link) &&
	              preset_remember(history, {"other.ozpreset", ""}) &&
	              preset_remember(history, link)
	links := preset_history_read(history)
	check(failures, remembered && len(links) == 2 && links[0] == link && links[1].model == "", "most recent preset first with one model per preset")
	app: App
	defer { delete(app.status); delete(app.active_preset.preset); delete(app.active_preset.model) }
	saved_format := image_format
	defer image_format = saved_format
	preset_restore(&app, history)
	check(failures, artist_preset(&app) == p && app.active_preset == link && !app.has_mesh, "startup restores settings without loading a model")
	preset_renamed_ok := preset_renamed(history, path, "renamed.ozpreset")
	renamed := preset_history_read(history)
	check(failures, preset_renamed_ok && len(renamed) == 2 && renamed[0] == Preset_Link{"renamed.ozpreset", link.model}, "renaming keeps the model link")
	apply_preset(&app, DEFAULT_PRESET)
	preset_restore(&app, history)
	check(failures, artist_preset(&app) == DEFAULT_PRESET, "missing startup preset leaves settings intact")
	edge_order_selftest(check, failures)
}
