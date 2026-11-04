# sja1110-config

gPTP (IEEE 802.1AS) support for the SJA1110 DSA switch on the NavQ95
(imx95-navq) board.

## Problem it solves

Two T1 nodes (a gPTP grandmaster and a time receiver) sync when connected
directly, but do NOT sync when connected through the SJA1110 switch. With the
mainline `sja1105`/SJA1110 DSA driver the switch does not relay gPTP
autonomously: 802.1AS event PDUs are link-local and are trapped to the CPU.
They must be processed by `ptp4l` running on the host, acting as a time-aware
boundary clock across the switch ports. Without that daemon nothing relays the
gPTP exchange, so the receiver never locks.

## What this recipe installs

- `/usr/sbin/sja1110-vlan-setup.sh` - builds the VLAN-filtering bridge over the
  DSA user ports (trx1..trx3 -> VLAN 10, trx4..trx6 -> VLAN 20).
- `/etc/linuxptp/gptp-bridge.conf` - 802.1AS boundary-clock config over
  trx1..trx6. trx1 is grandmaster-facing; `gmCapable 0` and `priority1/2 254`
  ensure the NavQ never becomes grandmaster.
- systemd services (auto-enabled), ordered:
  1. `sja1110-vlan.service` (oneshot bridge/VLAN setup)
  2. `gptp-bridge.service` (`ptp4l` boundary clock)
  3. `phc2sys-gptp.service` (`phc2sys -a -r`, disciplines host system clock)

Pulled into the image via `linuxptp` + `sja1110-config` in
`recipes-fsl/images/imx-image-robotics.bb` (imx95-navq block).

## Kernel prerequisites (already enabled in linux-imx 6.18.37)

```
CONFIG_NET_DSA=y
CONFIG_NET_DSA_SJA1105=m
CONFIG_NET_DSA_TAG_SJA1105=m
CONFIG_NET_DSA_SJA1105_PTP=y
CONFIG_PTP_1588_CLOCK=y
```

## On-target validation

```
systemctl status sja1110-vlan.service gptp-bridge.service phc2sys-gptp.service
bridge vlan show
ethtool -T trx1          # expect hardware tx/rx timestamping + a PHC index
journalctl -u gptp-bridge -f   # ports enter MASTER/SLAVE; GM selected via trx1
```

The downstream T1 time receiver should then lock to the grandmaster through the
switch.

## Notes

- gPTP is unaffected by the VLAN split: 802.1AS PDUs are untagged link-local
  frames handled per-port by ptp4l, not forwarded through bridge VLANs.
- Edit the trx-to-VLAN mapping in `files/sja1110-vlan-setup.sh` to match your
  cabling. trx1 is assumed grandmaster-facing in `gptp-bridge.conf`.
