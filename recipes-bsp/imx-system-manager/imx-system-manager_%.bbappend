
SRCBRANCH = "robotics-0.8.0"
IMX_SYSTEM_MANAGER_SRC = "git://git@github.com/nxp-robotics/robotics-sm.git;protocol=https;branch=${SRCBRANCH}"
SRCREV = "38c3c1d6c485f06f5e1652fb964044eba6566ba1"

LIC_FILES_CHKSUM = "file://LICENSE.txt;md5=f2a70813bc08547f509361c08b718861"

do_configure:prepend() {
    # Remove comments from all files in configs to fix the configtool parsing bugs
    for f in ${S}/configs/*.cfg; do
        [ -f "$f" ] && sed -i 's/#.*//' "$f"
    done
}
