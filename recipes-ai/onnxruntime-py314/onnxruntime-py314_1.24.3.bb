# onnxruntime built for the Python 3.14 ABI, shipped as a wheel only.

require recipes-libraries/onnxruntime/onnxruntime.inc

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRCBRANCH = "lf-6.18.20_2.0.0"
SRCREV = "8ee1d4340d862c0bcd3393a98e9bd733d31c5c78"

SRC_URI += "file://retag-wheel.py"

PYTHON_BASEVERSION:forcevariable = "3.14"

PYTHON3_314_BINDIR = "${STAGING_BINDIR_NATIVE}/python3-314-native"
PYTHON = "${PYTHON3_314_BINDIR}/python3"
EXTRANATIVEPATH:remove = "python3-native"
EXTRANATIVEPATH += "python3-314-native"

DEPENDS:remove = "python3-native python3"
DEPENDS:append = " python3-314-native python3-314"

# Shim for setuptools3's bare "nativepython3" call. Must stay under WORKDIR:
# recipe-sysroot-native is hardlinked from the shared sysroots-components
# store, so writing there would truncate python3-native for every recipe.
PYTHON3_314_SHIMDIR = "${WORKDIR}/py314-shim"

# The pure-python build backends install under python3.12/site-packages, which
# a 3.14 interpreter does not search by default.
export PYTHONPATH = "${STAGING_LIBDIR_NATIVE}/python3.12/site-packages"

# Singular _INCLUDE_DIR is the cache entry FindPython checks before running the
# interpreter, which cannot import the cp312 numpy. Only C headers are needed.
EXTRA_OECMAKE += "-DPython_NumPy_INCLUDE_DIR=${STAGING_LIBDIR}/python3.12/site-packages/numpy/_core/include"

PYTHON3_314_SYSCONFIGDATA_NAME = "_sysconfigdata__linux_${HOST_ARCH}-linux-gnu"

# Overrides python3targetconfig's 3.12 cross-compile wiring. Leaving
# _PYTHON_PROJECT_BASE unset keeps 3.14 sysconfig out of cross mode, which
# would need host_prefix keys absent from the 3.12 data.
setup_target_config() {
    export _PYTHON_SYSCONFIGDATA_NAME="${PYTHON3_314_SYSCONFIGDATA_NAME}"
    export PYTHONPATH="${STAGING_LIBDIR}/python3.14:${STAGING_LIBDIR_NATIVE}/python3.12/site-packages"

    mkdir -p ${PYTHON3_314_SHIMDIR}
    printf '%s\n' '#!/bin/sh' 'exec ${PYTHON} "$@"' \
        > ${PYTHON3_314_SHIMDIR}/nativepython3
    chmod 0755 ${PYTHON3_314_SHIMDIR}/nativepython3

    export PATH="${PYTHON3_314_SHIMDIR}:${PYTHON3_314_BINDIR}:$PATH"
}

EXTRA_OECMAKE += "\
    -DPython_EXECUTABLE=${PYTHON} \
    -DPython_INCLUDE_DIR=${STAGING_INCDIR}/python3.14 \
    -DPython_INCLUDE_DIRS=${STAGING_INCDIR}/python3.14 \
    -DPython_LIBRARY=${STAGING_LIBDIR}/libpython3.14.so \
"

export PYTHON_INCLUDE_DIR = "${STAGING_INCDIR}/python3.14"
export PYTHON_LIBRARY = "${STAGING_LIBDIR}/libpython3.14.so"

# Wheel only, so this coexists with the stock onnxruntime without file
# conflicts.
PACKAGES = "${PN}"
FILES:${PN} = "${datadir}/python-wheels/*.whl"
RDEPENDS:${PN} = ""
RRECOMMENDS:${PN} = ""

INHIBIT_DEFAULT_DEPS = ""
EXCLUDE_FROM_SHLIBS = "1"
INSANE_SKIP:${PN} += "buildpaths"

# Cross-built wheels carry the build host platform tag, which pip enforces when
# resolving from --find-links.
PYTHON3_314_WHEEL_PLAT = "linux_${HOST_ARCH}"

do_install() {
    install -d ${D}${datadir}/python-wheels
    ${PYTHON} ${UNPACKDIR}/retag-wheel.py \
        --platform "${PYTHON3_314_WHEEL_PLAT}" \
        --outdir "${D}${datadir}/python-wheels" \
        ${PEP517_WHEEL_PATH}/*.whl
}

# Discard onnxruntime.inc's do_install:append, which installs tools and test
# binaries this recipe does not ship. A second :append would concatenate, so
# the flag has to be deleted.
python () {
    d.delVarFlag('do_install', ':append')
}

do_populate_sysroot[noexec] = "1"

COMPATIBLE_MACHINE = "(imx95-navq)"
