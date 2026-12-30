cmake_minimum_required(VERSION 3.16)
set(CMAKE_TOOLCHAIN_FILE "$ENV{VITASDK}/share/vita.toolchain.cmake" CACHE PATH "toolchain file")
project(crash C)
include("${VITASDK}/share/vita.cmake" REQUIRED)

add_executable(crash main.c)
target_link_libraries(crash SceCtrl_stub)
vita_create_self(eboot.bin crash)
vita_create_vpk(crash.vpk CRSH00001 eboot.bin VERSION 01.00 NAME crash)
