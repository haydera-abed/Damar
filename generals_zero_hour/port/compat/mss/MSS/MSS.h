// GZH_PORT: a sound back end that answers the calls MilesAudioManager.cpp makes, so the
// game's own audio logic (priorities, limits, 3D placement, music, speech) runs
// unchanged. Written for the port from those call sites; it is not the Miles SDK and
// declares only what the game uses. Implementation: mss_sdl.cpp (SDL2 audio + own mixer).
#pragma once
#include <stdint.h>
#include <stddef.h>

typedef uint32_t U32;
typedef int32_t  S32;
typedef float    F32;
typedef uintptr_t MSS_FILE_HANDLE;   // the game stores a File* here (was U32 on Windows)
#define AILCALLBACK

struct GzhVoice;     // a 2D or 3D sample
struct GzhStream;    // a decoded-while-playing file (music, speech)
typedef GzhVoice*  HSAMPLE;
typedef GzhVoice*  H3DSAMPLE;
typedef GzhStream* HSTREAM;
typedef GzhStream* HAUDIO;           // "quick" playback is a stream
typedef void*      HDIGDRIVER;
typedef void*      H3DPOBJECT;       // the listener
typedef uintptr_t  HPROVIDER;
typedef S32        HPROENUM;
#define HPROENUM_FIRST 0

// WAVE format tags (from the WAV file format)
#define WAVE_FORMAT_PCM       1
#define WAVE_FORMAT_IMA_ADPCM 0x0011

// What the game reads from AIL_WAV_info; the rest describes the PCM/ADPCM payload.
struct AILSOUNDINFO {
  S32 format;            // WAVE_FORMAT_*
  const void* data_ptr;  // first byte of the sample data
  U32 data_len;          // bytes of sample data
  U32 rate;              // samples per second
  S32 bits;              // bits per sample (4 for IMA ADPCM)
  S32 channels;
  U32 samples;           // sample frames
  U32 block_size;        // ADPCM block alignment
  const void* initial_ptr;  // the whole file
};

// Speaker layouts (values only need to be distinct).
enum { AIL_3D_2_SPEAKER = 0, AIL_3D_HEADPHONE = 1, AIL_3D_SURROUND = 2, AIL_3D_4_SPEAKER = 3,
       AIL_3D_51_SPEAKER = 4, AIL_3D_71_SPEAKER = 5 };
enum { DP_FILTER = 0 };

typedef void (*AILSAMPLECB)(HSAMPLE);
typedef void (*AIL3DSAMPLECB)(H3DSAMPLE);
typedef void (*AILSTREAMCB)(HSTREAM);
typedef U32 (*AIL_file_open_callback)(const char* name, MSS_FILE_HANDLE* handle);
typedef void (*AIL_file_close_callback)(MSS_FILE_HANDLE handle);
typedef S32 (*AIL_file_seek_callback)(MSS_FILE_HANDLE handle, S32 offset, U32 type);
typedef U32 (*AIL_file_read_callback)(MSS_FILE_HANDLE handle, void* buffer, U32 bytes);

// ---- start-up / devices -------------------------------------------------------------
S32  AIL_startup(void);
void AIL_shutdown(void);
void AIL_set_redist_directory(const char* dir);
S32  AIL_quick_startup(S32 useDigital, S32 useMidi, U32 outputRate, S32 outputBits, S32 outputChannels);
void AIL_quick_handles(HDIGDRIVER* digital, void* midi, void* dls);
void AIL_MSS_version(char* buffer, U32 size);
S32  AIL_get_timer_highest_delay(void);
S32  AIL_get_DirectSound_info(void* sample, void** directSound, void** buffer);
void AIL_set_file_callbacks(AIL_file_open_callback open, AIL_file_close_callback close,
                            AIL_file_seek_callback seek, AIL_file_read_callback read);
void AIL_mem_free_lock(void* p);

// ---- WAV helpers ----------------------------------------------------------------------
S32  AIL_WAV_info(const void* wavFile, AILSOUNDINFO* info);
// Converts IMA ADPCM to a complete 16-bit PCM WAV image (free with AIL_mem_free_lock).
S32  AIL_decompress_ADPCM(const AILSOUNDINFO* info, void** outWav, U32* outSize);

// ---- 2D samples -----------------------------------------------------------------------
HSAMPLE AIL_allocate_sample_handle(HDIGDRIVER driver);
void AIL_release_sample_handle(HSAMPLE s);
void AIL_init_sample(HSAMPLE s);
S32  AIL_set_sample_file(HSAMPLE s, const void* wavFile, S32 block);
void AIL_start_sample(HSAMPLE s);
void AIL_stop_sample(HSAMPLE s);
void AIL_resume_sample(HSAMPLE s);
void AIL_set_sample_volume_pan(HSAMPLE s, F32 volume, F32 pan);
void AIL_sample_volume_pan(HSAMPLE s, F32* volume, F32* pan);
void AIL_set_sample_playback_rate(HSAMPLE s, S32 rate);
S32  AIL_sample_playback_rate(HSAMPLE s);
void AIL_set_sample_user_data(HSAMPLE s, U32 index, intptr_t value);
intptr_t AIL_sample_user_data(HSAMPLE s, U32 index);
AILSAMPLECB AIL_register_EOS_callback(HSAMPLE s, AILSAMPLECB cb);
void AIL_set_sample_processor(HSAMPLE s, S32 stage, HPROVIDER provider);
void AIL_set_filter_sample_preference(HSAMPLE s, const char* name, const void* value);

// ---- 3D samples -------------------------------------------------------------------------
S32  AIL_enumerate_3D_providers(HPROENUM* next, HPROVIDER* provider, char** name);
S32  AIL_open_3D_provider(HPROVIDER provider);           // 0 = success
void AIL_close_3D_provider(HPROVIDER provider);
void AIL_set_3D_speaker_type(HPROVIDER provider, S32 type);
S32  AIL_enumerate_filters(HPROENUM* next, HPROVIDER* provider, char** name);
H3DPOBJECT AIL_open_3D_listener(HPROVIDER provider);
void AIL_close_3D_listener(H3DPOBJECT listener);
void AIL_set_3D_position(void* object, F32 x, F32 y, F32 z);   // listener or 3D sample
void AIL_set_3D_orientation(void* object, F32 fx, F32 fy, F32 fz, F32 ux, F32 uy, F32 uz);
H3DSAMPLE AIL_allocate_3D_sample_handle(HPROVIDER provider);
void AIL_release_3D_sample_handle(H3DSAMPLE s);
S32  AIL_set_3D_sample_file(H3DSAMPLE s, const void* wavFile);
void AIL_start_3D_sample(H3DSAMPLE s);
void AIL_stop_3D_sample(H3DSAMPLE s);
void AIL_resume_3D_sample(H3DSAMPLE s);
void AIL_set_3D_sample_volume(H3DSAMPLE s, F32 volume);
// The game passes its global min and max ranges; the smaller is used as the full-volume
// radius and the larger as the distance where the sound fades out.
void AIL_set_3D_sample_distances(H3DSAMPLE s, F32 range0, F32 range1);
void AIL_set_3D_sample_occlusion(H3DSAMPLE s, F32 occlusion);
void AIL_set_3D_sample_playback_rate(H3DSAMPLE s, S32 rate);
S32  AIL_3D_sample_playback_rate(H3DSAMPLE s);
void AIL_set_3D_user_data(H3DSAMPLE s, U32 index, intptr_t value);
intptr_t AIL_3D_user_data(H3DSAMPLE s, U32 index);
AIL3DSAMPLECB AIL_register_3D_EOS_callback(H3DSAMPLE s, AIL3DSAMPLECB cb);

// ---- streams --------------------------------------------------------------------------
HSTREAM AIL_open_stream(HDIGDRIVER driver, const char* file, S32 memory);
void AIL_close_stream(HSTREAM s);
void AIL_start_stream(HSTREAM s);
void AIL_pause_stream(HSTREAM s, S32 onOff);
void AIL_set_stream_loop_count(HSTREAM s, S32 count);
S32  AIL_stream_loop_count(HSTREAM s);
void AIL_set_stream_volume_pan(HSTREAM s, F32 volume, F32 pan);
void AIL_stream_volume_pan(HSTREAM s, F32* volume, F32* pan);
void AIL_stream_ms_position(HSTREAM s, S32* totalMs, S32* currentMs);
AILSTREAMCB AIL_register_stream_callback(HSTREAM s, AILSTREAMCB cb);

// ---- "quick" one-shot playback ------------------------------------------------------------
HAUDIO AIL_quick_load_and_play(const char* file, U32 loopCount, S32 waitForCompletion);
void AIL_quick_set_volume(HAUDIO a, F32 volume, F32 pan);
void AIL_quick_unload(HAUDIO a);
