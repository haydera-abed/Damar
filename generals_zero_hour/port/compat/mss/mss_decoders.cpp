// GZH_PORT: WAV (PCM, IMA ADPCM) decoding for the SDL sound back end. Written for the
// port from the public RIFF/WAVE and IMA ADPCM format descriptions.
#include "mss_decoders.h"
#include <SDL.h>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {
inline uint16_t rd16(const uint8_t* p) { return (uint16_t)(p[0] | (p[1] << 8)); }
inline uint32_t rd32(const uint8_t* p) { return (uint32_t)(p[0] | (p[1] << 8) | (p[2] << 16) | ((uint32_t)p[3] << 24)); }
inline void wr16(uint8_t* p, uint16_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
inline void wr32(uint8_t* p, uint32_t v) { for (int i = 0; i < 4; ++i) p[i] = (uint8_t)(v >> (8 * i)); }

// IMA ADPCM tables (from the IMA/DVI ADPCM specification)
const int kIndexTable[16] = { -1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8 };
const int kStepTable[89] = {
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
  107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
  876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428,
  4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350,
  22385, 24623, 27086, 29794, 32767 };

struct ImaState { int pred, index; };
inline int16_t imaNibble(ImaState& s, int n) {
  int step = kStepTable[s.index];
  int diff = step >> 3;
  if (n & 1) diff += step >> 2;
  if (n & 2) diff += step >> 1;
  if (n & 4) diff += step;
  s.pred += (n & 8) ? -diff : diff;
  if (s.pred > 32767) s.pred = 32767; else if (s.pred < -32768) s.pred = -32768;
  s.index += kIndexTable[n & 15];
  if (s.index < 0) s.index = 0; else if (s.index > 88) s.index = 88;
  return (int16_t)s.pred;
}

// Decodes one IMA block; returns frames written.
int decodeImaBlock(const uint8_t* blk, size_t blkLen, int ch, int16_t* out, int maxFrames) {
  if (blkLen < (size_t)(4 * ch)) return 0;
  ImaState st[2];
  for (int c = 0; c < ch; ++c) {
    st[c].pred = (int16_t)rd16(blk + 4 * c);
    st[c].index = blk[4 * c + 2] > 88 ? 88 : blk[4 * c + 2];
    out[c] = (int16_t)st[c].pred;
  }
  int frames = 1;
  const uint8_t* p = blk + 4 * ch;
  const uint8_t* end = blk + blkLen;
  // data comes in groups of 4 bytes (8 samples) per channel, channels interleaved
  while (p + 4 * ch <= end && frames + 8 <= maxFrames) {
    for (int c = 0; c < ch; ++c) {
      for (int i = 0; i < 4; ++i) {
        uint8_t b = p[c * 4 + i];
        out[(frames + i * 2) * ch + c] = imaNibble(st[c], b & 15);
        out[(frames + i * 2 + 1) * ch + c] = imaNibble(st[c], b >> 4);
      }
    }
    p += 4 * ch; frames += 8;
  }
  return frames;
}
} // namespace

bool gzh_parse_wav(const void* wav, AILSOUNDINFO* info) {
  const uint8_t* p = (const uint8_t*)wav;
  if (!p || memcmp(p, "RIFF", 4) || memcmp(p + 8, "WAVE", 4)) return false;
  uint32_t riffLen = rd32(p + 4);
  const uint8_t* end = p + 8 + riffLen;
  const uint8_t* q = p + 12;
  memset(info, 0, sizeof(*info));
  info->initial_ptr = wav;
  bool haveFmt = false, haveData = false;
  while (q + 8 <= end) {
    uint32_t len = rd32(q + 4);
    if (!memcmp(q, "fmt ", 4) && len >= 16) {
      info->format = rd16(q + 8); info->channels = rd16(q + 10); info->rate = rd32(q + 12);
      info->block_size = rd16(q + 20); info->bits = rd16(q + 22); haveFmt = true;
    } else if (!memcmp(q, "data", 4)) {
      info->data_ptr = q + 8; info->data_len = len; haveData = true;
    }
    q += 8 + len + (len & 1);
  }
  if (!haveFmt || !haveData || info->channels < 1 || info->channels > 2) return false;
  if (info->format == WAVE_FORMAT_PCM && info->bits) info->samples = info->data_len / (info->channels * (info->bits / 8));
  else if (info->format == WAVE_FORMAT_IMA_ADPCM && info->block_size > (U32)(4 * info->channels)) {
    U32 perBlock = (info->block_size - 4 * info->channels) * 8 / (4 * info->channels) + 1;
    info->samples = (info->data_len / info->block_size) * perBlock;
  }
  return true;
}

bool gzh_decode_ima_adpcm_to_wav(const AILSOUNDINFO* info, void** outWav, U32* outSize) {
  if (!info || info->format != WAVE_FORMAT_IMA_ADPCM || !info->block_size) return false;
  int ch = info->channels;
  U32 perBlock = (info->block_size - 4 * ch) * 8 / (4 * ch) + 1;
  U32 blocks = (info->data_len + info->block_size - 1) / info->block_size;
  std::vector<int16_t> pcm((size_t)blocks * perBlock * ch);
  size_t frames = 0;
  const uint8_t* d = (const uint8_t*)info->data_ptr;
  for (U32 b = 0; b < blocks; ++b) {
    size_t off = (size_t)b * info->block_size;
    size_t len = info->data_len - off < info->block_size ? info->data_len - off : info->block_size;
    frames += decodeImaBlock(d + off, len, ch, &pcm[frames * ch], (int)perBlock);
  }
  uint32_t dataBytes = (uint32_t)(frames * ch * 2);
  uint8_t* w = (uint8_t*)malloc(44 + dataBytes);
  if (!w) return false;
  memcpy(w, "RIFF", 4); wr32(w + 4, 36 + dataBytes); memcpy(w + 8, "WAVEfmt ", 8); wr32(w + 16, 16);
  wr16(w + 20, WAVE_FORMAT_PCM); wr16(w + 22, (uint16_t)ch); wr32(w + 24, info->rate);
  wr32(w + 28, info->rate * ch * 2); wr16(w + 32, (uint16_t)(ch * 2)); wr16(w + 34, 16);
  memcpy(w + 36, "data", 4); wr32(w + 40, dataBytes);
  memcpy(w + 44, pcm.data(), dataBytes);
  *outWav = w; *outSize = 44 + dataBytes;
  return true;
}

namespace {
// Whole file read through the game's file system, then decoded to PCM in memory
// (WAV files used as streams are small enough).
class WavDecoder : public GzhDecoder {
public:
  explicit WavDecoder(std::vector<uint8_t>&& file) : m_file(std::move(file)) {
    AILSOUNDINFO info;
    if (!gzh_parse_wav(m_file.data(), &info)) return;
    if (info.format == WAVE_FORMAT_IMA_ADPCM) {
      void* w; U32 n;
      if (!gzh_decode_ima_adpcm_to_wav(&info, &w, &n)) return;
      m_file.assign((uint8_t*)w, (uint8_t*)w + n); free(w);
      if (!gzh_parse_wav(m_file.data(), &info)) return;
    }
    if (info.format != WAVE_FORMAT_PCM || (info.bits != 16 && info.bits != 8)) return;
    m_ch = info.channels; m_rate = (int)info.rate;
    size_t n = info.data_len / (info.bits / 8);
    m_pcm.resize(n);
    if (info.bits == 16) memcpy(m_pcm.data(), info.data_ptr, n * 2);
    else for (size_t i = 0; i < n; ++i) m_pcm[i] = (int16_t)((((const uint8_t*)info.data_ptr)[i] - 128) << 8);
    m_ok = true;
  }
  bool ok() const { return m_ok; }
  int channels() const override { return m_ch; }
  int rate() const override { return m_rate; }
  int read(int16_t* out, int maxFrames) override {
    size_t total = m_pcm.size() / m_ch;
    int n = (int)((total - m_pos) < (size_t)maxFrames ? (total - m_pos) : (size_t)maxFrames);
    memcpy(out, &m_pcm[m_pos * m_ch], (size_t)n * m_ch * 2);
    m_pos += n; return n;
  }
  void rewind() override { m_pos = 0; }
  uint32_t lengthMs() const override { return m_rate ? (uint32_t)((uint64_t)(m_pcm.size() / m_ch) * 1000 / m_rate) : 0; }
private:
  std::vector<uint8_t> m_file;
  std::vector<int16_t> m_pcm;
  int m_ch = 1, m_rate = 22050;
  size_t m_pos = 0;
  bool m_ok = false;
};

std::vector<uint8_t> readAll(const char* file, const GzhFileIO& io) {
  std::vector<uint8_t> data;
  MSS_FILE_HANDLE h = 0;
  if (!io.open || !io.open(file, &h) || !h) return data;
  uint8_t buf[65536];
  for (;;) { U32 n = io.read(h, buf, sizeof buf); if (!n || n == (U32)-1) break; data.insert(data.end(), buf, buf + n); }
  io.close(h);
  return data;
}
} // namespace

GzhDecoder* gzh_mp3_decoder(std::vector<uint8_t>&& file);   // mss_mp3.cpp

GzhDecoder* gzh_open_decoder(const char* file, const GzhFileIO& io) {
  std::vector<uint8_t> data = readAll(file, io);
  if (data.size() < 12) { SDL_Log("[gzh] audio: cannot open '%s'", file ? file : ""); return nullptr; }
  if (!memcmp(data.data(), "RIFF", 4)) {
    WavDecoder* d = new WavDecoder(std::move(data));
    if (d->ok()) return d;
    delete d; SDL_Log("[gzh] audio: unsupported WAV '%s'", file); return nullptr;
  }
  return gzh_mp3_decoder(std::move(data));
}
