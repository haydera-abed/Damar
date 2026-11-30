#!/bin/sh
# GZH_PORT: fetch and build DXVK Native (D3D8 + D3D9 on Vulkan, SDL2 window system).
# DXVK is zlib-licensed (https://github.com/doitsujin/dxvk); its bundled DirectX
# headers come from Wine/MinGW (LGPL 2.1). It is not stored in this repository.
#
# usage: port/build_dxvk.sh <work dir>
#   then: cmake -S port -B build -DGZH_USE_DXVK=ON -DGZH_DXVK_DIR=<work dir>/dxvk -DGZH_DXVK_BUILD=<work dir>/dxvk-build
# needs: git, meson, ninja, glslang (glslangValidator), SDL2 development files.
set -e
DXVK_COMMIT=a541938   # version tested with this port
work="${1:?work directory}"
mkdir -p "$work"
cd "$work"
if [ ! -d dxvk ]; then
  git clone https://github.com/doitsujin/dxvk dxvk
fi
git -C dxvk checkout "$DXVK_COMMIT"
git -C dxvk submodule update --init --recursive --depth 1
meson setup dxvk-build dxvk --buildtype=release \
  -Denable_dxgi=false -Denable_d3d10=false -Denable_d3d11=false \
  -Denable_d3d8=true -Denable_d3d9=true \
  -Dnative_sdl2=enabled -Dnative_sdl3=disabled -Dnative_glfw=disabled \
  -Dnative_xcb=disabled -Dnative_wayland=disabled
ninja -C dxvk-build
