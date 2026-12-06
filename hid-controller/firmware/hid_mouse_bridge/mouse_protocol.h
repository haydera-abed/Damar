// Serial mouse protocol: phone -> microcontroller.
//
// Packet (4 bytes):  [0x80][dx int8][dy int8][buttons]
//   dx, dy   : -127..127 (positive dy = down). -128 (0x80) is never sent.
//   buttons  : bit0 left, bit1 right, bit2 middle, bit3 back, bit4 forward. Bits 5-7 must be 0.
//
// 0x80 can only ever be a header (it is -128 as int8, and has bit 7 set, which a button byte
// never has), so the parser resynchronises on the next packet after any lost or corrupted byte.
//
// A complete frame is only accepted once it is confirmed: either the next byte is a header, or the
// line has been idle for a few byte times. Without that rule, losing two bytes close together
// (say a dy byte and the following header) could splice a valid-looking frame out of two packets,
// with made-up button bits. With it, a forged frame needs at least four lost bytes in one packet's
// span. The cost is under 1 ms of latency at 115200 baud.
//
// Mirror of com.damar.hidcontroller.protocol.SerialMouseProtocol. Header-only and free of Arduino
// dependencies so it can be unit-tested on a PC (see ../test/protocol_test.cpp).
#pragma once

#include <stdint.h>

namespace mouseproto {

constexpr uint8_t kHeader = 0x80;
constexpr uint8_t kPacketSize = 4;
constexpr uint8_t kButtonMask = 0x1F;
constexpr uint8_t kReservedMask = 0xE0;
// A partial packet older than this is dropped (a whole packet takes 0.35 ms at 115200 baud).
constexpr uint32_t kInterByteTimeoutUs = 50000;

// Idle time that confirms a frame: 8 byte times (8 x 10 bits) at `baud`, but at least 300 us.
constexpr uint32_t commitIdleUsForBaud(uint32_t baud) {
  return (80000000UL / baud) > 300 ? (80000000UL / baud) : 300;
}

struct Packet {
  int8_t dx;
  int8_t dy;
  uint8_t buttons;
};

class Parser {
 public:
  explicit Parser(uint32_t commitIdleUs = commitIdleUsForBaud(115200)) : commitIdleUs_(commitIdleUs) {}

  // Feeds one received byte at time `nowUs`. Returns true and fills `out` when this byte confirms
  // the previous frame (i.e. it is the next header).
  bool feed(uint8_t b, uint32_t nowUs, Packet& out) {
    if (b == kHeader) {
      const bool committed = (state_ == State::Complete);
      if (committed) {
        emit(out);
      } else if (state_ == State::Collecting) {
        ++dropped_;
      }
      state_ = State::Collecting;
      index_ = 0;
      lastByteUs_ = nowUs;
      return committed;
    }

    switch (state_) {
      case State::Idle:
        return false;  // stray byte between packets
      case State::Complete:
        // A fourth payload byte: this was not a real frame.
        ++dropped_;
        state_ = State::Idle;
        return false;
      case State::Collecting:
        break;
    }

    if (static_cast<uint32_t>(nowUs - lastByteUs_) > kInterByteTimeoutUs) {
      ++dropped_;
      state_ = State::Idle;
      return false;
    }
    lastByteUs_ = nowUs;
    payload_[index_++] = b;
    if (index_ == kPacketSize - 1) {
      if (payload_[2] & kReservedMask) {
        ++dropped_;
        state_ = State::Idle;
      } else {
        state_ = State::Complete;
      }
    }
    return false;
  }

  // Call when no byte is waiting. Returns true and fills `out` once a complete frame has been
  // followed by enough idle time; also expires stalled partial frames.
  bool poll(uint32_t nowUs, Packet& out) {
    const uint32_t idle = static_cast<uint32_t>(nowUs - lastByteUs_);
    if (state_ == State::Complete && idle >= commitIdleUs_) {
      emit(out);
      state_ = State::Idle;
      return true;
    }
    if (state_ == State::Collecting && idle > kInterByteTimeoutUs) {
      ++dropped_;
      state_ = State::Idle;
    }
    return false;
  }

  void reset() { state_ = State::Idle; }

  uint32_t droppedFrames() const { return dropped_; }

 private:
  enum class State : uint8_t { Idle, Collecting, Complete };

  void emit(Packet& out) const {
    out.dx = static_cast<int8_t>(payload_[0]);
    out.dy = static_cast<int8_t>(payload_[1]);
    out.buttons = payload_[2];
  }

  uint32_t commitIdleUs_;
  uint8_t payload_[kPacketSize - 1] = {0, 0, 0};
  uint8_t index_ = 0;
  State state_ = State::Idle;
  uint32_t lastByteUs_ = 0;
  uint32_t dropped_ = 0;
};

// Accumulates motion and hands it out in chunks that fit an 8-bit HID report.
class MotionAccumulator {
 public:
  void add(int8_t dx, int8_t dy) {
    x_ = clampBacklog(x_ + dx);
    y_ = clampBacklog(y_ + dy);
  }

  bool pending() const { return x_ != 0 || y_ != 0; }

  // Takes up to +-127 per axis. Returns false when nothing is pending.
  bool take(int8_t& dx, int8_t& dy) {
    if (!pending()) return false;
    const int32_t cx = x_ > 127 ? 127 : (x_ < -127 ? -127 : x_);
    const int32_t cy = y_ > 127 ? 127 : (y_ < -127 ? -127 : y_);
    x_ -= cx;
    y_ -= cy;
    dx = static_cast<int8_t>(cx);
    dy = static_cast<int8_t>(cy);
    return true;
  }

  void clear() { x_ = y_ = 0; }

 private:
  // Bound the backlog so the cursor never keeps drifting long after input stopped.
  static int32_t clampBacklog(int32_t v) {
    constexpr int32_t kMax = 4096;
    return v > kMax ? kMax : (v < -kMax ? -kMax : v);
  }

  int32_t x_ = 0;
  int32_t y_ = 0;
};

}  // namespace mouseproto
