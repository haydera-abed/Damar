// GZH_PORT: stand-ins for two WW3D2 services left out off Windows. Written for the port.
//  - AnimatedSoundMgrClass plays sounds embedded in animations through the Miles-based
//    WWAudio library; without it animations simply carry no sounds (the game's own
//    audio system, which drives unit voices and effects, is separate).
//  - DX8WebBrowser embeds Internet Explorer through ActiveX; never opened here.
#ifndef _WIN32
#include "animatedsoundmgr.h"
#include "dx8webbrowser.h"

void AnimatedSoundMgrClass::Initialize(const char*) {}
void AnimatedSoundMgrClass::Shutdown(void) {}
const char* AnimatedSoundMgrClass::Get_Embedded_Sound_Name(HAnimClass*) { return NULL; }
// Returns the frame the caller should remember as "last processed", like the original.
float AnimatedSoundMgrClass::Trigger_Sound(HAnimClass*, float, float new_frame, const Matrix3D&) { return new_frame; }

bool DX8WebBrowser::Initialize(const char*, const char*, const char*, const char*) { return false; }
void DX8WebBrowser::Shutdown(void) {}
void DX8WebBrowser::Update(void) {}
void DX8WebBrowser::Render(int) {}
#endif
