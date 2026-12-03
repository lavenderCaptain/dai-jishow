cmake_minimum_required(VERSION 3.22)
project(DaiJishowAndroidJNI LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

get_filename_component(DJ_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../.." ABSOLUTE)
add_subdirectory("${DJ_ROOT}" "${CMAKE_CURRENT_BINARY_DIR}/daijishow_core_build")

add_library(daijishow_jni SHARED
    dj_jni.cpp
)

target_link_libraries(daijishow_jni
    PRIVATE
        daijishow_core
        log
)
