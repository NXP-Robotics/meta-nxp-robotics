SUMMARY = "SoapySDR - vendor-neutral SDR support library"
DESCRIPTION = "SoapySDR is an open-source generalized API and runtime library \
for interfacing with Software Defined Radio devices. Device-specific support \
is provided by loadable modules (e.g. the gr-limesuiteng / LimeSuiteNG binding \
in this layer), which SoapySDR discovers at runtime from its modules directory."
HOMEPAGE = "https://github.com/pothosware/SoapySDR"

LICENSE = "BSL-1.0"
LIC_FILES_CHKSUM = "file://LICENSE_1_0.txt;md5=e4224ccaecb14d942c71d31bef20d78c"

# Latest stable SoapySDR release (v0.8.1), ABI 0.8 - matches the modules0.8
# module directory the LimeSuiteNG SoapySDR plugin installs into. The git
# fetcher needs a branch, so track master and pin the exact commit the
# soapy-sdr-0.8.1 tag resolves to via SRCREV.
SRC_URI = "git://github.com/pothosware/SoapySDR.git;protocol=https;branch=master"
SRCREV = "1cf5a539a21414ff509ff7d0eedfc5fa8edb90c6"

PV = "0.8.1"

inherit cmake pkgconfig

# Headless C++ runtime for an embedded ARM64 image. Build the loader library and
# the SoapySDRUtil tool, but drop the Python/LuaJIT bindings, docs and tests. The
# Python bindings are intentionally off to stay consistent with the headless GNU
# Radio build in this layer and to avoid a cross-wired python/swig toolchain.
# SoapySDR 0.8.1 still declares cmake_minimum_required(VERSION 2.8...), which
# cmake-native 4.x refuses ("Compatibility with CMake < 3.5 has been removed").
# Tell CMake to assume policy version 3.5 so the old project configures.
EXTRA_OECMAKE = " \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DENABLE_PYTHON=OFF \
    -DENABLE_PYTHON3=OFF \
    -DENABLE_LUAJIT=OFF \
    -DENABLE_DOCS=OFF \
    -DENABLE_TESTS=OFF \
"

# SoapySDR installs a CMake package-config consumed by downstream modules
# (find_package(SoapySDR CONFIG)), plus the empty modules0.8 loader directory
# that device plugins populate.
FILES:${PN} += "${libdir}/SoapySDR"
FILES:${PN}-dev += "${datadir}/cmake ${libdir}/cmake"
