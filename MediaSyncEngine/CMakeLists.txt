cmake_minimum_required(VERSION 3.24)
project(MediaSyncEngine VERSION 2.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# ===========================================================================
# Dependency setup — two options (pick one):
#
#  Option A — vcpkg (recommended):
#    cmake -B build
#          -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake
#          -DVCPKG_TARGET_TRIPLET=x64-windows
#    Required packages:
#      vcpkg install opencv4[core,videoio,imgproc]:x64-windows
#      vcpkg install nlohmann-json:x64-windows
#
#  Option B — manual SDK paths:
#    set OpenCV_DIR and ONNXRUNTIME_ROOT_DIR below, then:
#    cmake -B build
# ===========================================================================

set(ONNXRUNTIME_ROOT_DIR "C:/onnxruntime-win-x64-directml-1.20.1"
    CACHE PATH "ONNX Runtime DirectML root (must contain include/ and lib/)")

# --- OpenCV (no highgui in release — console only) ---
find_package(OpenCV REQUIRED COMPONENTS core videoio imgproc)

# --- nlohmann/json ---
find_package(nlohmann_json QUIET)
if(NOT nlohmann_json_FOUND)
    include(FetchContent)
    FetchContent_Declare(nlohmann_json
        GIT_REPOSITORY https://github.com/nlohmann/json.git
        GIT_TAG        v3.11.3
        GIT_SHALLOW    TRUE)
    FetchContent_MakeAvailable(nlohmann_json)
endif()

# --- ONNX Runtime DirectML ---
find_library(ORT_LIB onnxruntime
    PATHS "${ONNXRUNTIME_ROOT_DIR}/lib" REQUIRED)

set(ORT_INC "${ONNXRUNTIME_ROOT_DIR}/include")
if(NOT EXISTS "${ORT_INC}/onnxruntime_cxx_api.h")
    message(FATAL_ERROR
        "onnxruntime_cxx_api.h not found under ${ORT_INC}.\n"
        "Download the DirectML package from:\n"
        "  https://github.com/microsoft/onnxruntime/releases\n"
        "and set -DONNXRUNTIME_ROOT_DIR=<path>.")
endif()

# --- Executable ---
add_executable(mediasync
    src/main.cpp
    src/video_source.cpp
    src/inference_engine.cpp
    src/motion_predictor.cpp
    src/audio_monitor.cpp
    src/udp_client.cpp
)

target_include_directories(mediasync PRIVATE
    src
    ${ORT_INC}
    ${OpenCV_INCLUDE_DIRS}
)

target_link_libraries(mediasync PRIVATE
    ${OpenCV_LIBS}
    ${ORT_LIB}
    nlohmann_json::nlohmann_json
    ws2_32
    ole32
    oleaut32
    uuid
    winmm
    ksuser
    avrt          # MMCSS SetThreadCharacteristics
)

# --- Copy runtime DLLs ---
foreach(_dll onnxruntime.dll DirectML.dll)
    if(EXISTS "${ONNXRUNTIME_ROOT_DIR}/lib/${_dll}")
        add_custom_command(TARGET mediasync POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${ONNXRUNTIME_ROOT_DIR}/lib/${_dll}"
                "$<TARGET_FILE_DIR:mediasync>"
            COMMENT "Copying ${_dll}")
    endif()
endforeach()

# --- MSVC: stealth release flags (strip PDB, minimal footprint) ---
if(MSVC)
    target_compile_options(mediasync PRIVATE
        $<$<CONFIG:Release>:/O2 /GL /Gy /Gw /arch:AVX2>
        /W4 /wd4100 /wd4127
    )
    target_compile_definitions(mediasync PRIVATE
        _WIN32_WINNT=0x0A00
        NOMINMAX
        WIN32_LEAN_AND_MEAN
        _CRT_SECURE_NO_WARNINGS
        UNICODE _UNICODE
        $<$<CONFIG:Release>:NDEBUG>
    )
    # Strip debug information from Release binary
    target_link_options(mediasync PRIVATE
        $<$<CONFIG:Release>:/DEBUG:NONE /OPT:REF /OPT:ICF /LTCG>
    )
    set_target_properties(mediasync PROPERTIES
        OUTPUT_NAME "mediasync"
        WIN32_EXECUTABLE FALSE
        INTERPROCEDURAL_OPTIMIZATION_RELEASE TRUE
    )
endif()

message(STATUS "MediaSyncEngine v2 configured")
message(STATUS "  OpenCV  : ${OpenCV_VERSION}")
message(STATUS "  ORT lib : ${ORT_LIB}")
