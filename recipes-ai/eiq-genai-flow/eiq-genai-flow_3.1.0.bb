SUMMARY = "eIQ GenAI Flow demonstrator (wake word -> STT -> RAG -> LLM -> TTS)"
DESCRIPTION = "Conversational AI pipeline for i.MX: VIT wake-word detection, \
Voice ID, Speech-to-Text, Retrieval-Augmented Generation, LLM inference on the \
CPU, the eIQ Neutron NPU or the Kinara ARA240 discrete NPU, and Text-to-Speech. \
Also ships the SmolVLM vision-language demonstrator and the pre-built medical \
RAG database. Provides the 'eiq-genai-flow' and 'eiq-genai-flow-vlm' commands."
HOMEPAGE = "https://www.nxp.com/design/design-center/software/embedded-software/eiq-genai-flow-conversational-ai-software-pipeline-on-edge-devices:GEN-AI-FLOW"

LICENSE = "Proprietary"
LIC_FILES_CHKSUM = "file://LICENSE;md5=5a5269faabff841b575efa468fe8a52e"

EIQ_GENAI_FLOW_SRC ?= "git://github.com/nxp-appcodehub/dm-eiq-genai-flow-demonstrator.git;protocol=https"
SRCBRANCH = "release/v3.1"
SRCREV = "4440c4a979b251742e97b27543af5b09cbab96c9"

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# lfs=1 is required: the earcon WAVs, RAG database and VLM test images are
# git-LFS objects.
SRC_URI = "${EIQ_GENAI_FLOW_SRC};branch=${SRCBRANCH};lfs=1 \
    file://0001-installers-replace-the-ICMP-gate-with-an-HTTPS-reach.patch \
    file://0002-install.sh-provision-the-requested-Python-with-uv-wh.patch \
    file://0003-ara_detector-stop-requiring-a-dpkg-record-for-the-AA.patch \
    file://0004-vlm-import-the-GUI-stack-only-when-the-GUI-is-reques.patch \
    file://0005-cpu_governor_manager-treat-an-unavailable-governor-c.patch \
    file://0006-installers-keep-uv-and-pip-output-line-based.patch \
    file://0007-installers-anchor-the-install-to-the-script-director.patch \
    file://0008-install.sh-use-the-venv-interpreter-once-the-venv-is-.patch \
    file://0009-install.sh-also-look-for-wheels-provided-by-the-distr.patch \
    file://eiq-genai-flow \
    file://eiq-genai-flow-vlm \
"

inherit allarch

APP_DIR = "${datadir}/${BPN}"

# The pinned dependencies and the cp313/cp314 aarch64 nxp_eiq_* wheels cannot be
# packaged by Yocto, so ship the tree and let the patched install.sh build the
# runtime venv on target.
do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${UNPACKDIR}/eiq-genai-flow     ${D}${bindir}/
    install -m 0755 ${UNPACKDIR}/eiq-genai-flow-vlm ${D}${bindir}/

    install -d ${D}${APP_DIR}

    cp -r --no-preserve=ownership ${S}/eiq_genai_flow ${D}${APP_DIR}/
    cp -r --no-preserve=ownership ${S}/vlm           ${D}${APP_DIR}/

    # The generator itself is an x86_64 host tool.
    install -d ${D}${APP_DIR}/rag_database_generator/data/databases
    install -m 0644 ${S}/rag_database_generator/data/databases/medical_db.pkl \
        ${D}${APP_DIR}/rag_database_generator/data/databases/

    install -m 0644 ${S}/LICENSE   ${D}${APP_DIR}/LICENSE
    install -m 0644 ${S}/README.md ${D}${APP_DIR}/README.md
    cp -r --no-preserve=ownership ${S}/licenses ${D}${APP_DIR}/

    install -d ${D}${docdir}/${BPN}
    install -m 0644 ${S}/README.md                ${D}${docdir}/${BPN}/README.md
    install -m 0644 ${S}/eiq_genai_flow/README.md ${D}${docdir}/${BPN}/eiq_genai_flow-README.md
    install -m 0644 ${S}/vlm/README.md            ${D}${docdir}/${BPN}/vlm-README.md

    chmod 0755 ${D}${APP_DIR}/eiq_genai_flow/install.sh
    chmod 0755 ${D}${APP_DIR}/vlm/install.sh
}

FILES:${PN} += " \
	${APP_DIR} \
	${docdir}/${BPN} \
"

pkg_postrm:${PN} () {
	rm -rf ${APP_DIR}/eiq_genai_flow/venv
	rm -rf ${APP_DIR}/eiq_genai_flow/eiq_genai_flow.egg-info
	rm -rf ${APP_DIR}/vlm/VLM.egg-info
}

# Do not add alsa-utils: it pulls libatopology2, which conflicts with
# ubuntu-base and breaks do_rootfs. onnxruntime-py314 supplies the 3.14 ABI
# wheel; the stock onnxruntime is the 3.12 build the rest of the image links
# against.
RDEPENDS:${PN} = " \
	bash \
	uv \
	onnxruntime \
	onnxruntime-py314 \
	imx-nxp-ara2 \
	eiq-aaf-connector \
"

COMPATIBLE_MACHINE = "(imx95-navq)"
