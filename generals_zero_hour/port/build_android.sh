#!/bin/sh
# GZH_PORT: build the Android (arm64-v8a) APK.
#   ANDROID_HOME=<sdk> port/build_android.sh [work dir]
# Needs: Android SDK with an NDK (r27+), platform android-35 and build-tools; meson,
# ninja, cmake, glslang, Java 17 and Gradle 8. Submodules are initialised here.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
: "${ANDROID_HOME:?set ANDROID_HOME to the Android SDK}"
ndk="${ANDROID_NDK_HOME:-$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)}"
work="${1:-$here/build-android}"
prefix="$work/prefix"
abi=arm64-v8a
api=26
tc="-DCMAKE_TOOLCHAIN_FILE=$ndk/build/cmake/android.toolchain.cmake -DANDROID_ABI=$abi -DANDROID_PLATFORM=android-$api -DCMAKE_BUILD_TYPE=Release"
mkdir -p "$work"

git -C "$here/../.." submodule update --init generals_zero_hour/port/external/SDL2 \
    generals_zero_hour/port/external/freetype generals_zero_hour/port/external/dxvk generals_zero_hour/port/external/minimp3
git -C "$here/external/dxvk" submodule update --init --recursive --depth 1

echo "== SDL2"
cmake -S "$here/external/SDL2" -B "$work/sdl2" -G Ninja $tc -DCMAKE_INSTALL_PREFIX="$prefix" -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TEST=OFF
ninja -C "$work/sdl2" install

echo "== FreeType"
cmake -S "$here/external/freetype" -B "$work/freetype" -G Ninja $tc -DCMAKE_INSTALL_PREFIX="$prefix" -DBUILD_SHARED_LIBS=OFF \
  -DFT_DISABLE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON
ninja -C "$work/freetype" install

echo "== DXVK"
bin="$ndk/toolchains/llvm/prebuilt/linux-x86_64"
cat > "$work/android.cross" <<CROSS
[binaries]
c = '$bin/bin/aarch64-linux-android$api-clang'
cpp = '$bin/bin/aarch64-linux-android$api-clang++'
ar = '$bin/bin/llvm-ar'
strip = '$bin/bin/llvm-strip'
pkg-config = 'pkg-config'
[properties]
sys_root = '$bin/sysroot'
pkg_config_libdir = '$prefix/lib/pkgconfig'
[built-in options]
c_args = ['-I$prefix/include', '-I$prefix/include/SDL2']
cpp_args = ['-I$prefix/include', '-I$prefix/include/SDL2']
c_link_args = ['-L$prefix/lib']
cpp_link_args = ['-L$prefix/lib']
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'
CROSS
[ -d "$work/dxvk" ] || meson setup "$work/dxvk" "$here/external/dxvk" --cross-file "$work/android.cross" --buildtype=release \
  -Denable_dxgi=false -Denable_d3d10=false -Denable_d3d11=false -Denable_d3d8=true -Denable_d3d9=true \
  -Dnative_sdl2=enabled -Dnative_sdl3=disabled -Dnative_glfw=disabled -Dnative_xcb=disabled -Dnative_wayland=disabled
ninja -C "$work/dxvk"

echo "== game"
cmake -S "$here" -B "$work/game" -G Ninja $tc -DGZH_BUILD_DEVICE=ON -DGZH_USE_DXVK=ON -DGZH_DXVK_BUILD="$work/dxvk" \
  -DCMAKE_PREFIX_PATH="$prefix" -DCMAKE_FIND_ROOT_PATH="$prefix"
ninja -C "$work/game" main

echo "== APK"
libs="$here/android/app/src/main/jniLibs/$abi"
mkdir -p "$libs"
strip="$bin/bin/llvm-strip"
cp "$prefix/lib/libSDL2.so" "$work/dxvk/src/d3d8/libdxvk_d3d8.so" "$work/dxvk/src/d3d9/libdxvk_d3d9.so" "$work/game/libmain.so" "$libs/"
for f in "$libs"/*.so; do "$strip" --strip-unneeded "$f"; done
echo "sdk.dir=$ANDROID_HOME" > "$here/android/local.properties"
(cd "$here/android" && gradle --no-daemon assembleDebug)
ls -la "$here/android/app/build/outputs/apk/debug/"
