// SPDX-License-Identifier: BSD-3-Clause
//
// Copyright 2026 NXP
//
// iq_capture - minimal SoapySDR C++ application that captures raw IQ samples
// from a LimeSDR (via the limesuiteng SoapySDR driver) to a file.
//
// It opens a SoapySDR device, configures the RX chain (frequency, sample rate,
// bandwidth, gain, antenna, channel, optional ppm correction), runs a receive
// stream and writes the raw interleaved IQ samples to a file until the
// requested number of samples has been captured (or until Ctrl-C).
//
// Two on-the-wire / file sample formats are supported:
//   cf32  interleaved complex<float>  (8 bytes/sample)  -> NumPy np.complex64
//   cs16  interleaved int16 I,Q       (4 bytes/sample)  -> NumPy np.int16
//
// Load the cf32 output in NumPy with:
//     import numpy as np
//     x = np.fromfile("iq.cf32", dtype=np.complex64)
// Load the cs16 output with:
//     raw = np.fromfile("iq.cs16", dtype=np.int16)
//     x = (raw[0::2] + 1j*raw[1::2]).astype(np.complex64) / 32768.0
//
// This example uses only the SoapySDR C++ API (soapysdr-dev) and the installed
// limesuiteng SoapySDR module (limesuiteng-soapy) present on the
// imx-image-robotics rootfs.

#include <SoapySDR/Device.hpp>
#include <SoapySDR/Formats.hpp>
#include <SoapySDR/Errors.hpp>

#include <atomic>
#include <complex>
#include <csignal>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace {

std::atomic<bool> g_stop{false};

void handle_sigint(int) { g_stop.store(true); }

void usage(const char* prog)
{
    std::cerr
        << "Usage: " << prog << " [options]\n"
        << "  --args    <k=v,...> device arguments (default driver=limesuiteng)\n"
        << "  --freq    <Hz>      RX center frequency (default 2.4e9)\n"
        << "  --rate    <Hz>      sample rate         (default 20e6)\n"
        << "  --bw      <Hz>      analog LPF bandwidth (default 40e6)\n"
        << "  --gain    <dB>      overall RX gain      (default 30)\n"
        << "  --antenna <name>    antenna port (default: device default)\n"
        << "  --channel <idx>     RX channel index     (default 0)\n"
        << "  --ppm     <value>   frequency correction in ppm (default 0, unset)\n"
        << "  --format  <cf32|cs16> sample/file format (default cf32)\n"
        << "  --nsamples <N>      complex samples to capture (default 2000000; 0 = until Ctrl-C)\n"
        << "  --out     <path>    output file (default /tmp/iq.<format>)\n"
        << "  --help              show this help\n";
}

double parse_double(const char* s) { return std::strtod(s, nullptr); }

} // namespace

int main(int argc, char** argv)
{
    std::string args = "driver=limesuiteng";
    double freq = 2.4e9;
    double rate = 20e6;
    double gain = 30.0;
    double bw = 40e6;  // 0 => use rate
    double ppm = 0.0;
    bool ppm_set = false;
    std::string antenna;
    size_t channel = 0;
    std::string format = "cf32";
    uint64_t nsamples = 2000000ULL;
    std::string out;

    for (int i = 1; i < argc; ++i) {
        std::string a = argv[i];
        auto next = [&](const char* name) -> const char* {
            if (i + 1 >= argc) {
                std::cerr << "Missing value for " << name << "\n";
                std::exit(2);
            }
            return argv[++i];
        };
        if (a == "--args") args = next("--args");
        else if (a == "--freq") freq = parse_double(next("--freq"));
        else if (a == "--rate") rate = parse_double(next("--rate"));
        else if (a == "--gain") gain = parse_double(next("--gain"));
        else if (a == "--bw") bw = parse_double(next("--bw"));
        else if (a == "--ppm") { ppm = parse_double(next("--ppm")); ppm_set = true; }
        else if (a == "--antenna") antenna = next("--antenna");
        else if (a == "--channel") channel = std::strtoul(next("--channel"), nullptr, 10);
        else if (a == "--format") format = next("--format");
        else if (a == "--nsamples") nsamples = std::strtoull(next("--nsamples"), nullptr, 10);
        else if (a == "--out") out = next("--out");
        else if (a == "--help" || a == "-h") { usage(argv[0]); return 0; }
        else { std::cerr << "Unknown option: " << a << "\n"; usage(argv[0]); return 2; }
    }

    if (bw <= 0.0) bw = rate;
    if (format != "cf32" && format != "cs16") {
        std::cerr << "Invalid --format '" << format << "' (expected cf32 or cs16)\n";
        return 2;
    }
    if (out.empty()) out = "/tmp/iq." + format;

    const bool is_cf32 = (format == "cf32");
    const std::string soapy_format = is_cf32 ? SOAPY_SDR_CF32 : SOAPY_SDR_CS16;
    // Bytes per complex sample on the host side: cf32 = 2*float, cs16 = 2*int16.
    const size_t bytes_per_sample = is_cf32 ? (2 * sizeof(float)) : (2 * sizeof(int16_t));

    std::cout << "iq_capture (SoapySDR):\n"
              << "  args     = " << args << "\n"
              << "  freq     = " << freq << " Hz\n"
              << "  rate     = " << rate << " Hz\n"
              << "  gain     = " << gain << " dB\n"
              << "  bw       = " << bw << " Hz\n"
              << "  antenna  = " << (antenna.empty() ? "<default>" : antenna) << "\n"
              << "  channel  = " << channel << "\n"
              << "  ppm      = " << (ppm_set ? std::to_string(ppm) : std::string("<unset>")) << "\n"
              << "  format   = " << format << "\n"
              << "  nsamples = " << (nsamples == 0 ? std::string("until Ctrl-C") : std::to_string(nsamples)) << "\n"
              << "  out      = " << out << "\n";

    std::signal(SIGINT, handle_sigint);
    std::signal(SIGTERM, handle_sigint);

    SoapySDR::Device* dev = nullptr;
    SoapySDR::Stream* stream = nullptr;
    int rc = 0;

    try {
        dev = SoapySDR::Device::make(args);
        if (dev == nullptr) {
            std::cerr << "ERROR: no SoapySDR device found for args '" << args << "'\n";
            return 1;
        }

        dev->setSampleRate(SOAPY_SDR_RX, channel, rate);
        dev->setFrequency(SOAPY_SDR_RX, channel, freq);
        dev->setBandwidth(SOAPY_SDR_RX, channel, bw);
        dev->setGain(SOAPY_SDR_RX, channel, gain);
        if (!antenna.empty()) {
            dev->setAntenna(SOAPY_SDR_RX, channel, antenna);
        }
        if (ppm_set && dev->hasFrequencyCorrection(SOAPY_SDR_RX, channel)) {
            dev->setFrequencyCorrection(SOAPY_SDR_RX, channel, ppm);
        }

        // Report back the values the device actually applied.
        std::cout << "Actual: rate=" << dev->getSampleRate(SOAPY_SDR_RX, channel)
                  << " freq=" << dev->getFrequency(SOAPY_SDR_RX, channel)
                  << " bw=" << dev->getBandwidth(SOAPY_SDR_RX, channel)
                  << " gain=" << dev->getGain(SOAPY_SDR_RX, channel)
                  << " antenna=" << dev->getAntenna(SOAPY_SDR_RX, channel)
                  << "\n";

        const std::vector<size_t> channels = { channel };
        stream = dev->setupStream(SOAPY_SDR_RX, soapy_format, channels);
        dev->activateStream(stream);

        const size_t mtu = dev->getStreamMTU(stream);
        const size_t chunk = (mtu > 0) ? mtu : 4096;

        std::ofstream ofs(out, std::ios::binary | std::ios::trunc);
        if (!ofs) {
            std::cerr << "ERROR: cannot open output file '" << out << "'\n";
            dev->deactivateStream(stream);
            dev->closeStream(stream);
            SoapySDR::Device::unmake(dev);
            return 1;
        }

        // Host receive buffer sized to one MTU worth of complex samples.
        std::vector<uint8_t> buffer(chunk * bytes_per_sample);
        void* buffs[1] = { buffer.data() };

        const bool unbounded = (nsamples == 0);
        uint64_t captured = 0;
        uint64_t overflows = 0;

        std::cout << "Capturing... (" << (unbounded ? std::string("unbounded, Ctrl-C to stop")
                                                     : std::to_string(nsamples) + " samples")
                  << ")\n";

        while (!g_stop.load() && (unbounded || captured < nsamples)) {
            size_t to_read = chunk;
            if (!unbounded) {
                const uint64_t remaining = nsamples - captured;
                if (remaining < to_read) to_read = static_cast<size_t>(remaining);
            }

            int flags = 0;
            long long timeNs = 0;
            const long timeoutUs = 1000000; // 1 s
            int ret = dev->readStream(stream, buffs, to_read, flags, timeNs, timeoutUs);

            if (ret == SOAPY_SDR_OVERFLOW) {
                // Dropped samples (buffer overrun). Count and keep going.
                ++overflows;
                continue;
            }
            if (ret == SOAPY_SDR_TIMEOUT) {
                continue;
            }
            if (ret < 0) {
                std::cerr << "readStream error: " << SoapySDR::errToStr(ret) << "\n";
                break;
            }

            const size_t got = static_cast<size_t>(ret);
            ofs.write(reinterpret_cast<const char*>(buffer.data()),
                      static_cast<std::streamsize>(got * bytes_per_sample));
            captured += got;
        }

        ofs.flush();
        ofs.close();

        dev->deactivateStream(stream);
        dev->closeStream(stream);
        stream = nullptr;

        std::cout << "Done. Wrote " << captured << " samples ("
                  << (captured * bytes_per_sample) << " bytes) to " << out << "\n";
        if (overflows) {
            std::cout << "Note: " << overflows << " overflow event(s) occurred "
                      << "(host could not keep up; samples were dropped).\n";
        }
    } catch (const std::exception& e) {
        std::cerr << "ERROR: " << e.what() << "\n";
        rc = 1;
    }

    // Best-effort cleanup if we bailed out mid-stream via an exception.
    if (stream != nullptr && dev != nullptr) {
        dev->deactivateStream(stream);
        dev->closeStream(stream);
    }
    if (dev != nullptr) {
        SoapySDR::Device::unmake(dev);
    }

    return rc;
}
