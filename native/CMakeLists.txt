cmake_minimum_required(VERSION 3.20)
project(IMCNative LANGUAGES CXX)

set(IMC_NATIVE_VERSION "0.5.0")
string(REPLACE "." "," IMC_NATIVE_VERSION_COMMAS "${IMC_NATIVE_VERSION}")
set(IMC_NATIVE_BUILD_KIND "final" CACHE STRING "Native core build channel")
execute_process(
  COMMAND git rev-parse --short=12 HEAD
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/.."
  OUTPUT_VARIABLE IMC_NATIVE_GIT_HASH
  OUTPUT_STRIP_TRAILING_WHITESPACE
  ERROR_QUIET)
if(NOT IMC_NATIVE_GIT_HASH)
  set(IMC_NATIVE_GIT_HASH "nogit")
endif()
string(TIMESTAMP IMC_NATIVE_BUILD_TIMESTAMP "%Y%m%d%H%M%S" UTC)
set(IMC_NATIVE_BUILD_ID
  "${IMC_NATIVE_VERSION}-${IMC_NATIVE_BUILD_KIND}+${IMC_NATIVE_GIT_HASH}.${IMC_NATIVE_BUILD_TIMESTAMP}")
message(STATUS "IMC native build ID: ${IMC_NATIVE_BUILD_ID}")

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
set(REPENTOGON_SOURCE "" CACHE PATH "Matching REPENTOGON source checkout")
set(REPENTOGON_BUILD "" CACHE PATH "Build directory for that checkout")

foreach(required
    "${REPENTOGON_SOURCE}/include/IsaacRepentance.h"
    "${REPENTOGON_BUILD}/Release/libzhl.lib"
    "${REPENTOGON_BUILD}/Release/Lua5.3.3r.lib")
  if(NOT EXISTS "${required}")
    message(FATAL_ERROR "Missing REPENTOGON build artifact: ${required}")
  endif()
endforeach()

configure_file(src/Version.rc.in Version.rc @ONLY)

add_library(zhlIMC SHARED
  src/NativeCore.cpp
  src/CommandSync.cpp
  src/SteamCommandTransport.cpp
  src/OnlineLobbyCharacters.cpp
  "${CMAKE_CURRENT_BINARY_DIR}/Version.rc")
target_include_directories(zhlIMC PRIVATE
  "${REPENTOGON_SOURCE}/include"
  "${REPENTOGON_SOURCE}/libzhl"
  "${REPENTOGON_SOURCE}/libs/zydis/include"
  "${REPENTOGON_SOURCE}/libs/zydis/dependencies/zycore/include"
  "${REPENTOGON_SOURCE}/libs/lua"
  "${REPENTOGON_SOURCE}/repentogon"
  "${REPENTOGON_SOURCE}/libs/rapidxml"
  "${REPENTOGON_SOURCE}/libs/rapidjson/include/rapidjson"
  "${REPENTOGON_SOURCE}/libs/LuaBridge/Source/LuaBridge")
target_compile_options(zhlIMC PRIVATE /EHsc /W4 /wd4251 /wd4996)
target_compile_definitions(zhlIMC PRIVATE
  NOMINMAX
  WIN32_LEAN_AND_MEAN
  IMC_NATIVE_VERSION="${IMC_NATIVE_VERSION}"
  IMC_NATIVE_BUILD_ID="${IMC_NATIVE_BUILD_ID}")
target_link_libraries(zhlIMC PRIVATE
  "${REPENTOGON_BUILD}/Release/libzhl.lib"
  "${REPENTOGON_BUILD}/Release/Lua5.3.3r.lib")
set_target_properties(zhlIMC PROPERTIES OUTPUT_NAME "zhlIMC"
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
