# soapysdr-iq-capture

A minimal **SoapySDR C++** application that captures raw IQ samples from a
LimeSDR (via the `limesuiteng` SoapySDR driver) into a file, with the main
RX parameters configurable from the command line.

Unlike the sibling `limesdr-iq-capture` example (which builds a GNU Radio
flowgraph), this one talks to the radio through the plain SoapySDR C++ API, so
it has no GNU Radio dependency - only `soapysdr-dev` and the installed
`limesuiteng` SoapySDR module (`liblimesuitengSupport.so`).

## Prerequisites (already on the imx-image-robotics rootfs)

- `soapysdr` + `soapysdr-dev` (headers + `SoapySDRConfig.cmake`)
- `limesuiteng-soapy` (the `limesuiteng` SoapySDR factory module)
- native toolchain + `cmake` (from `tools-sdk`)

Sanity-check the driver is visible:

```sh
SoapySDRUtil --find
SoapySDRUtil --probe="driver=limesuiteng"
```

## Build (natively on the target)

```sh
cd /path/to/examples/soapysdr-iq-capture
cmake -S . -B build
cmake --build build -j"$(nproc)"
```

The resulting binary is `build/iq_capture`.

## Run

Capture 2,000,000 complex samples at 2.4 GHz, 20 Msps, 40 MHz bandwidth, into
`/tmp/iq.cf32` (defaults):

```sh
./build/iq_capture
```

FM broadcast band example, 4 Msps, 40 dB gain, 10M samples:

```sh
./build/iq_capture --freq 98e6 --rate 4e6 --gain 40 --nsamples 10000000 \
    --out /tmp/fm.cf32
```

Free-running capture until Ctrl-C, native int16 format (smaller file):

```sh
./build/iq_capture --rate 5e6 --format cs16 --nsamples 0 --out /tmp/iq.cs16
```

Select a specific antenna / channel and apply a ppm correction:

```sh
./build/iq_capture --antenna LNAW --channel 0 --ppm 2.5
```

### Options

| Option        | Meaning                                         | Default              |
|---------------|-------------------------------------------------|----------------------|
| `--args`      | SoapySDR device args                            | `driver=limesuiteng` |
| `--freq`      | RX center frequency (Hz)                        | `2.4e9`              |
| `--rate`      | Sample rate (Hz)                                | `20e6`               |
| `--bw`        | Analog LPF bandwidth (Hz)                       | `40e6`               |
| `--gain`      | Overall RX gain (dB)                            | `30`                 |
| `--antenna`   | Antenna port name                               | device default       |
| `--channel`   | RX channel index                                | `0`                  |
| `--ppm`       | Frequency correction (ppm)                      | unset                |
| `--format`    | Sample/file format: `cf32` or `cs16`            | `cf32`               |
| `--nsamples`  | Complex samples to capture (`0` = until Ctrl-C) | `2000000`            |
| `--out`       | Output file path                                | `/tmp/iq.<format>`   |

## Antenna / channel selection

The LimeSDR-Micro has a single RX channel, so use `--channel 0` (the default).

RX antenna port names come from the driver; list the exact strings your build
reports with:

```sh
SoapySDRUtil --probe="driver=limesuiteng"
```

and look at the `Rx` section's `Antennas:` list for channel 0. On LimeSuiteNG
the RX ports are typically:

| Port   | Band                              | Typical use                      |
|--------|-----------------------------------|----------------------------------|
| `LNAH` | high band (best above ~1.5-2 GHz) | 2.4 GHz ISM, GNSS L1, etc.       |
| `LNAL` | low band (up to a few hundred MHz)| FM ~100 MHz, VHF                 |
| `LNAW` | wideband (whole tuning range)     | safe default / sweeping          |
| `NONE` | disconnected                      | -                                |

Pick the port matching your frequency. For the 2402 MHz example use `LNAH`:

```sh
./build/iq_capture --freq 2402e6 --rate 4e6 --bw 4e6 --gain 40 \
    --antenna LNAH --channel 0
```

If you omit `--antenna`, the driver's default port is used (usually works, but
may be a few dB less sensitive than the band-matched LNA). Always match the
names reported by `--probe`, as they can vary slightly by LimeSuiteNG version.

## Output format

The file holds raw interleaved IQ with **no header**:

- `cf32`: interleaved `complex<float>` - 8 bytes per complex sample.
- `cs16`: interleaved `int16` I,Q - 4 bytes per complex sample.

The file size is therefore `nsamples * bytes_per_sample`.

### Loading in NumPy

`cf32`:

```python
import numpy as np
x = np.fromfile("iq.cf32", dtype=np.complex64)
```

`cs16`:

```python
import numpy as np
raw = np.fromfile("iq.cs16", dtype=np.int16)
x = (raw[0::2] + 1j * raw[1::2]).astype(np.complex64) / 32768.0
```

## Plotting a capture

A helper, `plot_iq.py`, plots the time-domain I/Q and an averaged spectrum. It
handles both `cf32` and `cs16` and takes an arbitrary sample rate (pass the same
rate you captured with). Requires `python3-numpy` and `matplotlib`.

```sh
# cf32 capture, baseband spectrum
python3 plot_iq.py /tmp/iq.cf32 --rate 4e6

# cs16 capture
python3 plot_iq.py /tmp/iq.cs16 --rate 4e6 --format cs16

# label the spectrum with absolute RF (center freq used at capture)
python3 plot_iq.py /tmp/iq.cf32 --rate 4e6 --freq 2402e6
```

The format is inferred from the file extension (`.cs16` -> cs16, otherwise
cf32); override with `--format`. The plotter's format must match how the file
was captured - reading a `cf32` file as int16 (or vice versa) produces garbage.

## Notes

- **Minimum sample rate (LA9310 LimeSDR-Micro).** On this platform the radio's
  internal system clock is derived from the sample rate (observed ratio ~8x).
  The driver refuses a system clock below 30 MHz
  (`LA9310 system clock should not be set <30MHz`), so sample rates below about
  3.84 Msps fail with `setSampleRate ... Failed`. The 20 Msps default is well
  above this floor; only lower rates (e.g. `--rate 2e6`) are a problem on this
  radio.
- Bandwidth vs sample rate: the default is 40 MHz LPF with 20 Msps. Note the
  digitized Nyquist span is +/- rate/2 (i.e. 20 MHz total at 20 Msps), so a
  40 MHz analog bandwidth passes energy beyond Nyquist that aliases into the
  captured band. For an alias-free baseband, set `--bw` close to `--rate`.
- `readStream()` overflow events (`SOAPY_SDR_OVERFLOW`, i.e. "O" overruns) are
  counted and reported at the end; they mean the host could not keep up and some
  samples were dropped. Lower the sample rate or write to faster storage if you
  see many.
- The capture does an orderly shutdown on `SIGINT`/`SIGTERM`, flushing and
  closing the file - useful for the unbounded (`--nsamples 0`) mode.
- For CMake-based builds you do not need pkg-config; `find_package(SoapySDR)`
  uses the CMake config package installed by `soapysdr-dev`.
