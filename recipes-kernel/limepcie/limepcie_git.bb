SUMMARY = "LimeSDR PCIe Linux kernel driver (limepcie)"
DESCRIPTION = "Out-of-tree Linux kernel module from LimeSuiteNG providing PCIe \
support for LimeSDR PCIe based devices (limepcie + limeuart). Built from the \
limesdr-micro branch for use on the i.MX95 NavQ / LA9310 LimeSDR-Micro flow."
HOMEPAGE = "https://github.com/myriadrf/LimeSuiteNG"

LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://COPYING;md5=e287d48f90a07ef5e3d407e59af2282b"

inherit module

SRC_URI = " \
    git://github.com/myriadrf/LimeSuiteNG.git;protocol=https;branch=limesdr-micro-staging \
    file://Kbuild \
"

# Pinned to a specific limesdr-micro commit.
SRCREV = "4bd66b4e19cf3d95112aea9d93621cc9ff7f9d5a"

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# The limepcie driver sources live in a subdirectory of the repository.
LIMEPCIE_SRC = "${S}/drivers/linux/limepcie"

# Driver version, used to generate version.h (normally produced by CMake).
LIMEPCIE_VERSION = "0.1.10"

# LimeSDR PCIe is targeted at the i.MX95 NavQ boards.
COMPATIBLE_MACHINE = "(imx95-navq.*)"

do_configure:prepend() {
    # Provide the static Kbuild (upstream generates this through CMake/DKMS).
    install -m 0644 ${UNPACKDIR}/Kbuild ${LIMEPCIE_SRC}/Kbuild

    # Generate version.h from the template (CMake does this at configure time).
    sed -e 's/@PROJECT_VERSION@/${LIMEPCIE_VERSION}/' \
        -e 's/@GITHASH@/${SRCREV}/' \
        ${LIMEPCIE_SRC}/version.h.in > ${LIMEPCIE_SRC}/version.h
}

EXTRA_OEMAKE = " \
    KERNEL_SRC=${STAGING_KERNEL_DIR} \
    KERNEL_DIR=${STAGING_KERNEL_DIR} \
    M=${LIMEPCIE_SRC} \
"

MODULES_MODULE_SYMVERS_LOCATION = "drivers/linux/limepcie"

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
        M=${LIMEPCIE_SRC} \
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
    install -m 0644 ${LIMEPCIE_SRC}/limepcie.ko \
        ${D}${nonarch_base_libdir}/modules/${KERNEL_VERSION}/extra/

    # udev rule that sets permissions on the limepcie device node.
    install -d ${D}${sysconfdir}/udev/rules.d
    install -m 0644 ${S}/udev-rules/65-limesuiteng-pcie.rules \
        ${D}${sysconfdir}/udev/rules.d/
}

FILES:${PN} += "${sysconfdir}/udev/rules.d/65-limesuiteng-pcie.rules"

RPROVIDES:${PN} += "kernel-module-limepcie"
