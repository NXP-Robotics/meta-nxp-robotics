#!/usr/bin/env bash
#
# install_ros2_env.sh
# One-shot ROS2 Jazzy environment configurator for NavQ95.
#
# Installs the Zenoh RMW middleware and generates a persistent ROS2
# environment config file (ros2rc) with NavQ95-specific exports.
#
# USAGE:
#   install_ros2_env [-i] [-l] [-h]
#
#   (no flags)  Non-interactive: run all steps unattended,
#               installs fixed version(s): RMW_ZENOH_PKG=ZENOH_FIXED_VERSION
#   -i          Interactive: prompt [Y/n] before each step
#   -l          Latest: install latest upstream packages (ignores fixed version)
#   -h          Show this help and exit
#
#   Flags can be combined, e.g.: install_ros2_env -i -l
#
set -eEuo pipefail
trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

# --- NavQ95-specific: RMW Zenoh package and fixed version --------------------
# Override by exporting RMW_ZENOH_PKG or ZENOH_FIXED_VERSION before running.
# Read the version currently INSTALLED on a board:
#   dpkg-query -W -f='${Version}\n' ros-jazzy-rmw-zenoh-cpp
# Read the versions AVAILABLE in the repo (per architecture):
#   apt-cache madison ros-jazzy-rmw-zenoh-cpp
# NOTE: the package version is architecture-specific; pin the arm64 build for NavQ95.
RMW_ZENOH_PKG="${RMW_ZENOH_PKG:-ros-jazzy-rmw-zenoh-cpp}"
ZENOH_FIXED_VERSION="${ZENOH_FIXED_VERSION:-0.2.10-1noble.20260902.013751}"

# --- ROS distro --------------------------------------------------------------
ROS_DISTRO_NAME="jazzy"

# --- Output path for the generated ros2rc file -------------------------------
# Override by exporting ROS2RC_PATH before running this script.
ROS2RC_PATH="${ROS2RC_PATH:-${HOME}/.ros2rc}"

# --- Flags -------------------------------------------------------------------
FLAG_INTERACTIVE="no"
FLAG_LATEST="no"

for arg in "$@"; do
    case "$arg" in
        -i) FLAG_INTERACTIVE="yes" ;;
        -l) FLAG_LATEST="yes" ;;
        -h)
            printf 'Usage: install_ros2_env [-i] [-l] [-h]\n\n'
            printf '  (no flags)  Non-interactive: run all steps unattended,\n'
            printf '              installs fixed version(s): %s=%s\n' \
                "${RMW_ZENOH_PKG}" "${ZENOH_FIXED_VERSION}"
            printf '  -i          Interactive: prompt [Y/n] before each step\n'
            printf '  -l          Latest: install latest upstream %s\n' "${RMW_ZENOH_PKG}"
            printf '              (ignores fixed version)\n'
            printf '  -h          Show this help and exit\n\n'
            printf 'Flags can be combined, e.g.: install_ros2_env -i -l\n'
            exit 0
            ;;
        *) printf 'Unknown flag: %s\nRun install_ros2_env -h for usage.\n' "$arg"; exit 1 ;;
    esac
done

# Prerequisite: ROS2 base must be installed (see install_ros2_base)
# Override ROS_SETUP_BASH before running to point at a different ROS2 install.
ROS_SETUP_BASH="${ROS_SETUP_BASH:-/opt/ros/jazzy/setup.bash}"
if [ ! -f "$ROS_SETUP_BASH" ]; then
    printf 'ERROR: ROS2 Jazzy not found (%s missing).\n' "$ROS_SETUP_BASH"
    printf 'Run install_ros2_base first.\n'
    exit 1
fi

# -l: fixed version is ignored
if [ "$FLAG_LATEST" = "yes" ]; then
    printf -- 'WARNING: -l (latest) flag specified, latest upstream %s will be installed\n' \
        "${RMW_ZENOH_PKG}"
    printf -- '         (ignoring pinned ZENOH_FIXED_VERSION=%s).\n' "${ZENOH_FIXED_VERSION}"
fi

TOTAL=3

run_step() {
    local idx="$1" desc="$2" fn="$3" ans="y"
    if [ "$FLAG_INTERACTIVE" = "yes" ]; then
        printf '\nStep %s/%s: %s  [Y/n] ' "$idx" "$TOTAL" "$desc"
        read -r ans || ans="y"
        ans="${ans:-y}"
        case "$ans" in
            n|N) printf 'Step %s/%s: SKIPPED\n' "$idx" "$TOTAL"; return 0 ;;
        esac
    else
        printf '\n=== Step %s/%s: %s ===\n' "$idx" "$TOTAL" "$desc"
    fi
    "$fn"
}

# --- apt_install_fixed <package> <fixed-version> ----------------------------
# Install <package>=<fixed-version> from packages.ros.org.
# If the version is not found there, fall back to the first snapshot on
# snapshots.ros.org on or after the build date embedded in the version string.
# Snapshots are frozen copies of packages.ros.org, so the first snapshot on or
# after the build date is guaranteed to contain the version.
# ros2.sources is backed up before and restored after -- no lasting side effects.
# --allow-downgrades is used so the install succeeds even when a newer version
# is already present (e.g. after a previous -l run).
# The -l (latest) flag never calls this function.
apt_install_fixed() {
    local package="$1" fixed_version="$2" apt_output apt_rc ros2_sources build_date
    local build_date_fmt snapshot_date snapshot_url codename

    # Try normal install. Silence the ERR trap for this block: with -E
    # (errtrace) the trap fires inside the $() subshell on non-zero exit.
    # Version-not-found is an expected, handled condition -- not a fatal error.
    trap '' ERR; set +e
    apt_output="$(sudo apt install -y "${package}=${fixed_version}" 2>&1)"
    apt_rc=$?
    set -e; trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

    if [ "$apt_rc" -eq 0 ]; then printf '%s\n' "$apt_output"; return 0; fi

    # Abort on any failure other than "version not found".
    if ! printf '%s' "$apt_output" | grep -qi "was not found"; then
        printf '%s\n' "$apt_output"
        printf '\nERROR: apt install failed (not a version-not-found error). Aborting.\n'
        return 1
    fi

    printf '%s\n' "$apt_output"
    printf '\nWARNING: Version %s not found on packages.ros.org; trying snapshots.ros.org.\n' \
        "$fixed_version"

    # Locate and back up the ros2 sources file.
    ros2_sources="$(find /etc/apt/sources.list.d/ -name 'ros2*' -print -quit)"
    [ -n "$ros2_sources" ] || { printf 'ERROR: ros2 sources file not found. Aborting.\n'; return 1; }
    sudo cp "$ros2_sources" "${ros2_sources}.bak"

    # Extract the 8-digit build date from the version string (e.g. 20260612)
    # and reformat to YYYY-MM-DD for comparison with snapshot directory names.
    build_date="$(printf '%s' "$fixed_version" | grep -oP '\d{8}(?=\.\d{6})')"
    if [ -z "$build_date" ]; then
        printf 'ERROR: Cannot extract build date from version %s. Aborting.\n' "$fixed_version"
        sudo mv "${ros2_sources}.bak" "$ros2_sources"; return 1
    fi
    build_date_fmt="${build_date:0:4}-${build_date:4:2}-${build_date:6:2}"

    # Pick the first snapshot on or after the build date. Snapshots are frozen
    # copies of the repo, so this snapshot is guaranteed to contain the version.
    snapshot_date="$(curl -sL "http://snapshots.ros.org/${ROS_DISTRO_NAME}/" \
        | grep -oP '\d{4}-\d{2}-\d{2}' | sort -u \
        | awk -v d="$build_date_fmt" '$0 >= d { print; exit }')"
    if [ -z "$snapshot_date" ]; then
        printf 'ERROR: No snapshot found on or after %s. Aborting.\n' "$build_date_fmt"
        sudo mv "${ros2_sources}.bak" "$ros2_sources"; return 1
    fi
    printf 'Selected snapshot: %s\n' "$snapshot_date"

    snapshot_url="http://snapshots.ros.org/${ROS_DISTRO_NAME}/${snapshot_date}/ubuntu"
    codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"

    # Temporarily replace ros2.sources with the snapshot source.
    # Use Trusted: yes / [trusted=yes] to bypass GPG: this source is signed
    # with a key not in the standard keyring and is removed right after install.
    if [[ "$ros2_sources" == *.sources ]]; then
        printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: main\nTrusted: yes\n' \
            "$snapshot_url" "$codename" | sudo tee "$ros2_sources" > /dev/null
    else
        printf 'deb [trusted=yes] %s %s main\n' \
            "$snapshot_url" "$codename" | sudo tee "$ros2_sources" > /dev/null
    fi

    # apt update + install, both with the ERR trap silenced so that any failure
    # is caught explicitly and the backup is always restored first.
    trap '' ERR; set +e
    sudo apt update
    local update_rc=$?
    if [ "$update_rc" -ne 0 ]; then
        set -e; trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR
        printf 'ERROR: apt update failed for snapshot %s.\n' "$snapshot_date"
        sudo mv "${ros2_sources}.bak" "$ros2_sources"; sudo apt update -qq || true; return 1
    fi
    sudo apt install -y --allow-downgrades "${package}=${fixed_version}"
    local install_rc=$?
    set -e; trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

    # Always restore ros2.sources and revert to the rolling source.
    printf 'Restoring %s from backup.\n' "$ros2_sources"
    sudo mv "${ros2_sources}.bak" "$ros2_sources"
    sudo apt update -qq

    [ "$install_rc" -eq 0 ] || { printf 'ERROR: Snapshot install failed. Aborting.\n'; return 1; }
    printf 'SUCCESS: Installed %s=%s from snapshot %s.\n' "$package" "$fixed_version" "$snapshot_date"
}

# --- Steps -------------------------------------------------------------------
step_1_zenoh() {
    sudo apt update
    sudo apt-mark unhold "${RMW_ZENOH_PKG}" 2>/dev/null || true  # release any hold from a previous run
    if [ "$FLAG_LATEST" = "yes" ]; then
        # LATEST install -- no version pin, no hold, no snapshot fallback.
        sudo apt install -y "${RMW_ZENOH_PKG}"
    else
        # FIXED install -- uses snapshot fallback if the pinned version is
        # no longer available on packages.ros.org.
        apt_install_fixed "${RMW_ZENOH_PKG}" "${ZENOH_FIXED_VERSION}"
        sudo apt-mark hold "${RMW_ZENOH_PKG}"    # prevent auto-upgrade off the baseline
    fi
}

step_2_ros2rc() {
    printf 'Generating %s ...\n' "${ROS2RC_PATH}"
    tee "${ROS2RC_PATH}" > /dev/null <<'EOF'
# ros2rc -- NavQ95 ROS2 environment configuration
# Source this file to activate the ROS2 Jazzy environment with Zenoh RMW:
#   source ~/.ros2rc

# Activate ROS2 Jazzy
source /opt/ros/jazzy/setup.bash

# Use Zenoh as the RMW implementation
export RMW_IMPLEMENTATION=rmw_zenoh_cpp
EOF
    chmod 644 "${ROS2RC_PATH}"
    printf 'ros2rc written to %s\n' "${ROS2RC_PATH}"
}

step_3_report() {
    if [ ! -f /opt/ros/jazzy/setup.bash ]; then
        printf 'ERROR: /opt/ros/jazzy/setup.bash not found. Run install_ros2_base first.\n'
        return 1
    fi
    set +u
    source /opt/ros/jazzy/setup.bash
    export RMW_IMPLEMENTATION=rmw_zenoh_cpp
    set -u
    printf 'ROS_DISTRO            = %s\n' "${ROS_DISTRO:-<unset>}"
    printf 'RMW_IMPLEMENTATION    = %s\n' "${RMW_IMPLEMENTATION:-<unset>}"
    printf '%s installed version: %s\n' "${RMW_ZENOH_PKG}" \
        "$(dpkg-query -W -f='${Version}' "${RMW_ZENOH_PKG}" 2>/dev/null || echo '<not found>')"
    printf 'ros2rc path           = %s\n' "${ROS2RC_PATH}"
}

# --- Main --------------------------------------------------------------------
printf 'ROS2 Jazzy env configurator -- mode: '
if [ "$FLAG_INTERACTIVE" = "yes" ]; then
    printf 'interactive'
else
    printf 'non-interactive'
fi
printf ', version: '
if [ "$FLAG_LATEST" = "yes" ]; then
    printf 'latest upstream packages\n'
    step1_desc="Install ${RMW_ZENOH_PKG} (latest upstream)"
else
    printf 'fixed %s (%s)\n' "${RMW_ZENOH_PKG}" "${ZENOH_FIXED_VERSION}"
    step1_desc="Install ${RMW_ZENOH_PKG} (fixed ${ZENOH_FIXED_VERSION})"
fi

run_step 1 "${step1_desc}"                               step_1_zenoh
run_step 2 "Generate ros2rc environment config"          step_2_ros2rc
run_step 3 "Report installation"                         step_3_report

printf '\nSUCCESS. All steps completed.\n'
printf 'To activate the ROS2 Zenoh environment, run:\n'
printf '  source %s\n' "${ROS2RC_PATH}"
printf '\nTo activate automatically on every login, add it to your shell startup script:\n'
printf '  echo "source %s" >> ~/.bashrc\n' "${ROS2RC_PATH}"