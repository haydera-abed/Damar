// GZH_PORT: offline stand-ins for the game-side GameSpy entry points whose real
// implementations call into the (unreleased) GameSpy SDK and are left out of the
// build. Everything reports "not connected" / "nothing to show"; local play, LAN
// and replays do not go through these.
#include "PreRTS.h"
#include "Common/INI.h"
#include "GameClient/GUICallbacks.h"
#include "GameNetwork/RankPointValue.h"
#include "GameNetwork/GameSpy/BuddyDefs.h"
#include "GameNetwork/GameSpy/BuddyThread.h"
#include "GameNetwork/GameSpy/GameResultsThread.h"
#include "GameNetwork/GameSpy/MainMenuUtils.h"
#include "GameNetwork/GameSpy/PeerDefs.h"
#include "GameNetwork/GameSpy/PeerDefsImplementation.h"
#include "GameNetwork/GameSpy/PeerThread.h"
#include "GameNetwork/GameSpy/PersistentStorageDefs.h"
#include "GameNetwork/GameSpy/PersistentStorageThread.h"
#include "GameNetwork/GameSpy/PingThread.h"

// ---- service singletons: never created, so callers see "no service" ------------
GameSpyPeerMessageQueueInterface* TheGameSpyPeerMessageQueue = NULL;
GameSpyBuddyMessageQueueInterface* TheGameSpyBuddyMessageQueue = NULL;
GameSpyPSMessageQueueInterface* TheGameSpyPSMessageQueue = NULL;
GameResultsInterface* TheGameResultsQueue = NULL;
PingerInterface* ThePinger = NULL;
std::list<PeerResponse> TheLobbyQueuedUTMs;
int isThreadHosting = 0;
int getQR2HostingStatus(void) { return 0; }

GameSpyPeerMessageQueueInterface* GameSpyPeerMessageQueueInterface::createNewMessageQueue(void) { return NULL; }
GameSpyBuddyMessageQueueInterface* GameSpyBuddyMessageQueueInterface::createNewMessageQueue(void) { return NULL; }
GameSpyPSMessageQueueInterface* GameSpyPSMessageQueueInterface::createNewMessageQueue(void) { return NULL; }
GameResultsInterface* GameResultsInterface::createNewGameResultsInterface(void) { return NULL; }
PingerInterface* PingerInterface::createNewPingerInterface(void) { return NULL; }

// ---- persistent player statistics (plain data, kept functional) -----------------
PSPlayerStats::PSPlayerStats(void) { reset(); }
PSPlayerStats::PSPlayerStats(const PSPlayerStats& other) = default;
void PSPlayerStats::reset(void)
{
	PerGeneralMap* maps[] = { &wins, &losses, &games, &duration, &unitsKilled, &unitsLost, &unitsBuilt,
		&buildingsKilled, &buildingsLost, &buildingsBuilt, &earnings, &techCaptured, &discons, &desyncs,
		&surrenders, &gamesOf2p, &gamesOf3p, &gamesOf4p, &gamesOf5p, &gamesOf6p, &gamesOf7p, &gamesOf8p,
		&customGames, &QMGames };
	for (PerGeneralMap* m : maps) m->clear();
	Int* ints[] = { &id, &locale, &gamesAsRandom, &lastGeneral, &gamesInRowWithLastGeneral, &challengeMedals,
		&battleHonors, &QMwinsInARow, &maxQMwinsInARow, &winsInARow, &maxWinsInARow, &lossesInARow,
		&maxLossesInARow, &disconsInARow, &maxDisconsInARow, &desyncsInARow, &maxDesyncsInARow,
		&builtParticleCannon, &builtNuke, &builtSCUD, &lastLadderPort };
	for (Int* i : ints) *i = 0;
	lastFPS = 0.0f;
	options.clear(); systemSpec.clear(); lastLadderHost.clear();
}
PSRequest::PSRequest() { player.reset(); requestType = PSREQUEST_READPLAYERSTATS; }
std::string GameSpyPSMessageQueueInterface::formatPlayerKVPairs(PSPlayerStats) { return std::string(); }
PSPlayerStats GameSpyPSMessageQueueInterface::parsePlayerKVPairs(std::string) { return PSPlayerStats(); }
void UpdateLocalPlayerStats(void) {}

// ---- chat (lobby text windows; the colour table stays in Chat.cpp) ---------------
void GameSpyInfo::registerTextWindow(GameWindow*) {}
void GameSpyInfo::unregisterTextWindow(GameWindow*) {}
Int GameSpyInfo::addText(UnicodeString, Color, GameWindow*) { return -1; }
void GameSpyInfo::addChat(PlayerInfo, UnicodeString, Bool, Bool, GameWindow*) {}
void GameSpyInfo::addChat(AsciiString, Int, UnicodeString, Bool, Bool, GameWindow*) {}
Bool GameSpyInfo::sendChat(UnicodeString, Bool, GameWindow*) { return FALSE; }

// ---- main menu helpers (patch check, HTTP) -----------------------------------------
void HTTPThinkWrapper(void) {}
void StopAsyncDNSCheck(void) {}
void StartPatchCheck(void) {}
void CancelPatchCheckCallback(void) {}
void StartDownloadingPatches(void) {}

// ---- buddies -------------------------------------------------------------------------
void HandleBuddyResponses(void) {}
void PopulateOldBuddyMessages(void) {}
void InitBuddyControls(Int) {}
void updateBuddyInfo(void) {}
void deleteNotificationBox(void) {}

// ---- quick match ladders -------------------------------------------------------------
void PopulateQMLadderComboBox(void) {}
void PopulateQMLadderListBox(GameWindow*) {}
void HandleQMLadderSelection(Int) {}

// ---- "WebpageURL" INI blocks (the in-game browser is not available): read and drop ----
namespace {
struct DiscardedURL { AsciiString m_url; };
const FieldParse s_discardedURLFields[] = {
	{ "URL", INI::parseAsciiString, NULL, offsetof(DiscardedURL, m_url) },
	{ NULL, NULL, NULL, 0 }
};
}
void INI::parseWebpageURLDefinition(INI* ini)
{
	ini->getNextToken();          // the URL's tag
	DiscardedURL url;
	ini->initFromINI(&url, s_discardedURLFields);
}

// ---- window callbacks of the online-only screens -------------------------------------
#define GZH_OFFLINE_SCREEN(Name) \
	void Name##Init(WindowLayout*, void*) {} \
	void Name##Update(WindowLayout*, void*) {} \
	void Name##Shutdown(WindowLayout*, void*) {} \
	WindowMsgHandledType Name##Input(GameWindow*, UnsignedInt, WindowMsgData, WindowMsgData) { return MSG_IGNORED; } \
	WindowMsgHandledType Name##System(GameWindow*, UnsignedInt, WindowMsgData, WindowMsgData) { return MSG_IGNORED; }
GZH_OFFLINE_SCREEN(WOLBuddyOverlay)
GZH_OFFLINE_SCREEN(WOLLadderScreen)
GZH_OFFLINE_SCREEN(WOLLobbyMenu)
GZH_OFFLINE_SCREEN(WOLLoginMenu)
GZH_OFFLINE_SCREEN(WOLQuickMatchMenu)
GZH_OFFLINE_SCREEN(WOLWelcomeMenu)
#undef GZH_OFFLINE_SCREEN
void WOLBuddyOverlayRCMenuInit(WindowLayout*, void*) {}
WindowMsgHandledType WOLBuddyOverlayRCMenuSystem(GameWindow*, UnsignedInt, WindowMsgData, WindowMsgData) { return MSG_IGNORED; }
WindowMsgHandledType BuddyControlSystem(GameWindow*, UnsignedInt, WindowMsgData, WindowMsgData) { return MSG_IGNORED; }
WindowMsgHandledType PopupBuddyNotificationSystem(GameWindow*, UnsignedInt, WindowMsgData, WindowMsgData) { return MSG_IGNORED; }
WindowMsgHandledType MOTDSystem(GameWindow*, UnsignedInt, WindowMsgData, WindowMsgData) { return MSG_IGNORED; }

// ---- lobby helpers (defined in the left-out lobby screen) -------------------------------
void SetLobbyAttemptHostJoin(Bool) {}
const Image* LookupSmallRankImage(Int, Int) { return NULL; }

// InGameChat.cpp declares this with C linkage, the WOL screens with C++ linkage;
// provide the C-named symbol as well (asm label keeps the C++ one above distinct).
extern "C" int gzh_getQR2HostingStatus_c(void) __asm__("getQR2HostingStatus");
extern "C" int gzh_getQR2HostingStatus_c(void) { return 0; }
