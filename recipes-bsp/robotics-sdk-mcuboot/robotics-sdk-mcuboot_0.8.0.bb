SUMMARY = "NXP Robotics SDK MCUboot firmware"
DESCRIPTION = "MCUboot firmware binaries built using NXP's Robotics SDK"
HOMEPAGE = "https://github.com/nxp-robotics/robotics-sdk"
BUGTRACKER = "https://github.com/NXP-Robotics/robotics-sdk/issues"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${ROBOTICS_SDK_MCUBOOT_PLATFORM}/realtime/mcuboot/LICENSE;md5=b6ee33f1d12a5e6ee3de1e82fb51eeb8"

ROBOTICS_SDK_MCUBOOT_SRC = "https://www.nxp.com/lgfiles/robotics/${PV}/realtime/packages"

ROBOTICS_SDK_MCUBOOT_REV = "6ebf512a"

SRC_URI = "${ROBOTICS_SDK_MCUBOOT_SRC}/robotics-sdk-fw_${PV}-${ROBOTICS_SDK_MCUBOOT_REV}.tar.gz"
SRC_URI[sha256sum] = "9b6822a0f689894d6c0192e3f6f79cfb8dd0e41a1520f06902a681c8342d580e"

S = "${UNPACKDIR}"

inherit deploy nopackages

ROBOTICS_SDK_MCUBOOT_PLATFORM ?= "INVALID"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

addtask do_deploy after do_install

# the imx-boot recipe expects the M7 binary to be placed in ${DEPLOY_DIR_IMAGE}/mcore-demos!
do_deploy() {
    install -d ${DEPLOYDIR}/mcore-demos
    install -m 0644 ${S}/${ROBOTICS_SDK_MCUBOOT_PLATFORM}/realtime/mcuboot/mcuboot.bin \
                    ${DEPLOYDIR}/mcore-demos/m7_mcuboot_image.bin
}
