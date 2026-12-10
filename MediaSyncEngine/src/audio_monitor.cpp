#include "audio_monitor.hpp"

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <avrt.h>
#pragma comment(lib, "avrt.lib")

#include <cmath>
#include <iostream>
#include <chrono>
#include <thread>

// WASAPI loopback — no COM headers needed beyond mmdeviceapi.h on Windows 10+
// We use runtime COM init per thread (MTA).

static const IID   IID_IAudioClient        = __uuidof(IAudioClient);
static const IID   IID_IAudioCaptureClient = __uuidof(IAudioCaptureClient);
static const CLSID CLSID_MMDeviceEnumerator = __uuidof(MMDeviceEnumerator);
static const IID   IID_IMMDeviceEnumerator  = __uuidof(IMMDeviceEnumerator);

AudioMonitor::AudioMonitor(AudioConfig cfg) : cfg_(std::move(cfg)) {}

AudioMonitor::~AudioMonitor() { stop(); }

bool AudioMonitor::start() {
    running_ = true;
    thread_  = std::thread(&AudioMonitor::capture_loop, this);
    return true;
}

void AudioMonitor::stop() {
    running_ = false;
    if (thread_.joinable()) thread_.join();
}

AudioEvent AudioMonitor::poll() {
    uint32_t packed = evt_packed_.exchange(0, std::memory_order_acq_rel);
    if (!(packed & 1u)) return {};   // valid bit clear
    AudioEvent e;
    e.valid     = true;
    e.direction = static_cast<AudioDirection>((packed >> 1) & 0x3);
    e.intensity = evt_intensity_.load(std::memory_order_relaxed);
    return e;
}

void AudioMonitor::capture_loop() {
    // MTA COM init for this background thread
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);

    IMMDeviceEnumerator* enumerator = nullptr;
    IMMDevice*           device     = nullptr;
    IAudioClient*        client     = nullptr;
    IAudioCaptureClient* capture    = nullptr;
    WAVEFORMATEX*        pwfx       = nullptr;

    auto cleanup = [&]{
        if (capture)    capture->Release();
        if (client)     client->Release();
        if (device)     device->Release();
        if (enumerator) enumerator->Release();
        if (pwfx)       CoTaskMemFree(pwfx);
        CoUninitialize();
    };

    if (FAILED(CoCreateInstance(CLSID_MMDeviceEnumerator, nullptr, CLSCTX_ALL,
                                 IID_IMMDeviceEnumerator, (void**)&enumerator))) {
        std::cerr << "[AudioMonitor] CoCreateInstance failed\n";
        cleanup(); return;
    }

    if (FAILED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device))) {
        std::cerr << "[AudioMonitor] GetDefaultAudioEndpoint failed\n";
        cleanup(); return;
    }

    if (FAILED(device->Activate(IID_IAudioClient, CLSCTX_ALL, nullptr, (void**)&client))) {
        std::cerr << "[AudioMonitor] IAudioClient Activate failed\n";
        cleanup(); return;
    }

    if (FAILED(client->GetMixFormat(&pwfx))) {
        std::cerr << "[AudioMonitor] GetMixFormat failed\n";
        cleanup(); return;
    }

    // Loopback: AUDCLNT_STREAMFLAGS_LOOPBACK
    REFERENCE_TIME buf_dur = 10000000LL; // 1 second in 100ns units
    if (FAILED(client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                                   AUDCLNT_STREAMFLAGS_LOOPBACK,
                                   buf_dur, 0, pwfx, nullptr))) {
        std::cerr << "[AudioMonitor] Initialize failed\n";
        cleanup(); return;
    }

    if (FAILED(client->GetService(IID_IAudioCaptureClient, (void**)&capture))) {
        std::cerr << "[AudioMonitor] GetService failed\n";
        cleanup(); return;
    }

    client->Start();
    std::cout << "[AudioMonitor] WASAPI loopback started ("
              << pwfx->nChannels << "ch, "
              << pwfx->nSamplesPerSec << " Hz)\n";

    // Determine if format is float or int
    bool is_float = (pwfx->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) ||
                    (pwfx->wFormatTag == WAVE_FORMAT_EXTENSIBLE &&
                     reinterpret_cast<WAVEFORMATEXTENSIBLE*>(pwfx)->SubFormat ==
                     KSDATAFORMAT_SUBTYPE_IEEE_FLOAT);

    int nch = (int)pwfx->nChannels;

    using Clock = std::chrono::steady_clock;
    auto t_last = Clock::now();

    while (running_.load(std::memory_order_relaxed)) {
        UINT32   pkt_frames = 0;
        BYTE*    data_ptr   = nullptr;
        DWORD    flags      = 0;
        UINT64   dev_pos    = 0, qpc_pos = 0;

        // Accumulate RMS over poll_interval_ms
        double sum_l = 0.0, sum_r = 0.0;
        uint64_t n_l = 0, n_r = 0;

        HRESULT hr;
        while (SUCCEEDED(hr = capture->GetNextPacketSize(&pkt_frames)) && pkt_frames > 0) {
            if (FAILED(capture->GetBuffer(&data_ptr, &pkt_frames, &flags, &dev_pos, &qpc_pos)))
                break;
            if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT)) {
                if (is_float) {
                    const float* samples = reinterpret_cast<const float*>(data_ptr);
                    for (UINT32 i = 0; i < pkt_frames; ++i) {
                        for (int c = 0; c < nch; ++c) {
                            float s = samples[i * nch + c];
                            if (c == 0 || nch == 1) { sum_l += (double)s*s; ++n_l; }
                            if (c == 1 || nch == 1) { sum_r += (double)s*s; ++n_r; }
                        }
                    }
                } else {
                    // 16-bit PCM fallback
                    const int16_t* samples = reinterpret_cast<const int16_t*>(data_ptr);
                    const double inv32k = 1.0 / 32768.0;
                    for (UINT32 i = 0; i < pkt_frames; ++i) {
                        for (int c = 0; c < nch; ++c) {
                            double s = samples[i * nch + c] * inv32k;
                            if (c == 0 || nch == 1) { sum_l += s*s; ++n_l; }
                            if (c == 1 || nch == 1) { sum_r += s*s; ++n_r; }
                        }
                    }
                }
            }
            capture->ReleaseBuffer(pkt_frames);
        }

        auto now = Clock::now();
        double elapsed_ms = std::chrono::duration<double,std::milli>(now - t_last).count();
        if (elapsed_ms >= cfg_.poll_interval_ms) {
            t_last = now;
            if (n_l > 0 && n_r > 0) {
                float rms_l = std::sqrt((float)(sum_l / n_l));
                float rms_r = std::sqrt((float)(sum_r / n_r));
                float rms_avg = (rms_l + rms_r) * 0.5f;

                if (rms_avg >= cfg_.threshold_rms) {
                    AudioDirection dir;
                    float ratio = (rms_r > 1e-9f) ? (rms_l / rms_r) : 999.f;

                    if      (ratio > cfg_.direction_ratio)         dir = AudioDirection::LEFT;
                    else if (ratio < (1.f / cfg_.direction_ratio)) dir = AudioDirection::RIGHT;
                    else                                           dir = AudioDirection::CENTER;

                    // Pack: bit0=valid, bits1-2=direction
                    uint32_t packed = 1u | ((uint32_t)dir << 1);
                    evt_intensity_.store(rms_avg, std::memory_order_relaxed);
                    evt_packed_.store(packed, std::memory_order_release);
                }
            }
            sum_l = sum_r = 0.0; n_l = n_r = 0;
        }

        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }

    client->Stop();
    cleanup();
}
