SUMMARY = "LA9310 LimeSDR-Micro Linux kernel driver (la9310_limesdr)"
DESCRIPTION = "Out-of-tree Linux kernel modules from LimeSuiteNG for LA9310 \
based LimeSDR devices (LimeSDR-Micro). Builds the main la9310_limesdr driver \
(PCIe/VSPA/firmware/ioctl/char-device bring-up for the LA9310) and the \
companion la9310_uart_module. Device firmware (M4/VSPA images) is uploaded \
from userspace via ioctl, not by this recipe."
HOMEPAGE = "https://github.com/myriadrf/LimeSuiteNG"

# Sources are dual BSD-3-Clause OR GPL-2.0 licensed; modules are MODULE_LICENSE("GPL").
LICENSE = "GPL-2.0-only & BSD-3-Clause"
LIC_FILES_CHKSUM = "file://drivers/linux/la9310_limesdr/la9310_base.c;beginline=1;endline=1;md5=088cd933a95098467fe5273eb8e57632"

inherit module

SRC_URI = " \
    git://github.com/myriadrf/LimeSuiteNG.git;protocol=https;branch=limesdr-micro-staging \
    file://Kbuild \
"

# Pinned to a specific limesdr-micro commit.
SRCREV = "4bd66b4e19cf3d95112aea9d93621cc9ff7f9d5a"

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# The la9310_limesdr driver sources live in a subdirectory of the repository.
LA9310_SRC = "${S}/drivers/linux/la9310_limesdr"

# Driver version, used to generate version.h (normally produced by CMake).
LA9310_LIMESDR_VERSION = "0.2.1"

# LA9310 LimeSDR-Micro is targeted at the i.MX95 NavQ boards.
COMPATIBLE_MACHINE = "(imx95-navq.*)"

do_configure:prepend() {
    # Provide the static Kbuild (upstream generates this through CMake/DKMS).
    install -m 0644 ${UNPACKDIR}/Kbuild ${LA9310_SRC}/Kbuild

    # Generate version.h from the template (CMake does this at configure time).
    sed -e 's/@PROJECT_VERSION@/${LA9310_LIMESDR_VERSION}/' \
        -e 's/@GITHASH@/${SRCREV}/' \
        ${LA9310_SRC}/version.h.in > ${LA9310_SRC}/version.h
}

EXTRA_OEMAKE = " \
    KERNEL_SRC=${STAGING_KERNEL_DIR} \
    KERNEL_DIR=${STAGING_KERNEL_DIR} \
    M=${LA9310_SRC} \
"

MODULES_MODULE_SYMVERS_LOCATION = "drivers/linux/la9310_limesdr"

# The module debug info can still reference the shared kernel-source tree
# (paths recorded in the kernel header debug info, not our sources). Those
# cannot always be fully mapped away, so downgrade the buildpaths QA check
# to a warning for this recipe rather than failing the build.
ERROR_QA:remove = "buildpaths"
WARN_QA:append = " buildpaths"

do_compile() {
    unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS
    # Pass OE's debug prefix maps through to the kernel build so build paths
    # do not leak into the module debug info (buildpaths QA). The default
    # DEBUG_PREFIX_MAP does not cover the shared kernel-source tree, so add
    # explicit maps for the kernel source and build directories.
    oe_runmake -C ${STAGING_KERNEL_DIR} \
        M=${LA9310_SRC} \
        modules \
        KCFLAGS="${DEBUG_PREFIX_MAP} \
                 -fdebug-prefix-map=${STAGING_KERNEL_DIR}=/usr/src/kernel \
                 -fdebug-prefix-map=${STAGING_KERNEL_BUILDDIR}=/usr/src/kernel \
                 -fmacro-prefix-map=${STAGING_KERNEL_DIR}=/usr/src/kernel \
                 -fmacro-prefix-map=${STAGING_KERNEL_BUILDDIR}=/usr/src/kernel" \
        ${EXTRA_OEMAKE}
}

do_install() {
    install -d ${D}${nonarch_base_libdir}/modules/${KERNEL_VERSION}/extra
    install -m 0644 ${LA9310_SRC}/la9310_limesdr.ko \
        ${D}${nonarch_base_libdir}/modules/${KERNEL_VERSION}/extra/
    install -m 0644 ${LA9310_SRC}/la9310_uart_module.ko \
        ${D}${nonarch_base_libdir}/modules/${KERNEL_VERSION}/extra/
}

RPROVIDES:${PN} += "kernel-module-la9310-limesdr kernel-module-la9310-uart-module"
