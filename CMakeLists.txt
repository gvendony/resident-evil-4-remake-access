cmake_minimum_required(VERSION 3.20)
project(re4access LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# Lua 5.4.3, the same version REFramework embeds (dependencies/lua).
file(GLOB LUA_SOURCES "${CMAKE_SOURCE_DIR}/third_party/lua/src/*.c")
list(REMOVE_ITEM LUA_SOURCES
    "${CMAKE_SOURCE_DIR}/third_party/lua/src/lua.c"
    "${CMAKE_SOURCE_DIR}/third_party/lua/src/luac.c")
add_library(lua54 STATIC ${LUA_SOURCES})
target_include_directories(lua54 PUBLIC "${CMAKE_SOURCE_DIR}/third_party/lua/src")

add_library(re4access_speech SHARED src/plugin/speech_plugin.cpp src/plugin/pathfind.cpp src/plugin/sound.cpp src/plugin/keycapture.cpp src/plugin/update.cpp)
target_include_directories(re4access_speech PRIVATE "${CMAKE_SOURCE_DIR}/third_party/reframework/include")
target_link_libraries(re4access_speech PRIVATE lua54 ole32 user32 xaudio2 winhttp bcrypt crypt32)
target_compile_definitions(re4access_speech PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE)

# Development tools: a stand-alone Lua 5.4 interpreter and compiler for the
# test suite (tests/run.lua) and syntax checks (scripts/check.ps1).
add_executable(lua_cli "${CMAKE_SOURCE_DIR}/third_party/lua/src/lua.c")
target_link_libraries(lua_cli PRIVATE lua54)
set_target_properties(lua_cli PROPERTIES OUTPUT_NAME lua)
add_executable(luac_cli "${CMAKE_SOURCE_DIR}/third_party/lua/src/luac.c")
target_link_libraries(luac_cli PRIVATE lua54)
set_target_properties(luac_cli PROPERTIES OUTPUT_NAME luac)

# Local development tools, when present (not part of the public repository).
file(GLOB LOCAL_TOOLS "${CMAKE_SOURCE_DIR}/tools/*/*/local.cmake")
foreach(local ${LOCAL_TOOLS})
    include("${local}")
endforeach()
