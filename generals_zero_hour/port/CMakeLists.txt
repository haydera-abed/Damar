# Experimental cross-platform build of Generals Zero Hour (GeneralsMD).
# Goal: compile the engine with GCC/Clang on Linux as a first step toward Android.
cmake_minimum_required(VERSION 3.20)
project(GeneralsZH_Port CXX C)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# On Android the game is a shared library loaded by the Java activity.
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(GZH_CODE "${CMAKE_CURRENT_SOURCE_DIR}/../GeneralsMD/Code")
include(${CMAKE_CURRENT_SOURCE_DIR}/sources.cmake)

# Old MSVC6 code: be permissive and quiet, we only care about hard errors for now.
add_compile_options(-fpermissive -w -fno-strict-aliasing -fmax-errors=100)
# The sources are Windows-1252 text (accented characters inside string literals).
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
  add_compile_options(-finput-charset=CP1252)
else()
  # Clang reads sources as UTF-8 only; the few non-ASCII literals are handled in the
  # sources (see README). Keep its encoding warnings quiet like the rest.
  add_compile_options(-Wno-invalid-source-encoding)
  # 'register' is gone from C++17; Clang rejects it where GCC only warns.
  add_compile_options(-Wno-register -ferror-limit=0)
  # Constant tables written with unsigned hex values for signed fields (GCC: -fpermissive).
  add_compile_options(-Wno-c++11-narrowing)
endif()
add_compile_definitions(NDEBUG _RELEASE GZH_PORT IG_DEBUG_STACKTRACE)
add_compile_options("SHELL:-include ${CMAKE_CURRENT_SOURCE_DIR}/compat/win32_compat.h")

# Renderer: DirectX 8 through DXVK Native (Vulkan). See build_dxvk.sh.
option(GZH_USE_DXVK "Build the renderer against DXVK Native's D3D8" OFF)
set(GZH_DXVK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/external/dxvk" CACHE PATH "DXVK source (git submodule)")
set(GZH_DXVK_BUILD "${CMAKE_CURRENT_SOURCE_DIR}/external/dxvk-build" CACHE PATH "DXVK meson build directory (build_dxvk.sh)")
if(GZH_USE_DXVK)
  if(NOT EXISTS "${GZH_DXVK_DIR}/include/native/directx/d3d8.h")
    message(FATAL_ERROR "GZH_DXVK_DIR must point at a DXVK checkout (run build_dxvk.sh)")
  endif()
  add_compile_definitions(GZH_USE_DXVK)
  # After compat/ (whose windows.h etc. chain to these with #include_next).
  include_directories(AFTER "${GZH_DXVK_DIR}/include/native/windows" "${GZH_DXVK_DIR}/include/native/directx"
                      "${GZH_DXVK_DIR}/include/native/wsi")
endif()

# Compatibility layer replacing Win32/MSVC headers (see compat/README.md).
set(GZH_COMPAT "${CMAKE_CURRENT_SOURCE_DIR}/compat")

function(gzh_library name)
  add_library(${name} STATIC ${${name}_SOURCES})
  target_include_directories(${name} BEFORE PRIVATE ${GZH_COMPAT} ${${name}_DIR} ${${name}_INCLUDES} ${ARGN})
  set_target_properties(${name} PROPERTIES LINKER_LANGUAGE CXX)
endfunction()

# Implementations behind compat/win32_compat.h.
# Stand-alone D3D8 shader assembler (also used by D3DXAssembleShader in the game).
if(NOT ANDROID)
  add_executable(gzh_shader_asm tools/shader_asm.cpp compat/d3dx8_asm.cpp)
  set_target_properties(gzh_shader_asm PROPERTIES COMPILE_OPTIONS "")
endif()
add_library(GZH_COMPAT STATIC compat/win32_compat.cpp compat/wide16.cpp compat/d3dx8_impl.cpp compat/d3dx8_asm.cpp)
# Font rasterising (GDI text on FreeType) is only needed with the renderer.
if(GZH_BUILD_DEVICE)
  find_package(Freetype REQUIRED)
  target_sources(GZH_COMPAT PRIVATE compat/gdi_text.cpp)
  target_link_libraries(GZH_COMPAT PUBLIC Freetype::Freetype)
endif()
target_include_directories(GZH_COMPAT PRIVATE ${GZH_COMPAT} ${FREETYPE_INCLUDE_DIRS})

set(WWV "${GZH_CODE}/Libraries/Source/WWVegas")
set(WW_COMMON ${WWV} ${WWV}/WWLib ${WWV}/WWDebug ${WWV}/WWMath ${WWV}/WWSaveLoad ${GZH_CODE}/Libraries/Include)

gzh_library(WWDEBUG ${WW_COMMON})
# Windows-only parts of WWLib (DirectDraw surfaces, COM helpers, launching a browser,
# reading executable version info, Win32 keyboard messages, rdtsc CPU timing).
# Nothing in the game engine is known to need them; the link step will tell.
list(FILTER WWLIB_SOURCES EXCLUDE REGEX "/WWLib/(ddraw|convert|dsurface|WWCOMUtil|LaunchWeb|verchk|keyboard|mpu)\\.cpp$")
gzh_library(WWLIB ${WW_COMMON})
gzh_library(WWMATH ${WW_COMMON})
gzh_library(WWSAVELOAD ${WW_COMMON})
gzh_library(WWUTIL ${WW_COMMON})
# FTP patch downloader used by the in-game download manager.
gzh_library(WWDOWNLOAD ${WW_COMMON} ${GZH_CODE}/GameEngine/Include)
# LZH-Light (used only by the NOXLZH method) was not released: stand-in reports failure.
list(FILTER COMPRESSION_SOURCES EXCLUDE REGEX "/LZHCompress/NoxCompress\\.cpp$")
list(APPEND COMPRESSION_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/compat/nox_lzh_unavailable.cpp")
gzh_library(COMPRESSION ${GZH_CODE}/Libraries/Source/Compression ${GZH_CODE}/Libraries/Include ${WWV}/WWLib)
# Online services: GameSpy shut down and its SDK was not released. Game-side files
# that call into the SDK are left out; the rest of the online UI (screens that only
# use the game's own types) still builds. compat/gamespy supplies the few plain
# types those headers mention, and gamespy_offline.cpp stands in for the left-out
# entry points (everything reports "offline").
option(GZH_ENABLE_GAMESPY "Build the GameSpy online code (needs the GameSpy SDK)" OFF)
if(NOT GZH_ENABLE_GAMESPY)
  list(FILTER GAMEENGINE_SOURCES EXCLUDE REGEX "/GameNetwork/GameSpy/(MainMenuUtils)\\.cpp$|/GameNetwork/GameSpy/Thread/(BuddyThread|GameResultsThread|PeerThread|PersistentStorageThread|PingThread)\\.cpp$|/GameNetwork/GameSpy(Chat|GP|GameInfo)\\.cpp$|/Menus/WOL(BuddyOverlay|LadderScreen|LobbyMenu|LoginMenu|QuickMatchMenu|WelcomeMenu)\\.cpp$|/INI/INIWebpageURL\\.cpp$")
  list(APPEND GAMEENGINE_EXTRA_INCLUDES "${GZH_COMPAT}/gamespy")
  list(APPEND GAMEENGINE_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/compat/gamespy/gamespy_offline.cpp")
endif()
# Crash stack dumps: portable implementation instead of the Windows debug-help one.
list(FILTER GAMEENGINE_SOURCES EXCLUDE REGEX "/Common/System/StackDump\\.cpp$")
list(APPEND GAMEENGINE_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/compat/stackdump_posix.cpp")
# Windows Input Method Editor: replaced by a manager that never composes.
list(FILTER GAMEENGINE_SOURCES EXCLUDE REGEX "/GameClient/GUI/IMEManager\\.cpp$")
list(APPEND GAMEENGINE_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/compat/ime_offline.cpp")
# The embedded web browser (Windows ActiveX) has no counterpart on other platforms.
list(FILTER GAMEENGINE_SOURCES EXCLUDE REGEX "/GameNetwork/WOLBrowser/")
gzh_library(GAMEENGINE ${GAMEENGINE_EXTRA_INCLUDES} ${WW_COMMON} ${GZH_CODE}/GameEngine/Include ${GZH_CODE}/GameEngine/Include/Precompiled)

# Platform-dependent layers (DirectX 8 / Win32 / Miles). Expected to fail until replaced.
option(GZH_BUILD_DEVICE "Also try the DirectX/Win32 device layers" OFF)
if(GZH_BUILD_DEVICE)
  # Windows-only WW3D2 parts: AVI movie capture (replaced by compat/framgrab_null.cpp),
  # the ActiveX web browser, and animation sounds played through the Miles-based WWAudio.
  list(FILTER WW3D2_SOURCES EXCLUDE REGEX "/WW3D2/(FramGrab|dx8webbrowser|animatedsoundmgr)\\.cpp$")
  list(APPEND WW3D2_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/compat/framgrab_null.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/compat/ww3d_offline.cpp")
  gzh_library(WW3D2 ${WW_COMMON})
  # WWAudio wraps the Miles Sound System (not released); audio goes through
  # platform/NullAudioManager.h until an SDL/OpenAL backend exists.
  if(WIN32)
    gzh_library(WWAUDIO ${WW_COMMON})
  endif()
  # Bump-mapping shaders include assembled vertex-shader code generated at build time
  # on Windows (*.vsh_code.h); those files are not in the release.
  list(FILTER WWSHADE_SOURCES EXCLUDE REGEX "/wwshade/shd[678]bump(diff|spec)\\.cpp$")
  gzh_library(WWSHADE ${WW_COMMON} ${WWV}/WW3D2)
  # Windows-only device parts replaced by port/platform: Win32 engine/CD/OS dialogs,
  # Win32 + DirectInput mouse and keyboard, the W3D cursor (built on Win32Mouse),
  # Bink video (SDK not released), the ActiveX web browser. The Miles audio manager
  # builds against compat/mss (SDL mixer).
  list(FILTER GAMEENGINEDEVICE_SOURCES EXCLUDE REGEX "/Win32Device/Common/(Win32GameEngine|Win32CDManager|Win32OSDisplay)\\.cpp$|/Win32Device/GameClient/|/W3DDevice/GameClient/(W3DMouse|W3DWebBrowser)\\.cpp$|/VideoDevice/Bink/")
  gzh_library(GAMEENGINEDEVICE ${GZH_COMPAT}/mss ${WW_COMMON} ${WWV}/WW3D2 ${GZH_CODE}/GameEngine/Include ${GZH_CODE}/GameEngine/Include/Precompiled ${GZH_CODE}/GameEngineDevice/Include ${CMAKE_CURRENT_SOURCE_DIR}/platform)
endif()

# ---- SDL2 platform layer and the game executable ------------------------------------
option(GZH_BUILD_PLATFORM "Build the SDL2 platform layer and audio back end" ON)
if(GZH_BUILD_PLATFORM)
find_package(SDL2 REQUIRED)
# Sound back end answering MilesAudioManager's calls (compat/mss).
add_library(GZH_AUDIO STATIC compat/mss/mss_sdl.cpp compat/mss/mss_decoders.cpp compat/mss/mss_mp3.cpp)
target_include_directories(GZH_AUDIO PRIVATE ${GZH_COMPAT}/mss ${CMAKE_CURRENT_SOURCE_DIR}/external/minimp3)
target_link_libraries(GZH_AUDIO PUBLIC SDL2::SDL2)
add_library(GZH_PLATFORM STATIC platform/SDLPlatform.cpp platform/sdl_os.cpp platform/sdl_globals.cpp
  platform/SDLInput.cpp platform/SDLGameEngine.cpp)
target_include_directories(GZH_PLATFORM BEFORE PRIVATE ${GZH_COMPAT} ${GZH_CODE}/GameEngine/Include
  ${GZH_CODE}/GameEngine/Include/Precompiled ${WW_COMMON} ${WWV}/WW3D2 ${GZH_CODE}/GameEngineDevice/Include
  ${CMAKE_CURRENT_SOURCE_DIR}/platform ${GZH_COMPAT}/mss)
target_link_libraries(GZH_PLATFORM PUBLIC SDL2::SDL2)

# ---- the game executable ---------------------------------------------------------------
endif() # GZH_BUILD_PLATFORM

if(GZH_BUILD_PLATFORM AND GZH_BUILD_DEVICE AND GZH_USE_DXVK)
  # The libraries depend on each other in cycles (as in the original single MSVC link).
  set(GZH_GAME_LIBS -Wl,--start-group GZH_PLATFORM GZH_AUDIO GAMEENGINEDEVICE GAMEENGINE WW3D2 WWSHADE WWDOWNLOAD
      WWLIB WWMATH WWDEBUG WWSAVELOAD WWUTIL COMPRESSION GZH_COMPAT -Wl,--end-group
      "${GZH_DXVK_BUILD}/src/d3d8/libdxvk_d3d8.so" SDL2::SDL2 Freetype::Freetype z)
  set(GZH_MAIN_INCLUDES ${GZH_COMPAT} ${GZH_CODE}/GameEngine/Include ${GZH_CODE}/GameEngine/Include/Precompiled
      ${WW_COMMON} ${CMAKE_CURRENT_SOURCE_DIR}/platform)
  if(ANDROID)
    # On Android the game is libmain.so, loaded by SDL's Java activity (SDL renames
    # main() to SDL_main()).
    add_library(main SHARED platform/sdl_main.cpp)
    # SDL's Java side finds SDL_main with dlsym: pull it (and everything it needs) in.
    # '#pragma comment(lib, ...)' in the Windows sources must not name ELF libraries.
    target_include_directories(main BEFORE PRIVATE ${GZH_MAIN_INCLUDES})
    target_link_libraries(main PRIVATE "-Wl,-u,SDL_main" "-Wl,--no-dependent-libraries" ${GZH_GAME_LIBS} log android)
  else()
    add_executable(generalszh platform/sdl_main.cpp)
    target_include_directories(generalszh BEFORE PRIVATE ${GZH_MAIN_INCLUDES})
    target_link_libraries(generalszh PRIVATE ${GZH_GAME_LIBS} pthread dl)
    # Find the DXVK libraries next to the executable or in the DXVK build tree.
    set_target_properties(generalszh PROPERTIES BUILD_RPATH "$ORIGIN;${GZH_DXVK_BUILD}/src/d3d8;${GZH_DXVK_BUILD}/src/d3d9")
  endif()
endif()

# ---- render smoke test (Linux) ----------------------------------------------------------
if(GZH_BUILD_PLATFORM AND GZH_BUILD_DEVICE AND GZH_USE_DXVK AND NOT ANDROID)
  add_executable(gzh_render_test tests/render_test.cpp)
  target_include_directories(gzh_render_test BEFORE PRIVATE ${GZH_COMPAT} ${WW_COMMON} ${WWV}/WW3D2 ${GZH_CODE}/GameEngine/Include)
  # W3D objects allocate from the engine's memory pools (GameMemory.cpp).
  target_link_libraries(gzh_render_test PRIVATE -Wl,--start-group WW3D2 WWSHADE GZH_PLATFORM GAMEENGINE GAMEENGINEDEVICE GZH_AUDIO
    WWDOWNLOAD COMPRESSION WWLIB WWMATH WWDEBUG WWSAVELOAD WWUTIL GZH_COMPAT -Wl,--end-group "${GZH_DXVK_BUILD}/src/d3d8/libdxvk_d3d8.so" SDL2::SDL2 Freetype::Freetype z pthread dl)
  set_target_properties(gzh_render_test PROPERTIES BUILD_RPATH "${GZH_DXVK_BUILD}/src/d3d8;${GZH_DXVK_BUILD}/src/d3d9")
endif()
