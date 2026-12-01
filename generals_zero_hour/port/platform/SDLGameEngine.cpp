// GZH_PORT: SDL game engine. Same subsystems as Win32GameEngine except where the
// Windows implementation depends on SDKs that are not part of the release:
// audio plays through compat/mss instead of Miles, and there is no web browser.
#include "PreRTS.h"
#include "SDLGameEngine.h"
#include "SDLPlatform.h"
#include "NullAudioManager.h"
#include "MilesAudioDevice/MilesAudioManager.h"

#include "Common/GameLOD.h"
#include "GameLogic/GameLogic.h"
#include "GameNetwork/LANAPICallbacks.h"
#include "GameNetwork/NetworkInterface.h"
#include "W3DDevice/Common/W3DFunctionLexicon.h"
#include "W3DDevice/Common/W3DModuleFactory.h"
#include "W3DDevice/Common/W3DRadar.h"
#include "W3DDevice/Common/W3DThingFactory.h"
#include "W3DDevice/GameClient/W3DGameClient.h"
#include "W3DDevice/GameClient/W3DParticleSys.h"
#include "W3DDevice/GameLogic/W3DGameLogic.h"
#include "Win32Device/Common/Win32BIGFileSystem.h"
#include "Win32Device/Common/Win32LocalFileSystem.h"

SDLGameEngine::SDLGameEngine() {}
SDLGameEngine::~SDLGameEngine() {}
void SDLGameEngine::init(void) { GameEngine::init(); }
void SDLGameEngine::reset(void) { GameEngine::reset(); }

extern DWORD TheMessageTime;   // defined in sdl_main.cpp

static void setEngineActive(bool active)
{
	if (TheGameEngine) TheGameEngine->setIsActive(active);
}

void SDLGameEngine::update(void)
{
	GameEngine::update();
	// While the window is in the background (minimised, or the Android app is
	// paused), idle instead of simulating, unless a network game must keep up.
	while (!isActive() && !getQuitting()) {
		if (TheGameLogic && (TheGameLogic->isInInternetGame() || TheGameLogic->isInLanGame())) break;
		if (SDLPlatform::isHeadless()) break;
		Sleep(5);
		serviceWindowsOS();
		if (TheLAN) TheLAN->setIsActive(isActive());
	}
	serviceWindowsOS();
}

void SDLGameEngine::serviceWindowsOS(void)
{
	TheMessageTime = timeGetTime();
	if (!SDLPlatform::pumpEvents(setEngineActive)) setQuitting(TRUE);
	TheMessageTime = 0;
}

GameLogic* SDLGameEngine::createGameLogic(void) { return NEW W3DGameLogic; }
GameClient* SDLGameEngine::createGameClient(void) { return NEW W3DGameClient; }
ModuleFactory* SDLGameEngine::createModuleFactory(void) { return NEW W3DModuleFactory; }
ThingFactory* SDLGameEngine::createThingFactory(void) { return NEW W3DThingFactory; }
FunctionLexicon* SDLGameEngine::createFunctionLexicon(void) { return NEW W3DFunctionLexicon; }
LocalFileSystem* SDLGameEngine::createLocalFileSystem(void) { return NEW Win32LocalFileSystem; }
ArchiveFileSystem* SDLGameEngine::createArchiveFileSystem(void) { return NEW Win32BIGFileSystem; }
NetworkInterface* SDLGameEngine::createNetwork(void) { return NetworkInterface::createNetwork(); }
Radar* SDLGameEngine::createRadar(void) { return NEW W3DRadar; }
WebBrowser* SDLGameEngine::createWebBrowser(void) { return NULL; }
// The game's own audio manager, playing through compat/mss (SDL mixer). Set GZH_SILENT=1
// to use the silent manager instead.
AudioManager* SDLGameEngine::createAudioManager(void)
{
	if (getenv("GZH_SILENT")) return NEW NullAudioManager;
	return NEW MilesAudioManager;
}
ParticleSystemManager* SDLGameEngine::createParticleSystemManager(void) { return NEW W3DParticleSystemManager; }

GameEngine* CreateGameEngine(void)
{
	SDLGameEngine* engine = NEW SDLGameEngine;
	engine->setIsActive(true);
	return engine;
}
