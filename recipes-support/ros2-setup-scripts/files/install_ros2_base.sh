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
#   (no flags)  Non-interactive: run all steps unattended, installs fixed version
#               (ROS_BASE_PKG=ROS_FIXED_VERSION).
#               The ROS apt source is permanently set to the matching snapshot URL.
#   -i          Interactive: prompt [Y/n] before each step.
#   -l          Latest: install latest upstream ROS_BASE_PKG (ignores fixed version).
#               The ROS apt source is permanently set to packages.ros.org.
#   -h          Show this help and exit.
#
#   Flags can be combined, e.g.: install_ros2_base -i -l
#
#   SOURCE FILE FINAL STATE (no revert happens after the script exits):
#     fixed mode  -> source stays on the snapshot URL chosen for ROS_FIXED_VERSION.
#     -l mode     -> source stays on packages.ros.org.
#   All subsequent apt installs (install_ros2_env, install_ros2_pkgs, apt upgrade)
#   use whichever source was written last by this script.
#
set -eEuo pipefail
trap 'printf "\nERROR: Installation aborted at line %s. Fix the issue above and\n\
re-run the script.\nTip: use -i for step-by-step control (prompt before each step).\n" \
"$LINENO"' ERR

# INT/TERM/EXIT trap for restoring the ROS apt source after a temporary switch.
# Set _ROS2_RESTORE_BAK to the .bak path just before a temporary switch;
# clear it after the restore completes so the trap becomes a no-op.
# install_ros2_base does not use temporary switches, so the restore body is
# always a no-op here; the variable and trap are defined for consistency with
# env and pkgs.  INT/TERM exit with the conventional signal exit codes so that
# Ctrl+C terminates the script instead of letting it continue.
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

# --- NavQ95-specific: ROS base package and fixed version -------------------
# Override by exporting ROS_BASE_PKG or ROS_FIXED_VERSION before running.
# Read the version currently INSTALLED on a board:
#   dpkg-query -W -f='${Version}\n' ros-jazzy-ros-base
# Read the versions AVAILABLE in the repo (per architecture):
#   apt-cache madison ros-jazzy-ros-base
# NOTE: the package version is architecture-specific; pin the arm64 build for NavQ95.
ROS_BASE_PKG="${ROS_BASE_PKG:-ros-jazzy-ros-base}"
ROS_FIXED_VERSION="${ROS_FIXED_VERSION:-0.11.0-1noble.20261006.040749}"

# --- ROS distro --------------------------------------------------------------
ROS_DISTRO_NAME="jazzy"

# --- Upstream ROS apt source URL --------------------------------------------
ROS_PACKAGES_URL="http://packages.ros.org/ros2/ubuntu"

# --- Flags -------------------------------------------------------------------
FLAG_INTERACTIVE="no"
FLAG_LATEST="no"

for arg in "$@"; do
    case "$arg" in
        -i) FLAG_INTERACTIVE="yes" ;;
        -l) FLAG_LATEST="yes" ;;
        -h)
            printf 'Usage: install_ros2_base [-i] [-l] [-h]\n\n'
            printf '  (no flags)  Non-interactive: installs fixed version (%s=%s).\n' \
                "${ROS_BASE_PKG}" "${ROS_FIXED_VERSION}"
            printf '              ROS apt source is permanently set to the matching snapshot URL.\n'
            printf '  -i          Interactive: prompt [Y/n] before each step.\n'
            printf '  -l          Latest: install latest upstream %s (ignores fixed version).\n' \
                "${ROS_BASE_PKG}"
            printf '              ROS apt source is permanently set to %s.\n' "${ROS_PACKAGES_URL}"
            printf '  -h          Show this help and exit.\n\n'
            printf 'Flags can be combined, e.g.: install_ros2_base -i -l\n\n'
            printf 'SOURCE FILE FINAL STATE (no revert happens after the script exits):\n'
            printf '  fixed mode  -> source stays on the snapshot URL.\n'
            printf '  -l mode     -> source stays on %s.\n' "${ROS_PACKAGES_URL}"
            exit 0
            ;;
        *) printf 'Unknown flag: %s\nRun install_ros2_base -h for usage.\n' "$arg"; exit 1 ;;
    esac
done

# -l: fixed version is ignored
if [ "$FLAG_LATEST" = "yes" ]; then
    printf -- 'WARNING: -l (latest) flag specified, latest upstream %s will be installed (ignoring pinned ROS_FIXED_VERSION=%s).\n' \
        "${ROS_BASE_PKG}" "${ROS_FIXED_VERSION}"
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

# --- get_ros2_sources_file --------------------------------------------------
# Print the path of the single ros2 sources file in /etc/apt/sources.list.d/.
# Fails with an error message if zero or more than one match is found.
get_ros2_sources_file() {
    local matches count
    matches="$(find /etc/apt/sources.list.d/ \( -name 'ros2*.sources' -o -name 'ros2*.list' \) 2>/dev/null)"
    count="$(printf '%s\n' "$matches" | grep -c . 2>/dev/null || true)"
    if [ "$count" -eq 0 ]; then
        printf 'ERROR: No ros2 sources file found in /etc/apt/sources.list.d/.\n' >&2
        return 1
    fi
    if [ "$count" -gt 1 ]; then
        printf 'ERROR: Multiple ros2 sources files found:\n%s\nExpected exactly one.\n' \
            "$matches" >&2
        return 1
    fi
    printf '%s' "$matches"
}

# --- set_ros_apt_source <url> -----------------------------------------------
# Rewrite the ros2 sources file from scratch to point at <url>, then run
# apt update.  Called with the snapshot URL (fixed mode) or ROS_PACKAGES_URL
# (-l mode).  The file is always rewritten; no backup or restore logic.
set_ros_apt_source() {
    local url="$1" ros2_sources codename signed_by
    ros2_sources="$(get_ros2_sources_file)"
    codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
    # snapshots.ros.org uses a separate GPG key not present in the board keyring;
    # use Trusted: yes for snapshot URLs (immutable frozen copies, safe to trust).
    # For packages.ros.org, preserve the Signed-By keyring path from the existing
    # file so apt can verify signatures normally.
    if [[ "$url" == *snapshots.ros.org* ]]; then
        if [[ "$ros2_sources" == *.sources ]]; then
            printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: main\nTrusted: yes\n' \
                "$url" "$codename" | sudo tee "$ros2_sources" > /dev/null
        else
            printf 'deb [trusted=yes] %s %s main\n' \
                "$url" "$codename" | sudo tee "$ros2_sources" > /dev/null
        fi
    else
        signed_by="$(grep -i '^Signed-By:' "$ros2_sources" 2>/dev/null | awk '{print $2}' || true)"
        if [[ "$ros2_sources" == *.sources ]]; then
            {
                printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: main\n' "$url" "$codename"
                if [ -n "$signed_by" ]; then
                    printf 'Signed-By: %s\n' "$signed_by"
                else
                    printf 'Trusted: yes\n'
                fi
            } | sudo tee "$ros2_sources" > /dev/null
        else
            printf 'deb [trusted=yes] %s %s main\n' \
                "$url" "$codename" | sudo tee "$ros2_sources" > /dev/null
        fi
    fi
    sudo apt update
}

# --- apt_install_fixed <package> <fixed-version> ----------------------------
# Install <package>=<fixed-version> from the dated ROS snapshot that contains
# the version.  The snapshot date is derived from the build date embedded in
# the version string (e.g. 20260614 -> first snapshot on or after 2026-06-14).
# Snapshots are frozen copies of packages.ros.org, so the chosen snapshot is
# guaranteed to contain the version.
#
# The ros2 sources file is rewritten to the snapshot URL via set_ros_apt_source
# and left there permanently on success; all subsequent apt installs and upgrades
# (install_ros2_env, install_ros2_pkgs, apt upgrade) draw from the same frozen
# sync as the installed ros-base.
#
# If the currently installed version is newer than the pin, a warning is printed
# and the install continues with --allow-downgrades.  Only ros-base is moved back
# to the pinned version; other ROS packages installed earlier remain at their
# newer versions.  For a fully clean state, reflash the board.
#
# The -l (latest) flag never calls this function.
apt_install_fixed() {
    local package="$1" fixed_version="$2"
    local build_date build_date_fmt snapshot_date snapshot_url

    # Extract the 8-digit build date from the version string (e.g. 20260614)
    # and reformat to YYYY-MM-DD for comparison with snapshot directory names.
    build_date="$(printf '%s' "$fixed_version" | grep -oP '\d{8}(?=\.\d{6})')"
    if [ -z "$build_date" ]; then
        printf 'ERROR: Cannot extract build date from version %s. Aborting.\n' "$fixed_version"
        return 1
    fi
    build_date_fmt="${build_date:0:4}-${build_date:4:2}-${build_date:6:2}"

    # Fetch the full snapshot list once.
    local _snapshot_list
    _snapshot_list="$(curl -sL "http://snapshots.ros.org/${ROS_DISTRO_NAME}/" \
        | grep -oP '\d{4}-\d{2}-\d{2}' | sort -u)"

    # Build the candidate list:
    #   1. exact match on build date
    #   2. up to 3 snapshots after build date (ascending) -- version published
    #      slightly after the build timestamp
    #   3. up to 3 snapshots before build date (descending) -- version published
    #      slightly before the build timestamp (e.g. 20261006 on 2026-10-05)
    local _exact _after _before _candidates
    _exact="$(printf '%s\n' "$_snapshot_list" \
        | awk -v d="$build_date_fmt" '$0 == d')"
    _after="$(printf '%s\n' "$_snapshot_list" \
        | awk -v d="$build_date_fmt" '$0 > d' | head -2)"
    _before="$(printf '%s\n' "$_snapshot_list" \
        | awk -v d="$build_date_fmt" '$0 < d' | sort -r | head -2)"
    _candidates="$(printf '%s\n%s\n%s\n' "$_exact" "$_after" "$_before" \
        | grep -v '^$' || true)"

    if [ -z "$_candidates" ]; then
        printf 'ERROR: No snapshot found near %s. Aborting.\n' "$build_date_fmt"
        return 1
    fi

    # Walk candidates: point the apt source at each one and check whether the
    # pinned version is available via apt-cache show.  Stop at the first hit.
    snapshot_date=""
    local _cand
    while IFS= read -r _cand; do
        [ -z "$_cand" ] && continue
        set_ros_apt_source \
            "http://snapshots.ros.org/${ROS_DISTRO_NAME}/${_cand}/ubuntu"
        if apt-get install -s --no-install-recommends \
                "${package}=${fixed_version}" > /dev/null 2>&1; then
            snapshot_date="$_cand"
            break
        fi
    done <<< "$_candidates"

    if [ -z "$snapshot_date" ]; then
        printf 'ERROR: Version %s not found in any snapshot near %s. Aborting.\n' \
            "$fixed_version" "$build_date_fmt"
        return 1
    fi
    printf 'Selected snapshot: %s\n' "$snapshot_date"

    # The apt source is already set to the correct snapshot by the loop above.

    # Warn if the currently installed version is newer than the pin.
    local installed_ver
    installed_ver="$(dpkg-query -W -f='${Version}' "$package" 2>/dev/null || true)"
    if [ -n "$installed_ver" ] && dpkg --compare-versions "$installed_ver" gt "$fixed_version"; then
        printf 'WARNING: Installed %s (%s) is newer than the pinned version (%s).\n' \
            "$package" "$installed_ver" "$fixed_version"
        printf '         Downgrading %s to the pinned version.\n' "$package"
        printf '         Other ROS packages installed earlier remain at their newer versions.\n'
        printf '         For a fully clean state, reflash the board.\n'
    fi

    sudo apt install -y --allow-downgrades "${package}=${fixed_version}"

    printf 'SUCCESS: Installed %s=%s from snapshot %s.\n' "$package" "$fixed_version" "$snapshot_date"
    printf 'NOTE: The ROS apt source is now permanently set to snapshot %s.\n' "$snapshot_date"
    printf '      All future apt installs will use packages from this frozen sync.\n'
    printf '      To switch back to the rolling upstream, re-run with -l.\n'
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

    # Skip the dpkg -i if the same version is already installed; re-running
    # dpkg -i would overwrite the sources file that step 5 may have written
    # on a previous run, undoing the snapshot or packages.ros.org setting.
    # dpkg reports the version as "<tag>~<codename>" (e.g. 1.3.0~noble) while
    # the GitHub tag is just "<tag>" (e.g. 1.3.0).  Build the expected installed
    # version string before comparing.
    local codename already
    codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
    already="$(dpkg-query -W -f='${Version}' ros2-apt-source 2>/dev/null || true)"
    if [ "$already" = "${ROS_APT_SOURCE_VERSION}~${codename}" ]; then
        printf 'ros2-apt-source %s already installed, skipping dpkg -i.\n' "$ROS_APT_SOURCE_VERSION"
        return 0
    fi

    curl -L -o /tmp/ros2-apt-source.deb \
      "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ROS_APT_SOURCE_VERSION}/ros2-apt-source_${ROS_APT_SOURCE_VERSION}.$(. /etc/os-release && echo "$VERSION_CODENAME")_all.deb"
    sudo dpkg -i /tmp/ros2-apt-source.deb
}

step_4_update() {
    sudo apt update
    # NOTE: apt upgrade is intentionally omitted here.  Running upgrade before
    # the snapshot install (step_5) can pull in newer ROS packages from
    # packages.ros.org, which then conflict with the pinned fixed version from
    # the snapshot (--allow-downgrades does not cover transitive dependency
    # downgrades).  System upgrades should be done separately, outside of this
    # ROS installer.
}

step_5_rosbase() {
    sudo apt-mark unhold "${ROS_BASE_PKG}" 2>/dev/null || true  # release any hold from a previous run
    if [ "$FLAG_LATEST" = "yes" ]; then
        # LATEST install -- point the source at packages.ros.org and install
        # without a version pin or hold.  The source is left on packages.ros.org
        # permanently so that subsequent apt installs use the rolling upstream.
        set_ros_apt_source "${ROS_PACKAGES_URL}"
        sudo apt install -y "${ROS_BASE_PKG}"
        printf 'NOTE: The ROS apt source is now permanently set to %s.\n' "${ROS_PACKAGES_URL}"
        printf '      All future apt installs will use the rolling upstream.\n'
    else
        # FIXED install -- the NavQ95-specific diff.
        # Finds the snapshot that contains ROS_FIXED_VERSION, rewrites the
        # source to that snapshot URL, and leaves it there permanently.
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
    # Show the active ROS apt source so the user can confirm which sync is in use.
    local ros2_sources
    ros2_sources="$(get_ros2_sources_file)" || true
    if [ -n "$ros2_sources" ]; then
        printf 'Active ROS apt source (%s):\n' "$ros2_sources"
        cat "$ros2_sources"
    fi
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
    step5_desc="Install ${ROS_BASE_PKG} (latest upstream, source -> packages.ros.org)"
else
    printf 'fixed (%s)\n' "${ROS_FIXED_VERSION}"
    step5_desc="Install ${ROS_BASE_PKG} (fixed ${ROS_FIXED_VERSION}, source -> snapshot)"
fi

run_step 1 "Set locale (UTF-8)"                          step_1_locale
run_step 2 "Enable universe repository"                  step_2_universe
run_step 3 "Add ROS2 apt source (ros2-apt-source deb)"   step_3_apt_source
run_step 4 "apt update"                                  step_4_update
run_step 5 "$step5_desc"                                 step_5_rosbase
run_step 6 "Install ros-dev-tools"                       step_6_dev_tools
run_step 7 "Report installation"                         step_7_report

printf '\nSUCCESS. All steps completed.\n'
printf 'NOTE: ROS2 is not yet active in this shell. Run: source /opt/ros/jazzy/setup.bash\n'
if [ "$FLAG_LATEST" = "yes" ]; then
    printf 'NOTE: ROS apt source is set to %s (rolling upstream).\n' "${ROS_PACKAGES_URL}"
else
    printf 'NOTE: ROS apt source is set to the snapshot chosen for %s.\n' "${ROS_FIXED_VERSION}"
fi
