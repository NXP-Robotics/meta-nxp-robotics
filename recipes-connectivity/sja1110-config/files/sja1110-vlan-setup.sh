#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright 2026 NXP
# SJA1110 DSA switch VLAN configuration for NavQ95.
#
# Builds a VLAN-filtering bridge over the DSA user ports (trx1..trx6):
#   - trx1, trx2, trx3 -> VLAN 10 (untagged access ports)
#   - trx4, trx5, trx6 -> VLAN 20 (untagged access ports)
#
# Note on gPTP: 802.1AS event PDUs are untagged link-local frames that are
# trapped to the CPU and handled per-port by ptp4l. They do not traverse the
# bridge VLAN forwarding path, so this VLAN segregation does not affect gPTP
# relay across the trx ports.
#
# Implementation notes:
#   - The script is idempotent and NON-destructive: it creates br0 and the VLAN
#     uppers only if missing and re-asserts configuration, so it is safe to
#     re-run and to retry on a failed boot. It never deletes br0 or the VLAN
#     uppers, which would otherwise hang on br0 refcount or hit a kernel BUG in
#     the 8021q unregister path.
#   - Correct ordering for the sja1105/SJA1110 DSA driver is important. If we
#     enslave ports while vlan_filtering is already on, the kernel auto-adds the
#     default VID 1 and the switch commits an asynchronous hardware reconfig.
#     Programming per-port VLAN membership before that reload completes causes
#     the entries to be dropped (symptom: membership missing on first boot, but
#     present after a manual re-run). To avoid the race we:
#       1. create the bridge with vlan_filtering OFF and default_pvid 0
#       2. enslave all trx ports
#       3. enable vlan_filtering
#       4. then program per-port VLAN membership, with a bounded retry so the
#          entries survive the switch reload.

set -e

# VLAN layout. Edit ONLY these two lists to change the port-to-VLAN mapping;
# everything else (PORTS, port_vid) is derived from them, so there is a single
# source of truth.
VLAN10_PORTS="trx1 trx2 trx3"
VLAN20_PORTS="trx4 trx5 trx6"

# VLAN assigned to the M7 Ethernet interface (end1 VF 1). Edit here to change it.
M7_VF_VLAN=20


# All switch ports = the union of the per-VLAN lists.
PORTS="$VLAN10_PORTS $VLAN20_PORTS"


# Return the VLAN id a given port is expected to carry, derived from the lists
# above (no hardcoded mapping to keep out of sync with VLANxx_PORTS).
port_vid() {
    local p
    for p in $VLAN10_PORTS; do [ "$p" = "$1" ] && { echo 10; return; }; done
    for p in $VLAN20_PORTS; do [ "$p" = "$1" ] && { echo 20; return; }; done
}


# List the VLAN IDs currently programmed on a device (one per line). Works for
# a trx port or the bridge itself (dev br0). The JSON key may be emitted as
# "vlan":10 or "vlan": 10 depending on the iproute2 build, so match an optional
# space after the colon (a fixed-space regex silently matched nothing on this
# target, which disabled stale-VID pruning).
dev_current_vids() {
    bridge -j vlan show dev "$1" 2>/dev/null \
        | grep -oE '"vlan":[[:space:]]*[0-9]+' \
        | grep -oE '[0-9]+'
}

# Check whether a port carries the expected VID *as its PVID* in the live bridge
# state. We verify PVID specifically (not mere membership): when a port is moved
# between VLANs, pruning removes the old PVID entry but a leftover plain
# egress-untagged entry for the new VID can survive without the PVID flag
# (symptom: "10 Egress Untagged" instead of "10 PVID Egress Untagged"). Checking
# membership alone would wrongly accept that state, so we parse for the PVID
# flag. The asynchronous SJA1105 reload can also silently drop an accepted entry,
# so we always verify the *resulting state* rather than trust "bridge vlan add".
port_has_pvid() {
    local port="$1" vid="$2"
    # JSON: the PVID entry carries "flags" including "PVID" within the object
    # for this vlan id. Match the vlan id object and require the PVID flag.
    bridge -j vlan show dev "$port" 2>/dev/null \
        | grep -oE "\"vlan\":[[:space:]]*$vid[^}]*" \
        | grep -q "PVID" && return 0
    # Fallback for non-JSON iproute2: a line with the vid and the PVID keyword.
    bridge vlan show dev "$port" 2>/dev/null \
        | grep -w "$vid" | grep -qi "PVID"
}



# Remove any VLAN membership a port should NOT have. This reconciles the live
# state when the port-to-VLAN mapping changes (e.g. a port moved from VLAN 10 to
# VLAN 20): without this the old VID lingers because the rest of the script is
# non-destructive. Note: we only "bridge vlan del" membership entries here - we
# never delete the netdev itself, so this is safe (it does not trigger the br0
# refcount hang or the 8021q unregister kernel BUG).
prune_stale_vids() {
    local port="$1" want="$2" v
    for v in $(dev_current_vids "$port"); do
        [ "$v" = "1" ] && continue   # default VID 1 handled elsewhere
        if [ "$v" != "$want" ]; then
            bridge vlan del dev "$port" vid "$v" 2>/dev/null || true
        fi
    done
}

# Check whether a port is currently enslaved to br0. Under boot traffic the
# asynchronous SJA1105 reload can delay or clobber enslavement of a port (often
# the last one, e.g. trx6), and a port that is not a bridge member cannot carry
# any VLAN entry (symptom: the port is simply absent from "bridge vlan show").
port_is_enslaved() {
    local port="$1"
    # The master symlink under sysfs resolves to the enslaving bridge netdev.
    [ "$(basename "$(readlink -f "/sys/class/net/$port/master" 2>/dev/null)" 2>/dev/null)" = "br0" ]
}

# Program (and keep re-programming) every port's VLAN membership until the live
# state confirms it, within a bounded overall timeout. This survives repeated
# switch reloads that would otherwise clobber entries added too early, and it
# prunes any stale VID left over from a previous (different) mapping. It also
# re-asserts bridge enslavement per port, because a port dropped from the bridge
# by a reload would otherwise be silently un-programmable (its "bridge vlan add"
# just fails) and absent from "bridge vlan show".
apply_and_verify() {
    local deadline=$(( $(date +%s) + 15 ))
    local all_ok port vid
    while :; do
        all_ok=1
        for port in $PORTS; do
            vid="$(port_vid "$port")"
            # Make sure the port is actually a bridge member first; if a reload
            # dropped it, re-enslave and retry on the next pass.
            if ! port_is_enslaved "$port"; then
                ip link set "$port" master br0 2>/dev/null || true
                all_ok=0
                continue
            fi
            # Drop any membership that is not the one this port should carry.
            prune_stale_vids "$port" "$vid"
            # Re-assert the PVID entry if it is missing OR present without the
            # PVID flag (a leftover plain-untagged entry can survive a prune).
            # "bridge vlan add" idempotently sets the flags on an existing
            # entry, so this also upgrades it to PVID.
            if ! port_has_pvid "$port" "$vid"; then
                bridge vlan add dev "$port" vid "$vid" pvid untagged 2>/dev/null || true
                all_ok=0
            fi
        done
        if [ "$all_ok" -eq 1 ]; then
            return 0
        fi
        if [ "$(date +%s)" -ge "$deadline" ]; then
            echo "sja1110-vlan-setup: timed out verifying port VLAN membership" >&2
            bridge vlan show >&2 || true
            return 1
        fi
        sleep 0.3
    done
}

# Simple retry on command exit code (used for the CPU-port self entries).
retry() {
    local tries=10
    while [ "$tries" -gt 0 ]; do
        if "$@"; then
            return 0
        fi
        tries=$((tries - 1))
        sleep 0.3
    done
    echo "sja1110-vlan-setup: command failed after retries: $*" >&2
    return 1
}

# Wait until every trx port netdev has been enumerated. The sja1105 DSA driver
# is a module and the trx interfaces appear asynchronously after the switch is
# probed, so systemd can start this service before they exist ("Cannot find
# device trx1"). Bounded poll avoids that race.
wait_for_ports() {
    local deadline=$(( $(date +%s) + 30 ))
    local p
    for p in $PORTS; do
        while ! ip link show "$p" >/dev/null 2>&1; do
            if [ "$(date +%s)" -ge "$deadline" ]; then
                echo "sja1110-vlan-setup: timeout waiting for interface $p" >&2
                return 1
            fi
            sleep 0.5
        done
    done
}


# -1. Wait for the DSA switch ports to be enumerated before touching them.
wait_for_ports

# 0. Idempotency without teardown. We deliberately do NOT delete br0 or the
#    VLAN upper interfaces on re-run:
#      - Deleting br0 while the trx ports / VLAN uppers / a bound ptp4l socket
#        still reference it hangs with "unregister_netdevice: waiting for br0 to
#        become free".
#      - Worse, deleting the VLAN uppers can hit a kernel BUG in the 8021q
#        unregister path (net/8021q/vlan.c) on this kernel and oops the box.
#    Instead every step below is made idempotent: create objects only if they
#    are missing and (re)assert configuration, which is safe to run repeatedly.

# 1. Create the bridge only if it does not already exist, with VLAN filtering
#    OFF and no default pvid so enslaving ports does not auto-assign VID 1 or
#    trigger a membership-losing reconfig while ports are still being attached.
if ! ip link show br0 >/dev/null 2>&1; then
    ip link add name br0 type bridge
fi
ip link set br0 type bridge vlan_filtering 0 vlan_default_pvid 0

# 2. Attach all ports to the bridge (idempotent: setting master again is a
#    no-op if already enslaved). Filtering is still off here.
for i in $PORTS; do
    ip link set "$i" master br0
done

# 3. Let the switch settle, then enable VLAN filtering.
sleep 0.5
ip link set br0 type bridge vlan_filtering 1

# 4. Program per-port VLAN membership (untagged access ports). This re-applies
#    and verifies against the live bridge state until all ports are correct, so
#    entries clobbered by an asynchronous SJA1105 reload are re-added.
apply_and_verify


# 5. Reconcile the bridge (CPU port) self VLANs with the current mapping: add
#    every VID the ports use, and remove any stale self VID left from a previous
#    layout. "bridge vlan del ... self" only removes a membership entry, never a
#    netdev, so it is safe.
WANT_VIDS="$(for p in $PORTS; do port_vid "$p"; done | sort -un)"
for v in $(dev_current_vids br0); do
    [ "$v" = "1" ] && continue
    echo "$WANT_VIDS" | grep -qx "$v" || bridge vlan del dev br0 vid "$v" self 2>/dev/null || true
done
for vid in $WANT_VIDS; do
    retry bridge vlan add dev br0 vid "$vid" self
done

# 6. Bring everything up last.
for i in $PORTS; do
    ip link set "$i" up
done
ip link set br0 up

# 7. SJA1110 end1 interface is impacted by DSA (distributed switch architecture) conduit
#    and TCP checksum offload is not applied across the end1 -> SJA switch -> trx*
#    forwarding path. As a result, frames leave with an unfinished checksum, arrive
#    corrupted at the external device, and eventually get dropped.
ethtool -K end1 tx off

# 8. Create the VLAN upper interfaces on br0 only if they are missing (we never
#    delete them, to avoid the 8021q unregister kernel BUG). Always (re)assert
#    they are up, which is idempotent.
if ! ip link show br0.20 >/dev/null 2>&1; then
    ip link add link br0 name br0.20 type vlan id 20
fi
ip link set br0.20 up
if ! ip link show br0.10 >/dev/null 2>&1; then
    ip link add link br0 name br0.10 type vlan id 10
fi
ip link set br0.10 up


# 9. Assign M7 Ethernet interface (end1 VF 1) to its VLAN (see M7_VF_VLAN above).
ip link set dev end1 vf 0 trust on
ip link set dev end1 vf 1 trust on
ip link set end1 vf 1 vlan "$M7_VF_VLAN"

# 10. Make sure the bridge does NOT hardware-forward the 802.1 PTP peer-delay
#    reserved group (01:80:C2:00:00:0E). ptp4l already sends/receives gPTP PDUs
#    directly on each trx port netdev and is the sole software relay between
#    ports. If the bridge *also* forwards that group (group_fwd_mask bit 14),
#    downstream devices receive each Sync/Pdelay twice (symptom: Zephyr
#    net_gptp "Too many responses (2 / 2)", offsets jittering, never converges).
#    Keep the mask at 0 so ptp4l is the only relay.
echo 0 > /sys/class/net/br0/bridge/group_fwd_mask
for i in $PORTS; do
    if [ -e "/sys/class/net/$i/brport/group_fwd_mask" ]; then
        echo 0 > "/sys/class/net/$i/brport/group_fwd_mask" 2>/dev/null || true
    fi
done


