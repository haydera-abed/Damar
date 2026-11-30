// GZH_PORT: IMEManagerInterface without the Windows Input Method Editor.
// Composed text (e.g. CJK) will come from the SDL text-input events instead;
// until then the manager is always "not composing".
#ifndef _WIN32
#include "PreRTS.h"
#include "GameClient/IMEManager.h"

namespace {
class NullIMEManager : public IMEManagerInterface {
public:
  void init() override {}
  void reset() override {}
  void update() override {}
  void attach(GameWindow* window) override { m_window = window; }
  void detatch() override { m_window = NULL; }
  void enable() override { m_enabled = TRUE; }
  void disable() override { m_enabled = FALSE; }
  Bool isEnabled() override { return m_enabled; }
  Bool isAttachedTo(GameWindow* window) override { return m_window == window; }
  GameWindow* getWindow() override { return m_window; }
  Bool isComposing() override { return FALSE; }
  void getCompositionString(UnicodeString& string) override { string.clear(); }
  Int getCompositionCursorPosition() override { return 0; }
  Int getIndexBase() override { return 1; }
  Int getCandidateCount() override { return 0; }
  UnicodeString* getCandidate(Int) override { return NULL; }
  Int getSelectedCandidateIndex() override { return 0; }
  Int getCandidatePageSize() override { return 0; }
  Int getCandidatePageStart() override { return 0; }
  Bool serviceIMEMessage(void*, UnsignedInt, Int, Int) override { return FALSE; }
  Int result() override { return 0; }
private:
  GameWindow* m_window = NULL;
  Bool m_enabled = FALSE;
};
}

IMEManagerInterface* TheIMEManager = NULL;
IMEManagerInterface* CreateIMEManagerInterface(void) { return NEW NullIMEManager; }
#endif
