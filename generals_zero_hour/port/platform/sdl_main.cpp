// GZH_PORT: program entry point on SDL2 platforms (Linux desktop, Android).
// Replaces Main/WinMain.cpp: sets up the window and the globals the engine
// expects from the platform, then hands control to GameMain() as WinMain does.
#include "PreRTS.h"
#include "Common/GameEngine.h"
#include "Common/GameMemory.h"
#include "Common/version.h"
#include "SDLPlatform.h"

#include <SDL.h>
#include <string>
#include <unistd.h>

// ---- globals the engine reads from the platform layer --------------------------
HINSTANCE ApplicationHInstance = NULL;
HWND ApplicationHWnd = NULL;        // holds the SDL_Window*
Bool ApplicationIsWindowed = true;
DWORD TheMessageTime = 0;
Bool DontShowMainMenu = FALSE;
// Localised text files, relative to the game directory.
const Char* g_strFile = "data/Generals.str";
const Char* g_csfFile = "data/%s/Generals.csf";

extern void GameMain(int argc, char* argv[]);

#ifndef GZH_VERSION_MAJOR
#define GZH_VERSION_MAJOR 1
#define GZH_VERSION_MINOR 4
#define GZH_VERSION_BUILDNUM 0
#define GZH_VERSION_LOCALBUILDNUM 0
#endif

static void usage(const char* exe)
{
	SDL_Log("usage: %s [-gamedir <Zero Hour install folder>] [-headless] [game options...]", exe);
}

int main(int argc, char* argv[])
{
	// Options for the platform layer itself; everything else goes to the engine.
	const char* gameDir = SDL_getenv("GZH_GAMEDIR");
	bool headless = SDL_getenv("GZH_HEADLESS") != NULL;
	for (int i = 1; i < argc; ++i) {
		if (!strcmp(argv[i], "-gamedir") && i + 1 < argc) gameDir = argv[++i];
		else if (!strcmp(argv[i], "-headless")) headless = true;
		else if (!strcmp(argv[i], "-help") || !strcmp(argv[i], "--help")) { usage(argv[0]); return 0; }
	}
	// DXVK Native needs to be told which window system it draws into.
	SDL_setenv("DXVK_WSI_DRIVER", "SDL2", 0);
#ifdef __ANDROID__
	// Default game folder on Android: <app external files>/game (copy the .big files there).
	static std::string androidGameDir;
	if (!gameDir) {
		const char* ext = SDL_AndroidGetExternalStoragePath();
		if (ext) { androidGameDir = std::string(ext) + "/game"; gameDir = androidGameDir.c_str(); }
	}
#endif
	if (gameDir && chdir(gameDir) != 0) {
		SDL_Log("cannot enter game directory '%s'", gameDir);
		return 1;
	}

	if (!SDLPlatform::init(headless)) return 1;
	ApplicationHWnd = (HWND)SDLPlatform::window();

	initMemoryManager();
	TheVersion = NEW Version;
	TheVersion->setVersion(GZH_VERSION_MAJOR, GZH_VERSION_MINOR, GZH_VERSION_BUILDNUM, GZH_VERSION_LOCALBUILDNUM,
		AsciiString("gzh-port"), AsciiString("sdl"), AsciiString(__TIME__), AsciiString(__DATE__));

	GameMain(argc, argv);

	delete TheVersion;
	TheVersion = NULL;
	shutdownMemoryManager();
	SDLPlatform::shutdown();
	return 0;
}
