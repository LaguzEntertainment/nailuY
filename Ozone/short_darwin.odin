package ozone

import "core:os"
import "core:path/filepath"
import "core:strings"

foreign import video {
	"lib/short_writer.a",
	"system:AVFoundation.framework",
	"system:CoreVideo.framework",
	"system:CoreMedia.framework",
	"system:Foundation.framework",
	"system:objc",
}
foreign video {
	oz_video_open :: proc "c" (path: cstring, w, h: i32, message: [^]u8) -> rawptr ---
	oz_video_append :: proc "c" (handle: rawptr, rgba: rawptr, frame: i32, message: [^]u8) -> i32 ---
	oz_video_close :: proc "c" (handle: rawptr, frames: i32, message: [^]u8) -> i32 ---
}

// Exercise the native encoder in macOS CI without requiring a window.
short_writer_selftest :: proc() -> bool {
	dir, err := os.make_directory_temp("", "ozone-video-*", context.temp_allocator)
	if err != nil do return false
	defer os.remove(dir)
	path, _ := filepath.join({dir, "test.mp4"}, context.temp_allocator)
	defer os.remove(path)
	msg: [512]u8
	writer := oz_video_open(strings.clone_to_cstring(path, context.temp_allocator), 128, 128, raw_data(msg[:]))
	if writer == nil do return false
	pixels := make([]u8, 128 * 128 * 4, context.temp_allocator)
	for i in 0 ..< 3 {
		if oz_video_append(writer, raw_data(pixels), i32(i), raw_data(msg[:])) == 0 {
			oz_video_close(writer, 0, raw_data(msg[:]))
			return false
		}
	}
	if oz_video_close(writer, 3, raw_data(msg[:])) == 0 do return false
	data, read_err := os.read_entire_file(path, context.temp_allocator)
	return read_err == nil && len(data) > 32 && string(data[4:8]) == "ftyp"
}
