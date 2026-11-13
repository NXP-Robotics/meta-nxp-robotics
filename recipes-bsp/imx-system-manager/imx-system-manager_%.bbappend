
SRCBRANCH = "robotics-0.8.0"
IMX_SYSTEM_MANAGER_SRC = "git://git@github.com/nxp-robotics/robotics-sm.git;protocol=https;branch=${SRCBRANCH}"
SRCREV = "01f795dc6849693416f3356f16693e7920db2cd8"

LIC_FILES_CHKSUM = "file://LICENSE.txt;md5=f2a70813bc08547f509361c08b718861"

do_configure:prepend() {
    # Remove comments from all files in configs to fix the configtool parsing bugs
    for f in ${S}/configs/*.cfg; do
        [ -f "$f" ] && sed -i 's/#.*//' "$f"
    done
}
