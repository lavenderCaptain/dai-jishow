cmake_minimum_required(VERSION 3.22)
project(DaiJishowCore VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_library(daijishow_core STATIC
    core/dj_storage/storage.cpp
    core/dj_nlp/romaji.cpp
    core/dj_graph/fisheye.cpp
    core/dj_state/session_state.cpp
    core/dj_capi.cpp
)

target_include_directories(daijishow_core
    PUBLIC
        ${CMAKE_CURRENT_SOURCE_DIR}/core/include
    PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/core
)

if(ANDROID)
    set(DJ_SQLITE_LOCAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/platform-android/third_party/sqlite3")
    if(EXISTS "${DJ_SQLITE_LOCAL_DIR}/sqlite3.c" AND EXISTS "${DJ_SQLITE_LOCAL_DIR}/sqlite3.h")
        set(DJ_SQLITE_DIR "${DJ_SQLITE_LOCAL_DIR}")
    else()
        include(FetchContent)
        FetchContent_Declare(
            sqlite_amalgamation
            URL https://www.sqlite.org/2025/sqlite-amalgamation-3490100.zip
            URL_HASH SHA256=6cebd1d8403fc58c30e93939b246f3e6e58d0765a5cd50546f16c00fd805d2c3
        )
        FetchContent_GetProperties(sqlite_amalgamation)
        if(NOT sqlite_amalgamation_POPULATED)
            FetchContent_Populate(sqlite_amalgamation)
        endif()
        set(DJ_SQLITE_DIR "${sqlite_amalgamation_SOURCE_DIR}")
    endif()

    add_library(dj_sqlite3 STATIC "${DJ_SQLITE_DIR}/sqlite3.c")
    target_include_directories(dj_sqlite3 PUBLIC "${DJ_SQLITE_DIR}")
    target_compile_definitions(dj_sqlite3 PRIVATE
        SQLITE_ENABLE_FTS5=1
        SQLITE_THREADSAFE=1
        SQLITE_OMIT_LOAD_EXTENSION=1
    )
    target_link_libraries(daijishow_core PUBLIC dj_sqlite3)
else()
    # Find system SQLite3 (built into macOS, iOS, watchOS)
    find_package(SQLite3 REQUIRED)
    target_link_libraries(daijishow_core PUBLIC SQLite::SQLite3)
endif()

if(NOT MSVC)
    target_compile_options(daijishow_core PRIVATE -Wall -Wextra -Wpedantic)
endif()

# Native CLI Test Harness & Benchmark Tool (desktop/host only)
if(NOT ANDROID)
    add_executable(dj_cli tools/dj_cli.cpp)
    target_link_libraries(dj_cli PRIVATE daijishow_core)
endif()
