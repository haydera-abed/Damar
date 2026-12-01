// GZH_PORT: MP3 decoding for streamed music and speech, using minimp3 (CC0,
// port/external/minimp3 git submodule). The file is read once through the game's file
// system and decoded on demand while it plays.
#include "mss_decoders.h"
#include <SDL.h>
#include <vector>
#define MINIMP3_IMPLEMENTATION
#include "minimp3_ex.h"

namespace {
class Mp3Decoder : public GzhDecoder {
public:
  explicit Mp3Decoder(std::vector<uint8_t>&& file) : m_file(std::move(file)) {
    m_ok = mp3dec_ex_open_buf(&m_dec, m_file.data(), m_file.size(), MP3D_SEEK_TO_SAMPLE) == 0 &&
           m_dec.info.channels > 0 && m_dec.info.hz > 0;
  }
  ~Mp3Decoder() override { mp3dec_ex_close(&m_dec); }
  bool ok() const { return m_ok; }
  int channels() const override { return m_dec.info.channels; }
  int rate() const override { return m_dec.info.hz; }
  int read(int16_t* out, int maxFrames) override {
    size_t got = mp3dec_ex_read(&m_dec, out, (size_t)maxFrames * channels());
    return (int)(got / channels());
  }
  void rewind() override { mp3dec_ex_seek(&m_dec, 0); }
  uint32_t lengthMs() const override {
    return (uint32_t)(m_dec.samples / (uint64_t)channels() * 1000 / (uint64_t)rate());
  }
private:
  std::vector<uint8_t> m_file;   // must outlive m_dec (decoded in place)
  mp3dec_ex_t m_dec = {};
  bool m_ok = false;
};
} // namespace

GzhDecoder* gzh_mp3_decoder(std::vector<uint8_t>&& file) {
  Mp3Decoder* d = new Mp3Decoder(std::move(file));
  if (d->ok()) return d;
  delete d;
  SDL_Log("[gzh] audio: not a WAV or MP3 file");
  return nullptr;
}
