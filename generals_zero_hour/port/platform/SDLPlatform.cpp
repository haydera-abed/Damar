#include "SDLPlatform.h"
#include <SDL.h>

namespace SDLInput { void queueEvent(const SDL_Event& e); }

namespace {
SDL_Window* s_window = nullptr;
bool s_headless = false;
}

namespace SDLPlatform {

bool init(bool headless)
{
	s_headless = headless;
	if (headless) SDL_SetHint(SDL_HINT_VIDEODRIVER, "dummy");
	if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_EVENTS | SDL_INIT_TIMER) != 0) {
		SDL_Log("SDL_Init failed: %s", SDL_GetError());
		return false;
	}
	Uint32 flags = SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI;
#ifdef __ANDROID__
	flags |= SDL_WINDOW_FULLSCREEN;
#endif
	if (headless) flags = SDL_WINDOW_HIDDEN;
	s_window = SDL_CreateWindow("Command & Conquer Generals Zero Hour", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
	                            800, 600, flags);
	if (!s_window) {
		SDL_Log("SDL_CreateWindow failed: %s", SDL_GetError());
		SDL_Quit();
		return false;
	}
	return true;
}

void shutdown()
{
	if (s_window) SDL_DestroyWindow(s_window);
	s_window = nullptr;
	SDL_Quit();
}

SDL_Window* window() { return s_window; }
bool isHeadless() { return s_headless; }

bool pumpEvents(void (*setActive)(bool))
{
	bool keepRunning = true;
	SDL_Event e;
	while (SDL_PollEvent(&e)) {
		switch (e.type) {
		case SDL_QUIT:
			keepRunning = false;
			break;
		case SDL_WINDOWEVENT:
			if (setActive && e.window.event == SDL_WINDOWEVENT_FOCUS_GAINED) setActive(true);
			if (setActive && e.window.event == SDL_WINDOWEVENT_FOCUS_LOST) setActive(false);
			break;
		case SDL_APP_WILLENTERBACKGROUND:   // Android: app sent to background
			if (setActive) setActive(false);
			break;
		case SDL_APP_DIDENTERFOREGROUND:
			if (setActive) setActive(true);
			break;
		case SDL_KEYDOWN: case SDL_KEYUP:
		case SDL_MOUSEMOTION: case SDL_MOUSEBUTTONDOWN: case SDL_MOUSEBUTTONUP: case SDL_MOUSEWHEEL:
			SDLInput::queueEvent(e);
			break;
		default:
			break;
		}
	}
	return keepRunning;
}

} // namespace SDLPlatform
