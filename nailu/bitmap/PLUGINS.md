# Image plugins, API 1

A host loads a trusted path once with `bitmap.image_plugin_load` and passes
the descriptor to `bitmap.image_save_filtered`. An absolute executable
path selects a PNG filter. An absolute JSON path declares a filter or
encoder. For example, this descriptor uses a separately installed ImageMagick
executable. Adjust its location and version to match your installation.

```json
{
  "api": 1,
  "id": "local.magick.dds",
  "name": "ImageMagick DDS",
  "vendor": "Local",
  "version": "1",
  "executable": "/usr/bin/magick",
  "input_bits": 8,
  "output": "dds",
  "determinism": "unknown",
  "license": "ImageMagick",
  "capabilities": "DDS encoding",
  "dependencies": "ImageMagick 7"
}
```

The required fields are api, id, name, version, executable and output.
The host invokes the executable directly with two separate path arguments.

```text
executable input.png output.dds
```

- The host provides one packed RGB or RGBA image with no color conversion.
  Input bits may be 8, 16 or 0 for either. Channels retain the recipe order.
- Output is `png`, `dds` or `ktx2`. The output extension must agree.
  PNG must retain the input dimensions, channels and bit depth. For encoded
  textures the host checks container magic and dimensions. The encoder owns
  mip generation, pixel format and payload correctness.
- Exit with code zero after closing the output. A failed launch, nonzero
  exit, five-minute timeout or rejected result leaves the destination alone.
  The host cleans up the two temporary files. Do not write other files there.
- Determinism is a declaration by the plugin author. External results are
  outside the built-in reproducibility guarantee. Record the version and
  dependencies alongside production assets.

The host does not link, download or bundle the executable. This interface
provides no security sandbox. Review each program's licensing and distribution
terms independently.
