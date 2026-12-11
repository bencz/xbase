// Hints: the one number type an element read or an instance variable read gives, from what the module's code stores
// into the arrays it makes and the variables of its classes (Instruction::hint, which typed continuations guard the
// read against; docs/xir.md). A hint only: a value of another type takes the guard's generic copy, so a store the
// analysis does not see costs speed, never a result.
//
// A location is an array's root with the depth of its elements (`a[i]` 1; `a[i, j]` and `aRow[j]` after `aRow :=
// a[i]` 2). A root is a value that is no element, taken as one with the values it is joined to: a LOCAL's values, the
// joins of block parameters, and a parameter of a function that only the module's own calls reach (`internal`) with
// the arguments those calls pass. Only a root an array literal or an Array() call makes has hints, none whose values
// also come from elsewhere (a parameter of a function other code may call, another call's result, an element, a
// variable shared, captured or STATIC), and none at the depths where its elements reach code that may store into them
// (`escapes`). Its types are those of the array literals' elements made there and of the values stored there (also by
// AFill()); a value read from the same location (a swap of rows) adds none. What is stored often comes from what is
// read (`x[i] += dt * v[i]`): the reads are first assumed of one number type, the one the values stored there that
// may be numbers give (the double when they give both and one gives a double alone), then a location whose stores,
// typed with those assumptions, give other types too loses its own, until none does. An instance variable is a location
// of its own (InstanceVariables), its types those of its INIT value and the values its stores store.
#include "xir/passes/Passes.h"

#include "xir/Analysis.h"
#include "xir/ClassModel.h"
#include "xir/Transform.h"
#include "xir/Types.h"

#include <algorithm>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace xb::xir {

namespace {

using Location = std::pair<const void *, uint32_t>;

bool isElement(const Value *v) { return asInstruction(v, Op::Index) != nullptr; }
// A runtime function that only reads the array it is given: Len(), ValType(), Empty(), AClone() (its copy holds
// copies of the arrays within too).
bool readsOnly(const Instruction &i) {
  static const char *const names[] = {"LEN", "VALTYPE", "EMPTY", "ACLONE"};
  return i.op == Op::Call && i.callee.native &&
         std::any_of(std::begin(names), std::end(names), [&](const char *n) { return i.callee.name == n; });
}
bool isAFill(const Instruction &i) {
  return i.op == Op::Call && i.callee.native && i.callee.name == "AFILL" && i.operands().size() >= 2;
}

// The module's functions that only its own calls reach, each with all of its arguments as named (no `...`, no
// reference, no func.ref, no forwarding), whose parameters it reads only by their names.
std::unordered_set<const Function *> internalFunctions(const Module &m) {
  std::unordered_set<const Function *> internal, reachedOtherwise;
  for (auto &f : m.functions)
    if (f->kind == Function::Kind::Program && f->internal && !f->method && !f->startup && !f->byRefBody &&
        !f->readsArgs && !f->readsParams && !f->usesRest)
      internal.insert(f.get());
  for (auto &g : m.functions)
    for (auto &b : g->blocks)
      for (auto &i : b->insts)
        if (const Function *callee = i->callee.function)
          if (i->op != Op::Call || i->hasRest() ||
              std::any_of(i->operands().begin(), i->operands().end(), isReference))
            reachedOtherwise.insert(callee);
  for (const Function *f : reachedOtherwise) internal.erase(f);
  return internal;
}

class Roots {
public:
  explicit Roots(const Module &m) : internal_(internalFunctions(m)) {
    // The functions that may run: every one other code may reach, the module's own roots, and the internal ones their
    // calls reach (an internal function inlined everywhere, called by none, does not run: its calls join nothing).
    std::unordered_set<const Function *> live =
        reachableFunctions(m, [&](const Function &f) { return !internal_.count(&f); });
    for (auto &f : m.functions)
      if (live.count(f.get())) live_.push_back(f.get());
    for (const Function *f : live_) // first: a parameter's loads are not foreign once its calls join it
      for (auto &b : f->blocks)
        for (auto &i : b->insts)
          if (const Function *g = internalCallee(*i))
            for (size_t k = 0; k < g->numParams && k < g->vars.size(); ++k) paramJoined_.insert(g->vars[k].get());
    for (const Function *f : live_) {
      for (auto &[block, terms] : predecessorTerminators(*f))
        for (const Instruction *t : terms)
          for (const Target &tg : t->targets)
            for (size_t k = 0; k < tg.args.size() && k < tg.block->params.size(); ++k)
              join(tg.block->params[k].get(), tg.args[k]);
      for (auto &b : f->blocks)
        for (auto &i : b->insts) {
          if (i->op == Op::Store && i->var && i->access == Access::Direct && joinable(*i->var) &&
              !i->operands().empty())
            join(i->var, i->operand(0));
          else if (i->var && i->op != Op::Load && i->op != Op::Store)
            foreign_.insert(i->var); // a FOR EACH variable, one taken by reference: it holds what else sets
          else if (i->op == Op::Store && i->var)
            foreign_.insert(i->var);
          if (const Function *g = internalCallee(*i))
            for (size_t k = 0; k < i->operands().size() && k < g->numParams && k < g->vars.size(); ++k)
              join(g->vars[k].get(), i->operand(k));
        }
    }
    for (const Function *f : live_) escapes(*f);
    for (const void *k : made_) owned_.insert(find(k));
    for (const void *k : foreign_) owned_.erase(find(k));
  }

  const std::vector<const Function *> &live() const { return live_; }
  Location locate(const Value *v) const {
    uint32_t depth = 0;
    v = rootOf(v, depth);
    return {find(keyOf(v)), depth};
  }
  bool owns(Location at) const {
    if (!owned_.count(at.first)) return false;
    auto t = tainted_.find(at.first);
    return t == tainted_.end() || at.second < t->second;
  }

private:
  const Function *internalCallee(const Instruction &i) const {
    return i.op == Op::Call && i.callee.function && !i.callee.native && internal_.count(i.callee.function)
               ? i.callee.function
               : nullptr;
  }
  static bool joinable(const Var &v) { return plainVar(&v) || (v.kind == Var::Kind::Frame && v.param && !v.shared); }
  static const void *keyOf(const Value *v) {
    const Instruction *load = asInstruction(v, Op::Load);
    return load && load->var ? static_cast<const void *>(load->var) : static_cast<const void *>(v);
  }
  static const Value *rootOf(const Value *v, uint32_t &depth) {
    while (const Instruction *i = asInstruction(v, Op::Index)) {
      v = i->operand(0);
      ++depth;
    }
    return v;
  }
  // Located like locate(), noting whether its root's value is made here or comes from elsewhere: a parameter of an
  // internal function comes from its calls' arguments, joined to it.
  Location note(const Value *v) {
    uint32_t depth = 0;
    v = rootOf(v, depth);
    const Instruction *i = dynamic_cast<const Instruction *>(v);
    const void *k = keyOf(v);
    if (i && i->op == Op::Load && i->var) {
      if (i->access != Access::Direct || !joinable(*i->var) || (i->var->param && !paramJoined_.count(i->var)))
        foreign_.insert(k);
    } else if (i && (i->op == Op::ArrayLit || (i->op == Op::Call && i->callee.native && i->callee.name == "ARRAY"))) {
      made_.insert(k);
    } else if (v->kind() != Value::Kind::Param) {
      foreign_.insert(k);
    }
    return {find(k), depth};
  }
  // `to` (a block parameter, a LOCAL, an internal function's parameter) holds what `v` gives: the same root, or an
  // element (its root then not only the module's own).
  void join(const void *to, const Value *v) {
    if (asConstant(v)) return; // NIL on a way that makes no array: no root
    if (isElement(v)) {
      foreign_.insert(to);
      return;
    }
    note(v);
    const void *a = find(to), *b = find(keyOf(v));
    if (a != b) parent_[a] = b;
  }
  const void *find(const void *k) const {
    for (auto it = parent_.find(k); it != parent_.end() && it->second != k; it = parent_.find(k)) k = it->second;
    return k;
  }
  void taint(Location at, uint32_t from) {
    auto [it, first] = tainted_.emplace(at.first, from);
    if (!first) it->second = std::min(it->second, from);
  }
  // The ways the elements of a root's arrays go to code that may store into them: as an operand that is not the array
  // an element is read from or stored into, computed with, stored into a LOCAL, passed to an internal function (joined
  // to its parameter), to AFill() (a store) or to a function that only reads it (readsOnly), or named by an inlined
  // body's inline.enter, they are no longer the module's own from the depth below the operand's (`tainted_`: a number
  // read from an array taints nothing read). A value stored as an element (AFill()'s too), or made one of a literal,
  // lets the elements below it be reached through it too; an element passed to a block parameter, an alias the roots do
  // not follow, takes those below it; a value returned, those of the array the caller gets. An object's operator method
  // and an error block given the array (its `args`) may still store into it unseen.
  void escapes(const Function &f) {
    for (auto &b : f.blocks)
      for (auto &i : b->insts) {
        const Instruction &u = *i;
        for (size_t k = 0; k < u.operands().size(); ++k) {
          const Value *v = u.operand(k);
          if (v->type() != Type::Item || asConstant(v)) continue;
          Location at = note(v);
          switch (u.op) {
          case Op::Index:
            if (k == 0) continue;
            break;
          case Op::IndexSet:
            if (k == 0) continue;
            if (k == 2) {
              Location to = locate(u.operand(0));
              if (isElement(v) && locate(v) == Location{to.first, to.second + 1}) continue; // a swap of rows
              taint(to, to.second + 2); // reached through the value too
            }
            break;
          case Op::ArrayLit:
            taint(note(&u), 2);
            break;
          case Op::Binary: case Op::Unary: case Op::Truth: case Op::ForTest: case Op::SubstCheck:
          case Op::InlineEnter: // the arguments of a body inlined, for the call stack: the body's code uses them
            continue;
          case Op::Store:
            if (u.var && u.access == Access::Direct && joinable(*u.var)) continue;
            break;
          case Op::Call:
            if (internalCallee(u) && !isElement(v)) continue;
            if (isAFill(u) && k == 0) continue;
            if (isAFill(u) && k == 1) taint(locate(u.operand(0)), locate(u.operand(0)).second + 2);
            if (readsOnly(u)) continue;
            break;
          default:
            break;
          }
          taint(at, at.second + 1);
        }
        for (const Target &tg : u.targets)
          for (const Value *v : tg.args)
            if (isElement(v)) taint(note(v), note(v).second + 1);
      }
  }

  std::unordered_set<const Function *> internal_;
  std::vector<const Function *> live_;
  std::unordered_set<const Var *> paramJoined_;
  std::unordered_map<const void *, const void *> parent_;
  std::set<const void *> made_, foreign_, owned_;
  std::unordered_map<const void *, uint32_t> tainted_;
};

// The instance variables of the module's classes, as hints know them: each by the class that declares it and its index
// among that class's variables (a location of its own, `variableAt`), what its reads read and its stores store (an
// object.get and object.set whose object's class ClassInfo knows; an object.set of an object whose class it does not
// know stores what it cannot tell into the variables at its slot), and its INIT value. None at all when the module
// sends a message that is a macro (which may assign any of them).
class InstanceVariables {
public:
  InstanceVariables(const Module &m, const std::vector<const Function *> &live,
                    const std::unordered_map<const Function *, std::unique_ptr<CFG>> &cfgs)
      : model_(classCount(m) ? std::make_unique<ClassModel>(m) : nullptr) {
    if (!model_) return;
    std::vector<int32_t> known; // the classes whose line is known
    for (int32_t c = 0; c < (int32_t)classCount(m); ++c) {
      std::optional<ClassModel::InitialValues> values = model_->initialValues(c);
      if (!values) continue;
      known.push_back(c);
      const std::vector<Module::Class::Variable> &vars = model_->declaration(c).vars;
      for (uint32_t v = 0; v < vars.size(); ++v) { // a class's own variables come first in its objects
        Location at{model_->line(c)->front(), v};
        byName_[vars[v].name].insert(at);
        initial_[at] = v < values->slots.size() ? values->slots[v] : std::nullopt;
      }
    }
    for (const Function *f : live) {
      bool objects = false;
      for (auto &b : f->blocks)
        for (auto &i : b->insts) {
          if (i->op == Op::SendMacro) blind_ = true;
          objects = objects || i->op == Op::ObjectGet || i->op == Op::ObjectSet;
        }
      if (!objects) continue;
      ClassInfo classes(*f, *cfgs.at(f), *model_);
      for (auto &b : f->blocks)
        for (auto &i : b->insts) {
          if (i->op != Op::ObjectGet && i->op != Op::ObjectSet) continue;
          int32_t c = classes.at(i->operand(0), b.get());
          std::optional<std::pair<const xb_class_def *, uint32_t>> v =
              c == kNoClass ? std::nullopt : model_->variableAt(c, i->index);
          if (v) {
            at_[i.get()] = Location{v->first, v->second};
          } else if (i->op == Op::ObjectSet) {
            for (int32_t k : known)
              if (auto any = model_->variableAt(k, i->index)) unseen_.insert(Location{any->first, any->second});
          }
        }
    }
  }

  // The location of variable read or store `i`, if hints know it.
  std::optional<Location> of(const Instruction &i) const {
    auto it = at_.find(&i);
    if (blind_ || it == at_.end()) return std::nullopt;
    return it->second;
  }
  // The variables a send reading by name may read (its object's class not known: every variable of the name).
  const std::set<Location> *readByName(const Instruction &i) const {
    if (blind_ || i.op != Op::Send || i.operands().size() != 1 || i.message.empty() || i.message[0] == '_')
      return nullptr;
    auto it = byName_.find(i.message);
    return it == byName_.end() ? nullptr : &it->second;
  }
  // Calls `add( at, value )` for each value stored in a variable by `i` (an object.set, a send assigning by name, whose
  // object's class the compiler does not know: every variable of the name).
  template <typename Add> void stores(const Instruction &i, Add add) const {
    if (blind_) return;
    if (i.op == Op::ObjectSet) {
      if (auto at = of(i)) add(*at, i.operand(1));
    } else if (i.op == Op::Send && i.message.size() > 1 && i.message[0] == '_') {
      auto it = byName_.find(i.message.substr(1));
      if (it == byName_.end()) return;
      if (i.operands().size() < 2) return; // no value: the variable unchanged
      for (Location at : it->second) add(at, i.operand(1)); // the first of several
    }
  }
  // Calls `add( at, constant )` for each variable's INIT value and `any( at )` for one that is no constant or that an
  // object.set of an object whose class is not known may store into. NIL (no INIT value) adds nothing: a hint holds for
  // the values the program stores.
  template <typename Add, typename Any> void initial(Add add, Any any) const {
    if (blind_) return;
    for (const auto &[at, value] : initial_) {
      if (!value) any(at);
      else if (*value) add(at, *value);
    }
    for (Location at : unseen_) any(at);
  }

private:
  std::unique_ptr<ClassModel> model_;
  std::unordered_map<std::string, std::set<Location>> byName_;
  std::map<Location, std::optional<const Constant *>> initial_;
  std::set<Location> unseen_;
  std::unordered_map<const Instruction *, Location> at_;
  bool blind_ = false;
};

// The types `v` gives by `t`, where + - * of two integers counts as an integer: only an overflow makes it a double,
// which the guard then takes to the generic copy (`a[i] := a[i] * 2 - 1`, `::nCount++`).
TypeSet storedTypes(const TypeInfo &t, const Value *v) {
  TypeSet s = t.of(v);
  const Instruction *i = asInstruction(v, Op::Binary);
  if (i && arithmetic(*i) && (s & ~(kNumberTypes | kUInt)) == 0 && t.of(i->operand(0)) == kIntType &&
      t.of(i->operand(1)) == kIntType)
    return kIntType;
  return s;
}

// The locations of one number type, each function's stores typed by `types` (its TypeInfo). `seed`: the first
// assumption, of what each value stored may give its numbers only, the double where they are both and a store gives a
// double alone, else the integer (the fixpoint then keeps a location only where its stores agree).
std::map<Location, TypeSet> locations(const Roots &roots, const InstanceVariables &variables,
                                      const std::function<const TypeInfo &(const Function &)> &types, bool seed) {
  std::map<Location, TypeSet> stored, doubles; // doubles: the locations a store gives a double alone
  std::set<Location> fields;                   // the instance variables' (no root, always the module's)
  auto add = [&](const TypeInfo &t, Location at, const Value *v) {
    TypeSet s = storedTypes(t, v);
    if (seed && s == typeBit(XB_T_DOUBLE)) doubles[at] = s;
    stored[at] |= seed && (s & kNumberTypes) ? s & kNumberTypes : s;
  };
  std::function<void(const TypeInfo &, const Instruction &, Location)> literal = [&](const TypeInfo &t,
                                                                                     const Instruction &lit,
                                                                                     Location at) {
    ++at.second;
    for (const Value *e : lit.operands()) {
      add(t, at, e);
      if (const auto *inner = asInstruction(e, Op::ArrayLit)) literal(t, *inner, at);
    }
  };
  for (const Function *f : roots.live()) {
    const TypeInfo &t = types(*f);
    for (auto &b : f->blocks)
      for (auto &i : b->insts) {
        if (i->op == Op::ArrayLit) {
          literal(t, *i, roots.locate(i.get()));
        } else if (i->op == Op::IndexSet || isAFill(*i)) {
          Location at = roots.locate(i->operand(0));
          ++at.second;
          const Value *v = i->operand(i->op == Op::IndexSet ? 2 : 1);
          if (isElement(v) && roots.locate(v) == at) continue;
          add(t, at, v);
          if (const auto *lit = asInstruction(v, Op::ArrayLit)) literal(t, *lit, at);
        } else {
          variables.stores(*i, [&](Location at, const Value *v) {
            fields.insert(at);
            add(t, at, v);
          });
        }
      }
    if (f == roots.live().front())
      variables.initial(
          [&](Location at, const Constant *c) {
            fields.insert(at);
            add(t, at, c);
          },
          [&](Location at) {
            fields.insert(at);
            stored[at] |= kAnyType;
          });
  }
  std::map<Location, TypeSet> one;
  for (auto &[at, s] : stored) {
    TypeSet t = seed && s == kNumberTypes ? (doubles.count(at) ? typeBit(XB_T_DOUBLE) : kIntType) : s;
    if ((fields.count(at) || roots.owns(at)) && (t == kIntType || t == typeBit(XB_T_DOUBLE))) one[at] = t;
  }
  return one;
}

} // namespace

void inferHints(Module &m) {
  Roots roots(m);
  std::unordered_map<const Function *, std::unique_ptr<CFG>> cfgs;
  for (auto &f : m.functions)
    for (auto &b : f->blocks)
      for (auto &i : b->insts) i->hint = 0;
  for (const Function *f : roots.live()) cfgs[f] = std::make_unique<CFG>(*f);
  InstanceVariables variables(m, roots.live(), cfgs);
  std::unordered_map<Instruction *, Location> reads; // each read of a location hints may know
  for (const Function *f : roots.live())
    for (auto &b : f->blocks)
      for (auto &i : b->insts)
        if (i->op == Op::Index && roots.owns(roots.locate(i.get()))) {
          reads[i.get()] = roots.locate(i.get());
        } else if (std::optional<Location> at = i->op == Op::ObjectGet ? variables.of(*i) : std::nullopt) {
          reads[i.get()] = *at;
        }
  if (reads.empty()) return;
  std::unordered_map<const Function *, std::unique_ptr<TypeInfo>> typed;
  auto plain = [&](const Function &f) -> const TypeInfo & {
    auto &t = typed[&f];
    if (!t) t = std::make_unique<TypeInfo>(*cfgs.at(&f), Substitution::None);
    return *t;
  };
  std::vector<std::pair<const Instruction *, const std::set<Location> *>> byName; // reads of variables by name
  for (const Function *f : roots.live())
    for (auto &b : f->blocks)
      for (auto &i : b->insts)
        if (const std::set<Location> *names = variables.readByName(*i)) byName.push_back({i.get(), names});
  std::map<Location, TypeSet> one = locations(roots, variables, plain, true);
  for (bool changed = true; changed && !one.empty();) {
    TypeInfo::Guards assumed;
    for (const auto &[r, at] : reads)
      if (auto it = one.find(at); it != one.end()) assumed[r] = it->second;
    for (const auto &[send, names] : byName) { // assumed of its variables' one type, when they all have the same
      TypeSet t = 0;
      for (Location at : *names) {
        auto it = one.find(at);
        t = it == one.end() || (t && t != it->second) ? kAnyType : it->second;
        if (t == kAnyType) break;
      }
      if (t && t != kAnyType) assumed[send] = t;
    }
    std::unordered_map<const Function *, std::unique_ptr<TypeInfo>> guarded;
    auto with = [&](const Function &f) -> const TypeInfo & {
      auto &t = guarded[&f];
      if (!t) t = std::make_unique<TypeInfo>(*cfgs.at(&f), Substitution::None, nullptr, &assumed);
      return *t;
    };
    std::map<Location, TypeSet> now = locations(roots, variables, with, false);
    changed = false;
    for (auto it = one.begin(); it != one.end();)
      if (auto n = now.find(it->first); n == now.end() || n->second != it->second) {
        it = one.erase(it);
        changed = true;
      } else {
        ++it;
      }
  }
  for (const auto &[r, at] : reads)
    if (auto it = one.find(at); it != one.end()) r->hint = it->second;
}

} // namespace xb::xir
