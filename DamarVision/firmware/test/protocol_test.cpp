// Host-side tests for mouse_protocol.h:  g++ -std=c++17 -Wall -Wextra -Werror -I../hid_mouse_bridge protocol_test.cpp && ./a.out
#include "mouse_protocol.h"

#include <cstdio>
#include <cstdlib>
#include <random>
#include <vector>

using mouseproto::Packet;
using mouseproto::Parser;

static int failures = 0;
#define CHECK(cond)                                                    \
  do {                                                                 \
    if (!(cond)) {                                                     \
      std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond);      \
      ++failures;                                                      \
    }                                                                  \
  } while (0)

static std::vector<uint8_t> encode(int dx, int dy, int buttons) {
  return {0x80, static_cast<uint8_t>(static_cast<int8_t>(dx)), static_cast<uint8_t>(static_cast<int8_t>(dy)),
          static_cast<uint8_t>(buttons & 0x1F)};
}

// Feeds a back-to-back burst (one byte time apart at 115200), then lets the line go idle.
static std::vector<Packet> decode(Parser& p, const std::vector<uint8_t>& bytes) {
  std::vector<Packet> out;
  Packet pk;
  uint32_t t = 0;
  for (uint8_t b : bytes) {
    if (p.feed(b, t, pk)) out.push_back(pk);
    t += 87;
  }
  if (p.poll(t + 10000, pk)) out.push_back(pk);
  return out;
}

static bool same(const Packet& a, const Packet& b) {
  return a.dx == b.dx && a.dy == b.dy && a.buttons == b.buttons;
}

int main() {
  {  // round trip, including extremes
    Parser p;
    auto bytes = encode(-127, 127, 0x1F);
    auto more = encode(5, -6, 1);
    bytes.insert(bytes.end(), more.begin(), more.end());
    auto got = decode(p, bytes);
    CHECK(got.size() == 2);
    CHECK(same(got[0], Packet{-127, 127, 0x1F}));
    CHECK(same(got[1], Packet{5, -6, 1}));
  }
  {  // lost byte -> resync on next header
    Parser p;
    auto a = encode(1, 2, 0);
    auto b = encode(3, 4, 2);
    std::vector<uint8_t> bytes(a.begin(), a.begin() + 3);
    bytes.insert(bytes.end(), b.begin(), b.end());
    auto got = decode(p, bytes);
    CHECK(got.size() == 1 && same(got[0], Packet{3, 4, 2}));
    CHECK(p.droppedFrames() == 1);
  }
  {  // reserved bits rejected
    Parser p;
    CHECK(decode(p, {0x80, 1, 1, 0x20}).empty());
  }
  {  // stalled frame times out
    Parser p;
    Packet pk;
    CHECK(!p.feed(0x80, 0, pk));
    CHECK(!p.feed(1, 10, pk));
    CHECK(!p.feed(2, 10 + mouseproto::kInterByteTimeoutUs + 1, pk));
    CHECK(!p.feed(0, 100000, pk));
    CHECK(!p.poll(200000, pk));
    CHECK(p.droppedFrames() == 1);
  }
  {  // a complete frame waits for confirmation: next header or idle line
    Parser p(500);
    Packet pk;
    for (uint8_t b : encode(9, 8, 1)) CHECK(!p.feed(b, 0, pk));
    CHECK(!p.poll(499, pk));
    CHECK(p.poll(500, pk) && same(pk, Packet{9, 8, 1}));
    CHECK(!p.poll(10000, pk));  // emitted once
    for (uint8_t b : encode(1, 1, 0)) CHECK(!p.feed(b, 20000, pk));
    CHECK(p.feed(0x80, 20001, pk) && same(pk, Packet{1, 1, 0}));
  }
  {  // a fourth payload byte means the frame was spliced: reject it
    Parser p;
    CHECK(decode(p, {0x80, 1, 2, 3, 4}).empty());
    CHECK(p.droppedFrames() == 1);
  }
  {  // the splice that a plain 4-byte parser accepts: dy and the next header both lost
    Parser p;
    auto a = encode(-42, -108, 20);
    auto b = encode(3, 4, 5);
    std::vector<uint8_t> bytes = {a[0], a[1], a[3], b[1], b[2], b[3]};
    CHECK(decode(p, bytes).empty());
  }
  {  // random byte loss never yields a packet that was not sent
    std::mt19937 rng(42);
    std::uniform_int_distribution<int> delta(-127, 127), btn(0, 31);
    std::uniform_real_distribution<float> chance(0.f, 1.f);
    std::vector<Packet> sent;
    std::vector<uint8_t> stream;
    for (int i = 0; i < 20000; ++i) {
      Packet pk{static_cast<int8_t>(delta(rng)), static_cast<int8_t>(delta(rng)), static_cast<uint8_t>(btn(rng))};
      sent.push_back(pk);
      for (uint8_t b : encode(pk.dx, pk.dy, pk.buttons))
        if (chance(rng) > 0.02f) stream.push_back(b);
    }
    Parser p;
    auto got = decode(p, stream);
    size_t i = 0;
    bool ok = true;
    for (const auto& pk : got) {
      while (i < sent.size() && !same(sent[i], pk)) ++i;
      if (i == sent.size()) ok = false;
      ++i;
    }
    CHECK(ok);
    CHECK(got.size() > sent.size() * 85 / 100);
  }
  {  // accumulator splits into <= 127 chunks and conserves distance
    mouseproto::MotionAccumulator acc;
    for (int i = 0; i < 3; ++i) acc.add(100, -100);
    int sx = 0, sy = 0, n = 0;
    int8_t dx, dy;
    while (acc.take(dx, dy)) {
      CHECK(dx <= 127 && dx >= -127 && dy <= 127 && dy >= -127);
      sx += dx;
      sy += dy;
      ++n;
    }
    CHECK(sx == 300 && sy == -300 && n == 3);
  }

  if (failures) {
    std::printf("%d failure(s)\n", failures);
    return EXIT_FAILURE;
  }
  std::printf("all protocol tests passed\n");
  return EXIT_SUCCESS;
}
