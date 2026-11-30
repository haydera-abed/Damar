// GZH_PORT: SDL keyboard/mouse input. Written for the port.
#include "PreRTS.h"
#include "GameClient/GameClient.h"
#include "GameClient/KeyDefs.h"
#include "SDLInput.h"
#include <SDL.h>
#include <deque>
#include <mutex>

namespace {

// ---- SDL scancode -> DirectInput scan code (the game's internal key ids) ----------
UnsignedByte dikFromScancode(SDL_Scancode sc)
{
	switch (sc) {
	case SDL_SCANCODE_ESCAPE: return DIK_ESCAPE;
	case SDL_SCANCODE_1: return DIK_1; case SDL_SCANCODE_2: return DIK_2; case SDL_SCANCODE_3: return DIK_3;
	case SDL_SCANCODE_4: return DIK_4; case SDL_SCANCODE_5: return DIK_5; case SDL_SCANCODE_6: return DIK_6;
	case SDL_SCANCODE_7: return DIK_7; case SDL_SCANCODE_8: return DIK_8; case SDL_SCANCODE_9: return DIK_9;
	case SDL_SCANCODE_0: return DIK_0;
	case SDL_SCANCODE_MINUS: return DIK_MINUS; case SDL_SCANCODE_EQUALS: return DIK_EQUALS;
	case SDL_SCANCODE_BACKSPACE: return DIK_BACK; case SDL_SCANCODE_TAB: return DIK_TAB;
	case SDL_SCANCODE_Q: return DIK_Q; case SDL_SCANCODE_W: return DIK_W; case SDL_SCANCODE_E: return DIK_E;
	case SDL_SCANCODE_R: return DIK_R; case SDL_SCANCODE_T: return DIK_T; case SDL_SCANCODE_Y: return DIK_Y;
	case SDL_SCANCODE_U: return DIK_U; case SDL_SCANCODE_I: return DIK_I; case SDL_SCANCODE_O: return DIK_O;
	case SDL_SCANCODE_P: return DIK_P;
	case SDL_SCANCODE_LEFTBRACKET: return DIK_LBRACKET; case SDL_SCANCODE_RIGHTBRACKET: return DIK_RBRACKET;
	case SDL_SCANCODE_RETURN: return DIK_RETURN; case SDL_SCANCODE_LCTRL: return DIK_LCONTROL;
	case SDL_SCANCODE_A: return DIK_A; case SDL_SCANCODE_S: return DIK_S; case SDL_SCANCODE_D: return DIK_D;
	case SDL_SCANCODE_F: return DIK_F; case SDL_SCANCODE_G: return DIK_G; case SDL_SCANCODE_H: return DIK_H;
	case SDL_SCANCODE_J: return DIK_J; case SDL_SCANCODE_K: return DIK_K; case SDL_SCANCODE_L: return DIK_L;
	case SDL_SCANCODE_SEMICOLON: return DIK_SEMICOLON; case SDL_SCANCODE_APOSTROPHE: return DIK_APOSTROPHE;
	case SDL_SCANCODE_GRAVE: return DIK_GRAVE; case SDL_SCANCODE_LSHIFT: return DIK_LSHIFT;
	case SDL_SCANCODE_BACKSLASH: return DIK_BACKSLASH;
	case SDL_SCANCODE_Z: return DIK_Z; case SDL_SCANCODE_X: return DIK_X; case SDL_SCANCODE_C: return DIK_C;
	case SDL_SCANCODE_V: return DIK_V; case SDL_SCANCODE_B: return DIK_B; case SDL_SCANCODE_N: return DIK_N;
	case SDL_SCANCODE_M: return DIK_M;
	case SDL_SCANCODE_COMMA: return DIK_COMMA; case SDL_SCANCODE_PERIOD: return DIK_PERIOD;
	case SDL_SCANCODE_SLASH: return DIK_SLASH; case SDL_SCANCODE_RSHIFT: return DIK_RSHIFT;
	case SDL_SCANCODE_KP_MULTIPLY: return DIK_MULTIPLY; case SDL_SCANCODE_LALT: return DIK_LMENU;
	case SDL_SCANCODE_SPACE: return DIK_SPACE; case SDL_SCANCODE_CAPSLOCK: return DIK_CAPITAL;
	case SDL_SCANCODE_F1: return DIK_F1; case SDL_SCANCODE_F2: return DIK_F2; case SDL_SCANCODE_F3: return DIK_F3;
	case SDL_SCANCODE_F4: return DIK_F4; case SDL_SCANCODE_F5: return DIK_F5; case SDL_SCANCODE_F6: return DIK_F6;
	case SDL_SCANCODE_F7: return DIK_F7; case SDL_SCANCODE_F8: return DIK_F8; case SDL_SCANCODE_F9: return DIK_F9;
	case SDL_SCANCODE_F10: return DIK_F10; case SDL_SCANCODE_F11: return DIK_F11; case SDL_SCANCODE_F12: return DIK_F12;
	case SDL_SCANCODE_NUMLOCKCLEAR: return DIK_NUMLOCK; case SDL_SCANCODE_SCROLLLOCK: return DIK_SCROLL;
	case SDL_SCANCODE_KP_7: return DIK_NUMPAD7; case SDL_SCANCODE_KP_8: return DIK_NUMPAD8; case SDL_SCANCODE_KP_9: return DIK_NUMPAD9;
	case SDL_SCANCODE_KP_MINUS: return DIK_SUBTRACT;
	case SDL_SCANCODE_KP_4: return DIK_NUMPAD4; case SDL_SCANCODE_KP_5: return DIK_NUMPAD5; case SDL_SCANCODE_KP_6: return DIK_NUMPAD6;
	case SDL_SCANCODE_KP_PLUS: return DIK_ADD;
	case SDL_SCANCODE_KP_1: return DIK_NUMPAD1; case SDL_SCANCODE_KP_2: return DIK_NUMPAD2; case SDL_SCANCODE_KP_3: return DIK_NUMPAD3;
	case SDL_SCANCODE_KP_0: return DIK_NUMPAD0; case SDL_SCANCODE_KP_PERIOD: return DIK_DECIMAL;
	case SDL_SCANCODE_NONUSBACKSLASH: return DIK_OEM_102;
	case SDL_SCANCODE_KP_ENTER: return DIK_NUMPADENTER; case SDL_SCANCODE_RCTRL: return DIK_RCONTROL;
	case SDL_SCANCODE_KP_DIVIDE: return DIK_DIVIDE; case SDL_SCANCODE_PRINTSCREEN: return DIK_SYSRQ;
	case SDL_SCANCODE_RALT: return DIK_RMENU; case SDL_SCANCODE_PAUSE: return DIK_PAUSE;
	case SDL_SCANCODE_HOME: return DIK_HOME; case SDL_SCANCODE_UP: return DIK_UP; case SDL_SCANCODE_PAGEUP: return DIK_PRIOR;
	case SDL_SCANCODE_LEFT: return DIK_LEFT; case SDL_SCANCODE_RIGHT: return DIK_RIGHT; case SDL_SCANCODE_END: return DIK_END;
	case SDL_SCANCODE_DOWN: return DIK_DOWN; case SDL_SCANCODE_PAGEDOWN: return DIK_NEXT;
	case SDL_SCANCODE_INSERT: return DIK_INSERT; case SDL_SCANCODE_DELETE: return DIK_DELETE;
	case SDL_SCANCODE_LGUI: return DIK_LWIN; case SDL_SCANCODE_RGUI: return DIK_RWIN; case SDL_SCANCODE_APPLICATION: return DIK_APPS;
	case SDL_SCANCODE_AC_BACK: return DIK_ESCAPE;   // Android back button
	default: return KEY_NONE;
	}
}

struct KeyRecord { UnsignedByte key; bool down; bool repeat; };
struct MouseRecord {
	enum Kind { MOVE, BUTTON, WHEEL } kind;
	int x, y;
	int button;      // 0 left, 1 right, 2 middle
	MouseButtonState state;
	int wheel;       // Win32 units: 120 per notch, + = away from the user
	UnsignedInt time;
};

std::mutex s_lock;
std::deque<KeyRecord> s_keys;
std::deque<MouseRecord> s_mouse;
UnsignedInt s_keySequence = 0;

} // namespace

void SDLInput::queueEvent(const SDL_Event& e)
{
	std::lock_guard<std::mutex> g(s_lock);
	switch (e.type) {
	case SDL_KEYDOWN:
	case SDL_KEYUP: {
		UnsignedByte k = dikFromScancode(e.key.keysym.scancode);
		if (k != KEY_NONE) s_keys.push_back({ k, e.type == SDL_KEYDOWN, e.key.repeat != 0 });
		break;
	}
	case SDL_MOUSEMOTION:
		s_mouse.push_back({ MouseRecord::MOVE, e.motion.x, e.motion.y, 0, MBS_Up, 0, e.motion.timestamp });
		break;
	case SDL_MOUSEBUTTONDOWN:
	case SDL_MOUSEBUTTONUP: {
		int b = e.button.button == SDL_BUTTON_LEFT ? 0 : e.button.button == SDL_BUTTON_RIGHT ? 1 : e.button.button == SDL_BUTTON_MIDDLE ? 2 : -1;
		if (b < 0) break;
		MouseButtonState st = e.type == SDL_MOUSEBUTTONUP ? MBS_Up : (e.button.clicks >= 2 ? MBS_DoubleClick : MBS_Down);
		s_mouse.push_back({ MouseRecord::BUTTON, e.button.x, e.button.y, b, st, 0, e.button.timestamp });
		break;
	}
	case SDL_MOUSEWHEEL: {
		int x = 0, y = 0;
		SDL_GetMouseState(&x, &y);
		int notches = e.wheel.direction == SDL_MOUSEWHEEL_FLIPPED ? -e.wheel.y : e.wheel.y;
		if (notches) s_mouse.push_back({ MouseRecord::WHEEL, x, y, 0, MBS_Up, notches * 120, e.wheel.timestamp });
		break;
	}
	default:
		break;   // touch input is translated into mouse events by SDL (SDL_HINT_TOUCH_MOUSE_EVENTS)
	}
}

// ---- keyboard -------------------------------------------------------------------------
SDLKeyboard::SDLKeyboard() {}
SDLKeyboard::~SDLKeyboard() {}
void SDLKeyboard::init(void) { Keyboard::init(); }
Bool SDLKeyboard::getCapsState(void) { return (SDL_GetModState() & KMOD_CAPS) != 0; }

void SDLKeyboard::getKey(KeyboardIO* key)
{
	key->key = KEY_NONE;
	key->status = KeyboardIO::STATUS_UNUSED;
	key->state = KEY_STATE_NONE;
	key->sequence = 0;
	std::lock_guard<std::mutex> g(s_lock);
	// Auto-repeat is produced by the engine itself (see Keyboard::checkKeyRepeat),
	// so OS key repeats are dropped as DirectInput never reported them either.
	while (!s_keys.empty() && s_keys.front().repeat) s_keys.pop_front();
	if (s_keys.empty()) return;
	KeyRecord r = s_keys.front();
	s_keys.pop_front();
	key->key = r.key;
	key->state = r.down ? KEY_STATE_DOWN : KEY_STATE_UP;
	key->sequence = ++s_keySequence;
}

// ---- mouse ----------------------------------------------------------------------------
SDLMouse::SDLMouse() {}
SDLMouse::~SDLMouse() {}
void SDLMouse::init(void) { Mouse::init(); }
void SDLMouse::initCursorResources(void) {}
// Cursor images are drawn by the renderer in the original (W3DMouse); until the
// renderer is ported the system cursor stays visible.
void SDLMouse::setCursor(MouseCursor cursor) { m_currentCursor = cursor; }
void SDLMouse::capture(void) { SDL_CaptureMouse(SDL_TRUE); }
void SDLMouse::releaseCapture(void) { SDL_CaptureMouse(SDL_FALSE); }
void SDLMouse::setVisibility(Bool visible) { Mouse::setVisibility(visible); SDL_ShowCursor(visible ? SDL_ENABLE : SDL_DISABLE); }

UnsignedByte SDLMouse::getMouseEvent(MouseIO* result, Bool flush)
{
	std::lock_guard<std::mutex> g(s_lock);
	if (s_mouse.empty()) return MOUSE_NONE;
	MouseRecord r = s_mouse.front();
	s_mouse.pop_front();
	if (flush) return MOUSE_OK;

	Int frame = TheGameClient ? TheGameClient->getFrame() : 1;
	result->leftState = result->middleState = result->rightState = MBS_Up;
	result->leftFrame = result->middleFrame = result->rightFrame = 0;
	result->wheelPos = 0;
	result->pos.x = r.x;
	result->pos.y = r.y;
	result->time = r.time;
	if (r.kind == MouseRecord::BUTTON) {
		if (r.button == 0) { result->leftState = r.state; result->leftFrame = frame; }
		else if (r.button == 1) { result->rightState = r.state; result->rightFrame = frame; }
		else { result->middleState = r.state; result->middleFrame = frame; }
	} else if (r.kind == MouseRecord::WHEEL) {
		result->wheelPos = r.wheel;
	}
	return MOUSE_OK;
}
