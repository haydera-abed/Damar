// GZH_PORT: thin SDL2 platform services shared by the entry point and the engine.
#pragma once

struct SDL_Window;

namespace SDLPlatform {
	// Creates the window (or, headless, uses SDL's dummy video driver).
	bool init(bool headless);
	void shutdown();
	SDL_Window* window();
	bool isHeadless();
	// Drains pending SDL events. Returns false once the user asked to quit.
	// Window focus changes are reported through setActive().
	bool pumpEvents(void (*setActive)(bool active));
}
