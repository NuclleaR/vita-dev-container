cmake_minimum_required(VERSION 3.16)

if(NOT DEFINED ENV{VITASDK})
  message(FATAL_ERROR "VITASDK is not set: run this inside the vita-dev container")
endif()
if(NOT DEFINED CMAKE_TOOLCHAIN_FILE)
  set(CMAKE_TOOLCHAIN_FILE "$ENV{VITASDK}/share/vita.toolchain.cmake" CACHE PATH "toolchain file")
endif()

project(hello-vita2d CXX)
include("${VITASDK}/share/vita.cmake" REQUIRED)

set(VITA_APP_NAME "hello-vita2d")
set(VITA_TITLEID "HELO00001")
set(VITA_VERSION "01.00")

set(CMAKE_CXX_STANDARD 23)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

add_executable(hello-vita2d source/main.cpp)
target_compile_options(hello-vita2d PRIVATE -Wall -Wextra -fno-rtti -fno-exceptions)
target_link_libraries(hello-vita2d
  vita2d freetype png jpeg z bz2 m
  SceAppMgr_stub SceCommonDialog_stub SceCtrl_stub SceDisplay_stub SceGxm_stub ScePgf_stub ScePvf_stub
  SceSysmodule_stub SceTouch_stub)

vita_create_self(eboot.bin hello-vita2d)
# The app brings its own font: the system one belongs to the firmware, which the emulator does not have.
vita_create_vpk(hello-vita2d.vpk ${VITA_TITLEID} eboot.bin
  VERSION ${VITA_VERSION}
  NAME ${VITA_APP_NAME}
  FILE /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf font.ttf)
