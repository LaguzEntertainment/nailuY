package ui

// The interface font: one raylib font made of the letters the interface can
// show. Its letters come from the first font file that has them: the main
// font (the language's own, else the theme's, else a monospace system font),
// then system fonts for other scripts (script_fonts, lang.odin). So the
// names in the Language menu (日本語, Русский, 한국어) show in every
// language, as do the letters of a translation the main font lacks.

import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import rl "vendor:raylib"
import stbtt "vendor:stb/truetype"

@(private = "file")
Font_File :: struct {
	data: []u8, // a plain font file (the first font of a .ttc collection)
	info: stbtt.fontinfo,
}

@(private = "file")
font_file_open :: proc(path: string) -> (f: Font_File, ok: bool) {
	if path == "" do return
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return
	if len(data) >= 4 && string(data[:4]) == "ttcf" {
		data = ttc_first_font(data, context.temp_allocator)
		if data == nil do return
	}
	f.data = data
	if !stbtt.InitFont(&f.info, raw_data(data), 0) do return
	return f, true
}

// The font for `wanted` letters at `size` px: from the first of `main_names`
// that opens, and letters it lacks from the first of `fallback_names` that
// has them. ok: false when no main font opened.
build_ui_font :: proc(main_names, fallback_names: []string, wanted: []rune, size: i32) -> (font: rl.Font, ok: bool) {
	files := make([dynamic]Font_File, context.temp_allocator)
	for name in main_names do if f, fok := font_file_open(name); fok { append(&files, f); break }
	if len(files) == 0 do return
	// Each letter's font: the main one if it has it, else the first fallback with it.
	owner := make([]int, len(wanted), context.temp_allocator)
	opened := make(map[string]int, context.temp_allocator) // fallback path -> files index (-1: doesn't open)
	for r, i in wanted {
		owner[i] = -1 // letters no font has are left out (raylib draws its "?"; asking
		// for them only got a warning, such as U+FE75, which isn't a letter)
		if stbtt.FindGlyphIndex(&files[0].info, r) != 0 { owner[i] = 0; continue }
		for name in fallback_names {
			k, seen := opened[name]
			if !seen {
				k = -1
				if f, fok := font_file_open(name); fok { append(&files, f); k = len(files) - 1 }
				opened[name] = k
			}
			if k >= 0 && stbtt.FindGlyphIndex(&files[k].info, r) != 0 { owner[i] = k; break }
		}
	}
	// Each font's letters drawn by raylib, then one atlas for all of them.
	all := make([dynamic]rl.GlyphInfo, context.temp_allocator)
	for &f, k in files {
		cps := make([dynamic]rune, context.temp_allocator)
		for r, i in wanted do if owner[i] == k do append(&cps, r)
		if len(cps) == 0 do continue
		n: i32
		g := rl.LoadFontData(raw_data(f.data), i32(len(f.data)), size, raw_data(cps), i32(len(cps)), .DEFAULT, &n)
		if g == nil do continue
		append(&all, ..g[:n])
		rl.MemFree(g) // the letters' images now belong to `all`
	}
	if len(all) == 0 do return
	glyphs := ([^]rl.GlyphInfo)(rl.MemAlloc(u32(len(all) * size_of(rl.GlyphInfo)))) // freed by UnloadFont
	copy(glyphs[:len(all)], all[:])
	PADDING :: 4
	recs: [^]rl.Rectangle
	atlas := rl.GenImageFontAtlas(glyphs, &recs, i32(len(all)), size, PADDING, 0)
	font = {baseSize = size, glyphCount = i32(len(all)), glyphPadding = PADDING, texture = rl.LoadTextureFromImage(atlas), recs = recs, glyphs = glyphs}
	rl.UnloadImage(atlas)
	return font, true
}

// The letters the interface needs: ASCII, accented Latin and Cyrillic, a few symbols, the translation's
// letters and those of every language's name.
ui_letters :: proc() -> []rune {
	out := make([dynamic]rune, context.temp_allocator)
	for r in rune(32) ..= 126 do append(&out, r)
	for r in rune(0xA0) ..= 0x17F do append(&out, r) // Latin-1 and Latin Extended-A: accented letters in file names
	for r in rune(0x400) ..= 0x4FF do append(&out, r) // Cyrillic (Russian, Ukrainian: ґ є і ї, ...)
	for r in ([]rune{0x1A0, 0x1A1, 0x1AF, 0x1B0}) do append(&out, r) // Vietnamese ơ ư
	for r in rune(0x1EA0) ..= 0x1EF9 do append(&out, r) // and its letters with two accents (ế, ộ, ...)
	for r in rune(0x05D0) ..= 0x05EA do append(&out, r) // Hebrew letters, and Arabic in its drawn forms:
	for r in rune(0xFE70) ..= 0xFEFC do append(&out, r) // file names in these scripts show in any language
	add :: proc(out: ^[dynamic]rune, r: rune) { if r > 126 && !slice.contains(out[:], r) do append(out, r) }
	for r in ([]rune{'°', '×', '…', '→', '←', '↑', '↓', '–'}) do add(&out, r)
	for r in lang_runes do add(&out, r)
	for l in langs do for r in display_text(l.name) do add(&out, r) // as drawn (Arabic forms)
	return out[:]
}

// System fonts for the letters beyond the main font: for each language's
// name in its own language's style, then for the translation in use.
ui_fallback_fonts :: proc() -> []string {
	out := make([dynamic]string, context.temp_allocator)
	append(&out, ..script_fonts(lang_runes[:], lang_code))
	for l in langs {
		name_runes := make([dynamic]rune, context.temp_allocator)
		for r in l.name do append(&name_runes, r)
		append(&out, ..script_fonts(name_runes[:], l.code))
	}
	// Last: fonts with most scripts, for any letter still missing (Vietnamese
	// accents, rare Latin or Cyrillic letters the monospace font lacks).
	when ODIN_OS == .Windows {
		append(&out, "C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/arial.ttf", "C:/Windows/Fonts/tahoma.ttf")
	} else when ODIN_OS == .Darwin {
		append(&out, "/System/Library/Fonts/Supplemental/Arial Unicode.ttf", "/System/Library/Fonts/Supplemental/Arial.ttf")
	} else {
		append(&out, ..system_fonts(SANS_FONT_NAMES[:]))
	}
	return out[:]
}

// ---------------------------------------------------------------------------
// Linux: the fonts installed are found in the system's font folders, so the
// interface gets a real monospace font wherever the distro put it (the paths
// differ: /usr/share/fonts/truetype/dejavu, /usr/share/fonts/liberation-mono-
// fonts, ...). Fontconfig's own choice is not asked: the folder holds every
// font anyway.

@(private = "file")
Font_Name :: struct { name, path: string } // name: lower case, for the wanted lists

// The monospace interface font, most wanted first: the usual fonts by name,
// else any regular font (a proportional one still beats the built-in pixel
// font). Empty when the folders hold no font at all.
MONO_FONT_NAMES := []string {
	"jetbrainsmono-regular.ttf", "cascadiamono.ttf", "firacode-regular.ttf",
	"sourcecodepro-regular.ttf", "hack-regular.ttf", "ubuntumono-r.ttf",
	"dejavusansmono.ttf", "liberationmono-regular.ttf", "notosansmono-regular.ttf",
	"adwaitamono-regular.ttf", "meslolgs nf regular.ttf", "inconsolata-regular.ttf",
	"terminus.ttf",
}

// Fonts with most of the scripts, for letters the interface font lacks.
SANS_FONT_NAMES := []string {
	"dejavusans.ttf", "notosans-regular.ttf", "liberationsans-regular.ttf",
	"freesans.ttf", "adwaitasans-regular.ttf", "arial.ttf",
}

@(private = "file")
linux_font_dirs :: proc() -> []string {
	out := make([dynamic]string, context.temp_allocator)
	append(&out, "/usr/share/fonts", "/usr/local/share/fonts", "/run/host/fonts")
	if home := os.get_env("HOME", context.temp_allocator); home != "" {
		p, _ := filepath.join({home, ".local/share/fonts"}, context.temp_allocator)
		q, _ := filepath.join({home, ".fonts"}, context.temp_allocator)
		append(&out, p, q)
	}
	if data := os.get_env("XDG_DATA_HOME", context.temp_allocator); data != "" {
		p, _ := filepath.join({data, "fonts"}, context.temp_allocator)
		append(&out, p)
	}
	return out[:]
}

@(private = "file")
is_font_name :: proc(name: string) -> bool {
	l := strings.to_lower(name, context.temp_allocator)
	return strings.has_suffix(l, ".ttf") || strings.has_suffix(l, ".ttc") || strings.has_suffix(l, ".otf")
}

@(private = "file")
font_files_walk :: proc(dir: string, out: ^[dynamic]Font_Name, depth: int) {
	if depth > 6 do return
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return
	for e in entries {
		p, _ := filepath.join({dir, e.name}, context.temp_allocator)
		if e.type == .Directory {
			font_files_walk(p, out, depth + 1)
		} else if is_font_name(e.name) {
			append(out, Font_Name{strings.to_lower(e.name, context.temp_allocator), strings.clone(p, context.temp_allocator)})
		}
	}
}

// The font files installed, by their file name (lower case).
@(private = "file")
installed_fonts :: proc() -> [dynamic]Font_Name {
	files := make([dynamic]Font_Name, context.temp_allocator)
	for dir in linux_font_dirs() do if os.exists(dir) do font_files_walk(dir, &files, 0)
	return files
}

// The fonts named in `names`, in that order (paths, allocated with `allocator`).
system_fonts :: proc(names: []string, allocator := context.temp_allocator) -> []string {
	files := installed_fonts()
	out := make([dynamic]string, allocator)
	for want in names do for f in files do if f.name == want do append(&out, strings.clone(f.path, allocator))
	return out[:]
}

// The interface's monospace font: MONO_FONT_NAMES, else any regular font.
system_mono_fonts :: proc(allocator := context.temp_allocator) -> []string {
	out := system_fonts(MONO_FONT_NAMES[:], allocator)
	if len(out) > 0 do return out
	files := installed_fonts()
	any := make([dynamic]string, allocator)
	for f in files {
		if !strings.has_suffix(f.name, ".ttf") do continue
		// Not a style of its own (a bold or italic face over the regular one).
		style := false
		for w in ([]string{"bold", "italic", "oblique", "light", "thin", "black", "medium", "semibold", "extrabold", "[", "condensed", "narrow"}) do if strings.contains(f.name, w) do style = true
		if style do continue
		append(&any, strings.clone(f.path, allocator))
	}
	return any[:]
}
