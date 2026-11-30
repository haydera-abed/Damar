// GZH_PORT: silent AudioManager used until an SDL/OpenAL backend replaces the Miles
// one. Keeps all of the engine's audio bookkeeping (events, music names) but plays
// nothing. Written for the port.
#pragma once
#include "Common/GameAudio.h"

class NullAudioManager : public AudioManager
{
public:
	void audioDebugDisplay(DebugDisplayInterface*, void*, FILE* = NULL) override {}
	void stopAudio(AudioAffect) override {}
	void pauseAudio(AudioAffect) override {}
	void resumeAudio(AudioAffect) override {}
	void pauseAmbient(Bool) override {}
	void killAudioEventImmediately(AudioHandle) override {}
	void nextMusicTrack(void) override {}
	void prevMusicTrack(void) override {}
	Bool isMusicPlaying(void) const override { return FALSE; }
	Bool hasMusicTrackCompleted(const AsciiString&, Int) const override { return TRUE; }
	AsciiString getMusicTrackName(void) const override { return AsciiString::TheEmptyString; }
	void openDevice(void) override {}
	void closeDevice(void) override {}
	void* getDevice(void) override { return NULL; }
	void notifyOfAudioCompletion(UnsignedInt, UnsignedInt) override {}
	UnsignedInt getProviderCount(void) const override { return 1; }
	AsciiString getProviderName(UnsignedInt) const override { return AsciiString("Silent"); }
	UnsignedInt getProviderIndex(AsciiString) const override { return 0; }
	void selectProvider(UnsignedInt) override {}
	void unselectProvider(void) override {}
	UnsignedInt getSelectedProvider(void) const override { return 0; }
	void setSpeakerType(UnsignedInt t) override { m_speakerType = t; }
	UnsignedInt getSpeakerType(void) override { return m_speakerType; }
	UnsignedInt getNum2DSamples(void) const override { return 0; }
	UnsignedInt getNum3DSamples(void) const override { return 0; }
	UnsignedInt getNumStreams(void) const override { return 0; }
	Bool doesViolateLimit(AudioEventRTS*) const override { return FALSE; }
	Bool isPlayingLowerPriority(AudioEventRTS*) const override { return FALSE; }
	Bool isPlayingAlready(AudioEventRTS*) const override { return FALSE; }
	Bool isObjectPlayingVoice(UnsignedInt) const override { return FALSE; }
	void adjustVolumeOfPlayingAudio(AsciiString, Real) override {}
	void removePlayingAudio(AsciiString) override {}
	void removeAllDisabledAudio() override {}
	Bool has3DSensitiveStreamsPlaying(void) const override { return FALSE; }
	void* getHandleForBink(void) override { return NULL; }
	void releaseHandleForBink(void) override {}
	void friend_forcePlayAudioEventRTS(const AudioEventRTS*) override {}
	void setPreferredProvider(AsciiString) override {}
	void setPreferredSpeaker(AsciiString) override {}
	Real getFileLengthMS(AsciiString) const override { return 0.0f; }
	void closeAnySamplesUsingFile(const void*) override {}
	void setDeviceListenerPosition(void) override {}
private:
	UnsignedInt m_speakerType = 0;
};
