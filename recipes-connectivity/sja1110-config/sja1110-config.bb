# SPDX-License-Identifier: MIT
# Copyright 2026 NXP
SUMMARY = "gPTP (802.1AS) boundary clock + VLAN setup for the SJA1110 switch on NavQ95"
DESCRIPTION = "Installs a gPTP boundary-clock ptp4l configuration and systemd \
services that make the NavQ95 act as an 802.1AS time-aware bridge across the \
SJA1110 DSA switch ports (trx1..trx6), so a grandmaster on one trx port and \
time receivers on the others stay synchronized through the switch. Also \
installs a oneshot VLAN/bridge setup script and a phc2sys service to \
discipline the host system clock to gPTP time."

# NavQ95-specific: depends on the SJA1110 DSA switch (trx1..trx6) and the
# M7 ENETC VF, which only exist on the MR-NavQ95.
COMPATIBLE_MACHINE = "(imx95-navq.*)"

LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = " \
    file://sja1110-vlan-setup.sh \
    file://sja1110-vlan.service \
    file://gptp-bridge.conf \
    file://gptp-bridge.service \
    file://phc2sys-gptp.service \
    file://phc2sys-netc.service \
    file://phc2sys-netc.conf \
"

S = "${UNPACKDIR}"

inherit systemd

# ptp4l / phc2sys come from linuxptp; bash runs the VLAN setup script.
RDEPENDS:${PN} = "linuxptp bash"

SYSTEMD_SERVICE:${PN} = "sja1110-vlan.service gptp-bridge.service phc2sys-gptp.service phc2sys-netc.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

# Data/config-only recipe: nothing to compile.
do_install() {
    # VLAN setup script
    install -d ${D}${sbindir}
    install -m 0755 ${S}/sja1110-vlan-setup.sh ${D}${sbindir}/sja1110-vlan-setup.sh

    # gPTP boundary clock config and phc2sys servo tuning
    install -d ${D}${sysconfdir}/linuxptp
    install -m 0644 ${S}/gptp-bridge.conf ${D}${sysconfdir}/linuxptp/gptp-bridge.conf
    install -m 0644 ${S}/phc2sys-netc.conf ${D}${sysconfdir}/linuxptp/phc2sys-netc.conf

    # systemd units
    install -d ${D}${systemd_unitdir}/system
    install -m 0644 ${S}/sja1110-vlan.service ${D}${systemd_unitdir}/system/sja1110-vlan.service
    install -m 0644 ${S}/gptp-bridge.service  ${D}${systemd_unitdir}/system/gptp-bridge.service
    install -m 0644 ${S}/phc2sys-gptp.service ${D}${systemd_unitdir}/system/phc2sys-gptp.service
    install -m 0644 ${S}/phc2sys-netc.service ${D}${systemd_unitdir}/system/phc2sys-netc.service
}

FILES:${PN} = " \
    ${sbindir}/sja1110-vlan-setup.sh \
    ${sysconfdir}/linuxptp/gptp-bridge.conf \
    ${sysconfdir}/linuxptp/phc2sys-netc.conf \
    ${systemd_unitdir}/system/sja1110-vlan.service \
    ${systemd_unitdir}/system/gptp-bridge.service \
    ${systemd_unitdir}/system/phc2sys-gptp.service \
    ${systemd_unitdir}/system/phc2sys-netc.service \
"
