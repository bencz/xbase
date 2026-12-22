// The bytes of xIR modules (Serialize.h). A header (the format's fingerprint; the modules compiled elsewhere the bodies
// name, by a function they call or a class: the runtime's carried ones with their stamps, other libraries' by their
// library), then each module: its
// STATICs, its functions' headers (so that any instruction may name any of them), their bodies, its startup lists, its
// requests and its classes. Numbers are LEB128 (signed ones
// zigzagged), doubles their 8 bytes little-endian, strings their length then their bytes. A body is its constants,
// its blocks, each instruction's operation and data, then the operands and targets of all of them (an operand may be
// defined later in block order).
#include "xir/Serialize.h"

#include "common/ByteWriter.h"
#include "xbrt.h" // XB_ABI_VERSION, XB_T_COUNT_

#include <algorithm>
#include <cstring>
#include <iterator>
#include <unordered_map>

namespace xb::xir {

namespace {

// What a reader checks first: the layout's revision, the operations' catalog, the sizes of the other catalogs written
// as numbers, the runtime's ABI and xbc's version (a reader of other ones reads none of it). Raise kRevision when the
// layout below or the meaning of an operation or a field changes.
constexpr const char *kMagic = "XBIR";
constexpr uint64_t kRevision = 9;
// The flags of a function, in their order (functionFlags).
constexpr unsigned kFunctionFlags = 12;

uint64_t fnv(uint64_t h, std::string_view s) {
  for (char c : s) {
    h ^= (unsigned char)c;
    h *= 1099511628211ull;
  }
  return h;
}

uint64_t fingerprint() {
  uint64_t h = fnv(14695981039346656037ull, "xir " + std::to_string(kRevision));
  for (unsigned op = 0; op <= (unsigned)Op::Ret; ++op) h = fnv(h, std::string(opName((Op)op)) + '\n');
  unsigned sizes[] = {(unsigned)BinOp::Shr,         (unsigned)UnOp::BitNot,     (unsigned)IntPred::Ge,
                      (unsigned)CType::Count_,      (unsigned)Access::MaybeRef, (unsigned)Type::Args,
                      (unsigned)Constant::Lit::UInt, (unsigned)Var::Kind::Static,
                      (unsigned)Function::Kind::ModuleInit, kFunctionFlags,
                      (unsigned)XB_T_COUNT_,        (unsigned)XB_ABI_VERSION,   (unsigned)XB_VERSION_MAJOR,
                      (unsigned)XB_VERSION_MINOR,   (unsigned)XB_VERSION_PATCH};
  for (unsigned n : sizes) h = fnv(h, std::to_string(n) + ',');
  return h;
}

using Writer = ByteWriter;

class Reader {
public:
  explicit Reader(std::string_view in) : in_(in) {}
  bool ok = true;
  bool atEnd() const { return pos_ == in_.size(); }
  uint64_t u() {
    uint64_t v = 0;
    for (unsigned shift = 0; shift < 64; shift += 7) {
      if (pos_ >= in_.size()) return fail();
      uint8_t c = (uint8_t)in_[pos_++];
      v |= (uint64_t)(c & 0x7F) << shift;
      if (!(c & 0x80)) return v;
    }
    return fail();
  }
  int64_t s() {
    uint64_t v = u();
    return (int64_t)(v >> 1) ^ -(int64_t)(v & 1);
  }
  bool b() {
    if (pos_ >= in_.size()) return fail();
    return in_[pos_++] != 0;
  }
  double d() {
    if (in_.size() - pos_ < 8) return (double)fail();
    uint64_t bits = 0;
    for (int k = 0; k < 8; ++k) bits |= (uint64_t)(uint8_t)in_[pos_++] << (8 * k);
    double v;
    std::memcpy(&v, &bits, sizeof v);
    return v;
  }
  std::string str() {
    uint64_t n = u();
    if (!ok || n > in_.size() - pos_) {
      fail();
      return {};
    }
    std::string v(in_.substr(pos_, n));
    pos_ += n;
    return v;
  }
  // A count of things each of at least one byte: no more than the bytes left.
  size_t count() {
    uint64_t n = u();
    if (n > in_.size() - pos_) return (size_t)fail();
    return (size_t)n;
  }
  uint64_t fail() {
    ok = false;
    pos_ = in_.size();
    return 0;
  }

private:
  std::string_view in_;
  size_t pos_ = 0;
};

// A number of a catalog whose last value is `last`; a damaged one is 0, the reader failed.
uint64_t ranged(Reader &r, uint64_t last) {
  uint64_t v = r.u();
  return v <= last ? v : r.fail();
}

void writeType(Writer &w, const ValueType &t) {
  w.u(t.tags);
  w.b(t.ranged);
  w.s(t.lo);
  w.s(t.hi);
}

ValueType readType(Reader &r) {
  ValueType t;
  t.tags = (uint32_t)r.u();
  t.ranged = r.b();
  t.lo = r.s();
  t.hi = r.s();
  return t;
}

void writeConstant(Writer &w, const Constant &c) {
  w.u((uint64_t)c.lit);
  w.u((uint64_t)c.type());
  w.b(c.logical);
  w.s(c.ival);
  w.d(c.dval);
  w.u(c.width);
  w.u(c.dec);
  w.str(c.str);
}

Constant *readConstant(Reader &r, Function &owner) {
  auto lit = (Constant::Lit)r.u();
  auto type = (Type)r.u();
  Type expected = lit == Constant::Lit::Bool ? Type::Bool : lit == Constant::Lit::I64 ? Type::I64 : Type::Item;
  if (lit > Constant::Lit::UInt || type != expected) {
    r.fail();
    lit = Constant::Lit::Nil;
    type = Type::Item;
  }
  owner.constants.push_back(std::make_unique<Constant>(lit, type));
  Constant *c = owner.constants.back().get();
  c->logical = r.b();
  c->ival = r.s();
  c->dval = r.d();
  c->width = (uint16_t)r.u();
  c->dec = (uint16_t)r.u();
  c->str = r.str();
  return c;
}

void writeVar(Writer &w, const Var &v) {
  w.u((uint64_t)v.kind);
  w.u(v.index);
  w.b(v.shared);
  w.b(v.param);
  w.str(v.name);
  w.b(v.table);
  w.u(v.items.size());
  for (const Constant *c : v.items) writeConstant(w, *c);
  w.u(v.declared);
}

std::unique_ptr<Var> readVar(Reader &r, Function &owner) {
  auto v = std::make_unique<Var>();
  v->kind = (Var::Kind)ranged(r, (uint64_t)Var::Kind::Static);
  v->index = (uint32_t)r.u();
  v->shared = r.b();
  v->param = r.b();
  v->name = r.str();
  v->table = r.b();
  size_t n = r.count();
  for (size_t k = 0; k < n && r.ok; ++k) v->items.push_back(readConstant(r, owner));
  v->declared = (uint32_t)r.u();
  return v;
}

// The modules being written, and the modules compiled elsewhere their bodies name (numbered as first named, so that
// the header lists those alone).
struct WriteState {
  std::unordered_map<const Function *, std::pair<uint32_t, uint32_t>> own; // function: module, index
  std::unordered_map<const Function *, const Module *> other;            // function: its module compiled elsewhere
  std::unordered_map<const Module *, uint32_t> otherIndex;
  std::vector<const Module *> others;                                    // the ones named, in order
  std::unordered_map<const Var *, std::pair<uint32_t, uint32_t>> vars;    // a variable: its kind (1, 2), its index
  std::string error;
};

// A function named by an instruction or a class: none (0), one of the modules written (1, module, index), or one of a
// module compiled elsewhere (2, its index in the header, its name).
void writeFunction(Writer &w, WriteState &st, const Function *f) {
  if (!f) {
    w.u(0);
    return;
  }
  if (auto it = st.own.find(f); it != st.own.end()) {
    w.u(1);
    w.u(it->second.first);
    w.u(it->second.second);
    return;
  }
  if (auto it = st.other.find(f); it != st.other.end()) {
    auto [at, fresh] = st.otherIndex.emplace(it->second, (uint32_t)st.others.size());
    if (fresh) st.others.push_back(it->second);
    w.u(2);
    w.u(at->second);
    w.str(f->name);
    return;
  }
  if (st.error.empty()) st.error = "a body names the function " + f->name + " of no module it can name";
  w.u(0);
}

// A class the code names (Instruction::classIndex, Function::paramClasses), in its module's numbering (classAt): none,
// or -2 for any class (0, the number), one of the module's (1, index), one of a module compiled elsewhere (2, its index
// in the header, the class's index there).
void writeClass(Writer &w, WriteState &st, const Module &m, int32_t k) {
  ClassRef r = classAt(m, k);
  if (!r.module) {
    w.u(0);
    w.s(k);
  } else if (r.module == &m) {
    w.u(1);
    w.u((uint64_t)k);
  } else {
    auto [at, fresh] = st.otherIndex.emplace(r.module, (uint32_t)st.others.size());
    if (fresh) st.others.push_back(r.module);
    w.u(2);
    w.u(at->second);
    w.u((uint64_t)r.index);
  }
}

// A variable an instruction names: none (0), one of its function's (1, index), one of its module's STATICs (2, index).
void writeVarRef(Writer &w, WriteState &st, const Function &f, const Var *v) {
  if (!v) {
    w.u(0);
    return;
  }
  if (auto it = st.vars.find(v); it != st.vars.end()) {
    w.u(it->second.first);
    w.u(it->second.second);
    return;
  }
  if (st.error.empty()) st.error = "the function " + f.name + " names a variable of no scope it can name";
  w.u(0);
}

// A C type: its kind, then a scalar's type, a record's name, an array's count and element, a pointer's pointee.
void writeCType(Writer &w, const CTypeRef &t) {
  w.u((uint64_t)t.kind);
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: w.u((uint64_t)t.scalar); return;
  case CTypeRef::Kind::Record: w.str(t.record); return;
  case CTypeRef::Kind::Array: w.u(t.count); writeCType(w, t.of[0]); return;
  case CTypeRef::Kind::Typed: writeCType(w, t.of[0]); return;
  }
}

CTypeRef readCType(Reader &r, unsigned depth = 0) {
  CTypeRef t;
  t.kind = (CTypeRef::Kind)ranged(r, (uint64_t)CTypeRef::Kind::Typed);
  constexpr unsigned kMaxDepth = 64; // POINTER TO POINTER TO ...: what a damaged file may repeat
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: t.scalar = (CType)ranged(r, (uint64_t)CType::Count_ - 1); break;
  case CTypeRef::Kind::Record: t.record = r.str(); break;
  case CTypeRef::Kind::Array:
    t.count = r.u();
    [[fallthrough]];
  case CTypeRef::Kind::Typed:
    if (depth >= kMaxDepth) {
      r.fail();
      break;
    }
    t.of.push_back(readCType(r, depth + 1));
    break;
  }
  return t;
}

void writeCallee(Writer &w, WriteState &st, const Callee &c) {
  writeFunction(w, st, c.function);
  w.str(c.name);
  w.b(c.native);
  w.str(c.library);
  w.b(c.readsCallerArgs);
  w.b(c.fold);
  writeType(w, c.result);
  w.u(c.paramTypes.size());
  for (const ValueType &t : c.paramTypes) writeType(w, t);
  w.b(c.total);
  w.b(c.chooses);
  w.u(c.minArgs);
  w.u(c.byref);
  w.b(c.c != nullptr); // a C function's signature
  if (!c.c) return;
  auto owner = [&](const COwner &o) {
    w.str(o.name);
    w.str(o.symbol);
    w.str(o.file);
    w.b(o.stdcall);
    w.b(o.blocking);
  };
  w.u(c.c->params.size());
  for (size_t k = 0; k < c.c->params.size(); ++k) {
    writeCType(w, c.c->params[k]);
    w.b(c.c->out[k]);
    owner(c.c->owners[k]);
  }
  writeCType(w, c.c->result);
  owner(c.c->resultOwner);
  w.str(c.c->symbol);
  w.str(c.c->file);
  w.b(c.c->stdcall);
  w.b(c.c->blocking);
  w.str(c.c->structure);
  w.u(c.c->records.size());
  for (const CStructDef &d : c.c->records) {
    w.str(d.name);
    w.b(d.isUnion);
    w.b(d.opaque);
    w.u(d.fields.size());
    for (const CFieldDef &f : d.fields) {
      w.str(f.name);
      writeCType(w, f.type);
    }
    w.b(d.callback);
    if (d.callback) {
      writeCType(w, d.result);
      w.b(d.stdcall);
      w.u(d.slots);
    }
  }
}

void writeBody(Writer &w, WriteState &st, const Module &m, const Function &f) {
  st.vars.clear(); // the function's variables, then its module's STATICs
  for (size_t k = 0; k < f.vars.size(); ++k) st.vars.emplace(f.vars[k].get(), std::make_pair(1u, (uint32_t)k));
  for (size_t k = 0; k < m.statics.size(); ++k) st.vars.emplace(m.statics[k].get(), std::make_pair(2u, (uint32_t)k));
  std::unordered_map<const Constant *, uint32_t> constants;
  std::unordered_map<const BasicBlock *, uint32_t> blocks;
  std::unordered_map<const Instruction *, uint32_t> insts;
  std::vector<const Constant *> order;
  auto useConstant = [&](const Value *v) {
    if (const Constant *c = asConstant(v); c && constants.emplace(c, (uint32_t)order.size()).second) order.push_back(c);
  };
  for (auto &b : f.blocks) {
    blocks.emplace(b.get(), (uint32_t)blocks.size());
    for (auto &i : b->insts) {
      insts.emplace(i.get(), (uint32_t)insts.size());
      for (const Value *v : i->operands()) useConstant(v);
      for (const Target &t : i->targets)
        for (const Value *v : t.args) useConstant(v);
    }
  }
  w.u(order.size());
  for (const Constant *c : order) writeConstant(w, *c);
  writeFunction(w, st, f.plainTwin);
  w.str(f.tree);
  w.u(f.blocks.size());
  for (auto &b : f.blocks) {
    w.str(b->name);
    w.u(b->params.size());
    for (auto &p : b->params) w.u((uint64_t)p->type());
    w.u(b->insts.size());
    w.u(b->unwind ? blocks.at(b->unwind) + 1 : 0);
    w.b(b->generic);
  }
  for (auto &b : f.blocks)
    for (auto &i : b->insts) {
      w.u((uint64_t)i->op);
      w.u((uint64_t)i->type());
      w.u(i->loc.line);
      w.u(i->loc.col);
      w.u((uint64_t)i->unop);
      w.u((uint64_t)i->binop);
      w.b(i->byOne);
      w.b(i->grows);
      w.b(i->moves);
      w.u((uint64_t)i->pred);
      w.d(i->imm);
      writeVarRef(w, st, f, i->var);
      w.u((uint64_t)i->access);
      writeCallee(w, st, i->callee);
      w.str(i->message);
      w.str(i->alias);
      w.u(i->index);
      writeClass(w, st, m, i->classIndex);
      w.b(i->superSend);
      w.b(i->dispatched);
      writeFunction(w, st, i->blockFn);
      w.u(i->captures.size());
      for (const Var *c : i->captures) writeVarRef(w, st, f, c);
      w.u(i->valueCells.size());
      for (bool cell : i->valueCells) w.b(cell);
    }
  // A value: a constant (0, index), a block parameter (1, block, index), an instruction's result (2, index).
  auto value = [&](const Value *v) {
    if (const Constant *c = asConstant(v)) {
      w.u(0);
      w.u(constants.at(c));
    } else if (const BlockParam *p = asParam(v)) {
      w.u(1);
      w.u(blocks.at(p->block));
      w.u(p->index);
    } else {
      w.u(2);
      w.u(insts.at(static_cast<const Instruction *>(v)));
    }
  };
  for (auto &b : f.blocks)
    for (auto &i : b->insts) {
      w.u(i->operands().size());
      for (const Value *v : i->operands()) value(v);
      w.u(i->targets.size());
      for (const Target &t : i->targets) {
        w.u(blocks.at(t.block));
        w.u(t.args.size());
        for (const Value *v : t.args) value(v);
      }
    }
}

void writeReflected(Writer &w, const Module::Class::Reflected &r) {
  w.str(r.spelled);
  w.str(r.type);
  w.u(r.attributes);
  w.u(r.classes.size());
  for (int32_t k : r.classes) w.s(k);
}

void writeClassDeclaration(Writer &w, WriteState &st, const Module::Class &c) {
  w.str(c.name);
  w.b(c.isStatic);
  w.b(c.scalar);
  w.u(c.kind);
  for (const auto *list : {&c.parents, &c.interfaces}) {
    w.u(list->size());
    for (const auto &p : *list) {
      w.str(p.name);
      w.s(p.local);
    }
  }
  for (const auto *list : {&c.vars, &c.classVars}) {
    w.u(list->size());
    for (const auto &v : *list) {
      w.str(v.name);
      w.u(v.flags);
      writeReflected(w, v.reflected);
    }
  }
  for (const auto *list : {&c.friendClasses, &c.friendFunctions}) {
    w.u(list->size());
    for (const std::string &n : *list) w.str(n);
  }
  w.u(c.methods.size());
  for (const auto &mt : c.methods) {
    w.str(mt.message);
    writeFunction(w, st, mt.fn);
    w.u(mt.flags);
    writeReflected(w, mt.reflected);
    w.u(mt.params.size());
    for (const auto &p : mt.params) {
      w.str(p.spelled);
      w.str(p.type);
    }
  }
  writeFunction(w, st, c.init);
  writeFunction(w, st, c.destructor);
  writeFunction(w, st, c.attributes);
  w.u(c.classAttributes);
}

uint32_t functionFlags(const Function &f) {
  bool flags[kFunctionFlags] = {f.internal, f.startup,  f.readsArgs, f.readsParams, f.runtime,   f.callsPrivates,
                                f.hidden,   f.method,   f.byRefBody, f.plainBody,   f.usesRest,  f.ownsPrivates};
  uint32_t out = 0;
  for (size_t k = 0; k < std::size(flags); ++k) out |= (uint32_t)flags[k] << k;
  return out;
}

void setFunctionFlags(Function &f, uint32_t in) {
  bool *flags[kFunctionFlags] = {&f.internal, &f.startup,   &f.readsArgs, &f.readsParams, &f.runtime,
                                 &f.callsPrivates, &f.hidden, &f.method, &f.byRefBody, &f.plainBody, &f.usesRest,
                                 &f.ownsPrivates};
  for (size_t k = 0; k < std::size(flags); ++k) *flags[k] = (in >> k) & 1;
}

} // namespace

std::string writeModules(const std::vector<const Module *> &modules, std::string &error) {
  WriteState st;
  for (size_t k = 0; k < modules.size(); ++k)
    for (size_t n = 0; n < modules[k]->functions.size(); ++n)
      st.own.emplace(modules[k]->functions[n].get(), std::make_pair((uint32_t)k, (uint32_t)n));
  // The modules compiled elsewhere any of them was given (each source may have been given its own).
  for (const Module *m : modules)
    for (const Module *l : m->library)
      for (auto &f : l->functions) st.other.emplace(f.get(), l);
  Writer w; // the modules, after the header (which names the ones their bodies call)
  w.u(modules.size());
  for (const Module *m : modules) {
    w.str(m->name);
    w.str(m->file);
    // STATICs' constant items are written by value, read into the module's first function.
    w.u(m->statics.size());
    for (auto &v : m->statics) writeVar(w, *v);
    w.u(m->functions.size());
    for (auto &f : m->functions) {
      w.u((uint64_t)f->kind);
      w.str(f->name);
      w.str(f->stackName);
      w.u(functionFlags(*f));
      w.u(f->numParams);
      w.u(f->returnTypes);
      w.u(f->paramTypes.size());
      for (uint32_t t : f->paramTypes) w.u(t);
      w.u(f->paramClasses.size());
      for (int32_t c : f->paramClasses) writeClass(w, st, *m, c);
      w.u(f->vars.size());
      for (auto &v : f->vars) writeVar(w, *v);
    }
    for (auto &f : m->functions) writeBody(w, st, *m, *f);
    writeFunction(w, st, m->init);
    for (const auto *list : {&m->initProcs, &m->exitProcs}) {
      w.u(list->size());
      for (const Function *f : *list) writeFunction(w, st, f);
    }
    w.u(m->requests.size());
    for (const Callee &c : m->requests) writeCallee(w, st, c);
    w.u(m->classes.size());
    for (const Module::Class &c : m->classes) writeClassDeclaration(w, st, c);
  }
  if (!st.error.empty()) {
    error = st.error;
    return {};
  }
  Writer h;
  h.out = kMagic;
  h.u(fingerprint());
  h.u(st.others.size());
  for (const Module *l : st.others) {
    h.str(l->xblibrary);
    h.str(l->name);
    h.u(l->sourceHash);
  }
  return h.out + w.out;
}

namespace {

// Variables a function can have: its frame's (slots within a frame the reader can make) and its captures (numbered
// from 0 by the codeblock's cells), as many parameters as frame variables.
bool plausibleVars(const Function &f) {
  constexpr uint32_t kMaxSlots = 1u << 20;
  uint32_t frame = 0, captures = 0;
  for (auto &v : f.vars) {
    if (v->kind == Var::Kind::Static || (v->kind == Var::Kind::Frame && v->index >= kMaxSlots)) return false;
    (v->kind == Var::Kind::Frame ? frame : captures)++;
  }
  for (auto &v : f.vars)
    if (v->kind == Var::Kind::Capture && v->index >= captures) return false;
  return f.numParams <= frame;
}

// Whether every class the module's code names is one it may name (classAt), the read being done.
bool classesNamed(const Module &m) {
  auto named = [&](int32_t k) { return k < 0 || classAt(m, k).module; };
  for (auto &f : m.functions) {
    if (!std::all_of(f->paramClasses.begin(), f->paramClasses.end(), named)) return false;
    for (auto &b : f->blocks)
      for (auto &i : b->insts)
        if (!named(i->classIndex) || (i->op == Op::ClassNew && i->classIndex < 0)) return false;
  }
  auto own = [&](int32_t k) { return k >= 0 && k < (int32_t)m.classes.size(); };
  for (const Module::Class &c : m.classes) {
    for (const auto *list : {&c.parents, &c.interfaces})
      for (const auto &p : *list)
        if (p.local >= (int32_t)m.classes.size() || p.local < -1) return false;
    for (const auto *list : {&c.vars, &c.classVars})
      for (const auto &v : *list)
        if (!std::all_of(v.reflected.classes.begin(), v.reflected.classes.end(), own)) return false;
    for (const auto &mt : c.methods)
      if (!std::all_of(mt.reflected.classes.begin(), mt.reflected.classes.end(), own)) return false;
  }
  return true;
}

struct ReadState {
  std::vector<std::unique_ptr<Module>> modules;
  // The modules compiled elsewhere the header names, in order (null when only the header is looked at), and whether
  // one of them is of the runtime's carried sources.
  std::vector<const Module *> others;
  bool runtime = false;
  bool unavailable = false; // a library's module named is not among `available`
  std::string error;
  // The module being read: the numbers of the classes its code names are known once its own classes are read (they
  // come last), so a class of another module is set then, and a number of its own checked then.
  struct Pending {
    int32_t *slot;
    const Module *owner;
    int32_t index;
  };
  std::vector<Pending> pending;
  int32_t ownClasses = 0; // 1 + the highest number of its own classes named
};

Function *readFunction(Reader &r, ReadState &st) {
  switch (r.u()) {
  case 0: return nullptr;
  case 1: {
    uint64_t m = r.u(), k = r.u();
    if (m < st.modules.size() && k < st.modules[m]->functions.size()) return st.modules[m]->functions[k].get();
    break;
  }
  case 2: {
    uint64_t m = r.u();
    std::string name = r.str();
    if (m < st.others.size() && st.others[m])
      for (auto &f : st.others[m]->functions)
        if (f->name == name) return f.get();
    break;
  }
  default: break;
  }
  r.fail();
  return nullptr;
}

// A class the code names into `slot` (see writeClass): -1 or -2 as it is, a number of the module's own once checked
// against its classes, another module's set once the module's own classes are read (settleClasses).
void readClass(Reader &r, ReadState &st, int32_t *slot) {
  *slot = -1;
  switch (r.u()) {
  case 0: {
    int64_t k = r.s();
    if (k == -1 || k == -2) return (void)(*slot = (int32_t)k);
    break;
  }
  case 1: {
    uint64_t k = r.u();
    if (k < (uint64_t)INT32_MAX) {
      st.ownClasses = std::max(st.ownClasses, (int32_t)k + 1);
      return (void)(*slot = (int32_t)k);
    }
    break;
  }
  case 2: {
    uint64_t h = r.u(), k = r.u();
    if (h < st.others.size() && st.others[h] && k < st.others[h]->classes.size())
      return st.pending.push_back({slot, st.others[h], (int32_t)k});
    break;
  }
  default: break;
  }
  r.fail();
}

// The module's own classes read: the numbers its code names checked, those of other modules' classes set.
bool settleClasses(ReadState &st, const Module &m) {
  bool ok = st.ownClasses <= (int32_t)m.classes.size();
  for (const ReadState::Pending &p : st.pending) {
    *p.slot = classIndexIn(m, p.owner, p.index);
    ok = ok && *p.slot >= 0;
  }
  st.pending.clear();
  st.ownClasses = 0;
  return ok;
}

Var *readVarRef(Reader &r, Function &f, Module &m) {
  switch (r.u()) {
  case 0: return nullptr;
  case 1: {
    uint64_t k = r.u();
    if (k < f.vars.size()) return f.vars[k].get();
    break;
  }
  case 2: {
    uint64_t k = r.u();
    if (k < m.statics.size()) return m.statics[k].get();
    break;
  }
  default: break;
  }
  r.fail();
  return nullptr;
}

Callee readCallee(Reader &r, ReadState &st) {
  Callee c;
  c.function = readFunction(r, st);
  c.name = r.str();
  c.native = r.b();
  c.library = r.str();
  c.readsCallerArgs = r.b();
  c.fold = r.b();
  c.result = readType(r);
  size_t n = r.count();
  for (size_t k = 0; k < n && r.ok; ++k) c.paramTypes.push_back(readType(r));
  c.total = r.b();
  c.chooses = r.b();
  c.minArgs = (uint32_t)r.u();
  c.byref = (uint32_t)r.u();
  if (!r.b()) return c;
  auto sig = std::make_shared<CSignature>();
  auto owner = [&] {
    COwner o;
    o.name = r.str();
    o.symbol = r.str();
    o.file = r.str();
    o.stdcall = r.b();
    o.blocking = r.b();
    return o;
  };
  size_t nparams = r.count();
  for (size_t k = 0; k < nparams && r.ok; ++k) {
    sig->params.push_back(readCType(r));
    sig->out.push_back(r.b());
    sig->owners.push_back(owner());
  }
  sig->result = readCType(r);
  sig->resultOwner = owner();
  sig->symbol = r.str();
  sig->file = r.str();
  sig->stdcall = r.b();
  sig->blocking = r.b();
  sig->structure = r.str();
  size_t nrecords = r.count();
  for (size_t k = 0; k < nrecords && r.ok; ++k) {
    CStructDef d;
    d.name = r.str();
    d.isUnion = r.b();
    d.opaque = r.b();
    size_t nfields = r.count();
    for (size_t f = 0; f < nfields && r.ok; ++f) {
      CFieldDef field;
      field.name = r.str();
      field.type = readCType(r);
      d.fields.push_back(std::move(field));
    }
    d.callback = r.b();
    if (d.callback) {
      d.result = readCType(r);
      d.stdcall = r.b();
      d.slots = (uint32_t)std::min<uint64_t>(r.u(), kCallbackSlotsMax + 1); // past the limit: checkCRecords refuses
    }
    sig->records.push_back(std::move(d));
  }
  // What the parser and sema let through, no more (the records by the rules sema checks them by, each name once): a
  // damaged signature is no call to make.
  CRecordsByName byName;
  bool valid = true;
  for (const CStructDef &d : sig->records) valid = byName.emplace(d.name, &d).second && valid;
  auto fault = [&](const std::string &) { valid = false; };
  valid = valid && checkCRecords(byName, [&](const std::string &, const std::string &) { valid = false; });
  auto structure = byName.find(sig->structure);
  valid = valid && !sig->result.is(CType::Buffer) && (sig->resultOwner.name.empty() || sig->result.isPointer()) &&
          (sig->result.is(CType::Void) || checkCType(sig->result, true, byName, fault)) &&
          (sig->structure.empty() || (structure != byName.end() && !structure->second->opaque));
  for (size_t k = 0; k < sig->params.size(); ++k)
    valid = valid && (k < 31 || !sig->out[k]) && checkCType(sig->params[k], true, byName, fault) &&
            (!sig->out[k] || sig->params[k].kind != CTypeRef::Kind::Record) &&
            (sig->owners[k].name.empty() || (sig->out[k] && sig->params[k].isPointer()));
  if (!valid) r.fail();
  c.c = std::move(sig);
  return c;
}

void readBody(Reader &r, ReadState &st, Module &m, Function &f) {
  std::vector<Constant *> constants(r.count());
  for (Constant *&c : constants) c = r.ok ? readConstant(r, f) : nullptr;
  f.plainTwin = readFunction(r, st);
  f.tree = r.str();
  size_t nblocks = r.count();
  std::vector<size_t> sizes, unwinds;
  for (size_t k = 0; k < nblocks && r.ok; ++k) {
    f.blocks.push_back(std::make_unique<BasicBlock>(&f, r.str()));
    size_t nparams = r.count();
    for (size_t p = 0; p < nparams && r.ok; ++p) {
      auto t = (Type)r.u();
      if (t > Type::Args) r.fail();
      f.blocks.back()->addParam(t);
    }
    sizes.push_back(r.count());
    unwinds.push_back((size_t)r.u());
    f.blocks.back()->generic = r.b();
  }
  if (!r.ok) return;
  for (size_t k = 0; k < nblocks; ++k) {
    if (unwinds[k] > nblocks) return (void)r.fail();
    f.blocks[k]->unwind = unwinds[k] ? f.blocks[unwinds[k] - 1].get() : nullptr;
  }
  std::vector<Instruction *> insts;
  for (size_t k = 0; k < nblocks && r.ok; ++k)
    for (size_t n = 0; n < sizes[k] && r.ok; ++n) {
      auto op = (Op)r.u();
      auto type = (Type)r.u();
      if (op > Op::Ret || type > Type::Args) return (void)r.fail();
      BasicBlock *b = f.blocks[k].get();
      b->insts.push_back(std::make_unique<Instruction>(op, type, b));
      Instruction *i = b->insts.back().get();
      i->loc.line = (uint32_t)r.u();
      i->loc.col = (uint32_t)r.u();
      i->unop = (UnOp)ranged(r, (uint64_t)UnOp::BitNot);
      i->binop = (BinOp)ranged(r, (uint64_t)BinOp::Shr);
      i->byOne = r.b();
      i->grows = r.b();
      i->moves = r.b();
      i->pred = (IntPred)ranged(r, (uint64_t)IntPred::Ge);
      i->imm = r.d();
      i->var = readVarRef(r, f, m);
      i->access = (Access)ranged(r, (uint64_t)Access::MaybeRef);
      i->callee = readCallee(r, st);
      i->message = r.str();
      i->alias = r.str();
      i->index = (uint32_t)r.u();
      readClass(r, st, &i->classIndex);
      i->superSend = r.b();
      i->dispatched = r.b();
      i->blockFn = readFunction(r, st);
      size_t ncaptures = r.count();
      for (size_t c = 0; c < ncaptures && r.ok; ++c) i->captures.push_back(readVarRef(r, f, m));
      size_t ncells = r.count();
      for (size_t c = 0; c < ncells && r.ok; ++c) i->valueCells.push_back(r.b());
      insts.push_back(i);
    }
  auto value = [&]() -> Value * {
    switch (r.u()) {
    case 0: {
      uint64_t k = r.u();
      if (k < constants.size()) return constants[k];
      break;
    }
    case 1: {
      uint64_t b = r.u(), p = r.u();
      if (b < f.blocks.size() && p < f.blocks[b]->params.size()) return f.blocks[b]->params[p].get();
      break;
    }
    case 2: {
      uint64_t k = r.u();
      if (k < insts.size()) return insts[k];
      break;
    }
    default: break;
    }
    r.fail();
    return nullptr;
  };
  for (Instruction *i : insts) {
    size_t nops = r.count();
    for (size_t k = 0; k < nops && r.ok; ++k)
      if (Value *v = value()) i->addOperand(v);
    size_t ntargets = r.count();
    i->targets.resize(ntargets);
    for (size_t t = 0; t < ntargets && r.ok; ++t) {
      uint64_t b = r.u();
      size_t nargs = r.count();
      std::vector<Value *> args;
      for (size_t k = 0; k < nargs && r.ok; ++k)
        if (Value *v = value()) args.push_back(v);
      if (b >= f.blocks.size()) return (void)r.fail();
      if (r.ok) i->setTarget(t, f.blocks[b].get(), std::move(args));
    }
    if (!r.ok) return;
  }
}

Module::Class::Reflected readReflected(Reader &r) {
  Module::Class::Reflected out;
  out.spelled = r.str();
  out.type = r.str();
  out.attributes = (uint32_t)r.u();
  size_t n = r.count();
  for (size_t k = 0; k < n && r.ok; ++k) out.classes.push_back((int32_t)r.s());
  return out;
}

void readClassDeclaration(Reader &r, ReadState &st, Module::Class &c) {
  c.name = r.str();
  c.isStatic = r.b();
  c.scalar = r.b();
  c.kind = (uint32_t)r.u();
  for (auto *list : {&c.parents, &c.interfaces}) {
    size_t n = r.count();
    for (size_t k = 0; k < n && r.ok; ++k) {
      Module::Class::Parent p;
      p.name = r.str();
      p.local = (int32_t)r.s();
      list->push_back(std::move(p));
    }
  }
  for (auto *list : {&c.vars, &c.classVars}) {
    size_t n = r.count();
    for (size_t k = 0; k < n && r.ok; ++k) {
      Module::Class::Variable v;
      v.name = r.str();
      v.flags = (uint32_t)r.u();
      v.reflected = readReflected(r);
      list->push_back(std::move(v));
    }
  }
  for (auto *list : {&c.friendClasses, &c.friendFunctions}) {
    size_t n = r.count();
    for (size_t k = 0; k < n && r.ok; ++k) list->push_back(r.str());
  }
  size_t n = r.count();
  for (size_t k = 0; k < n && r.ok; ++k) {
    Module::Class::Method mt;
    mt.message = r.str();
    mt.fn = readFunction(r, st);
    mt.flags = (uint32_t)r.u();
    mt.reflected = readReflected(r);
    size_t params = r.count();
    for (size_t p = 0; p < params && r.ok; ++p) {
      Module::Class::Param param;
      param.spelled = r.str();
      param.type = r.str();
      mt.params.push_back(std::move(param));
    }
    c.methods.push_back(std::move(mt));
  }
  c.init = readFunction(r, st);
  c.destructor = readFunction(r, st);
  c.attributes = readFunction(r, st);
  c.classAttributes = (uint32_t)r.u();
}

// The header: the fingerprint checked, the modules compiled elsewhere named (with `available`, each found there: a
// runtime's carried module by its name and stamp, a library's by its library and name).
bool readHeader(Reader &r, std::string_view bytes, const std::vector<const Module *> *available, ReadState &st) {
  if (bytes.substr(0, 4) != kMagic) return false;
  r = Reader(bytes.substr(4));
  if (r.u() != fingerprint() || !r.ok) return false;
  size_t n = r.count();
  for (size_t k = 0; k < n && r.ok; ++k) {
    std::string library = r.str(), name = r.str();
    uint64_t hash = r.u();
    st.runtime = st.runtime || library.empty();
    const Module *found = nullptr;
    if (available)
      for (const Module *l : *available)
        if (l->xblibrary == library && l->name == name && (!library.empty() || l->sourceHash == hash)) found = l;
    if (available && !found) {
      st.unavailable = !library.empty();
      st.error = library.empty() ? "its bodies were compiled with another build of the runtime's carried source " + name
                                 : "its bodies call the module " + name + " of the library " + library +
                                       ", whose bodies are not read";
      return false;
    }
    st.others.push_back(found);
  }
  return r.ok;
}

} // namespace

bool needsRuntimeLibrary(std::string_view bytes) {
  Reader r(bytes);
  ReadState st;
  return readHeader(r, bytes, nullptr, st) && st.runtime;
}

std::vector<std::unique_ptr<Module>> readModules(std::string_view bytes, const std::string &library,
                                                 const std::vector<const Module *> &available, std::string &error,
                                                 bool &unavailable) {
  Reader r(bytes);
  ReadState st;
  unavailable = false;
  if (!readHeader(r, bytes, &available, st)) {
    error = !st.error.empty() ? st.error : "its bodies were written by another xbc";
    unavailable = st.unavailable;
    return {};
  }
  size_t nmodules = r.count();
  for (size_t k = 0; k < nmodules && r.ok; ++k) {
    auto m = std::make_unique<Module>();
    m->name = r.str();
    m->file = r.str();
    m->xblibrary = library;
    for (const Module *l : st.others) // the numbering of the classes its code names: the header's modules
      if (l) m->library.push_back(l);
    st.modules.push_back(std::move(m));
    Module &mod = *st.modules.back();
    // STATICs' items need a function to own their constants: the module's first (its functions are made after them).
    size_t nstatics = r.count();
    auto holder = std::make_unique<Function>(Function::Kind::ModuleInit, "");
    for (size_t s = 0; s < nstatics && r.ok; ++s) {
      mod.statics.push_back(readVar(r, *holder));
      if (mod.statics.back()->kind != Var::Kind::Static || mod.statics.back()->index != s) r.fail();
    }
    size_t nfunctions = r.count();
    for (size_t n = 0; n < nfunctions && r.ok; ++n) {
      auto kind = (Function::Kind)ranged(r, (uint64_t)Function::Kind::ModuleInit);
      auto f = std::make_unique<Function>(kind, r.str());
      f->stackName = r.str();
      setFunctionFlags(*f, (uint32_t)r.u());
      f->numParams = (uint32_t)r.u();
      f->returnTypes = (uint32_t)r.u();
      size_t ntypes = r.count();
      for (size_t t = 0; t < ntypes && r.ok; ++t) f->paramTypes.push_back((uint32_t)r.u());
      f->paramClasses.resize(r.count()); // not resized again: readClass may set an element later
      for (size_t c = 0; c < f->paramClasses.size() && r.ok; ++c) readClass(r, st, &f->paramClasses[c]);
      size_t nvars = r.count();
      for (size_t v = 0; v < nvars && r.ok; ++v) f->vars.push_back(readVar(r, *f));
      if (!plausibleVars(*f)) r.fail();
      f->carried = true;
      mod.functions.push_back(std::move(f));
    }
    if (!mod.functions.empty())
      for (auto &c : holder->constants) mod.functions.front()->constants.push_back(std::move(c));
    else if (!holder->constants.empty())
      r.fail();
    for (size_t n = 0; n < nfunctions && r.ok; ++n) readBody(r, st, mod, *mod.functions[n]);
    mod.init = readFunction(r, st);
    for (auto *list : {&mod.initProcs, &mod.exitProcs}) {
      size_t n = r.count();
      for (size_t p = 0; p < n && r.ok; ++p) list->push_back(readFunction(r, st));
    }
    size_t nrequests = r.count();
    for (size_t q = 0; q < nrequests && r.ok; ++q) mod.requests.push_back(readCallee(r, st));
    size_t nclasses = r.count();
    for (size_t c = 0; c < nclasses && r.ok; ++c) {
      mod.classes.emplace_back();
      readClassDeclaration(r, st, mod.classes.back());
    }
    if (r.ok && (!settleClasses(st, mod) || !classesNamed(mod))) r.fail();
  }
  if (!r.ok || !r.atEnd()) {
    error = "its bodies are damaged";
    return {};
  }
  return std::move(st.modules);
}

} // namespace xb::xir
