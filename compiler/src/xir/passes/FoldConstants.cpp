// Constant folding on xIR: machine operations on constants, a machine value boxed and unboxed, the truth test of
// a constant or of a logical just made, arithmetic (also - and ~ of one) and
// comparisons of number constants (as the run-time operators compute them), comparisons of string
// constants for equality, calls of FOLD functions on constants, ValType() of a value whose type is known, element
// reads of read-only array literals, and branches on known conditions.
#include "xir/passes/Passes.h"

#include "opt/Fold.h"
#include "xir/Builder.h"
#include "xir/Transform.h"
#include "xir/Types.h"

#include <algorithm>
#include <memory>
#include <optional>
#include <unordered_map>
#include <unordered_set>

namespace xb::xir {

namespace {

const Instruction *producedBy(const Value *v, Op op) {
  if (v->kind() != Value::Kind::Instruction) return nullptr;
  auto *i = static_cast<const Instruction *>(v);
  return i->op == op ? i : nullptr;
}

bool compare(IntPred p, int64_t a, int64_t b) {
  switch (p) {
  case IntPred::Eq: return a == b;
  case IntPred::Ne: return a != b;
  case IntPred::Lt: return a < b;
  case IntPred::Le: return a <= b;
  case IntPred::Gt: return a > b;
  case IntPred::Ge: return a >= b;
  }
  return false;
}

const Constant *asString(const Value *v) {
  const Constant *c = asConstant(v);
  return c && c->lit == Constant::Lit::String ? c : nullptr;
}

// A number constant as the literal it was made from (for the folding rules of opt/Fold).
std::optional<NumberExpr> asNumber(const Value *v) {
  const Constant *c = asConstant(v);
  if (!c || (c->lit != Constant::Lit::Integer && c->lit != Constant::Lit::Double)) return std::nullopt;
  return NumberExpr({}, c->lit == Constant::Lit::Integer, c->ival, c->dval, c->dec, c->width);
}

// ValType() of a value whose types all have one letter (XB_TYPE_LETTERS); not a string, which may be a memo field's
// value ("M"), nor a cell or reference.
std::optional<char> typeLetter(TypeSet t) {
  constexpr TypeSet kNot = typeBit(XB_T_STRING) | typeBit(XB_T_CELL) | typeBit(XB_T_REF);
  if (!t || (t & kNot)) return std::nullopt;
  std::optional<char> letter;
  for (int tag = 0; tag < XB_T_COUNT_; ++tag) {
    if (!(t & typeBit((xb_type)tag))) continue;
    if (letter && *letter != XB_TYPE_LETTERS[tag]) return std::nullopt;
    letter = XB_TYPE_LETTERS[tag];
  }
  return letter;
}

// A call of a FOLD function on constants: the value it returns at run time (opt/Fold's evaluateCall).
Value *foldedCall(const Instruction &i, Builder &b) {
  if (!i.callee.fold) return nullptr;
  std::vector<ExprPtr> args;
  for (const Value *v : i.operands()) {
    const Constant *c = asConstant(v);
    if (!c) return nullptr;
    switch (c->lit) {
    case Constant::Lit::Integer:
    case Constant::Lit::Double: args.push_back(std::make_unique<NumberExpr>(*asNumber(v))); break;
    case Constant::Lit::String: args.push_back(std::make_unique<StringExpr>(SourceLoc{}, c->str)); break;
    case Constant::Lit::Logical: args.push_back(std::make_unique<LogicalExpr>(SourceLoc{}, c->logical)); break;
    case Constant::Lit::Nil: args.push_back(std::make_unique<NilExpr>(SourceLoc{})); break;
    default: return nullptr;
    }
  }
  ExprPtr r = evaluateCall(i.callee.name, {}, args, false);
  if (!r) return nullptr;
  switch (r->kind) {
  case ExprKind::Number: { // a run-time function's integer is a computed one (xb_set_int)
    auto &n = static_cast<NumberExpr &>(*r);
    if (n.isInt) n.width = 0;
    return b.number(n);
  }
  case ExprKind::String: return b.string(static_cast<const StringExpr &>(*r).value);
  case ExprKind::Logical: return b.logical(static_cast<const LogicalExpr &>(*r).value);
  default: return nullptr;
  }
}

// An array literal (no `...`) whose every use reads an element of it (`index` at a position that is a number: one
// that is not raises an error whose handler receives the array and may change it, then substitutes a value and goes
// on; a number out of bounds raises one that cannot go on) or holds it as an argument of a body inlined
// (`inline.enter`) that does not read its arguments as received (an ARGS function there could hand them on): none
// changes it or lets it out, so each element stays the value it was made with.
const Instruction *readOnlyArray(const Value *v, const TypeInfo &types) {
  const Instruction *array = asInstruction(v, Op::ArrayLit);
  if (!array || array->hasRest()) return nullptr;
  for (const Instruction *u : array->users()) {
    TypeSet position = u->op == Op::Index ? types.of(u->operand(1)) : 0;
    bool read = u->op == Op::Index && u->operand(0) == array && position && (position & ~kNumberTypes) == 0;
    bool held = u->op == Op::InlineEnter && !u->blockFn->readsArgs;
    if (!read && !held) return nullptr;
  }
  return array;
}

// The frame tables of `f` (xir::Var::table) whose slot holds NIL wherever a read of it runs: each read's position is a
// number (one out of bounds raises an error that cannot go on) in a block that unwinds nowhere, so a read that fails
// ends the call (an inlined body's too: its next run starts at enterBody; not a resumable function's, whose frame a
// later resumption finds as it was). Their reads and length are their items'.
std::unordered_set<const Var *> wholeTables(const Function &f, const TypeInfo &types) {
  if (isResumable(f)) return {};
  std::unordered_map<const Var *, bool> whole;
  for (auto &bb : f.blocks)
    for (auto &i : bb->insts) {
      if (i->op != Op::TableIndex || i->var->kind != Var::Kind::Frame) continue;
      TypeSet position = types.of(i->operand(0));
      bool ok = !bb->unwind && position && (position & ~kNumberTypes) == 0;
      auto [it, added] = whole.try_emplace(i->var, ok);
      if (!added) it->second = it->second && ok;
    }
  std::unordered_set<const Var *> out;
  for (auto [v, ok] : whole)
    if (ok) out.insert(v);
  return out;
}

// The value `i` always gives, or null. Counters wrap like the machine
// arithmetic they lower to.
Value *foldedValue(Function &f, Instruction &i, Builder &b, const TypeInfo &types,
                   const std::unordered_set<const Var *> &whole) {
  const auto &ops = i.operands();
  switch (i.op) {
  case Op::TableIndex: { // an element of a whole frame table at a constant position: its item
    const Constant *k = asConstant(ops[0]);
    if (!whole.count(i.var) || !k || k->lit != Constant::Lit::Integer || k->ival < 1 ||
        (uint64_t)k->ival > i.var->items.size())
      return nullptr;
    return copyConstant(f, *i.var->items[(size_t)k->ival - 1]);
  }
  case Op::TableLen: // of a whole frame table: its items' count, as Len() gives it
    if (!whole.count(i.var)) return nullptr;
    return b.integer((int64_t)i.var->items.size(), xb_num_int_width((int64_t)i.var->items.size()));
  case Op::Index: { // an element of a read-only array literal at a constant position: the value it was made with
    const Instruction *array = readOnlyArray(ops[0], types);
    const Constant *k = asConstant(ops[1]);
    if (!array || !k || k->lit != Constant::Lit::Integer || k->ival < 1 ||
        (uint64_t)k->ival > array->operands().size())
      return nullptr;
    return array->operand((size_t)k->ival - 1);
  }
  case Op::Unary:
    if (std::optional<NumberExpr> x = asNumber(ops[0]))
      if (ExprPtr r = foldNumber({}, i.unop, *x, true)) return b.number(static_cast<const NumberExpr &>(*r));
    return nullptr;
  case Op::Binary: {
    if (std::optional<NumberExpr> x = asNumber(ops[0]), y = asNumber(ops[1]); x && y) {
      // Two values the program computes at run time: the run-time operator's result.
      if (ExprPtr r = foldNumbers({}, i.binop, *x, *y, true)) return b.number(static_cast<const NumberExpr &>(*r));
      std::optional<bool> r = compareNumbers(i.binop, *x, *y);
      return r ? b.logical(*r) : nullptr;
    }
    const Constant *cx = asConstant(ops[0]), *cy = asConstant(ops[1]);
    if (cx && cy && cx->lit == Constant::Lit::Logical && cy->lit == Constant::Lit::Logical) {
      std::optional<bool> r = compareLogicals(i.binop, cx->logical, cy->logical);
      return r ? b.logical(*r) : nullptr;
    }
    if (cx && cy && (cx->lit == Constant::Lit::Nil || cy->lit == Constant::Lit::Nil)) {
      std::optional<bool> r = compareNil(i.binop, cx->lit == Constant::Lit::Nil, cy->lit == Constant::Lit::Nil);
      return r ? b.logical(*r) : nullptr;
    }
    const Constant *x = asString(ops[0]), *y = asString(ops[1]);
    if (!x || !y) return nullptr;
    if (std::optional<std::string> r = stringJoin(i.binop, x->str, y->str)) return b.string(*r);
    std::optional<bool> r = stringTest(i.binop, x->str, y->str);
    return r ? b.logical(*r) : nullptr;
  }
  case Op::Call:
    if (i.callee.function || !i.callee.native || i.hasRest()) return nullptr;
    if (Value *v = foldedCall(i, b)) return v;
    if (i.callee.name != "VALTYPE" || ops.size() != 1) return nullptr;
    if (std::optional<char> letter = typeLetter(types.of(ops[0]))) return b.string(std::string(1, *letter));
    return nullptr;
  case Op::UnboxI64: case Op::UnboxBool: { // a machine value kept in an item and taken back (a fused generator's)
    if (const Instruction *boxed = producedBy(ops[0], i.op == Op::UnboxI64 ? Op::BoxI64 : Op::BoxBool))
      return boxed->operand(0);
    const Constant *c = asConstant(ops[0]);
    if (c && i.op == Op::UnboxI64 && c->lit == Constant::Lit::Integer) return b.i64(c->ival);
    if (c && i.op == Op::UnboxBool && c->lit == Constant::Lit::Logical) return b.boolean(c->logical);
    return nullptr;
  }
  case Op::IntAdd: case Op::IntSub: {
    const Constant *x = asConstant(ops[0]), *y = asConstant(ops[1]);
    if (!x || !y) return nullptr;
    uint64_t r = i.op == Op::IntAdd ? (uint64_t)x->ival + (uint64_t)y->ival : (uint64_t)x->ival - (uint64_t)y->ival;
    return b.i64((int64_t)r);
  }
  case Op::IntCmp: {
    const Constant *x = asConstant(ops[0]), *y = asConstant(ops[1]);
    return x && y ? b.boolean(compare(i.pred, x->ival, y->ival)) : nullptr;
  }
  case Op::BoolAnd:
    for (size_t k = 0; k < 2; ++k)
      if (const Constant *c = asBool(ops[k])) return c->logical ? ops[1 - k] : b.boolean(false);
    return nullptr;
  case Op::BoolNot:
    if (const Constant *c = asBool(ops[0])) return b.boolean(!c->logical);
    if (const Instruction *inner = producedBy(ops[0], Op::BoolNot)) return inner->operand(0);
    return nullptr;
  case Op::FromBool:
    if (const Constant *c = asBool(ops[0])) return b.logical(c->logical);
    return nullptr;
  case Op::HasOperator: { // a value that is no object has no class (types none yet: not known)
    TypeSet t = types.of(ops[0]);
    if (t && !(t & typeBit(XB_T_OBJECT))) return b.boolean(false);
    return nullptr;
  }
  case Op::Truth: // a logical cannot fail the test
    if (const Constant *c = asConstant(ops[0]); c && c->lit == Constant::Lit::Logical) return b.boolean(c->logical);
    if (const Instruction *made = producedBy(ops[0], Op::FromBool)) return made->operand(0);
    return nullptr;
  default:
    return nullptr;
  }
}

} // namespace

// A folded instruction is removed here: it may be one that can fail, like
// `truth`, proven not to with these operands.
bool foldConstants(Function &f) {
  Builder b(&f);
  CFG cfg(f);
  TypeInfo types(cfg);
  std::unordered_set<const Var *> whole = wholeTables(f, types);
  bool changed = false;
  for (auto &bb : f.blocks) {
    std::unordered_set<const Instruction *> folded;
    for (auto &ip : bb->insts) {
      Instruction &i = *ip;
      if (i.users().empty()) continue; // dead code goes in its own pass
      if (Value *v = foldedValue(f, i, b, types, whole)) {
        i.replaceAllUsesWith(v);
        i.dropOperands();
        folded.insert(&i);
      }
    }
    if (!folded.empty()) {
      std::erase_if(bb->insts, [&](const std::unique_ptr<Instruction> &i) { return folded.count(i.get()) != 0; });
      changed = true;
    }
    Instruction *t = bb->terminator();
    if (t && t->op == Op::CondBr) {
      if (const Constant *c = asBool(t->operand(0))) {
        Target taken = t->targets[c->logical ? 0 : 1];
        b.jump(bb.get(), taken.block, taken.args);
        changed = true;
      }
    }
  }
  // A read-only array literal that inlined bodies only hold (its reads folded, or none), whose elements' lifetimes
  // nothing can see (heldUnseen, or values that refer to no heap object): the bodies hold NIL instead, and
  // remove-dead-code takes the array away. An element that is an object stays held by the array until the bodies end,
  // as a parameter holds its argument.
  for (auto &bb : f.blocks)
    for (auto &ip : bb->insts) {
      if (!readOnlyArray(ip.get(), types) || ip->users().empty()) continue;
      bool onlyHeld = std::all_of(ip->users().begin(), ip->users().end(),
                                  [](const Instruction *u) { return u->op == Op::InlineEnter; });
      bool unseen = std::all_of(ip->operands().begin(), ip->operands().end(),
                                [&](const Value *e) { return heldUnseen(e) || types.noHeap(e); });
      if (!onlyHeld || !unseen) continue;
      for (Instruction *u : std::vector<Instruction *>(ip->users())) u->replaceUses(ip.get(), b.nil());
      changed = true;
    }
  return changed;
}

namespace {

// An element a table holds as constant data: NIL, a logical or a number (a string's item points at its bytes).
bool tableElement(const Value *v) {
  const Constant *c = asConstant(v);
  return c && (c->lit == Constant::Lit::Nil || c->lit == Constant::Lit::Logical || c->lit == Constant::Lit::Integer ||
               c->lit == Constant::Lit::Double);
}

// A use of a table's load that leaves the array as it is and inside: an element read (`s[i]`, not by the array itself)
// or Len( s ).
bool readsTable(const Instruction &u, const Value *load) {
  if (u.op == Op::Index) return u.operand(0) == load && u.operand(1) != load;
  return u.op == Op::Call && !u.callee.function && u.callee.native && u.callee.name == "LEN" &&
         u.operands().size() == 1 && !u.hasRest();
}

// The STATICs of `arrays` (each initialized with its array literal) whose array no code changes or lets out: no
// instruction of the module but the init's store names them, besides loads whose every use reads the table; marked
// tables, their elements the literal's constants. A codeblock with an expression tree lets out what its body reads
// (b:Expression() gives the STATIC's value).
void markTables(Module &m, const std::unordered_map<const Var *, const Instruction *> &arrays) {
  std::unordered_set<const Var *> out;
  for (auto &f : m.functions)
    for (auto &b : f->blocks)
      for (auto &i : b->insts) {
        for (const Var *c : i->captures) out.insert(c);
        if (!i->var || !arrays.count(i->var)) continue;
        if (f.get() == m.init ? i->op != Op::Store : i->op != Op::Load || !f->tree.empty()) {
          out.insert(i->var);
          continue;
        }
        for (const Instruction *u : i->users())
          if (!readsTable(*u, i.get())) out.insert(i->var);
      }
  for (auto &v : m.statics) {
    auto array = arrays.find(v.get());
    if (array == arrays.end() || out.count(v.get())) continue;
    v->table = true;
    for (const Value *e : array->second->operands()) v->items.push_back(asConstant(e));
  }
}

// Each element read of a table becomes table.index (a Len() of it stays a call: the array's length changes once its
// table is broken, see table.index); a load left unused goes.
bool readTables(Function &f) {
  bool changed = false;
  for (auto &bb : f.blocks) {
    std::unordered_set<const Instruction *> gone;
    for (auto &ip : bb->insts) {
      Instruction &load = *ip;
      if (load.op != Op::Load || !load.var->table) continue;
      for (Instruction *u : std::vector<Instruction *>(load.users())) {
        if (u->op != Op::Index) continue;
        auto read = std::make_unique<Instruction>(Op::TableIndex, Type::Item, u->parent);
        read->loc = u->loc;
        read->var = load.var;
        read->access = load.access;
        read->addOperand(u->operand(1));
        u->replaceAllUsesWith(read.get());
        u->dropOperands();
        auto &slot = *std::find_if(u->parent->insts.begin(), u->parent->insts.end(),
                                   [&](const std::unique_ptr<Instruction> &p) { return p.get() == u; });
        slot = std::move(read);
        changed = true;
      }
      if (load.users().empty()) {
        load.dropOperands();
        gone.insert(&load);
      }
    }
    std::erase_if(bb->insts, [&](const std::unique_ptr<Instruction> &i) { return gone.count(i.get()) != 0; });
  }
  return changed;
}

} // namespace

bool foldConstantStatics(Module &m) {
  if (!m.init) return false;
  std::unordered_map<const Var *, const Constant *> value;
  std::unordered_map<const Var *, const Instruction *> arrays; // initialized with an array literal of table elements
  std::unordered_set<const Var *> written;
  for (auto &b : m.init->blocks)
    for (auto &i : b->insts)
      if (i->op == Op::Store && i->var && i->var->kind == Var::Kind::Static && !i->var->shared) {
        const Constant *c = asConstant(i->operand(0));
        const Instruction *array = asInstruction(i->operand(0), Op::ArrayLit);
        bool constants = array && array->hasOneUse() && !array->hasRest() &&
                         std::all_of(array->operands().begin(), array->operands().end(), tableElement);
        if (value.count(i->var) || arrays.count(i->var)) written.insert(i->var);
        else if (c) value[i->var] = c;
        else if (constants) arrays[i->var] = array;
        else written.insert(i->var);
      }
  for (auto &f : m.functions) {
    if (f.get() == m.init) continue;
    for (auto &b : f->blocks)
      for (auto &i : b->insts)
        if (i->var && (i->effects() & WritesVar)) written.insert(i->var);
  }
  for (const Var *v : written) arrays.erase(v);
  markTables(m, arrays);
  bool changed = false;
  for (auto &f : m.functions) {
    if (f.get() == m.init) continue;
    for (auto &b : f->blocks) {
      std::unordered_set<const Instruction *> folded;
      for (auto &i : b->insts) {
        if (i->op != Op::Load || !value.count(i->var) || written.count(i->var)) continue;
        i->replaceAllUsesWith(copyConstant(*f, *value.at(i->var)));
        i->dropOperands();
        folded.insert(i.get());
      }
      if (folded.empty()) continue;
      std::erase_if(b->insts, [&](const std::unique_ptr<Instruction> &i) { return folded.count(i.get()) != 0; });
      changed = true;
    }
    changed |= readTables(*f);
  }
  return changed;
}

} // namespace xb::xir
