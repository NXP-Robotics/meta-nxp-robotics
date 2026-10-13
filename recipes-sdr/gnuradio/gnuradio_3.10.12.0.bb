SUMMARY = "GNU Radio - software-defined radio runtime and blocks"
DESCRIPTION = "GNU Radio is a free software development toolkit that provides \
signal processing blocks to implement software-defined radios. This recipe \
builds a lean, headless runtime (no GUI, no gr-audio) sufficient to host the \
gr-limesuiteng out-of-tree module and run flowgraphs on the target."
HOMEPAGE = "https://www.gnuradio.org/"

LICENSE = "GPL-3.0-or-later"
LIC_FILES_CHKSUM = "file://COPYING;md5=d32239bcb673463ab874e80d47fae504"

# Latest stable GNU Radio 3.10 series. The git fetcher needs a branch, so track
# maint-3.10 and pin the exact commit via SRCREV below. SRCREV is the commit the
# v3.10.12.0 tag resolves to.
SRC_URI = "git://github.com/gnuradio/gnuradio.git;protocol=https;branch=maint-3.10"
SRCREV = "ec7a3239645162ffea1925e6f1e6e62bf1349d03"

PV = "3.10.12.0"

inherit cmake pkgconfig python3targetconfig

# Boost >= 1.69 made Boost.System header-only, and Boost 1.90 no longer ships a
# boost_system compiled library or CMake package-config. GNU Radio 3.10 still
# lists "system" in BOOST_REQUIRED_COMPONENTS, so find_package(Boost COMPONENTS
# system) fails. Drop it in-tree before configure (done here rather than via a
# patch to avoid context fuzz against the upstream file layout). The System
# functionality is header-only and comes in transitively via the other
# requested components.
do_configure:prepend() {
    sed -i 's/\(set(BOOST_REQUIRED_COMPONENTS .*\) system \(.*)\)/\1 \2/' \
        ${S}/cmake/Modules/GrBoost.cmake
}

# The same "system" Boost component is baked into the installed
# GnuradioConfig.cmake package-config. Downstream OOT modules (gr-limesuiteng)
# run find_package(Gnuradio), which re-runs find_dependency(Boost COMPONENTS
# ... system ...); against Boost 1.90 that fails and sets Gnuradio_FOUND=false,
# silently disabling the plugin. Strip "system" from the installed config too.
do_install:append() {
    sed -i 's/\(set(BOOST_REQUIRED_COMPONENTS .*\) system \(.*)\)/\1 \2/' \
        ${D}${libdir}/cmake/gnuradio/GnuradioConfig.cmake
}


# Core build dependencies. boost/gmp/fftwf/spdlog/log4cpp come from oe-core /
# meta-oe; volk is provided by the sibling recipe in this layer.
DEPENDS = " \
    boost \
    gmp \
    volk \
    fftwf \
    spdlog \
    log4cpp \
"

# Headless C++ runtime for an embedded ARM64 image. Build the runtime and the
# DSP blocks that gr-limesuiteng needs, but drop the Python/GRC bindings, GUI,
# audio, docs, tests and examples. The Python bindings are intentionally off:
# GNU Radio 3.10's pybind binding build mis-detects the host Python include
# dir (/usr/include/python3.12) under cross-compilation, which is both unsafe
# (poison-system-directories) and ABI-wrong for the target. gr-limesuiteng's
# C++ blocks link against this runtime; enabling Python here would require a
# fully cross-wired pybind/python toolchain that is out of scope for this BSP.
EXTRA_OECMAKE = " \
    -DENABLE_GR_CTRLPORT=OFF \
    -DENABLE_GRC=OFF \
    -DENABLE_PYTHON=OFF \
    -DENABLE_GR_BLOCKS=ON \
    -DENABLE_GR_FFT=ON \
    -DENABLE_GR_FILTER=ON \
    -DENABLE_GR_ANALOG=ON \
    -DENABLE_GR_DIGITAL=ON \
    -DENABLE_GR_QTGUI=OFF \
    -DENABLE_GR_AUDIO=OFF \
    -DENABLE_GR_UHD=OFF \
    -DENABLE_GR_VOCODER=OFF \
    -DENABLE_DOXYGEN=OFF \
    -DENABLE_TESTING=OFF \
    -DENABLE_EXAMPLES=OFF \
"

# GNU Radio installs CMake package config and headers used by OOT modules.
FILES:${PN}-dev += "${datadir}/cmake ${libdir}/cmake"

# The installed cmake package-config records build-tree paths (dev metadata).
INSANE_SKIP:${PN}-dev += "buildpaths"

# GNU Radio's generated gnuradio-runtime/lib/constants.cc embeds the build-time
# prefix/compiler strings (via gr::prefix()/build info), which bakes the build
# path into libgnuradio-runtime.so and the -src copy. That is cosmetic build
# metadata, so allow the buildpaths QA for these packages.
INSANE_SKIP:${PN} += "buildpaths"
INSANE_SKIP:${PN}-src += "buildpaths"

