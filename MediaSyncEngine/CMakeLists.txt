cmake_minimum_required(VERSION 3.24)
project(MediaSyncEngine VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# ===========================================================================
# Dependency paths — two options:
#
# Option A (recommended): pass vcpkg toolchain on the cmake command line:
#   cmake -B build -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake
#                  -DVCPKG_TARGET_TRIPLET=x64-windows
#   Required vcpkg packages:
#     vcpkg install opencv4[core,highgui,videoio]:x64-windows
#     vcpkg install nlohmann-json:x64-windows
#
# Option B: set these cache variables manually:
#   -DOpenCV_DIR=C:/opencv/build
#   -DONNXRUNTIME_ROOT_DIR=C:/onnxruntime-win-x64-directml-1.20.1
# ===========================================================================

set(ONNXRUNTIME_ROOT_DIR "C:/onnxruntime-win-x64-directml-1.20.1"
    CACHE PATH "ONNX Runtime DirectML root (contains include/ and lib/)")

# --- OpenCV ---
find_package(OpenCV REQUIRED COMPONENTS core highgui videoio imgproc)

# --- nlohmann/json ---
find_package(nlohmann_json QUIET)
if(NOT nlohmann_json_FOUND)
    message(STATUS "nlohmann_json not found via find_package; fetching single-header fallback")
    include(FetchContent)
    FetchContent_Declare(nlohmann_json
        GIT_REPOSITORY https://github.com/nlohmann/json.git
        GIT_TAG        v3.11.3
        GIT_SHALLOW    TRUE)
    FetchContent_MakeAvailable(nlohmann_json)
endif()

# --- ONNX Runtime (DirectML package) ---
find_library(ORT_LIB
    NAMES onnxruntime
    PATHS "${ONNXRUNTIME_ROOT_DIR}/lib"
    REQUIRED)

set(ORT_INCLUDE_DIR "${ONNXRUNTIME_ROOT_DIR}/include")
if(NOT EXISTS "${ORT_INCLUDE_DIR}/onnxruntime_cxx_api.h")
    message(FATAL_ERROR
        "onnxruntime_cxx_api.h not found in ${ORT_INCLUDE_DIR}.\n"
        "Download the DirectML package from:\n"
        "  https://github.com/microsoft/onnxruntime/releases\n"
        "and set ONNXRUNTIME_ROOT_DIR.")
endif()

# --- Executable ---
add_executable(mediasync
    src/main.cpp
    src/video_source.cpp
    src/inference_engine.cpp
    src/audio_monitor.cpp
    src/udp_client.cpp
)

target_include_directories(mediasync PRIVATE
    src
    ${ORT_INCLUDE_DIR}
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
    avrt
)

# Copy ONNX Runtime DLLs next to the executable after build
foreach(_dll onnxruntime.dll DirectML.dll)
    if(EXISTS "${ONNXRUNTIME_ROOT_DIR}/lib/${_dll}")
        add_custom_command(TARGET mediasync POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${ONNXRUNTIME_ROOT_DIR}/lib/${_dll}"
                "$<TARGET_FILE_DIR:mediasync>"
            COMMENT "Copying ${_dll}")
    endif()
endforeach()

# --- MSVC flags ---
if(MSVC)
    target_compile_options(mediasync PRIVATE
        /W4 /O2 /arch:AVX2
        /wd4100   # unreferenced formal parameter (ORT headers)
        /wd4127   # conditional expression is constant
    )
    target_compile_definitions(mediasync PRIVATE
        _WIN32_WINNT=0x0A00
        NOMINMAX
        WIN32_LEAN_AND_MEAN
        _CRT_SECURE_NO_WARNINGS
        UNICODE
        _UNICODE
    )
    # Subsystem: Console (shows terminal output)
    set_target_properties(mediasync PROPERTIES
        WIN32_EXECUTABLE FALSE
        OUTPUT_NAME "mediasync"
    )
endif()

message(STATUS "MediaSyncEngine configured")
message(STATUS "  OpenCV:       ${OpenCV_VERSION}")
message(STATUS "  ORT lib:      ${ORT_LIB}")
message(STATUS "  ORT include:  ${ORT_INCLUDE_DIR}")
