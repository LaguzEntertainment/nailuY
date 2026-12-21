package ozone

// The menu bar at the top of the window: File, Presets, Theme, Language, Layout
// (nailuY's ui.menu_frame / menu_draw). The Theme and Language menus are
// nailuY's shared items; the Theme menu adds the settings panel's
// background picture, the Layout menu the panes' order (panes.odin).

import "nailu:ui"

@(private = "file")
Menu_Action :: enum { None, Open, Save, Save_As, Short, Preset_Save, Preset_Load, Preset_Model, Preset_Rename, Reset, Quit, Panel_Image, Panel_Image_None, Pane_Move, Pane_Reset, Pane_Arrows }

menu_quit: bool // File > Quit was chosen

@(private = "file")
item :: proc(label: string, action: Menu_Action, enabled := true, shortcut := "", tip := "", arg := 0) -> ui.Menu_Item {
	return {label = label, action = int(action), arg = arg, enabled = enabled, shortcut = shortcut, tip = tip}
}

@(private = "file")
menus :: proc(app: ^App) -> []ui.Menu {
	file := make([dynamic]ui.Menu_Item, context.temp_allocator)
	append(&file,
		item("Open...", .Open, shortcut = "Ctrl+O", tip = "Open a model (.obj, .gltf, .glb, .fbx, .dae, .abc)."),
		item("Save", .Save, app.has_result, shortcut = "Ctrl+S", tip = "Save the unwrapped model next to the original."),
		item("Save as...", .Save_As, app.has_result, tip = "Save the unwrapped model under a name and format you choose."),
		ui.Menu_Item{separator = true},
		item("Export Short...", .Short, app.has_result && app.gpu_ready && app.job == nil, tip = "1080 × 1920 model, UVs and metrics. Use .png for a still or .mp4 for a six-second turntable."),
		ui.Menu_Item{separator = true},
		item("Quit", .Quit))
	presets := make([]ui.Menu_Item, 6, context.temp_allocator)
	copy(presets, []ui.Menu_Item{
		item("Load preset...", .Preset_Load),
		item("Load last model from Preset", .Preset_Model, app.active_preset.model != "" && app.job == nil, tip = "Reopen the model saved with the active preset and restore its settings."),
		item("Save preset...", .Preset_Save),
		item("Rename preset...", .Preset_Rename),
		{separator = true},
		item("Reset to Defaults", .Reset, tip = "Restore unwrap and output settings. Keeps the mesh, marks and saved presets."),
	})
	themes := make([dynamic]ui.Menu_Item, context.temp_allocator)
	ui.theme_menu_items(&themes)
	no_bg := item("No background image", .Panel_Image_None, ui.panel_bg_user != "", tip = "Back to the theme's own background (or none).")
	no_bg.check, no_bg.checked = true, ui.panel_bg_path() == ""
	append(&themes,
		ui.Menu_Item{separator = true},
		item("Panel background image...", .Panel_Image, tip = "A picture behind the settings panel."),
		no_bg)
	languages := make([dynamic]ui.Menu_Item, context.temp_allocator)
	ui.language_menu_items(&languages)
	// Layout: mirroring (for anyone; automatic for right-to-left languages) and the panes' order (panes.odin).
	layout := make([dynamic]ui.Menu_Item, context.temp_allocator)
	ui.mirror_menu_items(&layout)
	append(&layout, ui.Menu_Item{separator = true})
	MOVE_LABELS := [Pane][2]string{.Panel = {"Move settings panel left", "Move settings panel right"}, .Model = {"Move model view left", "Move model view right"}, .UV = {"Move UV view left", "Move UV view right"}}
	shown := shown_panes()
	for p in Pane do for side in 0 ..< 2 {
		at_end := side == 0 ? shown[0] == p : shown[2] == p
		append(&layout, item(MOVE_LABELS[p][side], .Pane_Move, !at_end, arg = 2 * int(p) + side))
	}
	append(&layout, item("Default pane order", .Pane_Reset, pane_order != DEFAULT_PANES))
	arrows := item("Hide movement arrows", .Pane_Arrows, tip = "Hide the views' small arrow buttons (this menu still moves the panes).")
	arrows.check, arrows.checked = true, pane_arrows_hidden
	append(&layout, ui.Menu_Item{separator = true}, arrows)
	out := make([]ui.Menu, 5, context.temp_allocator)
	out[0] = {title = "File", items = file[:]}
	out[1] = {title = "Presets", items = presets}
	out[2] = {title = "Theme", items = themes[:], opened = ui.theme_scan} // theme files added meanwhile show up
	out[3] = {title = "Language", items = languages[:], opened = ui.lang_scan} // and language files
	out[4] = {title = "Layout", items = layout[:]}
	return out
}

// Start of a frame: opens / closes menus and runs the chosen item. busy:
// a menu was open or opened this frame (the keyboard shortcuts wait).
menu_frame :: proc(app: ^App) -> (busy: bool) {
	chosen: ui.Menu_Item
	picked: bool
	chosen, picked, busy = ui.menu_frame(menus(app))
	if !picked do return
	if chosen.action < 0 {
		r := ui.menu_shared_action(chosen)
		if r.event == .Theme do theme_changed(app)
		if r.status != "" do set_status(app, r.status, r.arg)
		return
	}
	switch Menu_Action(chosen.action) {
	case .None:
	case .Open: gui_open(app)
	case .Save: save_output(app, default_out_path(app.mesh_path))
	case .Save_As: gui_save_as(app)
	case .Short: short_dialog(app)
	case .Preset_Save: preset_dialog(app, .Save)
	case .Preset_Load: preset_dialog(app, .Load)
	case .Preset_Model: preset_load_model(app)
	case .Preset_Rename: preset_dialog(app, .Rename)
	case .Reset:
		apply_preset(app, DEFAULT_PRESET)
		set_status(app, "Default unwrap and output settings restored")
	case .Quit: menu_quit = true
	case .Panel_Image:
		if path, ok := pick_file_dialog("Images", {"png", "jpg", "jpeg", "bmp", "tga"}, "A picture for behind the settings panel"); ok {
			ui.panel_bg_set(path)
			set_status(app, "Panel background: %s (a theme's panel_image_dim sets how faint it is)", path)
			delete(path)
		} else if why := dialog_unavailable(); why != "" do set_status(app, "%s", why)
	case .Panel_Image_None: ui.panel_bg_set("")
	case .Pane_Move: pane_move(Pane(chosen.arg / 2), chosen.arg % 2 == 0 ? -1 : 1)
	case .Pane_Reset: pane_order = DEFAULT_PANES
	case .Pane_Arrows: pane_arrows_hidden = !pane_arrows_hidden
	}
	return
}

menu_draw :: proc(app: ^App) { ui.menu_draw(menus(app)) }

