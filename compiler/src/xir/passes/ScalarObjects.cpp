// Scalar replacement of objects: an object the function makes (class.new) whose value only its own code reads and
// writes the variables of (object.get, object.set), tests the class of (object.is) and passes to the block parameters
// of objects like it, is no object at all: each of its variables becomes a LOCAL of the function (promote-variables
// then keeps them in registers), and making it costs nothing.
//
// A group is such objects and the block parameters that join them (each argument of the parameter one of the group: a
// loop's object carried from one pass to the next, `s := s:Add( v )` once its sends are resolved). Each member has
// LOCALs of its own; the way into a parameter copies the variables of the object passed into the parameter's (in a
// block of that way's own, all at once), which holds only when the object passed is not used after that way but through
// the parameter, nor passed twice on it (else two names would see one object, and a copy two). Any other use (a send, a
// call or an array that takes it, ==, a store into a variable) keeps the group's objects real. The class: one whose
// line the module knows, that breaks no rule (making its objects would raise the error), has no DESTRUCTOR nor ABSTRACT
// class in its line, and whose INIT values are constants (the values each object copies, which the runtime makes once:
// a constant made once is the same made each time; an array is not).
#include "xir/passes/Passes.h"

#include "xir/Analysis.h"
#include "xir/Builder.h"
#include "xir/ClassModel.h"
#include "xir/Transform.h"

#include <algorithm>
#include <map>
#include <memory>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace xb::xir {

namespace {

// The initial value of each variable (slot) of an object of class `c`, constants all, or nothing when the class is
// not one whose objects can be replaced.
std::optional<std::vector<const Constant *>> initialValues(const ClassModel &model, int32_t c) {
  const std::vector<const xb_class_def *> *line = model.line(c);
  if (!line || !model.check(c).empty()) return std::nullopt;
  std::vector<const Constant *> slots;
  for (const xb_class_def *def : *line) {
    const Module::Class &declared = model.declaration(model.indexOf(def));
    if (declared.destructor || (declared.kind & XB_CLASS_ABSTRACT)) return std::nullopt;
    const Function *init = declared.init;
    const Instruction *values = nullptr;
    if (init) { // the INIT values: the array literal it returns, and nothing else done (branches aside)
      for (auto &ib : init->blocks)
        for (auto &i : ib->insts) {
          if (i->op == Op::Br || i->op == Op::ArrayLit) continue;
          const Instruction *lit = i->op == Op::Ret && !i->operands().empty()
                                       ? asInstruction(i->operand(0), Op::ArrayLit)
                                       : nullptr;
          if (!lit || (values && values != lit)) return std::nullopt;
          values = lit;
        }
      if (!values || values->operands().size() < def->nvars) return std::nullopt;
    }
    for (uint32_t k = 0; k < def->nvars; ++k) {
      const Constant *v = values ? asConstant(values->operand(k)) : nullptr;
      if (values && !v) return std::nullopt;
      slots.push_back(v); // null: NIL
    }
  }
  return slots;
}

// Whether `v` is used, other than by `except`, in a block reachable from `from` without passing through the block
// that defines it (`def`): live on the way into `from`.
bool liveInto(const Value *v, const BasicBlock *def, const BasicBlock *from, const Instruction *except) {
  std::unordered_set<const BasicBlock *> uses;
  for (const Instruction *u : v->users())
    if (u != except) uses.insert(u->parent);
  std::vector<const BasicBlock *> work{from};
  std::unordered_set<const BasicBlock *> seen{from};
  while (!work.empty()) {
    const BasicBlock *b = work.back();
    work.pop_back();
    if (b == def) continue;
    if (uses.count(b)) return true;
    if (const Instruction *t = b->terminator())
      for (const Target &tg : t->targets)
        if (seen.insert(tg.block).second) work.push_back(tg.block);
  }
  return false;
}

class Groups {
public:
  Groups(Function &f, const ClassModel &model) {
    // The members: the objects made of classes that can be replaced, then the block parameters all of whose arguments
    // are members of one class (taken out until none is left that breaks it).
    for (auto &b : f.blocks)
      for (auto &i : b->insts)
        if (i->op == Op::ClassNew && i->classIndex >= 0) {
          auto it = values_.find(i->classIndex);
          if (it == values_.end()) it = values_.emplace(i->classIndex, initialValues(model, i->classIndex)).first;
          if (it->second) classOf_[i.get()] = i->classIndex;
        }
    std::unordered_map<const BlockParam *, std::vector<std::pair<Instruction *, size_t>>> incoming;
    for (auto &[block, terms] : predecessorTerminators(f))
      for (Instruction *t : terms)
        for (size_t k = 0; k < t->targets.size(); ++k)
          for (size_t a = 0; a < t->targets[k].args.size(); ++a)
            incoming[t->targets[k].block->params[a].get()].push_back({t, k});
    std::vector<BlockParam *> params;
    for (auto &b : f.blocks)
      for (auto &p : b->params)
        if (p->type() == Type::Item && incoming.count(p.get())) params.push_back(p.get());
    for (BlockParam *p : params) classOf_[p] = kNoClass; // not decided: a member while no argument says otherwise
    for (bool changed = true; changed;) {
      changed = false;
      for (BlockParam *p : params) {
        auto it = classOf_.find(p);
        if (it == classOf_.end()) continue;
        int32_t c = kNoClass;
        bool member = true;
        for (auto [t, k] : incoming.at(p)) {
          const Value *arg = t->targets[k].args[p->index];
          auto a = classOf_.find(arg);
          if (a == classOf_.end() || (a->second != kNoClass && c != kNoClass && a->second != c)) {
            member = false;
            break;
          }
          if (a->second != kNoClass) c = a->second;
        }
        if (!member) {
          classOf_.erase(it);
          changed = true;
        } else if (c != it->second && c != kNoClass) {
          it->second = c;
          changed = true;
        }
      }
    }
    for (auto it = classOf_.begin(); it != classOf_.end();) // a parameter only ever passed itself makes no object
      it = it->second == kNoClass ? classOf_.erase(it) : std::next(it);
    // One group per web of members joined by ways into parameters.
    for (auto &[v, c] : classOf_) parent_[v] = v;
    for (auto &[p, list] : incoming)
      if (classOf_.count(p))
        for (auto [t, k] : list) unite(p, t->targets[k].args[p->index]);
    // A group whose members are used otherwise, or passed on a way where the object stays in use, keeps its objects.
    for (auto &[v, c] : classOf_) {
      const BasicBlock *def = definingBlock(v);
      for (const Instruction *u : v->users())
        if (!allowed(*u, v, def)) bad_.insert(find(v));
    }
  }

  // The class of member `v` of a group that is replaced, or kNoClass.
  int32_t classOf(const Value *v) const {
    auto it = classOf_.find(v);
    return it != classOf_.end() && !bad_.count(find(v)) ? it->second : kNoClass;
  }
  const std::vector<const Constant *> &initial(int32_t c) const { return *values_.at(c); }
  bool any() const {
    return std::any_of(classOf_.begin(), classOf_.end(), [&](auto &e) { return !bad_.count(find(e.first)); });
  }

private:
  static const BasicBlock *definingBlock(const Value *v) {
    if (const BlockParam *p = asParam(v)) return p->block;
    return static_cast<const Instruction *>(v)->parent;
  }
  const Value *find(const Value *v) const {
    for (auto it = parent_.find(v); it != parent_.end() && it->second != v; it = parent_.find(v)) v = it->second;
    return v;
  }
  void unite(const Value *a, const Value *b) {
    a = find(a);
    b = find(b);
    if (a != b) parent_[a] = b;
  }
  // Whether use `u` of member `v` (made in block `def`) keeps it no object: its variables read or written, its class
  // tested, an inlined body's argument (held only for the call stack), or a way into a parameter of the group on which
  // `v` is not used after.
  bool allowed(const Instruction &u, const Value *v, const BasicBlock *def) const {
    size_t slots = values_.at(classOf_.at(v))->size();
    switch (u.op) {
    case Op::ObjectGet:
      return u.index < slots;
    case Op::ObjectIs:
      return true;
    case Op::InlineEnter: // held for the call stack alone, unless the body reads its arguments as received
      return !u.blockFn || !u.blockFn->readsArgs;
    case Op::ObjectSet:
      return u.operand(0) == v && u.operand(1) != v && u.index < slots;
    default:
      break;
    }
    if (u.operands().end() != std::find(u.operands().begin(), u.operands().end(), v)) return false;
    for (const Target &tg : u.targets) {
      if (std::count(tg.args.begin(), tg.args.end(), v) > 1) return false; // two names of one object
      for (size_t a = 0; a < tg.args.size(); ++a) {
        if (tg.args[a] != v) continue;
        const BlockParam *p = tg.block->params[a].get();
        if (!classOf_.count(p) || classOf_.at(p) != classOf_.at(v)) return false;
        if (p != v && liveInto(v, def, tg.block, &u)) return false;
      }
    }
    return true;
  }

  std::map<int32_t, std::optional<std::vector<const Constant *>>> values_;
  std::unordered_map<const Value *, int32_t> classOf_;
  std::unordered_map<const Value *, const Value *> parent_;
  std::unordered_set<const Value *> bad_;
};

} // namespace

bool scalarReplaceObjects(Module &m, Function &f) {
  if (!classCount(m) || isResumable(f)) return false;
  ClassModel model(m);
  Groups groups(f, model);
  if (!groups.any()) return false;
  Builder builder(&f);
  std::unordered_map<const Value *, std::vector<Var *>> slots; // a member's LOCALs
  auto vars = [&](const Value *v) -> std::vector<Var *> & {
    auto &list = slots[v];
    if (list.empty())
      for (size_t k = 0; k < groups.initial(groups.classOf(v)).size(); ++k) list.push_back(f.addFrameVar("(slot)"));
    return list;
  };
  std::vector<std::unique_ptr<Instruction>> gone;
  std::vector<std::pair<Instruction *, size_t>> edges; // the ways into members' parameters, their copies to make
  for (auto &bp : f.blocks) {
    BasicBlock *b = bp.get();
    std::vector<std::unique_ptr<Instruction>> out;
    for (auto &ip : b->insts) {
      Instruction *i = ip.get();
      int32_t c = i->operands().empty() ? kNoClass : groups.classOf(i->operand(0));
      if (i->op == Op::ClassNew && groups.classOf(i) != kNoClass) {
        const std::vector<const Constant *> &init = groups.initial(groups.classOf(i));
        for (size_t k = 0; k < init.size(); ++k)
          out.push_back(detachedStore(b, vars(i)[k], init[k] ? copyConstant(f, *init[k]) : builder.nil(), i->loc));
        gone.push_back(std::move(ip));
        continue;
      }
      if ((i->op == Op::ObjectGet || i->op == Op::ObjectSet) && c != kNoClass) { // a slot it has: allowed()
        Var *var = vars(i->operand(0))[i->index];
        if (i->op == Op::ObjectSet) {
          Value *value = i->operand(1);
          out.push_back(detachedStore(b, var, value, i->loc));
          i->replaceAllUsesWith(value);
        } else {
          out.push_back(detachedLoad(b, var, i->loc));
          i->replaceAllUsesWith(out.back().get());
        }
        i->dropOperands(); // freed with the others at the end, in any order
        gone.push_back(std::move(ip));
        continue;
      }
      if (i->op == Op::ObjectIs && c != kNoClass) {
        i->replaceAllUsesWith(builder.boolean(c == i->classIndex));
        i->dropOperands();
        gone.push_back(std::move(ip));
        continue;
      }
      if (i->op == Op::InlineEnter)
        for (Value *v : std::vector<Value *>(i->operands()))
          if (groups.classOf(v) != kNoClass) i->replaceUses(v, builder.nil()); // nothing holds it: no object
      for (size_t t = 0; t < i->targets.size(); ++t)
        for (size_t a = 0; a < i->targets[t].args.size(); ++a)
          if (groups.classOf(i->targets[t].args[a]) != kNoClass && i->targets[t].block->params[a].get() !=
                                                                        i->targets[t].args[a]) {
            edges.push_back({i, t});
            break;
          }
      out.push_back(std::move(ip));
    }
    b->insts = std::move(out);
  }
  // Each way into members' parameters gets a block of its own (the copies are that way's alone: not the other ways of
  // its branch, nor of another branch to the same block), where the members' variables are copied all at once: every
  // load, then every store (a swap of two objects passes each into the other).
  for (auto [term, t] : edges) {
    BasicBlock *from = term->parent, *to = term->targets[t].block;
    BasicBlock *way = f.addBlock(from->name + ".slots");
    way->unwind = from->unwind;
    std::vector<Value *> args = term->targets[t].args;
    std::vector<std::pair<Var *, Value *>> copies;
    for (size_t a = 0; a < args.size(); ++a) {
      const BlockParam *p = to->params[a].get();
      if (groups.classOf(args[a]) == kNoClass || p == args[a]) continue;
      std::vector<Var *> &source = vars(args[a]), &target = vars(p);
      for (size_t k = 0; k < source.size(); ++k) {
        way->insts.push_back(detachedLoad(way, source[k], term->loc));
        copies.push_back({target[k], way->insts.back().get()});
      }
      args[a] = builder.nil(); // the parameter, read by nothing now, is remove-dead-code's
    }
    for (auto [var, value] : copies) way->insts.push_back(detachedStore(way, var, value, term->loc));
    builder.setBlock(way);
    builder.br(to, args);
    term->setTarget(t, way, {});
  }
  return true;
}

} // namespace xb::xir
