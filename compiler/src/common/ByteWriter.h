#pragma once

#include <cstdint>
#include <cstring>
#include <string>

namespace xb {

// Bytes in the encoding the module files (xir/Serialize.cpp) and the codeblocks' expression trees (xir/BlockTree.cpp,
// XB_TREE_* in xbrt.h) share: unsigned numbers in LEB128, signed ones zigzagged so, doubles their 8 bytes
// little-endian, strings their length then their bytes.
class ByteWriter {
public:
  std::string out;
  void u(uint64_t v) {
    do {
      uint8_t b = v & 0x7F;
      v >>= 7;
      out += (char)(b | (v ? 0x80 : 0));
    } while (v);
  }
  void s(int64_t v) { u(((uint64_t)v << 1) ^ (uint64_t)(v >> 63)); }
  void b(bool v) { out += (char)(v ? 1 : 0); }
  void d(double v) {
    uint64_t bits;
    std::memcpy(&bits, &v, sizeof bits);
    for (int k = 0; k < 8; ++k) out += (char)(uint8_t)(bits >> (8 * k));
  }
  void str(const std::string &v) {
    u(v.size());
    out += v;
  }
};

} // namespace xb
