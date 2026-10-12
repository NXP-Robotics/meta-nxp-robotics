#!/usr/bin/env bash
#
# install_ros2_base
# One-shot ROS2 Jazzy base installer.
#
# Mirrors the official ROS2 Jazzy deb install, step-by-step:
#   https://docs.ros.org/en/jazzy/Installation/Ubuntu-Install-Debs.html
# The ONLY board-specific difference is the fixed ROS base package version
# (see ROS_BASE_PKG and ROS_FIXED_VERSION below).
#
# USAGE:
#   install_ros2_base [-i] [-l] [-h]
#
#   (no flags)  Non-interactive: run all steps unattended, installs fixed version (ROS_BASE_PKG=ROS_FIXED_VERSION)
#   -i          Interactive: prompt [Y/n] before each step
#   -l          Latest: install latest upstream ROS_BASE_PKG (ignores fixed version)
#   -h          Show this help and exit
#
#   Flags can be combined, e.g.: install_ros2_base -i -l
#
set -eEuo pipefail
trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

# --- NavQ95-specific: ROS base package and fixed version -------------------
# Override by exporting ROS_BASE_PKG or ROS_FIXED_VERSION before running.
# Read the version currently INSTALLED on a board:
#   dpkg-query -W -f='${Version}\n' ros-jazzy-ros-base
# Read the versions AVAILABLE in the repo (per architecture):
#   apt-cache madison ros-jazzy-ros-base
# NOTE: the package version is architecture-specific; pin the arm64 build for NavQ95.
ROS_BASE_PKG="${ROS_BASE_PKG:-ros-jazzy-ros-base}"
ROS_FIXED_VERSION="${ROS_FIXED_VERSION:-0.11.0-1noble.20260903.024458}"

# --- ROS distro --------------------------------------------------------------
ROS_DISTRO_NAME="jazzy"

# --- Flags -------------------------------------------------------------------
FLAG_INTERACTIVE="no"
FLAG_LATEST="no"

for arg in "$@"; do
    case "$arg" in
        -i) FLAG_INTERACTIVE="yes" ;;
        -l) FLAG_LATEST="yes" ;;
        -h)
            printf 'Usage: install_ros2_base [-i] [-l] [-h]\n\n'
            printf '  (no flags)  Non-interactive: run all steps unattended, installs fixed version (%s=%s)\n' "${ROS_BASE_PKG}" "${ROS_FIXED_VERSION}"
            printf '  -i          Interactive: prompt [Y/n] before each step\n'
            printf '  -l          Latest: install latest upstream %s (ignores fixed version)\n' "${ROS_BASE_PKG}"
            printf '  -h          Show this help and exit\n\n'
            printf 'Flags can be combined, e.g.: install_ros2_base -i -l\n'
            exit 0
            ;;
        *) printf 'Unknown flag: %s\nRun install_ros2_base -h for usage.\n' "$arg"; exit 1 ;;
    esac
done

# -l: fixed version is ignored
if [ "$FLAG_LATEST" = "yes" ]; then
    printf -- 'WARNING: -l (latest) flag specified, latest upstream %s will be installed (ignoring pinned ROS_FIXED_VERSION=%s).\n' "${ROS_BASE_PKG}" "${ROS_FIXED_VERSION}"
fi

TOTAL=7

# run_step <index> <description> <function>
# non-interactive: announce + run. interactive: prompt [Y/n] (Enter=Y), n=skip.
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

    # Extract the 8-digit build date from the version string (e.g. 20260614)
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
step_1_locale() {
    sudo apt update && sudo apt install -y locales
    sudo locale-gen en_US en_US.UTF-8
    sudo update-locale LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8
    export LANG=en_US.UTF-8
}

step_2_universe() {
    sudo apt install -y software-properties-common
    sudo add-apt-repository -y universe
}

step_3_apt_source() {
    sudo apt install -y curl
    ROS_APT_SOURCE_VERSION="$(curl -s https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest \
      | grep -F 'tag_name' | awk -F\" '{print $4}')"
    curl -L -o /tmp/ros2-apt-source.deb \
      "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ROS_APT_SOURCE_VERSION}/ros2-apt-source_${ROS_APT_SOURCE_VERSION}.$(. /etc/os-release && echo "$VERSION_CODENAME")_all.deb"
    sudo dpkg -i /tmp/ros2-apt-source.deb
}

step_4_update() {
    sudo apt update
    sudo apt upgrade -y
}

step_5_rosbase() {
    sudo apt-mark unhold "${ROS_BASE_PKG}" 2>/dev/null || true  # release any hold from a previous run
    if [ "$FLAG_LATEST" = "yes" ]; then
        # LATEST install -- no version pin, no hold, no snapshot fallback.
        sudo apt install -y "${ROS_BASE_PKG}"
    else
        # FIXED install -- the NavQ95-specific diff.
        # Uses snapshot fallback if the pinned version is no longer on packages.ros.org.
        apt_install_fixed "${ROS_BASE_PKG}" "${ROS_FIXED_VERSION}"
        sudo apt-mark hold "${ROS_BASE_PKG}"    # prevent auto-upgrade off the baseline
    fi
}

step_6_dev_tools() {
    sudo apt install -y ros-dev-tools
}

step_7_report() {
    # source may reference unbound ament vars -- temporarily disable set -u
    set +u
    source /opt/ros/jazzy/setup.bash
    set -u
    printf 'ROS_DISTRO = %s\n' "${ROS_DISTRO:-<unset>}"
    ros2 doctor --report 2>/dev/null | grep -i "middleware name" || true
    printf '%s installed version: %s\n' "${ROS_BASE_PKG}" \
        "$(dpkg-query -W -f='${Version}' "${ROS_BASE_PKG}" 2>/dev/null || echo '<not found>')"
}

# --- Main --------------------------------------------------------------------
printf 'ROS2 Jazzy base installer -- mode: '
if [ "$FLAG_INTERACTIVE" = "yes" ]; then
    printf 'interactive'
else
    printf 'non-interactive'
fi
printf ', version: '
if [ "$FLAG_LATEST" = "yes" ]; then
    printf 'latest upstream\n'
    step5_desc="Install ${ROS_BASE_PKG} (latest upstream)"
else
    printf 'fixed (%s)\n' "${ROS_FIXED_VERSION}"
    step5_desc="Install ${ROS_BASE_PKG} (fixed ${ROS_FIXED_VERSION})"
fi

run_step 1 "Set locale (UTF-8)"                          step_1_locale
run_step 2 "Enable universe repository"                  step_2_universe
run_step 3 "Add ROS2 apt source (ros2-apt-source deb)"   step_3_apt_source
run_step 4 "apt update && upgrade"                       step_4_update
run_step 5 "$step5_desc"                                 step_5_rosbase
run_step 6 "Install ros-dev-tools"                       step_6_dev_tools
run_step 7 "Report installation"                         step_7_report

printf '\nSUCCESS. All steps completed.\n'
printf 'NOTE: ROS2 is not yet active in this shell. Run: source /opt/ros/jazzy/setup.bash\n'