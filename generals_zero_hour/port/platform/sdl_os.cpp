// GZH_PORT: OS services the engine asks the device layer for (Win32OSDisplay.cpp,
// Win32CDManager.cpp on Windows).
#include "PreRTS.h"
#include "Common/CDManager.h"
#include "Common/OSDisplay.h"
#include "GameClient/GameText.h"
#include "SDLPlatform.h"
#include <SDL.h>

// Message box with OK or OK/Cancel. Title and message are string-table labels when
// the text system is up, plain text otherwise.
OSDisplayButtonType OSDisplayWarningBox(AsciiString p, AsciiString m, UnsignedInt buttonFlags, UnsignedInt otherFlags)
{
	AsciiString title = p, message = m;
	if (TheGameText) {
		title.translate(TheGameText->fetch(p));
		message.translate(TheGameText->fetch(m));
	}
	SDL_MessageBoxButtonData buttons[2];
	int count = 0;
	buttons[count++] = { SDL_MESSAGEBOX_BUTTON_RETURNKEY_DEFAULT, OSDBT_OK, "OK" };
	if (buttonFlags & OSDBT_CANCEL) buttons[count++] = { SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT, OSDBT_CANCEL, "Cancel" };
	SDL_MessageBoxData box = {};
	box.flags = (otherFlags & OSDOF_EXCLAMATIONICON) ? SDL_MESSAGEBOX_WARNING
	          : (otherFlags & OSDOF_INFORMATIONICON) ? SDL_MESSAGEBOX_INFORMATION : SDL_MESSAGEBOX_ERROR;
	box.window = SDLPlatform::window();
	box.title = title.str();
	box.message = message.str();
	box.numbuttons = count;
	box.buttons = buttons;
	int pressed = OSDBT_OK;
	SDL_Log("%s: %s", title.str(), message.str());
	if (SDLPlatform::isHeadless() || SDL_ShowMessageBox(&box, &pressed) != 0) return OSDBT_OK;
	return (OSDisplayButtonType)pressed;
}

// No optical drives: the game data is installed (Steam/EA App releases need no disc).
namespace {
class SDLCDManager : public CDManager {
public:
	CDDriveInterface* createDrive(void) override { return NULL; }
};
}
CDManagerInterface* CreateCDManager(void) { return NEW SDLCDManager; }
