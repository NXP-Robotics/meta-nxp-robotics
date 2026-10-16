SUMMARY = "Expose the Yocto python site-packages dir to Ubuntu's python3"
DESCRIPTION = "Yocto installs modules into ${PYTHON_SITEPACKAGES_DIR}, but the \
Ubuntu rootfs interpreter only searches dist-packages. Ship a .pth so bare \
python3 scripts can import them. Appends, so Ubuntu packages keep precedence."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

inherit allarch python3-dir

DISTPKGDIR = "${libdir}/python3/dist-packages"

do_install() {
    install -d ${D}${DISTPKGDIR}
    echo "${PYTHON_SITEPACKAGES_DIR}" > ${D}${DISTPKGDIR}/zz-yocto-site-packages.pth
}

FILES:${PN} = "${DISTPKGDIR}/zz-yocto-site-packages.pth"
