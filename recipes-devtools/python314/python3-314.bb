# Private CPython 3.14 for building extensions that need a 3.14 ABI
# (currently onnxruntime-py314). A distinct PN rather than
# PREFERRED_VERSION_python3-native, which would switch the host interpreter for
# every recipe inheriting setuptools3/python3native.

PYTHON3_314_CORE_DIR = "${COREBASE}/meta/recipes-devtools/python"

FILESEXTRAPATHS:prepend := "${PYTHON3_314_CORE_DIR}/python3:"

# Get available 3.14.x recipe from oe-core
PV = "${@sorted(f.split('_')[1].removesuffix('.bb') for f in os.listdir(d.getVar('PYTHON3_314_CORE_DIR')) if f.startswith('python3_3.14.'))[-1]}"

# The required recipe's anonymous block hardcodes THISDIR/python3/
# python3-manifest.json, so the python3 -> oe-core symlink beside this recipe is
# load-bearing; parsing fails with FileNotFoundError without it.
require ${PYTHON3_314_CORE_DIR}/python3_${PV}.bb

PYTHON_BASEVERSION:forcevariable = "3.14"

BBCLASSEXTEND = "native"

# Cross-compiling CPython needs a build-host interpreter of the same version;
# the inherited bare "nativepython3" resolves to the distro 3.12.
EXTRA_OECONF:remove:class-target = "--with-build-python=nativepython3"
EXTRA_OECONF:append:class-target = " --with-build-python=${STAGING_BINDIR_NATIVE}/python3-314-native/python3"
DEPENDS:append:class-target = " python3-314-native"

# The required recipe hardcodes these package names instead of deriving them
# from PN, so do_rootfs would fail on duplicates with the stock python3.
PACKAGES:remove = "libpython3 libpython3-staticdev"
PACKAGES =+ "libpython3-314 libpython3-314-staticdev"
FILES:libpython3 = ""
FILES:libpython3-staticdev = ""
FILES:libpython3-314 = "${libdir}/libpython*.so.*"
FILES:libpython3-314-staticdev = "${libdir}/python${PYTHON_MAJMIN}/config-${PYTHON_MAJMIN}-*/libpython${PYTHON_MAJMIN}.a"

# The required recipe builds native RPROVIDES from a hardcoded pn = 'python3',
# so this would otherwise advertise python3-core-native and ~55 more and could
# satisfy recipes expecting the distro 3.12.
python __anonymous() {
    if bb.data.inherits_class('native', d):
        d.setVar('RPROVIDES:class-native', '')
        d.setVar('RPROVIDES', '')
}

# The 3.12 and 3.14 pythons share a sysroot, so any file whose name lacks the
# version is claimed by both and staging.bbclass aborts. Consumers here use the
# versioned paths via ${PYTHON}.
SYSROOT_PREPROCESS_FUNCS:append = " python3_314_drop_unversioned"

python3_314_drop_unversioned() {
    rm -f ${SYSROOT_DESTDIR}${bindir}/python3-config
    rm -f ${SYSROOT_DESTDIR}${bindir}/nativepython3
    rm -f ${SYSROOT_DESTDIR}${libdir}/libpython3.so
    rm -f ${SYSROOT_DESTDIR}${libdir}/pkgconfig/python3.pc
    rm -f ${SYSROOT_DESTDIR}${libdir}/pkgconfig/python3-embed.pc
    rm -rf ${SYSROOT_DESTDIR}${libdir}/python-sysconfigdata
    rm -rf ${SYSROOT_DESTDIR}${exec_prefix}/python-target-config
}
