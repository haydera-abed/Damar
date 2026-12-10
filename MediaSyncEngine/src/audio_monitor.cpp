#include "audio_monitor.hpp"

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <wrl/client.h>

#include <cmath>
#include <iostream>

using Microsoft::WRL::ComPtr;

AudioMonitor::AudioMonitor(Config cfg) : cfg_(std::move(cfg)) {}

AudioMonitor::~AudioMonitor() { stop(); }

bool AudioMonitor::start() {
    running_ = true;
    thread_  = std::thread(&AudioMonitor::loop, this);
    return true;
}

void AudioMonitor::stop() {
    running_ = false;
    if (thread_.joinable()) thread_.join();
}

AudioEvent AudioMonitor::poll() {
    if (!evt_flag_.exchange(false)) return {};
    AudioEvent e;
    e.triggered = true;
    e.intensity  = evt_intensity_.load(std::memory_order_relaxed);
    int64_t ns  = evt_time_ns_.load(std::memory_order_relaxed);
    e.timestamp  = std::chrono::steady_clock::time_point(std::chrono::nanoseconds(ns));
    return e;
}

void AudioMonitor::loop() {
    HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool com_owned = SUCCEEDED(hr) || hr == RPC_E_CHANGED_MODE;

    auto die = [&](const char* msg) {
        std::cerr << "[AudioMonitor] " << msg << " (hr=" << std::hex << hr << ")\n";
        if (com_owned) CoUninitialize();
    };

    ComPtr<IMMDeviceEnumerator> enumerator;
    hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                          IID_PPV_ARGS(&enumerator));
    if (FAILED(hr)) { die("CoCreateInstance(MMDeviceEnumerator) failed"); return; }

    ComPtr<IMMDevice> device;
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
    if (FAILED(hr)) { die("GetDefaultAudioEndpoint failed"); return; }

    ComPtr<IAudioClient> audio_client;
    hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                          reinterpret_cast<void**>(audio_client.GetAddressOf()));
    if (FAILED(hr)) { die("IMMDevice::Activate failed"); return; }

    WAVEFORMATEX* pwfx = nullptr;
    hr = audio_client->GetMixFormat(&pwfx);
    if (FAILED(hr)) { die("GetMixFormat failed"); return; }

    const int    n_ch   = pwfx->nChannels;
    const WORD   tag    = pwfx->wFormatTag;
    const WORD   bits   = pwfx->wBitsPerSample;

    // WASAPI mix format is almost always IEEE-float 32-bit.
    // WAVE_FORMAT_EXTENSIBLE with SubFormat == KSDATAFORMAT_SUBTYPE_IEEE_FLOAT also qualifies.
    const bool is_float = (tag == WAVE_FORMAT_IEEE_FLOAT) ||
                          (tag == WAVE_FORMAT_EXTENSIBLE && bits == 32);

    // 20 ms buffer (100 ns per unit)
    const REFERENCE_TIME buf_dur = 200000LL;
    hr = audio_client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                                   AUDCLNT_STREAMFLAGS_LOOPBACK,
                                   buf_dur, 0, pwfx, nullptr);
    CoTaskMemFree(pwfx);

    if (FAILED(hr)) { die("IAudioClient::Initialize failed"); return; }

    ComPtr<IAudioCaptureClient> capture;
    hr = audio_client->GetService(__uuidof(IAudioCaptureClient),
                                   reinterpret_cast<void**>(capture.GetAddressOf()));
    if (FAILED(hr)) { die("GetService(IAudioCaptureClient) failed"); return; }

    hr = audio_client->Start();
    if (FAILED(hr)) { die("IAudioClient::Start failed"); return; }

    std::cout << "[AudioMonitor] WASAPI loopback started ("
              << n_ch << " ch, " << (is_float ? "float32" : "other") << ")\n";

    while (running_.load(std::memory_order_relaxed)) {
        std::this_thread::sleep_for(std::chrono::milliseconds(cfg_.poll_interval_ms));

        UINT32 pkt_size = 0;
        while (SUCCEEDED(capture->GetNextPacketSize(&pkt_size)) && pkt_size > 0) {
            BYTE*  data   = nullptr;
            UINT32 frames = 0;
            DWORD  flags  = 0;
            if (FAILED(capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr)))
                break;

            if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT) && data && frames > 0 && is_float) {
                const float* s     = reinterpret_cast<const float*>(data);
                const int    total = static_cast<int>(frames) * n_ch;
                float sum = 0.f;
                for (int i = 0; i < total; ++i) sum += s[i] * s[i];
                float rms = std::sqrt(sum / static_cast<float>(total));

                if (rms > cfg_.rms_threshold) {
                    evt_intensity_.store(rms, std::memory_order_relaxed);
                    evt_time_ns_.store(
                        std::chrono::duration_cast<std::chrono::nanoseconds>(
                            std::chrono::steady_clock::now().time_since_epoch()).count(),
                        std::memory_order_relaxed);
                    evt_flag_.store(true, std::memory_order_release);
                }
            }
            capture->ReleaseBuffer(frames);
        }
    }

    audio_client->Stop();
    if (com_owned) CoUninitialize();
}
