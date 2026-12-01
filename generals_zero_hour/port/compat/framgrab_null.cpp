// GZH_PORT: FrameGrabClass (in-engine movie capture to AVI) without Video for Windows.
// Capture is not supported on this platform; the object only provides a frame buffer
// so callers that write into it keep working. Written for the port.
#ifndef _WIN32
#include "framgrab.h"
#include <cstdlib>
#include <cstdio>

FrameGrabClass::FrameGrabClass(const char* filename, MODE mode, int width, int height, int, float framerate)
	: Filename(filename), FrameRate(framerate), Mode(mode), Counter(0), AVIFile(NULL), Bitmap(NULL), Stream(NULL)
{
	Bitmap = (long*)calloc((size_t)width * height, sizeof(long));
	fprintf(stderr, "[gzh] movie capture is not supported on this platform\n");
}
FrameGrabClass::~FrameGrabClass() { free(Bitmap); }
void FrameGrabClass::ConvertGrab(void*) { ++Counter; }
void FrameGrabClass::Grab(void*) { ++Counter; }
void FrameGrabClass::GrabAVI(void*) {}
void FrameGrabClass::GrabRawFrame(void*) {}
void FrameGrabClass::CleanupAVI() {}
void FrameGrabClass::ConvertFrame(void*) {}
#endif
