SUMMARY = "Miscellaneous networking configuration drop-ins"
DESCRIPTION = "Collection of small, board-specific networking configuration \
files. Currently installs a NetworkManager drop-in that marks the SJA1110 \
switch ports (trx1..trx6) and the end1 interface as unmanaged, so \
NetworkManager does not override their IP settings."

LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://99-trx-unmanaged.conf"

# Data-only recipe: nothing to compile or configure. The fetched file lands in
# ${UNPACKDIR} (newer bitbake no longer allows S = ${WORKDIR}).
do_install() {
    install -d ${D}${sysconfdir}/NetworkManager/conf.d
    install -m 0644 ${UNPACKDIR}/99-trx-unmanaged.conf \
        ${D}${sysconfdir}/NetworkManager/conf.d/99-trx-unmanaged.conf
}


FILES:${PN} = "${sysconfdir}/NetworkManager/conf.d/99-trx-unmanaged.conf"

# NOTE: deliberately no RDEPENDS on networkmanager. This is an Ubuntu-base hybrid
# image where NetworkManager is provided by the prebuilt Ubuntu rootfs (apt), not
# by a Yocto package. Depending on the Yocto "networkmanager" would drag its
# entire Yocto dependency chain (incl. a second libtirpc3) into the image, which
# both balloons the rootfs and conflicts with ubuntu-base over files like
# /etc/bindresvport.blacklist. The drop-in is a plain config file that NM reads
# if present, so no runtime dependency is required.

