#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
#
# Copyright 2026 NXP
#
# plot_iq.py - plot IQ captures produced by the soapysdr-iq-capture example.
#
# Handles both output formats written by iq_capture:
#   cf32  interleaved complex<float>  (np.complex64)
#   cs16  interleaved int16 I,Q       (np.int16, scaled by 1/32768)
#
# It shows the time-domain I/Q and an averaged power spectrum (PSD). The
# sample rate is required for correct frequency/time axes; pass the same
# --rate you captured with.
#
# Examples:
#   python3 plot_iq.py /tmp/iq.cf32 --rate 20e6
#   python3 plot_iq.py /tmp/iq.cs16 --rate 20e6 --format cs16
#   python3 plot_iq.py /tmp/iq.cf32 --rate 20e6 --freq 2402e6   # label absolute RF

import argparse
import os
import sys

import numpy as np
import matplotlib.pyplot as plt
from numpy.fft import fft, fftshift


def load_iq(path, fmt):
    if fmt == "cf32":
        return np.fromfile(path, dtype=np.complex64)
    # cs16: interleaved int16 I,Q, normalised to [-1, 1).
    raw = np.fromfile(path, dtype=np.int16)
    if raw.size % 2:
        raw = raw[:-1]
    return (raw[0::2].astype(np.float32) + 1j * raw[1::2].astype(np.float32)) / 32768.0


def guess_format(path, explicit):
    if explicit:
        return explicit
    ext = os.path.splitext(path)[1].lower()
    if ext == ".cs16":
        return "cs16"
    return "cf32"


def main():
    ap = argparse.ArgumentParser(description="Plot soapysdr-iq-capture IQ files")
    ap.add_argument("file", help="input IQ file (.cf32 or .cs16)")
    ap.add_argument("--rate", type=float, required=True, help="sample rate in Hz (e.g. 4e6)")
    ap.add_argument("--format", choices=["cf32", "cs16"], default=None,
                    help="sample format (default: inferred from extension, else cf32)")
    ap.add_argument("--freq", type=float, default=0.0,
                    help="center RF frequency in Hz; if set, spectrum x-axis is absolute RF")
    ap.add_argument("--nfft", type=int, default=1024, help="FFT size for the PSD (default 1024)")
    args = ap.parse_args()

    fmt = guess_format(args.file, args.format)
    iq = load_iq(args.file, fmt)
    if iq.size == 0:
        print("No samples read from", args.file, file=sys.stderr)
        return 1

    fs = args.rate
    print("file     =", args.file)
    print("format   =", fmt)
    print("samples  =", iq.size)
    print("rate     =", fs, "Hz")
    print("duration =", iq.size / fs, "s")

    t_us = np.arange(iq.size) / fs * 1e6

    # Averaged power spectrum over nfft-sized blocks.
    nfft = args.nfft
    nblocks = iq.size // nfft
    if nblocks < 1:
        nfft = 1 << int(np.floor(np.log2(iq.size)))
        nblocks = iq.size // nfft
    blocks = iq[:nblocks * nfft].reshape(nblocks, nfft)
    spec = np.mean(np.abs(fftshift(fft(blocks, axis=1), axes=1)), axis=0)
    psd_db = 20 * np.log10(spec / nfft + 1e-12)

    if args.freq > 0:
        f_axis = (args.freq + np.linspace(-fs / 2, fs / 2, nfft, endpoint=False)) / 1e6
        xlabel = "Frequency [MHz]"
    else:
        f_axis = np.linspace(-fs / 2, fs / 2, nfft, endpoint=False) / 1e6
        xlabel = "Baseband frequency [MHz]"

    fig, axes = plt.subplots(3, 1, figsize=(10, 8))
    axes[0].plot(t_us, np.real(iq))
    axes[0].set_title("Time domain I [%s]" % args.file)
    axes[0].set_xlabel("time [us]")
    axes[0].set_ylabel("Amplitude")
    axes[0].grid(True, linestyle="--")

    axes[1].plot(t_us, np.imag(iq))
    axes[1].set_title("Time domain Q")
    axes[1].set_xlabel("time [us]")
    axes[1].set_ylabel("Amplitude")
    axes[1].grid(True, linestyle="--")

    axes[2].plot(f_axis, psd_db)
    axes[2].set_title("Averaged spectrum (nfft=%d, %d blocks)" % (nfft, nblocks))
    axes[2].set_xlabel(xlabel)
    axes[2].set_ylabel("Magnitude [dBFS]")
    axes[2].grid(True, linestyle="--")

    fig.tight_layout()
    plt.show()
    return 0


if __name__ == "__main__":
    sys.exit(main())
