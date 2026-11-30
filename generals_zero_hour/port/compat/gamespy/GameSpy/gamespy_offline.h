// GZH_PORT: plain types that the game's own GameSpy headers mention, so that core
// engine code including those headers compiles without the (unreleased) GameSpy SDK.
// These are NOT the SDK's definitions: only names the game code uses, with values
// chosen for this port. No online functionality exists behind them.
#pragma once

typedef int GPProfile;          // a player's online profile id
typedef int GPEnum;             // status / option codes, see below
typedef int GPResult;
typedef int GPErrorCode;
typedef void* GPConnection;

// Buffer sizes for profile text fields (local choices; only used for local buffers).
enum {
  GP_NICK_LEN = 31,
  GP_EMAIL_LEN = 51,
  GP_PASSWORD_LEN = 31,
  GP_REASON_LEN = 1025,
  GP_STATUS_STRING_LEN = 256,
  GP_LOCATION_STRING_LEN = 256,
  GP_COUNTRYCODE_LEN = 3,
};

// Buddy presence states referenced by the game.
enum {
  GP_OFFLINE = 0,
  GP_ONLINE,
  GP_PLAYING,
  GP_STAGING,
  GP_CHATTING,
  GP_AWAY,
};

// Chat room kinds referenced by the game.
enum RoomType { TitleRoom, GroupRoom, StagingRoom, NumRooms };
