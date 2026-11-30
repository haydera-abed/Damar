// GZH_PORT: keyboard and mouse devices fed by SDL events (replace Win32Mouse and
// DirectInputKeyboard). SDLPlatform::pumpEvents() hands input events to
// SDLInput::queueEvent(); the engine pulls them through the usual interfaces.
#pragma once
#include "GameClient/Keyboard.h"
#include "GameClient/Mouse.h"

union SDL_Event;

namespace SDLInput {
	// Called from the event pump for keyboard, mouse and touch events.
	void queueEvent(const SDL_Event& e);
}

class SDLKeyboard : public Keyboard
{
public:
	SDLKeyboard();
	virtual ~SDLKeyboard();
	virtual void init(void);
	virtual Bool getCapsState(void);
protected:
	virtual void getKey(KeyboardIO* key);
};

class SDLMouse : public Mouse
{
public:
	SDLMouse();
	virtual ~SDLMouse();
	virtual void init(void);
	virtual void initCursorResources(void);
	virtual void setCursor(MouseCursor cursor);
	virtual void capture(void);
	virtual void releaseCapture(void);
	virtual void setVisibility(Bool visible);
protected:
	virtual UnsignedByte getMouseEvent(MouseIO* result, Bool flush);
};
