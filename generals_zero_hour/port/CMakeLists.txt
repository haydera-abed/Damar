# Experimental cross-platform build of Generals Zero Hour (GeneralsMD).
# Goal: compile the engine with GCC/Clang on Linux as a first step toward Android.
cmake_minimum_required(VERSION 3.20)
project(GeneralsZH_Port CXX C)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(GZH_CODE "${CMAKE_CURRENT_SOURCE_DIR}/../GeneralsMD/Code")
include(${CMAKE_CURRENT_SOURCE_DIR}/sources.cmake)

# Old MSVC6 code: be permissive and quiet, we only care about hard errors for now.
add_compile_options(-fpermissive -w -fno-strict-aliasing -fmax-errors=5)
add_compile_definitions(NDEBUG _RELEASE GZH_PORT)
add_compile_options("SHELL:-include ${CMAKE_CURRENT_SOURCE_DIR}/compat/win32_compat.h")

# Compatibility layer replacing Win32/MSVC headers (see compat/README.md).
set(GZH_COMPAT "${CMAKE_CURRENT_SOURCE_DIR}/compat")

function(gzh_library name)
  add_library(${name} STATIC ${${name}_SOURCES})
  target_include_directories(${name} BEFORE PRIVATE ${GZH_COMPAT} ${${name}_DIR} ${${name}_INCLUDES} ${ARGN})
  set_target_properties(${name} PROPERTIES LINKER_LANGUAGE CXX)
endfunction()

set(WWV "${GZH_CODE}/Libraries/Source/WWVegas")
set(WW_COMMON ${WWV} ${WWV}/WWLib ${WWV}/WWDebug ${WWV}/WWMath ${WWV}/WWSaveLoad ${GZH_CODE}/Libraries/Include)

gzh_library(WWDEBUG ${WW_COMMON})
gzh_library(WWLIB ${WW_COMMON})
gzh_library(WWMATH ${WW_COMMON})
gzh_library(WWSAVELOAD ${WW_COMMON})
gzh_library(WWUTIL ${WW_COMMON})
gzh_library(COMPRESSION ${GZH_CODE}/Libraries/Source/Compression)
gzh_library(GAMEENGINE ${WW_COMMON} ${GZH_CODE}/GameEngine/Include ${GZH_CODE}/GameEngine/Include/Precompiled)

# Platform-dependent layers (DirectX 8 / Win32 / Miles). Expected to fail until replaced.
option(GZH_BUILD_DEVICE "Also try the DirectX/Win32 device layers" OFF)
if(GZH_BUILD_DEVICE)
  gzh_library(WW3D2 ${WW_COMMON})
  gzh_library(WWAUDIO ${WW_COMMON})
  gzh_library(WWSHADE ${WW_COMMON} ${WWV}/WW3D2)
  gzh_library(GAMEENGINEDEVICE ${WW_COMMON} ${WWV}/WW3D2 ${GZH_CODE}/GameEngine/Include ${GZH_CODE}/GameEngineDevice/Include)
endif()
