// GZH_PORT: audio decoders for the SDL sound back end. Written for the port.
#pragma once
#include "MSS/MSS.h"
#include <stdint.h>

struct GzhFileIO {        // the game's file system, registered via AIL_set_file_callbacks
  AIL_file_open_callback open;
  AIL_file_close_callback close;
  AIL_file_seek_callback seek;
  AIL_file_read_callback read;
};

// Decodes a file to interleaved 16-bit PCM in chunks.
class GzhDecoder {
public:
  virtual ~GzhDecoder() {}
  virtual int channels() const = 0;
  virtual int rate() const = 0;
  virtual int read(int16_t* out, int maxFrames) = 0;   // frames read, 0 at the end
  virtual void rewind() = 0;
  virtual uint32_t lengthMs() const = 0;
};

// Parses a RIFF WAVE image in memory.
bool gzh_parse_wav(const void* wav, AILSOUNDINFO* info);
// IMA ADPCM WAV -> malloc'ed 16-bit PCM WAV image.
bool gzh_decode_ima_adpcm_to_wav(const AILSOUNDINFO* info, void** outWav, U32* outSize);
// Opens a streamed file (WAV; MP3 when built with an MP3 decoder) through the game's files.
GzhDecoder* gzh_open_decoder(const char* file, const GzhFileIO& io);
