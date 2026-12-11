// A send to an object whose class is known exactly (a class the module names, its own or a library's, whose whole line
// is its module's: ClassInfo), and a Super send of a method to its own Self (a method), reaches what the runtime would
// reach: found when compiling by the runtime's own rules (xbclass.h, through ClassModel), a method becomes a call of
// its function, an instance variable read or assigned an object.get or object.set of its slot.
//
// A send to an object whose class is not known (made by a macro, read from an array, a method's Self) reaches the same
// when the object is of a class whose messages are resolved here: when the classes the module names that answer the
// message all reach one method (or one class reaches an instance variable), the send is versioned on the object's class
// (`object.is`): the version for those classes reaches what resolving gives (a call the inliner may then run in place),
// the other keeps the send (`dispatched`). When they reach small methods of their own instead, the send is versioned on
// each method's classes in turn, a chain of tests; a loop's sends to an object from outside it are versioned with the
// whole loop on the one class that answers them all. A class's members are fixed once it is prepared, so an object of
// the class, exactly and seen as itself (not a cast), reaches them whatever made it. A method's sends to its own Self
// are left alone: its body stays as small as it was, to be inlined where its class is known (resolve-sends there, or
// its copy typed for it) or not (its sends are then the caller's, which this versions). But for two, which reach one
// thing whatever the object's class (the method's or a subclass of it): every send to Self in a method of a FINAL
// class, which has no subclass, and a send to Self that reaches a FINAL method, which no subclass that makes objects
// declares again (xb_class_check).
#include "xir/passes/Passes.h"

#include "xir/Analysis.h"
#include "xir/Builder.h"
#include "xir/ClassModel.h"
#include "xir/Transform.h"
#include "xir/Types.h"

#include "xbrt.h" // type tags

#include <algorithm>
#include <cstddef>
#include <memory>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace xb::xir {

namespace {

// A read of the method's own Self (its parameter 0), which nothing in it assigns (onlyLoaded): a Super send to it
// reaches the parent's method of the method's class, which the runtime finds from that class alone (a value that is
// no object included: runtime.md). A variable's slot is the object's class's (the runtime's to find).
// Whether send `i` to its method's own Self reaches one thing whatever the object's class: the method's class is FINAL,
// or the message reaches a FINAL method from it.
bool sealed(const ClassModel &model, const Instruction &i) {
  if (model.declaration(i.classIndex).kind & XB_CLASS_FINAL) return true;
  std::optional<xb_member> member = model.resolve(i.classIndex, i.classIndex, false, i.message);
  return member && member->kind == XB_MK_METHOD && (member->flags & XB_MEMBER_FINAL);
}

bool readsOwnSelf(const Function &f, const Value *v) {
  const Instruction *load = asInstruction(v, Op::Load);
  const Var *self = load ? load->var : nullptr;
  return f.method && self && self->kind == Var::Kind::Frame && self->index == 0 && onlyLoaded(f, self);
}

// What send `i` becomes in block `b` when its receiver is an object of class `c` that reaches `member`: a call of a
// method, an object.get or object.set of an instance variable; null for what the runtime answers itself (a class
// variable, an assignment of several values or of a reference).
std::unique_ptr<Instruction> resolved(const ClassModel &model, int32_t c, const xb_member &member, const Instruction &i,
                                      BasicBlock *b) {
  std::unique_ptr<Instruction> made;
  switch (member.kind) {
  case XB_MK_METHOD: {
    Function *fn = model.method(member);
    if (!fn) return nullptr;
    made = std::make_unique<Instruction>(Op::Call, Type::Item, b);
    made->callee.function = fn;
    for (Value *v : i.operands()) made->addOperand(v);
    break;
  }
  case XB_MK_GET: // the arguments are ignored, as the runtime does
    made = std::make_unique<Instruction>(Op::ObjectGet, Type::Item, b);
    made->addOperand(i.operand(0));
    made->index = model.slot(c, member);
    break;
  case XB_MK_SET: // none (the value unchanged), the first of several, the value a reference designates: the runtime's
    if (i.operands().size() != 2 || isReference(i.operand(1))) return nullptr;
    made = std::make_unique<Instruction>(Op::ObjectSet, Type::Item, b);
    made->addOperand(i.operand(0));
    made->addOperand(i.operand(1));
    made->index = model.slot(c, member);
    break;
  default: return nullptr; // a class variable: the runtime's
  }
  made->loc = i.loc;
  return made;
}

// New sent to an object of class `c` (send `k` of block `b`) that no member of its line answers, nor names (a cast):
// what the runtime answers itself, the class's Init sent from the class with the arguments, then the object: a call
// of that method (its result unused) when it is one the class reaches, nothing when no member answers Init; the send's
// value is the object. False, the send kept, for anything else (an Init variable, a scope only a friend passes);
// `erased` tells that the send left the block with nothing in its place. The send goes to `removed`, kept to the end of
// the pass: ClassInfo knows values by address, which a new instruction must not take over.
bool newByInit(const ClassModel &model, int32_t c, BasicBlock *b, size_t k, bool &erased,
               std::vector<std::unique_ptr<Instruction>> &removed) {
  Instruction &send = *b->insts[k];
  if (send.message != "NEW" || !model.answersByDefault(c, "NEW")) return false;
  Value *object = send.operand(0);
  std::unique_ptr<Instruction> made;
  if (std::optional<xb_member> init = model.resolve(c, c, false, "INIT")) {
    if (init->kind != XB_MK_METHOD || !(made = resolved(model, c, *init, send, b))) return false;
  } else if (!model.answersByDefault(c, "INIT")) {
    return false;
  }
  send.replaceAllUsesWith(object);
  send.dropOperands();
  erased = !made;
  removed.push_back(std::move(b->insts[k]));
  if (made) b->insts[k] = std::move(made);
  else b->insts.erase(b->insts.begin() + (std::ptrdiff_t)k);
  return true;
}

// The classes a test of the receiver may take for a send, at most this many (a test each).
constexpr size_t kMaxSpeculated = 8;

// Whether class `c` makes objects of its own (not a SCALAR class, whose values are no objects, nor an ABSTRACT class
// or an interface).
bool makesObjects(const ClassModel &model, int32_t c) {
  const Module::Class &declared = model.declaration(c);
  return !declared.scalar && !(declared.kind & (XB_CLASS_ABSTRACT | XB_CLASS_INTERFACE));
}

// The classes a speculation of send `i` looks at: the module's own when one of them answers it, else its libraries'.
std::pair<int32_t, int32_t> speculatedRange(const Module &m, const ClassModel &model, const Instruction &i) {
  int32_t own = (int32_t)m.classes.size();
  for (int32_t c = 0; c < own; ++c)
    if (model.resolve(c, i.classIndex, false, i.message)) return {0, own};
  return {own, (int32_t)classCount(m)};
}

// The classes the module names that make objects of their own that answer send `i` by resolving it to what `*member`
// is set to: a method all of them reach, or an instance variable of the one class that reaches it; none when the
// classes answering reach different members, or too many of them do (speculatedRange: the module's own first, as
// alone; the libraries' classes when none of its own answers).
std::vector<int32_t> answering(const Module &m, const ClassModel &model, const Instruction &i,
                               std::optional<xb_member> &member) {
  auto [from, to] = speculatedRange(m, model, i);
  std::vector<int32_t> out;
  const Function *fn = nullptr;
  for (int32_t c = from; c < to; ++c) {
    if (!makesObjects(model, c)) continue;
    std::optional<xb_member> reached = model.resolve(c, i.classIndex, false, i.message);
    if (!reached) continue;
    const Function *g = reached->kind == XB_MK_METHOD ? model.method(*reached) : nullptr;
    if (!out.empty() && (!g || g != fn)) return {};
    fn = g;
    member = reached;
    out.push_back(c);
  }
  return out.size() > kMaxSpeculated ? std::vector<int32_t>{} : out;
}

// The methods that the classes the module names (speculatedRange) that make objects of their own reach for send `i`,
// with those classes, when more than one does, each method small enough to be inlined (kMaxInlinedInstructions),
// at most kMaxSpeculated of them: the send is then versioned on each group of classes in turn, one test each (the
// send's cost is the tests alone where the bodies are inlined); none when a class answers it otherwise (a variable).
struct MethodGroup {
  std::vector<int32_t> classes;
  xb_member member;
};
std::vector<MethodGroup> answeringEach(const Module &m, const ClassModel &model, const Instruction &i) {
  auto [from, to] = speculatedRange(m, model, i);
  std::vector<MethodGroup> out;
  std::vector<const Function *> methods;
  for (int32_t c = from; c < to; ++c) {
    if (!makesObjects(model, c)) continue;
    std::optional<xb_member> reached = model.resolve(c, i.classIndex, false, i.message);
    if (!reached) continue;
    const Function *fn = reached->kind == XB_MK_METHOD ? model.method(*reached) : nullptr;
    if (!fn || instructionCount(*fn) > kMaxInlinedInstructions) return {};
    auto at = std::find(methods.begin(), methods.end(), fn);
    if (at != methods.end()) {
      out[(size_t)(at - methods.begin())].classes.push_back(c);
    } else {
      methods.push_back(fn);
      out.push_back({{c}, *reached});
    }
  }
  return out.size() < 2 || out.size() > kMaxSpeculated ? std::vector<MethodGroup>{} : out;
}

// The one class (that makes objects of its own) answering every message sent in loop `l` to `receiver`, a value from
// outside it or one the loop carries: the class each of those sends is versioned on, alone (its receiver's test the
// same in every pass, which the loop passes take out of the loop); -1 when no class or more than one answers them all.
int32_t loopClass(const Module &m, const ClassModel &model, const Loop &l, const Value *receiver) {
  std::vector<const Instruction *> sends;
  for (const BasicBlock *b : l.blocks)
    for (const auto &i : b->insts)
      if (i->op == Op::Send && !i->superSend && i->operand(0) == receiver) sends.push_back(i.get());
  int32_t found = -1;
  for (int32_t c = 0; c < (int32_t)classCount(m) && !sends.empty(); ++c) {
    if (!makesObjects(model, c)) continue;
    bool all = std::all_of(sends.begin(), sends.end(), [&](const Instruction *s) {
      return model.resolve(c, s->classIndex, false, s->message).has_value();
    });
    if (!all) continue;
    if (found >= 0) return -1;
    found = c;
  }
  return found;
}

// Whether `v` is a value loop `l` carries: a parameter of its header.
bool carriedBy(const Loop &l, const Value *v) {
  const BlockParam *p = asParam(v);
  return p && p->block == l.header;
}

// Whether `v` is defined outside loop `l` (an argument, a value of a block before it).
bool definedOutside(const Loop &l, const Value *v) {
  if (const auto *i = dynamic_cast<const Instruction *>(v)) return !l.contains(i->parent);
  if (const BlockParam *p = asParam(v)) return !l.contains(p->block);
  return false;
}

// Versions send `s` (at position `k` of block `b`) on the class of its receiver: the test goes right before it, and the
// copy that runs when the receiver is one of `classes` holds `made` instead of the send; the block that keeps the
// send, first in it, is returned. `chained`: a test of a chain (object.is `index` 1), no likelier than the next.
BasicBlock *version(Function &f, BasicBlock *b, size_t k, const std::vector<int32_t> &classes,
                    std::unique_ptr<Instruction> made, bool chained = false) {
  Instruction *s = b->insts[k].get();
  Builder builder(&f);
  builder.setBlock(b);
  builder.setLoc(s->loc);
  size_t before = b->insts.size();
  Value *test = nullptr;
  for (int32_t c : classes) {
    Instruction *is = builder.objectIs(s->operand(0), c);
    is->index = chained ? 1 : 0;
    test = test ? builder.boolNot(builder.boolAnd(builder.boolNot(test), builder.boolNot(is))) : is;
  }
  size_t tests = b->insts.size() - before; // made at the end: moved before the send
  std::rotate(b->insts.begin() + (std::ptrdiff_t)k, b->insts.end() - (std::ptrdiff_t)tests, b->insts.end());
  BasicBlock *region = splitAfter(f, b, k + tests - 1);
  splitAfter(f, region, 0);
  BlockCopy copy = copyBlocks(f, {region}, ".resolved");
  BasicBlock *direct = copy.blocks.at(region);
  auto *copied = static_cast<Instruction *>(copy.values.at(s));
  made->parent = direct;
  copy.values[s] = made.get();
  copied->replaceAllUsesWith(made.get());
  copied->dropOperands();
  for (auto &slot : direct->insts)
    if (slot.get() == copied) slot = std::move(made);
  s->dispatched = true; // the version for the other classes
  b->takeTerminator();
  builder.setBlock(b);
  builder.condBr(test, direct, region);
  joinDefinitions(f, {{{region, s}, {direct, copy.values.at(s)}}}, {region, direct});
  return region;
}

// A loop that sends to more values than this from outside it or carried, whose classes are not known, is versioned send
// by send: a version of the whole loop for each value would copy it again for each (18 objects carried: 25 s to
// compile).
constexpr size_t kMaxLoopReceivers = 2;
// A loop versioned whole is at most this many instructions, with those of the methods its sends to the receiver reach
// (which the copy may inline): its copy doubles them.
constexpr size_t kMaxVersionedLoop = 500;

// Whether instruction `k` of block `b` is a send an AWAIT right before it fuses with: the runtime hands the AWAIT the
// method the send reaches, so it stays a send.
bool fusedWithAwait(const BasicBlock &b, size_t k) { return k > 0 && b.insts[k - 1]->op == Op::AwaitFuse; }

// Versions loop `l` (the innermost one around a send, with the loops inside it) whole on the class of `receiver`, a
// value from outside it or one the loop carries (tested again on each way back: `latch`), when every message the loop
// sends it reaches a member of class `c` (loopClass): the test runs once before the loop, the loop's copy that runs
// when the receiver is an object of that class holds each send resolved, and the original keeps them (`dispatched`).
// The values of the loop used after it are joined where the two meet. False, nothing changed, when the loop unwinds
// (unwind blocks take no parameters: a value of the copy could not be joined there), is too large, holds a send kept
// dispatched already (a loop is versioned once: only its copy is again, on another receiver, so the copies grow with
// the receivers, not exponentially), or a send to the receiver would stay the runtime's in the copy (one with `...`,
// one an AWAIT fuses, a class variable, several values assigned).
bool versionLoop(Function &f, const ClassModel &model, const Loop &l, Value *receiver, int32_t c) {
  std::vector<std::pair<Instruction *, xb_member>> sends;
  std::unordered_set<const Value *> receivers; // from outside it or carried, of the sends the runtime answers still
  size_t count = 0;
  for (BasicBlock *b : l.blocks) {
    if (b->unwind) return false;
    count += b->insts.size();
    for (size_t k = 0; k < b->insts.size(); ++k) {
      Instruction *i = b->insts[k].get();
      if (i->op != Op::Send) continue;
      if (i->dispatched) return false;
      if (!i->superSend && (definedOutside(l, i->operand(0)) || carriedBy(l, i->operand(0))))
        receivers.insert(i->operand(0));
      if (i->superSend || i->operand(0) != receiver) continue;
      if (i->hasRest() || fusedWithAwait(*b, k)) return false;
      std::optional<xb_member> member = model.resolve(c, i->classIndex, false, i->message);
      if (!member || !resolved(model, c, *member, *i, b)) return false;
      if (const Function *method = member->kind == XB_MK_METHOD ? model.method(*member) : nullptr)
        count += instructionCount(*method); // what inlining may bring into the copy
      sends.push_back({i, *member});
    }
  }
  if (sends.empty() || receivers.size() > kMaxLoopReceivers || count > kMaxVersionedLoop ||
      instructionCount(f) + count > kMaxCallerInstructions)
    return false;
  // The block the loop is entered from: the ways into the header from outside go to it, with the header's arguments.
  BasicBlock *header = l.header;
  BasicBlock *pre = f.addBlock(header->name + ".version");
  std::vector<Value *> args;
  for (auto &p : header->params) args.push_back(pre->addParam(p->type()));
  for (auto &b : f.blocks) {
    if (l.contains(b.get()) || b.get() == pre) continue;
    if (Instruction *t = b->terminator())
      for (size_t k = 0; k < t->targets.size(); ++k)
        if (t->targets[k].block == header) t->setTarget(k, pre, t->targets[k].args);
  }
  BlockCopy copy = copyBlocks(f, l.blocks, ".class");
  for (auto &[s, member] : sends) {
    auto *copied = static_cast<Instruction *>(copy.values.at(s));
    BasicBlock *b = copied->parent;
    std::unique_ptr<Instruction> made = resolved(model, c, member, *copied, b);
    copied->replaceAllUsesWith(made.get());
    copy.values[s] = made.get();
    copied->dropOperands();
    for (auto &slot : b->insts)
      if (slot.get() == copied) slot = std::move(made);
    s->dispatched = true; // the version for any other value
  }
  Builder builder(&f);
  builder.setLoc(sends.front().first->loc);
  builder.setBlock(pre);
  // A receiver the loop carries (its header's parameter) is tested where the loop is entered, and again on each way
  // back in the copy (its block `latch`): a value of another class goes on in the original from there.
  const BlockParam *carried = asParam(receiver);
  if (carried && carried->block != header) carried = nullptr;
  BasicBlock *into = copy.blocks.at(header);
  builder.condBr(builder.objectIs(carried ? args[carried->index] : receiver, c), into, header, args, args);
  std::unordered_set<const BasicBlock *> inside(l.blocks.begin(), l.blocks.end());
  if (carried) {
    BasicBlock *latch = f.addBlock(header->name + ".class.back");
    std::vector<Value *> back;
    for (auto &p : header->params) back.push_back(latch->addParam(p->type()));
    for (auto &[orig, made] : copy.blocks)
      if (Instruction *t = made->terminator())
        for (size_t k = 0; k < t->targets.size(); ++k)
          if (t->targets[k].block == into) t->setTarget(k, latch, t->targets[k].args);
    builder.setBlock(latch);
    builder.condBr(builder.objectIs(back[carried->index], c), into, header, back, back);
    inside.insert(latch);
  }
  // The loop's values used after it: the original's and the copy's, joined.
  for (auto &[orig, made] : copy.blocks) inside.insert(made);
  inside.insert(pre);
  std::vector<Definitions> defs;
  for (BasicBlock *b : l.blocks) {
    BasicBlock *mine = copy.blocks.at(b);
    auto usedAfter = [&](const Value &v) {
      return std::any_of(v.users().begin(), v.users().end(),
                         [&](const Instruction *u) { return !inside.count(u->parent); });
    };
    for (size_t k = 0; k < b->params.size(); ++k)
      if (usedAfter(*b->params[k])) defs.push_back({{b, b->params[k].get()}, {mine, mine->params[k].get()}});
    for (auto &i : b->insts)
      if (i->type() != Type::Void && usedAfter(*i))
        defs.push_back({{b, i.get()}, {copy.ends.count(b) ? copy.ends.at(b) : mine, copy.values.at(i.get())}});
  }
  if (!defs.empty()) joinDefinitions(f, defs, inside);
  return true;
}

} // namespace

bool resolveSends(Module &m, Function &f) {
  if (!classCount(m)) return false;
  ClassModel model(m);
  CFG cfg(f);
  ClassInfo classes(f, cfg, model);
  std::vector<std::unique_ptr<Instruction>> removed; // freed at the end: ClassInfo knows values by address
  bool changed = false;
  // A test of a value whose class is known where it runs (made by class.new, a typed copy's parameter, a test that
  // dominates it): its answer, a constant (a method versioned before it was inlined where its object's class is known).
  for (BasicBlock *b : cfg.order())
    for (auto &i : b->insts)
      if (i->op == Op::ObjectIs && !i->users().empty())
        if (int32_t c = classes.at(i->operand(0), b); c != kNoClass) {
          i->replaceAllUsesWith(Builder(&f).boolean(c == i->classIndex));
          changed = true;
        }
  for (BasicBlock *b : cfg.order()) {
    for (size_t k = 0; k < b->insts.size(); ++k) {
      Instruction &i = *b->insts[k];
      // An AWAIT fuses with the send right after it: the runtime hands it the method the send reaches.
      if (i.op != Op::Send || i.hasRest() || fusedWithAwait(*b, k)) continue;
      int32_t c = classes.at(i.operand(0), b);
      bool fromMethod = c == kNoClass && i.superSend && i.classIndex >= 0 && readsOwnSelf(f, i.operand(0));
      if (fromMethod) c = i.classIndex;
      bool toSelf = c == kNoClass && !i.superSend && i.classIndex >= 0 &&
                    !model.declaration(i.classIndex).scalar && readsOwnSelf(f, i.operand(0));
      if (toSelf && sealed(model, i)) c = i.classIndex;
      else if (toSelf) continue;
      if (c == kNoClass) continue;
      std::optional<xb_member> member = model.resolve(c, i.classIndex, i.superSend, i.message);
      bool erased = false;
      if (!member && !i.superSend && !fromMethod && !toSelf && newByInit(model, c, b, k, erased, removed)) {
        if (erased) --k; // the next instruction is at k now (unsigned: wraps, then back to 0)
        changed = true;
        continue;
      }
      if (!member || (fromMethod && member->kind != XB_MK_METHOD)) continue;
      std::unique_ptr<Instruction> made = resolved(model, c, *member, i, b);
      if (!made) continue;
      i.replaceAllUsesWith(made.get());
      i.dropOperands();
      removed.push_back(std::move(b->insts[k]));
      b->insts[k] = std::move(made);
      changed = true;
    }
  }
  return changed;
}

bool speculateSends(Module &m, Function &f) {
  if (!classCount(m)) return false;
  ClassModel model(m);
  bool changed = false;
  for (bool again = true; again;) {
    again = false;
    CFG cfg(f);
    TypeInfo types(cfg);
    ClassInfo classes(f, cfg, model);
    Loops loops(cfg);
    // The sends a loop's class versions first (a loop versioned whole holds no send dispatched yet), then the others.
    for (int pass = 0; pass < 2 && !again; ++pass) {
      for (BasicBlock *b : cfg.order()) {
        for (size_t k = 0; k < b->insts.size() && !again; ++k) {
          Instruction &s = *b->insts[k];
          if (s.op != Op::Send || s.hasRest() || s.superSend || s.dispatched ||
              fusedWithAwait(*b, k) ||
              classes.at(s.operand(0), b) != kNoClass || !(types.of(s.operand(0)) & typeBit(XB_T_OBJECT)) ||
              readsOwnSelf(f, s.operand(0)))
            continue;
          std::optional<xb_member> member;
          std::vector<int32_t> those;
          const Loop *l = loops.innermost(b);
          int32_t c = l && (definedOutside(*l, s.operand(0)) || carriedBy(*l, s.operand(0)))
                          ? loopClass(m, model, *l, s.operand(0))
                          : -1;
          if ((c >= 0) != (pass == 0)) continue;
          if (c >= 0) {
            if (versionLoop(f, model, *l, s.operand(0), c)) {
              again = changed = true;
              break;
            }
            member = model.resolve(c, s.classIndex, false, s.message);
            those = {c};
          } else {
            those = answering(m, model, s, member);
          }
          if (those.empty()) { // classes that reach methods of their own: a chain of tests, one a method, in turn
            std::vector<MethodGroup> groups = answeringEach(m, model, s);
            if (groups.empty() || std::any_of(groups.begin(), groups.end(), [&](const MethodGroup &g) {
                  return !resolved(model, g.classes.front(), g.member, s, b);
                }))
              continue;
            BasicBlock *at = b;
            size_t pos = k;
            for (const MethodGroup &g : groups) { // each next test goes in the version that keeps the send
              at = version(f, at, pos, g.classes, resolved(model, g.classes.front(), g.member, s, at), true);
              pos = 0;
            }
            again = changed = true;
            break;
          }
          if (!member) continue;
          std::unique_ptr<Instruction> made = resolved(model, those.front(), *member, s, b);
          if (!made) continue;
          version(f, b, k, those, std::move(made));
          again = changed = true;
        }
        if (again) break;
      }
    }
  }
  return changed;
}

} // namespace xb::xir
