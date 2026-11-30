// GZH_PORT: GameEngine for SDL platforms (the counterpart of Win32GameEngine).
#pragma once
#include "Common/GameEngine.h"

class SDLGameEngine : public GameEngine
{
public:
	SDLGameEngine();
	virtual ~SDLGameEngine();
	virtual void init(void);
	virtual void reset(void);
	virtual void update(void);
	virtual void serviceWindowsOS(void);

protected:
	virtual GameLogic* createGameLogic(void);
	virtual GameClient* createGameClient(void);
	virtual ModuleFactory* createModuleFactory(void);
	virtual ThingFactory* createThingFactory(void);
	virtual FunctionLexicon* createFunctionLexicon(void);
	virtual LocalFileSystem* createLocalFileSystem(void);
	virtual ArchiveFileSystem* createArchiveFileSystem(void);
	virtual NetworkInterface* createNetwork(void);
	virtual Radar* createRadar(void);
	virtual WebBrowser* createWebBrowser(void);
	virtual AudioManager* createAudioManager(void);
	virtual ParticleSystemManager* createParticleSystemManager(void);
};
