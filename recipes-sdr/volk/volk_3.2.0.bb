SUMMARY = "VOLK - Vector Optimized Library of Kernels"
DESCRIPTION = "VOLK is a free library that contains kernels of hand-written \
SIMD code for different mathematical operations. It is used by GNU Radio and \
its out-of-tree modules (such as gr-limesuiteng) to accelerate signal \
processing on the host CPU."
HOMEPAGE = "https://www.libvolk.org/"

LICENSE = "LGPL-3.0-or-later"
LIC_FILES_CHKSUM = "file://COPYING;md5=3000208d539ec061b899bce1d9ce9404"

# VOLK is maintained as its own project (split out of GNU Radio). It vendors
# google/cpu_features as a git submodule, so use the gitsm fetcher to pull the
# submodule automatically. Latest stable VOLK release (v3.2.0): the git fetcher
# needs a branch, so track main and pin the exact commit via SRCREV (the commit
# the v3.2.0 tag resolves to).
SRC_URI = "gitsm://github.com/gnuradio/volk.git;protocol=https;branch=main"
SRCREV = "308948abf8384bb4bf6467e14b585df708789782"

PV = "3.2.0"

inherit cmake python3native python3-dir

DEPENDS = "python3-mako-native"

EXTRA_OECMAKE = " \
    -DENABLE_TESTING=OFF \
    -DENABLE_PROFILING=OFF \
"

# VOLK installs the volk_modtool python helper into site-packages; ship it in
# the main package along with the installed CMake package-config.
FILES:${PN} += " \
    ${datadir}/cmake \
    ${PYTHON_SITEPACKAGES_DIR}/volk_modtool \
"

# VOLK's generated constants.c embeds the build-time compiler/CMake invocation
# (via volk_get_build_date/compiler strings), which bakes the build path into
# the shared library, the generated python .pyc/.pyo and the -src copy. That is
# cosmetic build metadata, so allow the buildpaths QA for these packages.
INSANE_SKIP:${PN} += "buildpaths"
INSANE_SKIP:${PN}-src += "buildpaths"


