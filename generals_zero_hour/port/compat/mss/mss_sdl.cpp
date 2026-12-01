// GZH_PORT: implementation of compat/mss/MSS/MSS.h on SDL2 audio. Written for the port.
// One mixer callback runs on SDL's audio thread; all voice/stream state is guarded by
// one mutex. End-of-sound callbacks are queued and run from the game thread (inside the
// next API call that touches the mixer) because the engine's handlers are not
// thread-safe.
#include "MSS/MSS.h"
#include "mss_decoders.h"
#include <SDL.h>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

namespace {

struct Pcm {                      // decoded 16-bit sample data
  std::vector<int16_t> frames;    // interleaved
  int channels = 1;
  int rate = 22050;
};

} // namespace

struct GzhVoice {
  bool is3D = false;
  bool allocated = true;
  Pcm pcm;
  double pos = 0.0;               // in source frames
  bool playing = false, finished = false;
  S32 rate = 22050;               // playback rate (game changes it for pitch shifts)
  F32 volume = 1.0f, pan = 0.5f;  // pan 0 = left, 0.5 = centre, 1 = right
  float x = 0, y = 0, z = 0, minDist = 1, maxDist = 1000, occlusion = 0;
  intptr_t user[8] = {};
  AILSAMPLECB eos2D = nullptr;
  AIL3DSAMPLECB eos3D = nullptr;
};

struct GzhStream {
  GzhDecoder* dec = nullptr;
  bool playing = false, paused = false, finished = false, quick = false;
  S32 loops = 1;                  // remaining plays; 0 = forever
  F32 volume = 1.0f, pan = 0.5f;
  double pos = 0.0;               // fractional source position within 'buf'
  std::vector<int16_t> buf;       // decoded frames not yet consumed
  size_t bufFrames = 0, bufStart = 0;
  uint64_t playedFrames = 0;
  AILSTREAMCB eos = nullptr;
};

namespace {
std::mutex g_lock;
SDL_AudioDeviceID g_dev = 0;
int g_outRate = 44100;
std::vector<GzhVoice*> g_voices;
std::vector<GzhStream*> g_streams;
std::vector<GzhVoice*> g_doneVoices;      // EOS callbacks to deliver on the game thread
std::vector<GzhStream*> g_doneStreams;
struct Listener { float x = 0, y = 0, z = 0, fx = 0, fy = 1, fz = 0, ux = 0, uy = 0, uz = 1; } g_listener;
GzhFileIO g_io = {};

// Distance gain and stereo pan of a 3D voice relative to the listener.
void spatialise(const GzhVoice* v, float& gain, float& pan) {
  float dx = v->x - g_listener.x, dy = v->y - g_listener.y, dz = v->z - g_listener.z;
  float d = std::sqrt(dx * dx + dy * dy + dz * dz);
  float lo = std::fmin(v->minDist, v->maxDist), hi = std::fmax(v->minDist, v->maxDist);
  if (d <= lo || lo <= 0) gain = 1.0f;
  else if (d >= hi) gain = 0.0f;
  else gain = lo / d * (1.0f - (d - lo) / (hi - lo));   // inverse distance, faded to 0 at the far range
  gain *= 1.0f - 0.5f * std::fmax(0.0f, std::fmin(1.0f, v->occlusion));
  // right = forward x up
  float rx = g_listener.fy * g_listener.uz - g_listener.fz * g_listener.uy;
  float ry = g_listener.fz * g_listener.ux - g_listener.fx * g_listener.uz;
  float rz = g_listener.fx * g_listener.uy - g_listener.fy * g_listener.ux;
  float rl = std::sqrt(rx * rx + ry * ry + rz * rz);
  float side = (d > 0 && rl > 0) ? (dx * rx + dy * ry + dz * rz) / (d * rl) : 0.0f;
  pan = 0.5f + 0.5f * side;
}

inline void mixFrame(float* out, float l, float r, float gain, float pan) {
  float pl = std::cos(pan * (float)M_PI * 0.5f), pr = std::sin(pan * (float)M_PI * 0.5f);   // constant power
  out[0] += l * gain * pl * 1.41421356f;
  out[1] += r * gain * pr * 1.41421356f;
}

void mixVoice(GzhVoice* v, float* out, int frames) {
  if (!v->playing || v->pcm.frames.empty()) return;
  float gain = v->volume, pan = v->pan;
  if (v->is3D) { float g3, p3; spatialise(v, g3, p3); gain *= g3; pan = p3; }
  const int ch = v->pcm.channels;
  const size_t total = v->pcm.frames.size() / ch;
  const double step = (double)v->rate / g_outRate;
  for (int i = 0; i < frames; ++i) {
    size_t idx = (size_t)v->pos;
    if (idx + 1 >= total) { v->playing = false; v->finished = true; g_doneVoices.push_back(v); return; }
    float t = (float)(v->pos - idx);
    const int16_t* a = &v->pcm.frames[idx * ch];
    const int16_t* b = &v->pcm.frames[(idx + 1) * ch];
    float l = (a[0] + (b[0] - a[0]) * t) / 32768.0f;
    float r = ch > 1 ? (a[1] + (b[1] - a[1]) * t) / 32768.0f : l;
    mixFrame(out + i * 2, l, r, gain, pan);
    v->pos += step;
  }
}

// Ensures at least two frames are buffered; returns false at the end of the data.
bool fillStream(GzhStream* s) {
  while (s->bufFrames - s->bufStart < 2) {
    int16_t tmp[4096];
    int ch = s->dec->channels();
    int got = s->dec->read(tmp, 4096 / ch);
    if (got <= 0) {
      if (s->loops == 0 || --s->loops > 0) { s->dec->rewind(); continue; }
      return false;
    }
    // drop consumed frames, append new ones
    s->buf.erase(s->buf.begin(), s->buf.begin() + s->bufStart * ch);
    s->bufFrames -= s->bufStart; s->bufStart = 0;
    s->buf.insert(s->buf.end(), tmp, tmp + got * ch);
    s->bufFrames += got;
  }
  return true;
}

void mixStream(GzhStream* s, float* out, int frames) {
  if (!s->playing || s->paused || !s->dec) return;
  const int ch = s->dec->channels();
  const double step = (double)s->dec->rate() / g_outRate;
  for (int i = 0; i < frames; ++i) {
    if (!fillStream(s)) { s->playing = false; s->finished = true; g_doneStreams.push_back(s); return; }
    size_t idx = s->bufStart;
    float t = (float)s->pos;
    const int16_t* a = &s->buf[idx * ch];
    const int16_t* b = &s->buf[(idx + 1) * ch];
    float l = (a[0] + (b[0] - a[0]) * t) / 32768.0f;
    float r = ch > 1 ? (a[1] + (b[1] - a[1]) * t) / 32768.0f : l;
    mixFrame(out + i * 2, l, r, s->volume, s->pan);
    s->pos += step;
    while (s->pos >= 1.0) { s->pos -= 1.0; ++s->bufStart; ++s->playedFrames; }
  }
}

void SDLCALL audioCallback(void*, Uint8* stream, int len) {
  int frames = len / (int)(2 * sizeof(float));
  float* out = (float*)stream;
  memset(out, 0, len);
  std::lock_guard<std::mutex> g(g_lock);
  for (GzhVoice* v : g_voices) mixVoice(v, out, frames);
  for (GzhStream* s : g_streams) mixStream(s, out, frames);
  for (int i = 0; i < frames * 2; ++i) out[i] = std::fmax(-1.0f, std::fmin(1.0f, out[i]));
}

// Delivers queued end-of-sound callbacks on the calling (game) thread.
void deliverCallbacks() {
  std::vector<GzhVoice*> vs; std::vector<GzhStream*> ss;
  { std::lock_guard<std::mutex> g(g_lock); vs.swap(g_doneVoices); ss.swap(g_doneStreams); }
  for (GzhVoice* v : vs) { if (v->is3D ? (bool)v->eos3D : (bool)v->eos2D) { if (v->is3D) v->eos3D(v); else v->eos2D(v); } }
  for (GzhStream* s : ss) if (s->eos) s->eos(s);
}

bool loadWav(GzhVoice* v, const void* wav) {
  AILSOUNDINFO info;
  if (!AIL_WAV_info(wav, &info) || info.format != WAVE_FORMAT_PCM) return false;
  v->pcm.channels = info.channels; v->pcm.rate = (int)info.rate; v->rate = (S32)info.rate;
  size_t n = info.data_len / (info.bits / 8);
  v->pcm.frames.resize(n);
  if (info.bits == 16) memcpy(v->pcm.frames.data(), info.data_ptr, n * 2);
  else { const uint8_t* p = (const uint8_t*)info.data_ptr; for (size_t i = 0; i < n; ++i) v->pcm.frames[i] = (int16_t)((p[i] - 128) << 8); }
  v->pos = 0; v->finished = false;
  return true;
}
} // namespace

// ---- start-up / devices -------------------------------------------------------------
S32 AIL_startup(void) { return 1; }
void AIL_shutdown(void) {
  if (g_dev) { SDL_CloseAudioDevice(g_dev); g_dev = 0; }
  std::lock_guard<std::mutex> g(g_lock);
  for (GzhVoice* v : g_voices) delete v;
  for (GzhStream* s : g_streams) { delete s->dec; delete s; }
  g_voices.clear(); g_streams.clear(); g_doneVoices.clear(); g_doneStreams.clear();
}
void AIL_set_redist_directory(const char*) {}
S32 AIL_quick_startup(S32 useDigital, S32, U32 outputRate, S32, S32) {
  if (!useDigital) return 0;
  if (!SDL_WasInit(SDL_INIT_AUDIO) && SDL_InitSubSystem(SDL_INIT_AUDIO) != 0) return 0;
  SDL_AudioSpec want = {}, have = {};
  want.freq = outputRate ? (int)outputRate : 44100;
  want.format = AUDIO_F32SYS; want.channels = 2; want.samples = 1024; want.callback = audioCallback;
  g_dev = SDL_OpenAudioDevice(NULL, 0, &want, &have, SDL_AUDIO_ALLOW_FREQUENCY_CHANGE);
  if (!g_dev) { SDL_Log("[gzh] audio device: %s", SDL_GetError()); return 0; }
  g_outRate = have.freq;
  SDL_PauseAudioDevice(g_dev, 0);
  return 1;
}
void AIL_quick_handles(HDIGDRIVER* digital, void*, void*) { if (digital) *digital = g_dev ? (HDIGDRIVER)(uintptr_t)g_dev : nullptr; }
void AIL_MSS_version(char* buffer, U32 size) { if (buffer && size) SDL_snprintf(buffer, size, "SDL mixer (gzh port)"); }
S32 AIL_get_timer_highest_delay(void) { return 0; }
S32 AIL_get_DirectSound_info(void*, void** ds, void** buf) { if (ds) *ds = nullptr; if (buf) *buf = nullptr; return 0; }
void AIL_set_file_callbacks(AIL_file_open_callback o, AIL_file_close_callback c, AIL_file_seek_callback s, AIL_file_read_callback r) {
  g_io.open = o; g_io.close = c; g_io.seek = s; g_io.read = r;
}
void AIL_mem_free_lock(void* p) { free(p); }

// ---- WAV helpers ----------------------------------------------------------------------
S32 AIL_WAV_info(const void* wav, AILSOUNDINFO* info) { return gzh_parse_wav(wav, info) ? 1 : 0; }
S32 AIL_decompress_ADPCM(const AILSOUNDINFO* info, void** outWav, U32* outSize) {
  return gzh_decode_ima_adpcm_to_wav(info, outWav, outSize) ? 1 : 0;
}

// ---- 2D / 3D samples -------------------------------------------------------------------------
static GzhVoice* newVoice(bool is3D) {
  GzhVoice* v = new GzhVoice; v->is3D = is3D;
  std::lock_guard<std::mutex> g(g_lock); g_voices.push_back(v);
  return v;
}
static void deleteVoice(GzhVoice* v) {
  if (!v) return;
  std::lock_guard<std::mutex> g(g_lock);
  for (size_t i = 0; i < g_voices.size(); ++i) if (g_voices[i] == v) { g_voices.erase(g_voices.begin() + i); break; }
  for (size_t i = 0; i < g_doneVoices.size(); ++i) if (g_doneVoices[i] == v) { g_doneVoices.erase(g_doneVoices.begin() + i); --i; }
  delete v;
}
HSAMPLE AIL_allocate_sample_handle(HDIGDRIVER) { deliverCallbacks(); return newVoice(false); }
void AIL_release_sample_handle(HSAMPLE s) { deleteVoice(s); }
void AIL_init_sample(HSAMPLE s) {
  if (!s) return;
  std::lock_guard<std::mutex> g(g_lock);
  s->playing = false; s->finished = false; s->pos = 0; s->volume = 1; s->pan = 0.5f; s->pcm = Pcm(); s->eos2D = nullptr; s->eos3D = nullptr;
}
S32 AIL_set_sample_file(HSAMPLE s, const void* wav, S32) { if (!s) return 0; std::lock_guard<std::mutex> g(g_lock); return loadWav(s, wav) ? 1 : 0; }
void AIL_start_sample(HSAMPLE s) { if (!s) return; deliverCallbacks(); std::lock_guard<std::mutex> g(g_lock); s->pos = 0; s->finished = false; s->playing = true; }
void AIL_stop_sample(HSAMPLE s) { if (!s) return; std::lock_guard<std::mutex> g(g_lock); s->playing = false; }
void AIL_resume_sample(HSAMPLE s) { if (!s) return; std::lock_guard<std::mutex> g(g_lock); if (!s->finished) s->playing = true; }
void AIL_set_sample_volume_pan(HSAMPLE s, F32 v, F32 p) { if (!s) return; std::lock_guard<std::mutex> g(g_lock); s->volume = v; s->pan = p; }
void AIL_sample_volume_pan(HSAMPLE s, F32* v, F32* p) { if (!s) return; if (v) *v = s->volume; if (p) *p = s->pan; }
void AIL_set_sample_playback_rate(HSAMPLE s, S32 r) { if (s && r > 0) { std::lock_guard<std::mutex> g(g_lock); s->rate = r; } }
S32 AIL_sample_playback_rate(HSAMPLE s) { return s ? s->rate : 0; }
void AIL_set_sample_user_data(HSAMPLE s, U32 i, intptr_t v) { if (s && i < 8) s->user[i] = v; }
intptr_t AIL_sample_user_data(HSAMPLE s, U32 i) { return (s && i < 8) ? s->user[i] : 0; }
AILSAMPLECB AIL_register_EOS_callback(HSAMPLE s, AILSAMPLECB cb) { if (!s) return nullptr; AILSAMPLECB o = s->eos2D; s->eos2D = cb; return o; }
void AIL_set_sample_processor(HSAMPLE, S32, HPROVIDER) {}            // filters (e.g. delay) are not modelled
void AIL_set_filter_sample_preference(HSAMPLE, const char*, const void*) {}

static char g_providerName[] = "Miles Fast 2D Positional Audio";   // the name the game looks for
S32 AIL_enumerate_3D_providers(HPROENUM* next, HPROVIDER* provider, char** name) {
  if (!next || *next != HPROENUM_FIRST) return 0;
  *next = 1; if (provider) *provider = 1; if (name) *name = g_providerName;
  return 1;
}
S32 AIL_open_3D_provider(HPROVIDER) { return 0; }
void AIL_close_3D_provider(HPROVIDER) {}
void AIL_set_3D_speaker_type(HPROVIDER, S32) {}
S32 AIL_enumerate_filters(HPROENUM*, HPROVIDER*, char**) { return 0; }
H3DPOBJECT AIL_open_3D_listener(HPROVIDER) { return &g_listener; }
void AIL_close_3D_listener(H3DPOBJECT) {}
void AIL_set_3D_position(void* o, F32 x, F32 y, F32 z) {
  std::lock_guard<std::mutex> g(g_lock);
  if (o == &g_listener) { g_listener.x = x; g_listener.y = y; g_listener.z = z; return; }
  if (GzhVoice* v = (GzhVoice*)o) { v->x = x; v->y = y; v->z = z; }
}
void AIL_set_3D_orientation(void* o, F32 fx, F32 fy, F32 fz, F32 ux, F32 uy, F32 uz) {
  if (o != &g_listener) return;
  std::lock_guard<std::mutex> g(g_lock);
  g_listener.fx = fx; g_listener.fy = fy; g_listener.fz = fz; g_listener.ux = ux; g_listener.uy = uy; g_listener.uz = uz;
}
H3DSAMPLE AIL_allocate_3D_sample_handle(HPROVIDER) { deliverCallbacks(); return newVoice(true); }
void AIL_release_3D_sample_handle(H3DSAMPLE s) { deleteVoice(s); }
S32 AIL_set_3D_sample_file(H3DSAMPLE s, const void* wav) { return AIL_set_sample_file(s, wav, 0); }
void AIL_start_3D_sample(H3DSAMPLE s) { AIL_start_sample(s); }
void AIL_stop_3D_sample(H3DSAMPLE s) { AIL_stop_sample(s); }
void AIL_resume_3D_sample(H3DSAMPLE s) { AIL_resume_sample(s); }
void AIL_set_3D_sample_volume(H3DSAMPLE s, F32 v) { if (s) { std::lock_guard<std::mutex> g(g_lock); s->volume = v; } }
void AIL_set_3D_sample_distances(H3DSAMPLE s, F32 a, F32 b) { if (s) { std::lock_guard<std::mutex> g(g_lock); s->minDist = a; s->maxDist = b; } }
void AIL_set_3D_sample_occlusion(H3DSAMPLE s, F32 o) { if (s) s->occlusion = o; }
void AIL_set_3D_sample_playback_rate(H3DSAMPLE s, S32 r) { AIL_set_sample_playback_rate(s, r); }
S32 AIL_3D_sample_playback_rate(H3DSAMPLE s) { return AIL_sample_playback_rate(s); }
void AIL_set_3D_user_data(H3DSAMPLE s, U32 i, intptr_t v) { AIL_set_sample_user_data(s, i, v); }
intptr_t AIL_3D_user_data(H3DSAMPLE s, U32 i) { return AIL_sample_user_data(s, i); }
AIL3DSAMPLECB AIL_register_3D_EOS_callback(H3DSAMPLE s, AIL3DSAMPLECB cb) { if (!s) return nullptr; AIL3DSAMPLECB o = s->eos3D; s->eos3D = cb; return o; }

// ---- streams --------------------------------------------------------------------------
HSTREAM AIL_open_stream(HDIGDRIVER, const char* file, S32) {
  deliverCallbacks();
  GzhDecoder* d = gzh_open_decoder(file, g_io);
  if (!d) return nullptr;
  GzhStream* s = new GzhStream; s->dec = d;
  std::lock_guard<std::mutex> g(g_lock); g_streams.push_back(s);
  return s;
}
void AIL_close_stream(HSTREAM s) {
  if (!s) return;
  { std::lock_guard<std::mutex> g(g_lock);
    for (size_t i = 0; i < g_streams.size(); ++i) if (g_streams[i] == s) { g_streams.erase(g_streams.begin() + i); break; }
    for (size_t i = 0; i < g_doneStreams.size(); ++i) if (g_doneStreams[i] == s) { g_doneStreams.erase(g_doneStreams.begin() + i); --i; } }
  delete s->dec; delete s;
}
void AIL_start_stream(HSTREAM s) { if (!s) return; std::lock_guard<std::mutex> g(g_lock); s->playing = true; s->paused = false; }
void AIL_pause_stream(HSTREAM s, S32 on) { if (!s) return; std::lock_guard<std::mutex> g(g_lock); s->paused = on != 0; }
void AIL_set_stream_loop_count(HSTREAM s, S32 c) { if (s) { std::lock_guard<std::mutex> g(g_lock); s->loops = c; } }
S32 AIL_stream_loop_count(HSTREAM s) { return s ? s->loops : 0; }
void AIL_set_stream_volume_pan(HSTREAM s, F32 v, F32 p) { if (s) { std::lock_guard<std::mutex> g(g_lock); s->volume = v; s->pan = p; } }
void AIL_stream_volume_pan(HSTREAM s, F32* v, F32* p) { if (!s) return; if (v) *v = s->volume; if (p) *p = s->pan; }
void AIL_stream_ms_position(HSTREAM s, S32* total, S32* current) {
  if (!s) return;
  if (total) *total = (S32)s->dec->lengthMs();
  if (current) *current = (S32)(s->playedFrames * 1000 / (uint64_t)(s->dec->rate() ? s->dec->rate() : 1));
}
AILSTREAMCB AIL_register_stream_callback(HSTREAM s, AILSTREAMCB cb) { if (!s) return nullptr; AILSTREAMCB o = s->eos; s->eos = cb; return o; }

// ---- "quick" playback -------------------------------------------------------------------------
HAUDIO AIL_quick_load_and_play(const char* file, U32 loopCount, S32) {
  HSTREAM s = AIL_open_stream(nullptr, file, 0);
  if (!s) return nullptr;
  s->quick = true; AIL_set_stream_loop_count(s, (S32)loopCount); AIL_start_stream(s);
  return s;
}
void AIL_quick_set_volume(HAUDIO a, F32 v, F32 p) { AIL_set_stream_volume_pan(a, v, p); }
void AIL_quick_unload(HAUDIO a) { AIL_close_stream(a); }
