#!/usr/bin/env python3
# Copyright 2026 NXP
# SPDX-License-Identifier: MIT
#
# Rewrite the platform tag of a cross-compiled wheel: setuptools labels it for
# the build host, and pip enforces that tag when resolving from --find-links.
# Updates the filename, the WHEEL metadata Tag: lines and the RECORD hash.
# Members are copied individually so permission bits survive.

import argparse
import base64
import csv
import hashlib
import io
import os
import re
import sys
import zipfile


def urlsafe_b64encode_nopad(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def record_hash(data):
    return "sha256=" + urlsafe_b64encode_nopad(hashlib.sha256(data).digest())


def retag_wheel_bytes(name, data, platform):
    """Return the rewritten WHEEL contents, or None if nothing changed."""
    text = data.decode("utf-8")
    # Tag: <python>-<abi>-<platform>
    new = re.sub(
        r"^(Tag:\s*[^-\s]+-[^-\s]+)-\S+$",
        r"\1-" + platform,
        text,
        flags=re.MULTILINE,
    )
    return None if new == text else new.encode("utf-8")


def retag(src, outdir, platform):
    base = os.path.basename(src)

    stem, ext = os.path.splitext(base)
    if ext != ".whl":
        raise SystemExit("%s: not a .whl" % src)

    # <name>-<version>(-<build>)?-<python>-<abi>-<platform>.whl
    parts = stem.rsplit("-", 1)
    if len(parts) != 2:
        raise SystemExit("%s: cannot parse wheel filename" % base)
    if parts[1] == platform:
        print("retag-wheel: %s already tagged %s" % (base, platform))
        dest = os.path.join(outdir, base)
    else:
        dest = os.path.join(outdir, "%s-%s.whl" % (parts[0], platform))

    with zipfile.ZipFile(src) as zin:
        members = zin.infolist()

        wheel_name = None
        record_name = None
        for info in members:
            if re.match(r"^[^/]+\.dist-info/WHEEL$", info.filename):
                wheel_name = info.filename
            elif re.match(r"^[^/]+\.dist-info/RECORD$", info.filename):
                record_name = info.filename

        if wheel_name is None:
            raise SystemExit("%s: no .dist-info/WHEEL member" % base)

        new_wheel = retag_wheel_bytes(
            wheel_name, zin.read(wheel_name), platform
        )

        new_record = None
        if new_wheel is not None and record_name is not None:
            rows = []
            text = zin.read(record_name).decode("utf-8")
            for row in csv.reader(io.StringIO(text)):
                if not row:
                    continue
                if row[0] == wheel_name:
                    row = [
                        wheel_name,
                        record_hash(new_wheel),
                        str(len(new_wheel)),
                    ]
                rows.append(row)
            buf = io.StringIO()
            csv.writer(buf, lineterminator="\n").writerows(rows)
            new_record = buf.getvalue().encode("utf-8")

        with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as zout:
            for info in members:
                if new_wheel is not None and info.filename == wheel_name:
                    payload = new_wheel
                elif new_record is not None and info.filename == record_name:
                    payload = new_record
                else:
                    payload = zin.read(info.filename)

                out = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                out.external_attr = info.external_attr
                out.internal_attr = info.internal_attr
                out.create_system = info.create_system
                out.compress_type = info.compress_type
                zout.writestr(out, payload)

    print("retag-wheel: %s -> %s" % (base, os.path.basename(dest)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--platform", required=True,
                    help="platform tag to write, e.g. linux_aarch64")
    ap.add_argument("--outdir", required=True)
    ap.add_argument("wheels", nargs="+")
    args = ap.parse_args()

    if not args.wheels:
        raise SystemExit("retag-wheel: no wheels given")

    for whl in args.wheels:
        retag(whl, args.outdir, args.platform)

    return 0


if __name__ == "__main__":
    sys.exit(main())
