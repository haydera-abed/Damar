// GZH_PORT: globals the engine reads from the platform layer (on Windows they are
// defined in Main/WinMain.cpp). Kept apart from main() so tools and tests can link
// the platform library with their own entry point.
#include "PreRTS.h"

HINSTANCE ApplicationHInstance = NULL;
HWND ApplicationHWnd = NULL;        // holds the SDL_Window*
Bool ApplicationIsWindowed = true;
DWORD TheMessageTime = 0;
Bool DontShowMainMenu = FALSE;
// Localised text files, relative to the game directory.
const Char* g_strFile = "data/Generals.str";
const Char* g_csfFile = "data/%s/Generals.csf";

