cmake_minimum_required(VERSION 3.16)
project(kinect-bridge CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

# --- OpenNI2 + NiTE2 ---------------------------------------------------------
# Set these env vars or pass -DOPENNI2_ROOT=... -DNITE2_ROOT=...
set(OPENNI2_ROOT "$ENV{OPENNI2_REDIST}" CACHE PATH "OpenNI2 redist root")
set(NITE2_ROOT   "$ENV{NITE2_REDIST}"   CACHE PATH "NiTE2 redist root")

find_path(OPENNI2_INCLUDE OpenNI.h
  HINTS ${OPENNI2_ROOT}/Include ${OPENNI2_ROOT}/include
        /usr/include/openni2 /usr/include/ni2)
find_library(OPENNI2_LIB OpenNI2
  HINTS ${OPENNI2_ROOT}/Lib ${OPENNI2_ROOT}/lib /usr/lib /usr/lib/aarch64-linux-gnu)

find_path(NITE2_INCLUDE NiTE.h
  HINTS ${NITE2_ROOT}/Include ${NITE2_ROOT}/include)
find_library(NITE2_LIB NiTE2
  HINTS ${NITE2_ROOT}/Lib ${NITE2_ROOT}/lib /usr/lib /usr/lib/aarch64-linux-gnu)

if(NOT OPENNI2_INCLUDE OR NOT OPENNI2_LIB)
  message(FATAL_ERROR "OpenNI2 not found. Set OPENNI2_REDIST or -DOPENNI2_ROOT")
endif()
if(NOT NITE2_INCLUDE OR NOT NITE2_LIB)
  message(FATAL_ERROR "NiTE2 not found. Set NITE2_REDIST or -DNITE2_ROOT")
endif()

# --- Target ------------------------------------------------------------------
add_executable(kinect-bridge src/main.cpp src/jpeg_encoder.cpp)
target_include_directories(kinect-bridge PRIVATE
  ${OPENNI2_INCLUDE} ${NITE2_INCLUDE} src)
target_link_libraries(kinect-bridge PRIVATE ${OPENNI2_LIB} ${NITE2_LIB})

# Optimize for speed (FPS-critical)
if(MSVC)
  target_compile_options(kinect-bridge PRIVATE /O2 /Oi /GL)
  target_link_options(kinect-bridge PRIVATE /LTCG)
else()
  target_compile_options(kinect-bridge PRIVATE -O3 -ffast-math)
endif()

# --- Output naming for Tauri sidecar -----------------------------------------
# Tauri expects: kinect-bridge-<target-triple>(.exe)
if(WIN32)
  set(TARGET_TRIPLE "x86_64-pc-windows-msvc")
elseif(APPLE)
  set(TARGET_TRIPLE "x86_64-apple-darwin")
elseif(UNIX)
  if(CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64|arm64")
    set(TARGET_TRIPLE "aarch64-unknown-linux-gnu")
  elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "armv7|arm")
    set(TARGET_TRIPLE "armv7-unknown-linux-gnueabihf")
  else()
    set(TARGET_TRIPLE "x86_64-unknown-linux-gnu")
  endif()
endif()

set_target_properties(kinect-bridge PROPERTIES
  OUTPUT_NAME "kinect-bridge-${TARGET_TRIPLE}")

# Copy to Tauri binaries/ directory after build
add_custom_command(TARGET kinect-bridge POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E make_directory
    ${CMAKE_SOURCE_DIR}/../src-tauri/binaries
  COMMAND ${CMAKE_COMMAND} -E copy
    $<TARGET_FILE:kinect-bridge>
    ${CMAKE_SOURCE_DIR}/../src-tauri/binaries/)
