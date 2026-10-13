FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

SRC_URI:append:imx-nxp-bsp = "\
    file://0001-ucm2-NXP-add-configuration-for-WM8962-based-MR-NAVQ9.patch \
"
