# SPDX-License-Identifier: BSD-3-Clause
#
# Copyright 2026 NXP
#
# Build the soapysdr-iq-capture raw-IQ capture example. Intended to be compiled
# natively on the imx95-navq target (the imx-image-robotics rootfs ships the
# native toolchain via the tools-sdk IMAGE_FEATURE, plus the soapysdr-dev
# headers / CMake package-config and the limesuiteng SoapySDR module).

cmake_minimum_required(VERSION 3.16)
project(soapysdr-iq-capture CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# soapysdr-dev installs SoapySDRConfig.cmake. Note that SoapySDR's config does
# NOT export a namespaced imported target (SoapySDR::SoapySDR); it sets the
# SoapySDR_INCLUDE_DIRS and SoapySDR_LIBRARIES variables instead. Use those,
# but also accept the imported target if a newer config happens to provide one.
find_package(SoapySDR REQUIRED)

add_executable(iq_capture iq_capture.cpp)

if(TARGET SoapySDR::SoapySDR)
    target_link_libraries(iq_capture PRIVATE SoapySDR::SoapySDR)
else()
    target_include_directories(iq_capture PRIVATE ${SoapySDR_INCLUDE_DIRS})
    target_link_libraries(iq_capture PRIVATE ${SoapySDR_LIBRARIES})
endif()


install(TARGETS iq_capture RUNTIME DESTINATION bin)
