SUMMARY = "SDR example applications for the imx95-navq (LimeSDR via SoapySDR)"
DESCRIPTION = "Builds and installs the soapysdr-iq-capture example: a small \
SoapySDR C++ application that captures raw IQ samples from a LimeSDR (via the \
limesuiteng SoapySDR driver) to a file. The prebuilt iq_capture binary is \
installed to the standard bindir; the full sources, the plot_iq.py helper and \
the README are installed under datadir for on-device reference and rebuilding."
HOMEPAGE = "https://github.com/myriadrf/LimeSuiteNG"

LICENSE = "BSD-3-Clause"
LIC_FILES_CHKSUM = "file://LICENSE;md5=3d63247e4ca272d2efbb18b3f4fa9212"

SRC_URI = "file://soapysdr-iq-capture"

# SoapySDR provides the headers/library (SoapySDRConfig.cmake) and the runtime.
DEPENDS = "soapysdr"
RDEPENDS:${PN} += "soapysdr"

inherit cmake

# The example's CMakeLists lives in the copied source subdir.
OECMAKE_SOURCEPATH = "${UNPACKDIR}/soapysdr-iq-capture"
S = "${UNPACKDIR}/soapysdr-iq-capture"

# In addition to the prebuilt binary (installed by the CMake install() rule),
# ship the sources + plot helper + README for on-device reference/rebuild.
do_install:append() {
    install -d ${D}${datadir}/sdr-examples/soapysdr-iq-capture
    install -m 0644 ${S}/iq_capture.cpp     ${D}${datadir}/sdr-examples/soapysdr-iq-capture/
    install -m 0644 ${S}/CMakeLists.txt     ${D}${datadir}/sdr-examples/soapysdr-iq-capture/
    install -m 0644 ${S}/README.md          ${D}${datadir}/sdr-examples/soapysdr-iq-capture/
    install -m 0644 ${S}/LICENSE            ${D}${datadir}/sdr-examples/soapysdr-iq-capture/
    install -m 0755 ${S}/plot_iq.py         ${D}${datadir}/sdr-examples/soapysdr-iq-capture/
}

FILES:${PN} += " \
    ${bindir}/iq_capture \
    ${datadir}/sdr-examples \
"
