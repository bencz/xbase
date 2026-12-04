#include "xir/Stats.h"

#include "xir/Analysis.h"
#include "xir/Types.h"

#include <bit>
#include <cstdio>

namespace xb::xir {

namespace {

struct Counts {
  size_t insts = 0, generic = 0, ops = 0, exact = 0, several = 0, any = 0;
  void add(const Counts &c) {
    insts += c.insts;
    generic += c.generic;
    ops += c.ops;
    exact += c.exact;
    several += c.several;
    any += c.any;
  }
};

Counts count(const Function &f) {
  Counts c;
  CFG cfg(f);
  TypeInfo types(cfg);
  for (const BasicBlock *b : cfg.order())
    for (auto &i : b->insts) {
      ++c.insts;
      if (b->generic) ++c.generic;
      if (i->op != Op::Binary && i->op != Op::Unary) continue;
      ++c.ops;
      bool any = false, several = false;
      for (const Value *v : i->operands()) {
        TypeSet t = types.of(v);
        any |= t == kAnyType;
        several |= std::popcount(t) > 1;
      }
      if (any) ++c.any;
      else if (several) ++c.several;
      else ++c.exact;
    }
  return c;
}

std::string line(const std::string &name, const Counts &c) {
  char buf[256];
  auto pct = [](size_t part, size_t whole) { return whole ? 100.0 * (double)part / (double)whole : 0.0; };
  std::snprintf(buf, sizeof buf, " insts %zu generic %zu (%.1f%%) ops %zu exact %zu several %zu any %zu (%.1f%%)\n",
                c.insts, c.generic, pct(c.generic, c.insts), c.ops, c.exact, c.several, c.any, pct(c.any, c.ops));
  return name + buf;
}

} // namespace

std::string statistics(const Module &m) {
  std::string out;
  Counts total;
  for (auto &f : m.functions) {
    Counts c = count(*f);
    total.add(c);
    out += line("xir " + f->name + ":", c);
  }
  return out + line("xir total " + m.name + ":", total);
}

} // namespace xb::xir
