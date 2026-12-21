package ozone

import "core:encoding/json"
import "core:os"
import "core:path/filepath"
import "core:strings"

// Keep workstation paths out of portable .ozpreset files. The first entry
// is the last successful save. Loading a preset is a session-only choice.
Preset_Link :: struct {
	preset, model: string,
}

preset_history_path :: proc() -> string {
	gui := prefs_path()
	if gui == "" do return ""
	path, _ := filepath.join({filepath.dir(gui), "presets.json"}, context.temp_allocator)
	return path
}

preset_history_read :: proc(path: string) -> []Preset_Link {
	if path == "" do return nil
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return nil
	links: []Preset_Link
	if json.unmarshal(data, &links, allocator = context.temp_allocator) != nil do return nil
	return links
}

preset_history_write :: proc(path: string, links: []Preset_Link) -> bool {
	if path == "" do return false
	data, err := json.marshal(links, {}, context.temp_allocator)
	if err != nil do return false
	_ = os.make_directory_all(filepath.dir(path))
	return os.write_entire_file(path, data) == nil
}

preset_remember :: proc(path: string, link: Preset_Link) -> bool {
	links := make([dynamic]Preset_Link, context.temp_allocator)
	append(&links, link)
	for old in preset_history_read(path) do if old.preset != link.preset do append(&links, old)
	return preset_history_write(path, links[:])
}

preset_renamed :: proc(path, src, dst: string) -> bool {
	links := preset_history_read(path)
	for &link in links do if link.preset == src {
		link.preset = dst
		return preset_history_write(path, links)
	}
	return true
}

preset_activate :: proc(app: ^App, link: Preset_Link) {
	next := Preset_Link{strings.clone(link.preset), strings.clone(link.model)}
	delete(app.active_preset.preset)
	delete(app.active_preset.model)
	app.active_preset = next
}

preset_restore :: proc(app: ^App, history: string) {
	links := preset_history_read(history)
	if len(links) == 0 do return
	link := links[0]
	p, ok := preset_read(link.preset)
	if !ok {
		set_status(app, "Last preset unavailable: %s", filepath.base(link.preset))
		return
	}
	apply_preset(app, p)
	preset_activate(app, link)
	set_status(app, "Restored %s", filepath.base(link.preset))
}

preset_load_model :: proc(app: ^App) {
	link := app.active_preset
	if link.model == "" || app.job != nil do return
	p, ok := preset_read(link.preset)
	if !ok { set_status(app, "Preset unavailable: %s", filepath.base(link.preset)); return }
	// Opening the same mesh again would discard unsaved seam marks and edits.
	if current, _ := filepath.abs(app.mesh_path, context.temp_allocator); app.has_mesh && current == link.model {
		apply_preset(app, p)
		set_status(app, "Applied %s to the open model", filepath.base(link.preset))
		return
	}
	load_mesh(app, link.model, &p)
}
