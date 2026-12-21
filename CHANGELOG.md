# Release notes

## Unreleased

### Adjustments

- OzoneUV now groups file controls in two columns. Preset management lives in the Presets menu, with Load preset also available on the left. Export Short is in the File menu.
- Layout image and Lightmap UVs start off. Reset to Defaults restores unwrap and output settings while keeping saved presets and mesh edits.
- Numeric fields select the current value on the first click. They support caret movement, selection, clipboard shortcuts, decimal commas and Escape to cancel.
- Seam marking uses individual edge clicks. Keep and Erase remain area brushes.

### Bug fixes

- Fixed missing Short MP4s on macOS when FFmpeg was unavailable. Failed exports now report errors and preserve existing videos.
- Fixed long waits during part segmentation on dense models. The new stable sort preserves edge order for equal weights.
- Fixed Alt-click interception by X11 window managers in the focused model view. Clicking a partially marked loop now completes it. Repeating the action clears the loop.
- A failed unwrap keeps the last successful result and its settings together. Automatic unwrap waits for a settings change before retrying.
- Lightmap generation now clears material grouping and density overrides to keep lightmap UVs on one tile.
- Fixed Windows file-dialog buffer compatibility with newer Odin bindings.

### New features

- OzoneUV displays the active unwrap step, elapsed times, dart activity and CPU use. On Windows it also shows time spent in GPU raster calls.
- Save, load and rename presets. OzoneUV restores the last saved preset at startup. **Presets → Load last model from Preset** reopens the associated model on demand. Paths stay local.
- In Edges mode, Alt-click or Shift-click selects a connected loop. The preview shows the affected edges and one undo reverses the entire selection.
- Choose an exact count of 1–100 UDIM tiles in the GUI or with `--tiles N`. Each tile needs an independent chart.
- Export a 1080 × 1920 PNG or six-second MP4 turntable with the model, UV layout and metrics. macOS uses native H.264 encoding. Windows and Linux use FFmpeg.
- Adsorption supports standalone PNG filters and DDS or KTX2 encoders through the [nailuY plugin interface](nailu/bitmap/PLUGINS.md). Set `ADSORPTION_PLUGIN` to opt in.
