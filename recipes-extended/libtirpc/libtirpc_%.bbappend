# meta-nxp-robotics: hybrid ubuntu-base image append for libtirpc.
#
# limesuiteng (and transitively libnsl2) links libtirpc.so.3, so the shlibs
# scanner adds a hard runtime dependency on the Yocto libtirpc package - that
# dependency cannot be dropped without breaking the link. The only real problem
# is a file collision at do_rootfs: the Yocto libtirpc package ships
# /etc/bindresvport.blacklist and /etc/netconfig, and the prebuilt ubuntu-base
# rootfs already provides the same files. dnf refuses the overlap.
#
# ubuntu-base owns these config files, so remove them from the Yocto package.
# The shared library (/usr/lib/libtirpc.so.3*) is still shipped and satisfies
# the shlib dependency; only the duplicate /etc content is dropped.
do_install:append() {
    rm -f ${D}${sysconfdir}/bindresvport.blacklist
    rm -f ${D}${sysconfdir}/netconfig
    rmdir ${D}${sysconfdir} 2>/dev/null || true
}
