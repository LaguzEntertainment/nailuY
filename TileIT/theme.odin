package tileit

// TileIT's look: nailuY's ui (the same panel, menus, tooltips, theme
// files and languages as OzoneUV) with TileIT's palette, amber on
// near-black like an old monochrome terminal. Contrast first: text is bright
// amber (9.8:1), the active choice inverted, and disabled controls stay
// readable in a dimmer amber (5.7:1) instead of fading to grey. Built in:
// Dark (themes/dark.ini) and Light (themes/light.ini); theme files
// re-colour either (Theme menu).

import "base:runtime"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "nailu:ui"

Theme :: ui.Theme

THEME_DARK :: Theme {
	background = {0x07, 0x09, 0x0C, 255},
	panel = {0x02, 0x04, 0x06, 255},
	panel_hover = {0x08, 0x0D, 0x09, 255},
	text = {0xFF, 0x9E, 0x58, 255},
	text_bright = {0xF2, 0xF3, 0x80, 255},
	border = {0xC9, 0x9A, 0x55, 255},
	text_dim = {0x9B, 0x88, 0x49, 255},
	line_dim = {0x9B, 0x88, 0x49, 255},
	text_on_text = {0x07, 0x09, 0x0C, 255},
	font_size = 18,
	small_size = 15,
	row_height = 27,
	panel_width = 400,
	panel_image_dim = 0.7,
}

THEME_DARK_INI :: #load("themes/dark.ini", string)
THEME_LIGHT_INI :: #load("themes/light.ini", string)

// The current theme (ui.theme_set fills it).
theme := THEME_DARK
@(private = "file") theme_dark_value := THEME_DARK

// nailuY's ui learns TileIT's name, languages and theme before anything runs.
@(init)
ui_settings :: proc "contextless" () {
	context = runtime.default_context()
	ui.app_name = "TileIT"
	ui.builtin_po = #load_directory("lang")
	ui.theme_register(&theme, &theme_dark_value, THEME_DARK_INI, THEME_LIGHT_INI)
}

// nailuY's ui under shorter names (procedures and types; its variables,
// such as the colours ACCENT... and FONT_SIZE, are written ui.X).
tr :: ui.tr
text_width :: ui.text_width
draw_text :: ui.draw_text
draw_text_centred :: ui.draw_text_centred
Panel :: ui.Panel
panel_begin :: ui.panel_begin
panel_section :: ui.panel_section
panel_field :: ui.panel_field
panel_button :: ui.panel_button
panel_choice :: ui.panel_choice
panel_check :: ui.panel_check
panel_slider :: ui.panel_slider
panel_number :: ui.panel_number
panel_note :: ui.panel_note
panel_end :: ui.panel_end
ui_tip :: ui.ui_tip

// ---------------------------------------------------------------------------
// Settings between sessions: the window, the theme, the language, the
// layout and the view options, in gui.ini in the settings folder
// (%LOCALAPPDATA%\TileIT on Windows, ~/.config/TileIT on Linux,
// ~/Library/Application Support/TileIT on macOS). Plain "key value" lines;
// a line this version can't read is skipped.

Gui_Prefs :: struct {
	window:     [2]f32, // 0: not stored
	theme:      f32, // the Theme choice + 1; 0: not stored
	language:   string, // the language's code; "" = English. Temp-allocated when loaded
	theme_file: string, // the theme file picked ("" = theme.ini). Temp-allocated when loaded
	background: string, // Theme > panel background picture ("" = the theme's). Temp-allocated when loaded
	mirror:     f32, // Layout > mirror + 1; 0: not stored
	tiles:      f32, // the preview's copies per side; 0: not stored
	swap:       f32, // 1 off, 2 on; 0: not stored
	tile_input: f32, // 1 off, 2 on; 0: not stored
}

@(private = "file")
prefs_path :: proc(allocator := context.temp_allocator) -> string {
	dir := ui.settings_dir(allocator)
	if dir == "" do return ""
	p, _ := filepath.join({dir, "gui.ini"}, allocator)
	return p
}

gui_prefs_load :: proc() -> (p: Gui_Prefs, ok: bool) {
	path := prefs_path()
	if path == "" do return
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return
	text := string(data)
	for line in strings.split_lines_iterator(&text) {
		f := strings.fields(line, context.temp_allocator)
		if len(f) < 2 do continue
		if f[0] == "language" { p.language = f[1]; continue }
		if f[0] == "theme_file" { p.theme_file = strings.trim_space(strings.trim_space(line)[len(f[0]):]); continue } // a path may hold spaces
		if f[0] == "background" { p.background = strings.trim_space(strings.trim_space(line)[len(f[0]):]); continue }
		v := make([]f32, len(f) - 1, context.temp_allocator)
		bad := false
		for s, i in f[1:] { x, xok := strconv.parse_f32(s); if !xok do bad = true; v[i] = x }
		if bad do continue
		switch f[0] {
		case "window": if len(v) >= 2 do p.window = {v[0], v[1]}
		case "theme": p.theme = v[0]
		case "mirror": p.mirror = v[0]
		case "tiles": p.tiles = v[0]
		case "swap": p.swap = v[0]
		case "tile_input": p.tile_input = v[0]
		}
	}
	return p, true
}

gui_prefs_save :: proc(p: Gui_Prefs) {
	path := prefs_path()
	if path == "" do return
	_ = os.make_directory_all(filepath.dir(path))
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "window ")
	strings.write_int(&b, int(p.window.x)); strings.write_byte(&b, ' '); strings.write_int(&b, int(p.window.y))
	lines := [?]struct { key: string, v: f32 }{{"theme", p.theme}, {"mirror", p.mirror}, {"tiles", p.tiles}, {"swap", p.swap}, {"tile_input", p.tile_input}}
	for l in lines { strings.write_byte(&b, '\n'); strings.write_string(&b, l.key); strings.write_byte(&b, ' '); strings.write_int(&b, int(l.v)) }
	strings.write_string(&b, "\nlanguage ")
	strings.write_string(&b, p.language == "" ? "en" : p.language)
	strings.write_string(&b, "\ntheme_file ")
	strings.write_string(&b, p.theme_file)
	strings.write_string(&b, "\nbackground ")
	strings.write_string(&b, p.background)
	strings.write_byte(&b, '\n')
	_ = os.write_entire_file(path, b.buf[:])
}
