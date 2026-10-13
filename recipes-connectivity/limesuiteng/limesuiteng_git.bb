SUMMARY = "LimeSuiteNG - drivers and tools for LimeSDR devices"
DESCRIPTION = "LimeSuiteNG is the next-generation driver and software suite for \
Lime Microsystems LimeSDR family radios. This recipe builds the core library \
and command line interface tools (limeDevice, limeConfig, limeSPI, limeTRX, \
etc.), the udev rules and the device firmware. The GUI, out-of-tree kernel \
driver (see the separate limepcie recipe), plugins, docs and unit tests are \
disabled."
HOMEPAGE = "https://github.com/myriadrf/LimeSuiteNG"

LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://COPYING;md5=e287d48f90a07ef5e3d407e59af2282b"

inherit cmake pkgconfig

SRC_URI = " \
    git://github.com/myriadrf/LimeSuiteNG.git;protocol=https;branch=limesdr-micro-staging \
    file://0001-cmake-use-target-processor-for-march-x86-64-guard.patch \
    file://0002-streaming-drop-march-native-from-perf-test.patch \
"

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# Pinned to a specific limesdr-micro commit.
SRCREV = "4bd66b4e19cf3d95112aea9d93621cc9ff7f9d5a"

DEPENDS = "libusb1 libtirpc"

# Optional gr-limesuiteng GNU Radio out-of-tree module. Enabling this PACKAGECONFIG
# builds the plugins/ tree (BUILD_PLUGINS=ON) and pulls in GNU Radio + VOLK, which
# are provided by the recipes-sdr recipes in this layer. Left off by default so the
# plain core/CLI build is unaffected when GNU Radio is not wanted.
PACKAGECONFIG ??= ""
PACKAGECONFIG[gnuradio] = "-DBUILD_PLUGINS=ON,-DBUILD_PLUGINS=OFF,gnuradio volk boost"

# Optional SoapySDR support module (driver key "limesuiteng"). Enabling this
# PACKAGECONFIG builds plugins/soapysdr (BUILD_PLUGINS_SOAPYSDR=ON) and pulls in
# the soapysdr recipe from recipes-sdr in this layer. The plugin links the
# in-tree limesuiteng target, so BUILD_PLUGINS/BUILD_CORE must also be on; both
# "soapysdr" and "gnuradio" turn BUILD_PLUGINS on, which is harmless if combined.
PACKAGECONFIG[soapysdr] = "-DBUILD_PLUGINS=ON -DBUILD_PLUGINS_SOAPYSDR=ON,-DBUILD_PLUGINS_SOAPYSDR=OFF,soapysdr"


# gr-limesuiteng's CMakeLists runs "gnuradio-config-info --cxx" to compare the
# GNU Radio build compiler against the current one. Under cross-compilation that
# target binary cannot execute on the host, so GNURADIO_CXX_VERSION is empty and
# the following unquoted string(FIND ${GNURADIO_CXX_VERSION} ...) collapses to
# too few arguments, failing configure. Quote both operands so an empty value is
# handled gracefully; the block is only an advisory compiler-mismatch warning.
do_configure:prepend() {
    grcmake=${S}/plugins/gr-limesuiteng/CMakeLists.txt
    if [ -f "$grcmake" ]; then
        sed -i 's|string(FIND ${GNURADIO_CXX_VERSION} ${CMAKE_CXX_COMPILER_VERSION} CXX_VERSIONS_MATCH)|string(FIND "${GNURADIO_CXX_VERSION}" "${CMAKE_CXX_COMPILER_VERSION}" CXX_VERSIONS_MATCH)|' \
            "$grcmake"
    fi
}


# Build the core library + CLI tools only. The limepcie kernel module is built
# by the separate limepcie recipe, so BUILD_DRIVERS is OFF here. Plugins are
# controlled by the gnuradio PACKAGECONFIG above (OFF unless requested).
EXTRA_OECMAKE = " \
    -DBUILD_CORE=ON \
    -DBUILD_CLI=ON \
    -DBUILD_GUI=OFF \
    -DBUILD_DRIVERS=OFF \
    -DBUILD_DOCS=OFF \
    -DENABLE_UNIT_TESTS=OFF \
    -DINSTALL_UDEV_RULES=ON \
    -DINSTALL_FIRMWARE=ON \
"

# Upstream installs device firmware to /lib/firmware. On a usrmerge distro the
# package must use /usr/lib, so relocate it there in do_install.
do_install:append() {
    if [ -d ${D}/lib/firmware ]; then
        install -d ${D}${nonarch_base_libdir}
        cp -a ${D}/lib/firmware ${D}${nonarch_base_libdir}/firmware
        rm -rf ${D}/lib/firmware
        rmdir ${D}/lib 2>/dev/null || true
    fi

    # The cli/utilities helpers (frontendDelayTest, limeLOsweep) are built when
    # BUILD_CLI=ON but have no upstream install() rule - they are only emitted
    # into the build tree's bin/. Install them to ${bindir}.
    install -d ${D}${bindir}
    install -m 0755 ${B}/bin/frontendDelayTest ${D}${bindir}/
    install -m 0755 ${B}/bin/limeLOsweep ${D}${bindir}/
}

FILES:${PN} += " \
    ${nonarch_base_libdir}/firmware \
    ${nonarch_base_libdir}/udev/rules.d \
    ${sysconfdir}/udev/rules.d \
    ${datadir}/limesuiteng \
"

# When the gnuradio PACKAGECONFIG is enabled, the gr-limesuiteng OOT module is
# built. The GNU Radio runtime in this layer is a headless C++ build (no Python
# bindings), so ship only the gr-limesuiteng C++ runtime library here, in a
# dedicated package so the base limesuiteng package stays GR-free.
PACKAGES =+ "${PN}-grc"
FILES:${PN}-grc = " \
    ${libdir}/libgnuradio-limesuiteng*.so.* \
    ${datadir}/gnuradio \
"
RDEPENDS:${PN}-grc += "gnuradio ${PN}"

# When the soapysdr PACKAGECONFIG is enabled, the plugins/soapysdr tree builds
# the LimeSuiteNG SoapySDR support module (driver key "limesuiteng"). It is a
# loadable SoapySDR module, installed into the SoapySDR modules0.8 directory, so
# ship it in a dedicated package that pulls in soapysdr and the core library.
PACKAGES =+ "${PN}-soapy"
FILES:${PN}-soapy = "${libdir}/SoapySDR/modules*/*.so"
RDEPENDS:${PN}-soapy += "soapysdr ${PN}"


# The installed CMake package-config (limesuitengTargets.cmake, in -dev) records
# the build tree path; that is cosmetic dev metadata, so allow the buildpaths QA.

INSANE_SKIP:${PN}-dev += "buildpaths"

# The LimeSDR firmware images (limesdr-micro-*.bin/.eld) are binaries for the
# radio/LMS co-processor, not the host target, so their ELF arch/bitsize will
# not match AArch64. Skip the arch QA for this package.
INSANE_SKIP:${PN} += "arch"

# limesuiteng-dev would otherwise pull libtirpc-dev -> the Yocto libtirpc3
# runtime, whose /etc/bindresvport.blacklist collides with the prebuilt
# ubuntu-base rootfs in this hybrid image. The headers do not need libtirpc-dev
# dragged in, so drop it from the -dev package dependency chain.
RDEPENDS:${PN}-dev:remove = "libtirpc-dev"
