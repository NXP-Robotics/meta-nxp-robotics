#!/usr/bin/env bash
#
# install_ros2_pkgs.sh
# One-shot ROS2 Jazzy packages installer for NavQ95.
#
# Installs a set of additional ROS2 packages on top of a ROS2 base +
# environment setup (see install_ros2_base and install_ros2_env).
#
# Apt packages are installed from the board's active ROS apt source, which is
# set by install_ros2_base. If install_ros2_base pinned ros-base from a dated
# snapshot (snapshots.ros.org), that snapshot is already the active source and
# all apt packages will be drawn from the same frozen sync -- no version pins
# needed here. px4_msgs is built from source (git) and is unaffected by the
# apt source.
#
# USAGE:
#   install_ros2_pkgs [-i] [-l] [--all-px4-msgs] [-h]
#
#   (no flags)  Non-interactive: install all packages unattended from the
#               board's active ROS apt source.
#   -i          Interactive: prompt [Y/n] before each package
#   -l          Latest: install latest upstream apt packages from
#               packages.ros.org, regardless of the active apt source.
#               WARNING: if the board's ROS apt source is a dated snapshot,
#               installing from packages.ros.org may create a mixed-sync
#               installation. The snapshot source is restored after the install.
#               For px4_msgs, -l clones the latest upstream release branch.
#   --all-px4-msgs  Build every px4_msgs message instead of the T1 subset
#               (see PX4_MSGS_T1_SUBSET)
#   -h          Show this help and exit
#
#   Flags can be combined, e.g.: install_ros2_pkgs -i -l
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

# ============================================================================
# Package lookup table (single source of truth).
#
# To add a package:
#   1. Add a ROS2PKG_<ID>_* block below (NAME, VERSION, INSTALL, REPORT, USAGE).
#   2. Append <ID> to ROS2PKG_IDS.
#   3. For a standard apt package, set INSTALL="pkg_install_apt". For a
#      non-standard install (e.g. git clone + colcon), add a bespoke
#      pkg_install_<id> function and point INSTALL at it.
#
#   NAME    - package / clone identifier
#   VERSION - for apt packages: unused (installed from active apt source);
#             for git packages: branch/tag to clone (e.g. release/1.17)
#   INSTALL - install function for this package (pkg_install_apt or a bespoke one)
#   REPORT  - command that prints the installed version
#   USAGE   - post-install tip (\n for multiple lines)
# ============================================================================
# demo-nodes-cpp: ROS2 demo nodes (talker/listener) -- functional smoke test
ROS2PKG_DEMO_NODES_CPP_NAME="ros-jazzy-demo-nodes-cpp"
ROS2PKG_DEMO_NODES_CPP_VERSION=""
ROS2PKG_DEMO_NODES_CPP_INSTALL="pkg_install_apt"
ROS2PKG_DEMO_NODES_CPP_REPORT="dpkg-query -W -f='\${Version}' ros-jazzy-demo-nodes-cpp"
ROS2PKG_DEMO_NODES_CPP_REPORT+=" 2>/dev/null || echo '<not found>'"
ROS2PKG_DEMO_NODES_CPP_USAGE="Try the demo talker/listener in two terminals"
ROS2PKG_DEMO_NODES_CPP_USAGE+=" (after sourcing your ROS2 env):"
ROS2PKG_DEMO_NODES_CPP_USAGE+="\n  ros2 run demo_nodes_cpp talker"
ROS2PKG_DEMO_NODES_CPP_USAGE+="\n  ros2 run demo_nodes_cpp listener"

# rosbag2: record and play back ROS2 topics
ROS2PKG_ROSBAG2_NAME="ros-jazzy-rosbag2"
ROS2PKG_ROSBAG2_VERSION=""
ROS2PKG_ROSBAG2_INSTALL="pkg_install_apt"
ROS2PKG_ROSBAG2_REPORT="dpkg-query -W -f='\${Version}' ros-jazzy-rosbag2"
ROS2PKG_ROSBAG2_REPORT+=" 2>/dev/null || echo '<not found>'"
ROS2PKG_ROSBAG2_USAGE="Record and play back topics (after sourcing your ROS2 env):"
ROS2PKG_ROSBAG2_USAGE+="\n  ros2 bag record -a -o <bag>"
ROS2PKG_ROSBAG2_USAGE+="\n  ros2 bag play <bag>"

# px4_msgs: PX4 uORB message definitions (git clone + colcon build)
ROS2PKG_PX4_MSGS_NAME="px4_msgs"
# VERSION is a commit hash or a branch name. Must match the PX4 firmware msg/
# definitions and the RIHS01 hashes in the T1 firmware (zenoh_px4 type_hashes.h).
ROS2PKG_PX4_MSGS_VERSION="${ROS2PKG_PX4_MSGS_VERSION:-release/1.17}"
ROS2PKG_PX4_MSGS_INSTALL="pkg_install_px4_msgs"
ROS2PKG_PX4_MSGS_REPORT="git -C \"\$HOME/ros2_ws/src/px4_msgs\" rev-parse HEAD"
ROS2PKG_PX4_MSGS_REPORT+=" 2>/dev/null || echo '<not found>'"
ROS2PKG_PX4_MSGS_USAGE="Source the workspace overlay before use:"
ROS2PKG_PX4_MSGS_USAGE+="\n  source ~/ros2_ws/install/setup.bash"

# px4_msgs messages exchanged by the T1 sensor nodes over zenoh

PX4_MSGS_T1_SUBSET=(
    "DistanceSensor"      # tx  optical_flow
    "SensorOpticalFlow"   # tx  optical_flow
    "SensorCombined"      # tx  optical_flow
    "SensorGps"           # tx  gnss, io_exp
    "SensorMag"           # tx  gnss, io_exp
    "SensorUwb"           # tx  uwb_ranging_controller
    "GpsInjectData"       # rx  gnss, io_exp (RTCM3 corrections)
)
# Override the subset if necessary, e.g.:
#   ROS2PKG_PX4_MSGS_T1_SUBSET="SensorGps,GpsInjectData" install_ros2_pkgs px4_msgs
if [ -n "${ROS2PKG_PX4_MSGS_T1_SUBSET:-}" ]; then
    IFS=', ' read -r -a PX4_MSGS_T1_SUBSET <<< "$ROS2PKG_PX4_MSGS_T1_SUBSET"
fi

# --- ROS distro -------------------------------------------------------------
ROS_DISTRO_NAME="jazzy"

# Ordered list of package ids to process (one <ID> per ROS2PKG_<ID>_* block above).
ROS2PKG_IDS=(
    "DEMO_NODES_CPP"
    "ROSBAG2"
    "PX4_MSGS"
)

# --- Lookup-table accessors --------------------------------------------------
# Read a field from the package lookup table.
# pkg_field <ID> <FIELD>  ->  prints ROS2PKG_<ID>_<FIELD>
pkg_field() {
    local var="ROS2PKG_$1_$2"
    printf '%s' "${!var}"
}

# Resolve a package NAME to its <ID> (prints the id, or nothing if unknown).
# pkg_id_by_name <package-name>
pkg_id_by_name() {
    local want="$1" id
    for id in "${ROS2PKG_IDS[@]}"; do
        if [ "$(pkg_field "$id" NAME)" = "$want" ]; then
            printf '%s' "$id"
            return 0
        fi
    done
    return 1
}

# --- Flags & package selection ----------------------------------------------
FLAG_INTERACTIVE="no"
FLAG_LATEST="no"
FLAG_ALL_PX4_MSGS="no"
SELECTED_NAMES=()   # package names requested on the CLI (empty = all)

for arg in "$@"; do
    case "$arg" in
        -i) FLAG_INTERACTIVE="yes" ;;
        -l) FLAG_LATEST="yes" ;;
        --all-px4-msgs) FLAG_ALL_PX4_MSGS="yes" ;;
        -h)
            printf 'Usage: install_ros2_pkgs [-i] [-l] [--all-px4-msgs] [-h] [package ...]\n\n'
            printf '  (no args)   Non-interactive: install all packages unattended\n'
            printf '              from the board'"'"'s active ROS apt source.\n'
            printf '  package ... Install only the named package(s); default is all.\n'
            printf '  -i          Interactive: prompt [Y/n] before each package\n'
            printf '  -l          Latest: install latest upstream apt packages from\n'
            printf '              packages.ros.org. WARNING: may create a mixed-sync\n'
            printf '              install if the board is on a dated snapshot.\n'
            printf '              For px4_msgs, clones the latest upstream release branch.\n'
            printf '  --all-px4-msgs  Build every px4_msgs message definition instead\n'
            printf '              of only a subset needed for the T1 usecase:\n'
            printf '              %s\n' "${PX4_MSGS_T1_SUBSET[*]}"
            printf '  -h          Show this help and exit\n\n'
            printf 'Packages:\n'
            for id in "${ROS2PKG_IDS[@]}"; do
                local_version="$(pkg_field "$id" VERSION)"
                if [ -n "$local_version" ]; then
                    printf '  %-30s(branch/tag: %s)\n' "$(pkg_field "$id" NAME)" "$local_version"
                else
                    printf '  %-30s(from active ROS apt source)\n' "$(pkg_field "$id" NAME)"
                fi
            done
            printf '\nExamples:\n'
            printf '  install_ros2_pkgs                        # install all packages\n'
            printf '  install_ros2_pkgs ros-jazzy-rosbag2      # install only the named package\n'
            printf '  install_ros2_pkgs -i                     # prompt before each package\n'
            printf '  install_ros2_pkgs -i -l px4_msgs         # flags and packages combine\n'
            printf '  install_ros2_pkgs --all-px4-msgs         # build all px4_msgs messages\n'
            exit 0
            ;;
        -*) printf 'Unknown flag: %s\nRun install_ros2_pkgs -h for usage.\n' "$arg"; exit 1 ;;
        *)  SELECTED_NAMES+=("$arg") ;;
    esac
done

# Resolve the requested package names to ids; default to all when none given.
SELECTED_IDS=()   # package ids to install this run (resolved from SELECTED_NAMES, or all)
if [ "${#SELECTED_NAMES[@]}" -eq 0 ]; then
    SELECTED_IDS=("${ROS2PKG_IDS[@]}")
else
    for name in "${SELECTED_NAMES[@]}"; do
        id="$(pkg_id_by_name "$name")" || {
            printf 'Unknown package: %s\n' "$name"
            printf 'Known packages:\n'
            for kid in "${ROS2PKG_IDS[@]}"; do printf '  %s\n' "$(pkg_field "$kid" NAME)"; done
            exit 1
        }
        SELECTED_IDS+=("$id")
    done
fi

# Prerequisite: ROS2 base must be installed (see install_ros2_base)
# Override ROS_SETUP_BASH before running to point at a different ROS2 install.
ROS_SETUP_BASH="${ROS_SETUP_BASH:-/opt/ros/jazzy/setup.bash}"
if [ ! -f "$ROS_SETUP_BASH" ]; then
    printf 'ERROR: ROS2 Jazzy not found (%s missing).\n' "$ROS_SETUP_BASH"
    printf 'Run install_ros2_base first.\n'
    exit 1
fi

if [ "$FLAG_LATEST" = "yes" ]; then
    # Warn only when the active source is a snapshot AND at least one selected
    # package uses pkg_install_apt (px4_msgs is a git build; it is unaffected
    # by the apt source and does not trigger a mixed-sync risk).
    _warn_ros2_sources="$(find /etc/apt/sources.list.d/ \( -name 'ros2*.sources' -o -name 'ros2*.list' \) -print -quit 2>/dev/null || true)"
    _warn_on_snapshot="no"
    if [ -n "$_warn_ros2_sources" ] && grep -q "snapshots.ros.org" "$_warn_ros2_sources" 2>/dev/null; then
        _warn_on_snapshot="yes"
    fi
    _warn_has_apt_pkg="no"
    for _id in "${SELECTED_IDS[@]}"; do
        if [ "$(pkg_field "$_id" INSTALL)" = "pkg_install_apt" ]; then
            _warn_has_apt_pkg="yes"; break
        fi
    done
    if [ "$_warn_on_snapshot" = "yes" ] && [ "$_warn_has_apt_pkg" = "yes" ]; then
        printf -- 'WARNING: -l (latest) specified and the board'"'"'s ROS apt source is a dated\n'
        printf -- '         snapshot. Installing apt packages from packages.ros.org may produce\n'
        printf -- '         a mixed-sync installation. The snapshot source will be restored\n'
        printf -- '         after each apt install.\n'
    fi
    unset _warn_ros2_sources _warn_on_snapshot _warn_has_apt_pkg _id
fi

INSTALLED_IDS=()   # packages installed this run (populated on success; used by report/usage)

# ============================================================================
# Generic helpers (do not change when adding a package)
# ============================================================================

# pkg_run_install <ID> <DESC> <FN>
# Runs the install function (passing <ID> to it); on success records <ID> in
# INSTALLED_IDS. A skipped package (interactive 'n') returns before the install
# and is not recorded; a failed install aborts the script via the ERR trap.
pkg_run_install() {
    local id="$1" desc="$2" fn="$3" ans="y"
    if [ "$FLAG_INTERACTIVE" = "yes" ]; then
        printf '\n%s  [Y/n] ' "$desc"
        read -r ans || ans="y"
        ans="${ans:-y}"
        case "$ans" in
            n|N) printf '%s: SKIPPED\n' "$desc"; return 0 ;;
        esac
    else
        printf '\n=== %s ===\n' "$desc"
    fi
    "$fn" "$id"
    INSTALLED_IDS+=("$id")
}

# Report installed versions for the packages installed this run.
pkg_report() {
    local id name report
    printf '\n=== Report installation ===\n'
    for id in "${INSTALLED_IDS[@]}"; do
        name="$(pkg_field "$id" NAME)"
        report="$(pkg_field "$id" REPORT)"
        printf '%s installed version: %s\n' "$name" "$(eval "$report")"
    done
}

# Print post-install usage tips for the packages installed this run.
pkg_usage() {
    local id name
    for id in "${INSTALLED_IDS[@]}"; do
        name="$(pkg_field "$id" NAME)"
        printf '\n=== Usage: %s ===\n' "$name"
        printf '%b\n' "$(pkg_field "$id" USAGE)"
    done
}

# ============================================================================
# Reusable install functions (referenced by a package's INSTALL field)
# ============================================================================

# pkg_install_apt <ID>
# Default (no -l): install from the board's active ROS apt source. This is the
# same source set by install_ros2_base -- either packages.ros.org or a dated
# frozen snapshot. Either way the package comes from the same sync as ros-base.
#
# With -l: install the latest package from packages.ros.org. If the active
# source is a dated snapshot, warn the user about the mixed-sync risk,
# temporarily switch to packages.ros.org, install, then restore the snapshot.
pkg_install_apt() {
    local id="$1" name ros2_sources on_snapshot="no"
    name="$(pkg_field "$id" NAME)"

    ros2_sources="$(find /etc/apt/sources.list.d/ \( -name 'ros2*.sources' -o -name 'ros2*.list' \) -print -quit)"

    # Detect whether the active ROS source is a dated snapshot.
    if [ -n "$ros2_sources" ] && grep -q "snapshots.ros.org" "$ros2_sources" 2>/dev/null; then
        on_snapshot="yes"
    fi

    sudo apt-mark unhold "$name" 2>/dev/null || true  # release any hold from a previous run

    if [ "$FLAG_LATEST" = "yes" ] && [ "$on_snapshot" = "yes" ]; then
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
        printf 'NOTE: The board'"'"'s ROS apt source has been restored to the snapshot.\n'
    else
        # DEFAULT or -l with packages.ros.org already active: install directly.
        # For the default (no -l) path, query the exact version offered by the
        # active source and install it explicitly so that a previous -l install
        # is always downgraded back to the snapshot version. For the -l path
        # when already on packages.ros.org, just install the latest normally.
        sudo apt update
        if [ "$FLAG_LATEST" = "yes" ]; then
            sudo apt install -y "$name"
        else
            local target_version
            target_version="$(apt-cache madison "$name" | awk 'NR==1 {print $3}')"
            if [ -z "$target_version" ]; then
                printf 'ERROR: Cannot determine available version of %s from active apt source.\n' "$name"
                return 1
            fi
            printf 'Installing %s=%s from active ROS apt source.\n' "$name" "$target_version"
            sudo apt install -y --allow-downgrades "${name}=${target_version}"
        fi
    fi
}

# ============================================================================
# Package-specific install functions (only for non-standard installs, e.g.
# git clone + colcon build). Standard apt packages use pkg_install_apt above.
# ============================================================================

# pkg_install_px4_msgs <ID>
# Build px4_msgs from source: fresh shallow fetch of the requested ref (VERSION:
# a commit hash or a branch name), then colcon build into ~/ros2_ws. With -l,
# fetch the latest upstream release branch (release/X.YY).
# The px4_msgs source is always re-fetched so the checked-out ref matches the
# request; only src/px4_msgs is removed (the rest of the workspace is kept).
pkg_install_px4_msgs() {
    local id="$1" ref ws url dst m keep
    ref="$(pkg_field "$id" VERSION)"
    ws="${HOME}/ros2_ws"
    url="https://github.com/PX4/px4_msgs.git"
    dst="${ws}/src/px4_msgs"
    printf 'NOTE: px4_msgs is built from source with colcon -- this may take a while.\n'
    mkdir -p "${ws}/src"
    rm -rf "$dst"
    if [ "$FLAG_LATEST" = "yes" ]; then
        # Resolve the latest upstream release branch (release/X.YY) from the
        # remote rather than cloning the default branch (main), which is a
        # development branch and not a stable release.
        ref="$(git ls-remote --heads "$url" 'refs/heads/release/*' \
            | awk -F'/' '{print $NF}' \
            | sort -V \
            | tail -1)"
        if [ -z "$ref" ]; then
            printf 'ERROR: Could not determine latest release branch from %s. Aborting.\n' "$url"
            return 1
        fi
        printf 'Latest upstream release branch: release/%s\n' "$ref"
        ref="release/${ref}"
    fi
    # git clone --branch does not accept a commit hash, so init + shallow fetch
    # of the exact ref (works for both commit hashes and branch names).
    git init -q "$dst"
    git -C "$dst" remote add origin "$url"
    git -C "$dst" fetch --depth 1 origin "$ref"
    git -C "$dst" -c advice.detachedHead=false checkout -q FETCH_HEAD
    printf 'px4_msgs checked out at %s\n' "$(git -C "$dst" rev-parse HEAD)"
    # Build only the T1 subset (PX4_MSGS_T1_SUBSET): px4_msgs globs msg/*.msg
    # and srv/*.srv, so removing the rest from the clone reduces the package.
    if [ "$FLAG_ALL_PX4_MSGS" = "no" ]; then
        for m in "${PX4_MSGS_T1_SUBSET[@]}"; do
            [ -f "$dst/msg/${m}.msg" ] || {
                printf 'ERROR: %s.msg not found in px4_msgs %s. Aborting.\n' "$m" "$ref"
                return 1
            }
        done
        for m in "$dst"/msg/*.msg; do
            keep="no"
            for k in "${PX4_MSGS_T1_SUBSET[@]}"; do
                [ "$(basename "$m" .msg)" = "$k" ] && { keep="yes"; break; }
            done
            [ "$keep" = "yes" ] || rm -f "$m"
        done
        find "$dst/srv" -name '*.srv' -delete
        printf 'WARNING: This script only builds necessary messages for the T1 usecase.\n'
        printf '         For full message support, rerun with --all-px4-msgs.\n'
    fi
    printf 'Building px4_msgs with %s messages.\n' "$(find "$dst/msg" -name '*.msg' | wc -l)"
    # colcon needs the ROS2 build system (ament_cmake) sourced, which the
    # prerequisite check does not guarantee. Source it if not already active.
    if [ -z "${AMENT_PREFIX_PATH:-}" ]; then
        set +u                # ROS setup files reference some unset vars
        # shellcheck disable=SC1090
        source "$ROS_SETUP_BASH"
        set -u
    fi
    ( cd "$ws" && colcon build --packages-select px4_msgs --cmake-args -DBUILD_TESTING=OFF )
}

# ============================================================================
# Main
# ============================================================================
printf 'ROS2 Jazzy package installer -- mode: '
if [ "$FLAG_INTERACTIVE" = "yes" ]; then
    printf 'interactive'
else
    printf 'non-interactive'
fi
if [ "$FLAG_LATEST" = "yes" ]; then
    printf ', version: latest upstream\n'
else
    printf ', version: from active ROS apt source\n'
fi

# Install (loop over the selected packages)
for id in "${SELECTED_IDS[@]}"; do
    name="$(pkg_field "$id" NAME)"
    if [ "$FLAG_LATEST" = "yes" ]; then
        desc="Install ${name} (latest upstream)"
    else
        desc="Install ${name} (from active ROS apt source)"
    fi
    pkg_run_install "$id" "$desc" "$(pkg_field "$id" INSTALL)"
done

pkg_report

printf '\nSUCCESS. All requested packages completed.\n'

pkg_usage
