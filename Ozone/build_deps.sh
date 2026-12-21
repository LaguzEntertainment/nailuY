#!/usr/bin/env sh
# Prepares a Linux or macOS build: OzoneUV's C and C++ dependencies (xatlas,
# ufbx, stb_image) are nailuY's, built as static libraries by
# ../nailu/build_deps.sh, which on Linux also builds Odin's vendor:stb
# libraries. build.sh runs it before every build; it only rebuilds what is
# missing or older than its sources ("force" rebuilds everything).
set -e
cd "$(dirname "$0")"
sh ../nailu/build_deps.sh "$@"

if [ "$(uname -s)" = Darwin ]; then
	mkdir -p lib
	if [ "${1:-}" = force ] || [ ! -f lib/short_writer.a ] || [ native/short_writer.m -nt lib/short_writer.a ]; then
		clang -O2 -fobjc-arc -fblocks -c native/short_writer.m -o lib/short_writer.o
		ar rcs lib/short_writer.a lib/short_writer.o
	fi
fi
