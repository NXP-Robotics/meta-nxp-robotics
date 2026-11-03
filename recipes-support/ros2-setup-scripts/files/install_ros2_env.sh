#!/usr/bin/env bash
#
# install_ros2_env.sh
# One-shot ROS2 Jazzy environment configurator for NavQ95.
#
# Installs the Zenoh RMW middleware and generates a persistent ROS2
# environment config file (ros2rc) with NavQ95-specific exports.
#
# Zenoh is installed from the board's active ROS apt source, which is set by
# install_ros2_base. In fixed mode that source is a dated snapshot
# (snapshots.ros.org); with -l it is packages.ros.org. Either way Zenoh comes
# from the same sync as ros-base -- no version pin needed here.
#
# USAGE:
#   install_ros2_env [-i] [-l] [-h]
#
#   (no flags)  Non-interactive: run all steps unattended,
#               installs RMW_ZENOH_PKG from the board's active ROS apt source.
#   -i          Interactive: prompt [Y/n] before each step
#   -l          Latest: install the latest upstream RMW_ZENOH_PKG from
#               packages.ros.org, regardless of the active apt source.
#               WARNING: if the board's ROS apt source is a dated snapshot,
#               installing Zenoh from packages.ros.org may create a mixed-sync
#               installation (Zenoh from a newer sync than ros-base).
#               The snapshot source is restored after the install.
#   -h          Show this help and exit
#
#   Flags can be combined, e.g.: install_ros2_env -i -l
#
set -eEuo pipefail
trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

# INT/TERM/EXIT trap for restoring the ROS apt source after a temporary switch.
# Set _ROS2_RESTORE_BAK to the .bak path just before a temporary switch;
# clear it after the restore completes so the trap becomes a no-op.
# INT/TERM exit with the conventional signal exit codes so that Ctrl+C
# terminates the script instead of letting it continue.
_ROS2_RESTORE_BAK=""
_ROS2_TRAPPED_SIGNAL=""
_restore_ros2_source_on_interrupt() {
    if [ -n "$_ROS2_RESTORE_BAK" ] && [ -f "$_ROS2_RESTORE_BAK" ]; then
        printf '\nInterrupted: restoring ROS apt source from %s.\n' \
            "$_ROS2_RESTORE_BAK" >&2
        sudo mv "$_ROS2_RESTORE_BAK" "${_ROS2_RESTORE_BAK%.bak}" || true
        sudo apt update -qq || true
        _ROS2_RESTORE_BAK=""
    fi
    case "$_ROS2_TRAPPED_SIGNAL" in
        INT)  exit 130 ;;
        TERM) exit 143 ;;
    esac
    # EXIT: return so the original exit code propagates.
}
trap '_ROS2_TRAPPED_SIGNAL=INT;  _restore_ros2_source_on_interrupt' INT
trap '_ROS2_TRAPPED_SIGNAL=TERM; _restore_ros2_source_on_interrupt' TERM
trap '_ROS2_TRAPPED_SIGNAL=EXIT; _restore_ros2_source_on_interrupt' EXIT

# --- NavQ95-specific: RMW Zenoh package ------------------------------------
# Zenoh is installed from whatever ROS apt source is active on the board.
# Override by exporting RMW_ZENOH_PKG before running.
RMW_ZENOH_PKG="${RMW_ZENOH_PKG:-ros-jazzy-rmw-zenoh-cpp}"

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
            printf '  (no flags)  Non-interactive: run all steps unattended.\n'
            printf '              Installs %s from the board'"'"'s active ROS apt source.\n' \
                "${RMW_ZENOH_PKG}"
            printf '  -i          Interactive: prompt [Y/n] before each step\n'
            printf '  -l          Latest: install latest upstream %s from packages.ros.org.\n' \
                "${RMW_ZENOH_PKG}"
            printf '              WARNING: may create a mixed-sync install if the board\n'
            printf '              is on a dated snapshot. The snapshot source is restored\n'
            printf '              after the install.\n'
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

# --- Steps -------------------------------------------------------------------

# step_1_zenoh
# Default (no -l): install from the board's active ROS apt source. This is the
# same source set by install_ros2_base -- the snapshot URL (fixed mode) or
# packages.ros.org (-l mode). Either way Zenoh comes from the same sync as ros-base.
#
# With -l: install the latest Zenoh from packages.ros.org. If the active source
# is a dated snapshot, warn the user about the mixed-sync risk, temporarily
# switch to packages.ros.org, install, then restore the snapshot source.
step_1_zenoh() {
    local name="${RMW_ZENOH_PKG}" ros2_sources on_snapshot="no"

    ros2_sources="$(find /etc/apt/sources.list.d/ \( -name 'ros2*.sources' -o -name 'ros2*.list' \) -print -quit)"

    # Detect whether the active ROS source is a dated snapshot.
    if [ -n "$ros2_sources" ] && grep -q "snapshots.ros.org" "$ros2_sources" 2>/dev/null; then
        on_snapshot="yes"
    fi

    sudo apt-mark unhold "$name" 2>/dev/null || true  # release any hold from a previous run

    if [ "$FLAG_LATEST" = "yes" ]; then
        if [ "$on_snapshot" = "yes" ]; then
            printf 'WARNING: -l (latest) specified but the board'"'"'s ROS apt source is a dated\n'
            printf '         snapshot (%s).\n' "$ros2_sources"
            printf '         Installing the latest %s from packages.ros.org may produce a\n' \
                "$name"
            printf '         mixed-sync install (Zenoh from a newer sync than ros-base).\n'
            printf '         The snapshot source will be restored after the install.\n'

            # Temporarily switch to packages.ros.org, install latest, restore snapshot.
            sudo cp "$ros2_sources" "${ros2_sources}.bak"
            _ROS2_RESTORE_BAK="${ros2_sources}.bak"  # arm interrupt restore
            local codename
            codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
            if [[ "$ros2_sources" == *.sources ]]; then
                printf 'Types: deb\nURIs: http://packages.ros.org/ros2/ubuntu\nSuites: %s\nComponents: main\nTrusted: yes\n' \
                    "$codename" | sudo tee "$ros2_sources" > /dev/null
            else
                printf 'deb [trusted=yes] http://packages.ros.org/ros2/ubuntu %s main\n' \
                    "$codename" | sudo tee "$ros2_sources" > /dev/null
            fi

            # apt update + install with ERR trap silenced so we can always restore.
            trap '' ERR; set +e
            sudo apt update
            local update_rc=$?
            if [ "$update_rc" -ne 0 ]; then
                set -e; trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR
                printf 'ERROR: apt update failed; restoring snapshot source.\n'
                sudo mv "${ros2_sources}.bak" "$ros2_sources"; sudo apt update -qq || true; return 1
            fi
            sudo apt install -y "$name"
            local install_rc=$?
            set -e; trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

            # Always restore the snapshot source.
            printf 'Restoring snapshot source %s.\n' "$ros2_sources"
            sudo mv "${ros2_sources}.bak" "$ros2_sources"
            _ROS2_RESTORE_BAK=""  # disarm interrupt restore
            sudo apt update -qq

            [ "$install_rc" -eq 0 ] || { printf 'ERROR: Install failed. Aborting.\n'; return 1; }
            printf 'SUCCESS: Installed latest %s from packages.ros.org.\n' "$name"
            printf 'NOTE: The board'"'"'s ROS apt source has been restored to the snapshot.\n'
        else
            # Active source is already packages.ros.org -- install latest directly.
            sudo apt update
            sudo apt install -y "$name"
        fi
    else
        # DEFAULT: install from whatever the board's active apt source is.
        # Query the exact version offered by the active source and install it
        # explicitly so that a previous -l install is always downgraded back
        # to the snapshot version (plain apt install without a version spec
        # will not downgrade an already-installed newer version).
        sudo apt update
        local target_version
        target_version="$(apt-cache madison "$name" | awk 'NR==1 {print $3}')"
        if [ -z "$target_version" ]; then
            printf 'ERROR: Cannot determine available version of %s from active apt source.\n' \
                "$name"
            return 1
        fi
        printf 'Installing %s=%s from active ROS apt source.\n' "$name" "$target_version"
        sudo apt install -y --allow-downgrades "${name}=${target_version}"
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
if [ "$FLAG_LATEST" = "yes" ]; then
    printf ', version: latest upstream %s\n' "${RMW_ZENOH_PKG}"
    step1_desc="Install ${RMW_ZENOH_PKG} (latest upstream from packages.ros.org)"
else
    printf ', version: from active ROS apt source\n'
    step1_desc="Install ${RMW_ZENOH_PKG} (from active ROS apt source)"
fi

run_step 1 "${step1_desc}"                               step_1_zenoh
run_step 2 "Generate ros2rc environment config"          step_2_ros2rc
run_step 3 "Report installation"                         step_3_report

printf '\nSUCCESS. All steps completed.\n'
printf 'To activate the ROS2 Zenoh environment, run:\n'
printf '  source %s\n' "${ROS2RC_PATH}"
printf '\nTo activate automatically on every login, add it to your shell startup script:\n'
printf '  echo "source %s" >> ~/.bashrc\n' "${ROS2RC_PATH}"
