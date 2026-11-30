#!/bin/sh
# GZH_PORT: build DXVK Native (D3D8 + D3D9 on Vulkan, SDL2 window system).
# DXVK (zlib licence, https://github.com/doitsujin/dxvk) is a git submodule at
# port/external/dxvk, pinned to the commit tested with this port. Its bundled
# DirectX headers come from Wine/MinGW (LGPL 2.1).
#
# usage: port/build_dxvk.sh [build dir]     (default: port/external/dxvk-build)
#   then: cmake -S port -B build -DGZH_BUILD_DEVICE=ON -DGZH_USE_DXVK=ON
# needs: meson, ninja, glslang (glslangValidator), SDL2 development files.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
src="$here/external/dxvk"
out="${1:-$here/external/dxvk-build}"
git -C "$here/../.." submodule update --init generals_zero_hour/port/external/dxvk
git -C "$src" submodule update --init --recursive --depth 1
meson setup "$out" "$src" --buildtype=release \
  -Denable_dxgi=false -Denable_d3d10=false -Denable_d3d11=false \
  -Denable_d3d8=true -Denable_d3d9=true \
  -Dnative_sdl2=enabled -Dnative_sdl3=disabled -Dnative_glfw=disabled \
  -Dnative_xcb=disabled -Dnative_wayland=disabled
ninja -C "$out"
