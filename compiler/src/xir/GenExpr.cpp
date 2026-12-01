// AST to xIR: expressions, in Clipper's evaluation order.
#include "xir/Gen.h"

#include "opt/Fold.h"

#include "xbrt.h" // XB_OPERATOR_*

namespace xb::xir {

namespace {

// Whether two lvalues written in the source name the same place: one variable (not a field: its width is fixed), an
// element of one place at an index that is the same variable or literal, or an instance variable of one place. It
// decides a hint alone: a `+` that grows computes what any `+` does.
bool samePlace(const Expr &a, const Expr &b) {
  if (a.kind != b.kind) return false;
  switch (a.kind) {
  case ExprKind::Var: {
    auto &x = static_cast<const VarExpr &>(a), &y = static_cast<const VarExpr &>(b);
    return x.where != VarWhere::Field && x.where == y.where && x.slot == y.slot && x.name == y.name &&
           x.memvarAlias == y.memvarAlias;
  }
  case ExprKind::Number: {
    auto &x = static_cast<const NumberExpr &>(a), &y = static_cast<const NumberExpr &>(b);
    return x.isInt && y.isInt && x.isUnsigned == y.isUnsigned && x.ival == y.ival;
  }
  case ExprKind::String: return static_cast<const StringExpr &>(a).value == static_cast<const StringExpr &>(b).value;
  case ExprKind::Index: {
    auto &x = static_cast<const IndexExpr &>(a), &y = static_cast<const IndexExpr &>(b);
    return samePlace(*x.base, *y.base) && samePlace(*x.index, *y.index);
  }
  case ExprKind::Send: {
    auto &x = static_cast<const SendExpr &>(a), &y = static_cast<const SendExpr &>(b);
    return !x.withArgs && !y.withArgs && !x.messageText && !y.messageText && !x.super && !y.super &&
           x.message == y.message && samePlace(*x.object, *y.object);
  }
  default: return false;
  }
}

// `target := value` puts back a string that grows: the value is a chain of `+` that starts with the target.
bool appendsTo(const Expr &target, const Expr &value) {
  const Expr *e = &value;
  if (e->kind != ExprKind::Binary || static_cast<const BinaryExpr *>(e)->op != BinOp::Add) return false;
  while (e->kind == ExprKind::Binary && static_cast<const BinaryExpr *>(e)->op == BinOp::Add)
    e = static_cast<const BinaryExpr *>(e)->lhs.get();
  return samePlace(target, *e);
}

// Marks the adds of the chain whose result is `v` (v, then its left operand while that is an add) as growing.
void markGrows(Value *v) {
  while (v->kind() == Value::Kind::Instruction) {
    auto *i = static_cast<Instruction *>(v);
    if (i->op != Op::Binary || i->binop != BinOp::Add || i->byOne) return;
    i->grows = true;
    v = i->operand(0);
  }
}

} // namespace

Value *Generator::genExpr(const Expr &e) {
  Builder &b = *cur_.b;
  switch (e.kind) {
  case ExprKind::Nil: return b.nil();
  case ExprKind::Logical: return b.logical(static_cast<const LogicalExpr &>(e).value);
  case ExprKind::Number: {
    auto &n = static_cast<const NumberExpr &>(e);
    if (!n.isInt && n.dec == kDefaultDecimals) return b.numDefaultDec(n.dval); // decimals known at run time
    return b.number(n);
  }
  case ExprKind::String: return b.string(static_cast<const StringExpr &>(e).value);
  case ExprKind::Var: return load(static_cast<const VarExpr &>(e));
  case ExprKind::Call: return genCall(static_cast<const CallExpr &>(e));
  case ExprKind::Unary: {
    auto &u = static_cast<const UnaryExpr &>(e);
    Value *a = genExpr(*u.operand);
    return u.op == UnOp::Plus ? a : b.unary(u.op, a);
  }
  case ExprKind::Await: return genAwait(static_cast<const AwaitExpr &>(e));
  case ExprKind::Binary: {
    auto &bin = static_cast<const BinaryExpr &>(e);
    Value *l = genExpr(*bin.lhs);
    Value *r = genExpr(*bin.rhs);
    return b.binary(bin.op, l, r);
  }
  case ExprKind::And:
  case ExprKind::Or: return genLogic(static_cast<const LogicExpr &>(e), false);
  case ExprKind::Assign: return genAssign(static_cast<const AssignExpr &>(e));
  case ExprKind::IncDec: return genIncDec(static_cast<const IncDecExpr &>(e));
  case ExprKind::IIf: return genIIf(static_cast<const IIfExpr &>(e));
  case ExprKind::List: {
    auto &l = static_cast<const ListExpr &>(e);
    for (size_t k = 0; k + 1 < l.exprs.size(); ++k) genDiscard(*l.exprs[k]);
    return genExpr(*l.exprs.back());
  }
  case ExprKind::ArrayLit: {
    return b.arrayLit(genArgs(static_cast<const ArrayLitExpr &>(e).elems));
  }
  case ExprKind::HashLit: {
    auto &h = static_cast<const HashLitExpr &>(e);
    std::vector<Value *> pairs;
    for (size_t k = 0; k < h.keys.size(); ++k) {
      pairs.push_back(genExpr(*h.keys[k]));
      pairs.push_back(genExpr(*h.values[k]));
    }
    return b.hashLit(pairs);
  }
  case ExprKind::Index: {
    auto &ix = static_cast<const IndexExpr &>(e);
    if (Var *table = tableOf(*ix.base)) return b.tableIndex(table, genExpr(*ix.index));
    Value *base = genExpr(*ix.base);
    Value *idx = genExpr(*ix.index);
    return b.index(base, idx);
  }
  case ExprKind::Block: return genCodeblock(static_cast<const BlockExpr &>(e));
  case ExprKind::Send: {
    auto &m = static_cast<const SendExpr &>(e);
    Value *text = m.messageText ? genExpr(*m.messageText) : nullptr; // a macro message's text comes first
    Value *object = genExpr(*m.object);
    std::vector<Value *> args = genArgs(m.args);
    b.setLoc(m.loc);
    return sendFrom(m, text, false, object, args); // a method receives values (see CodeGen::withRest)
  }
  case ExprKind::Ref: { // a call argument passed by reference, or a function reference
    const Expr &target = *static_cast<const RefExpr &>(e).target;
    if (target.kind == ExprKind::Call) return b.funcRef(calleeOf(static_cast<const CallExpr &>(target)));
    if (target.kind == ExprKind::Macro) { // @&name: what the text designates
      Value *text = genExpr(*static_cast<const MacroExpr &>(target).text);
      b.setLoc(target.loc);
      return b.macro(Op::MacroRef, text);
    }
    if (target.kind == ExprKind::Var) {
      auto &v = static_cast<const VarExpr &>(target);
      return v.where == VarWhere::Memvar ? b.memvar(Op::MvRef, v.name) : b.refVar(varOf(v));
    }
    auto &ix = static_cast<const IndexExpr &>(target);
    Value *base = genExpr(*ix.base);
    Value *idx = genExpr(*ix.index);
    return b.refIndex(base, idx);
  }
  case ExprKind::Spread: break; // only an element of a list (genArgs)
  case ExprKind::Macro: {
    Value *text = genExpr(*static_cast<const MacroExpr &>(e).text);
    b.setLoc(e.loc);
    return b.macro(Op::MacroGet, text);
  }
  case ExprKind::MacroText:
    return b.macro(Op::MacroText, b.string(static_cast<const MacroTextExpr &>(e).value));
  case ExprKind::MacroCall: {
    auto &m = static_cast<const MacroCallExpr &>(e);
    Value *text = genExpr(*m.text);
    std::vector<Value *> args = genArgs(m.args);
    b.setLoc(m.loc);
    return b.macro(Op::MacroCall, text, args);
  }
  case ExprKind::Field: {
    auto &f = static_cast<const FieldExpr &>(e);
    Value *area = f.aliasExpr ? genExpr(*f.aliasExpr) : nullptr;
    b.setLoc(f.loc);
    return b.field(f.alias, area, f.name);
  }
  }
  return b.nil();
}

void Generator::genDiscard(const Expr &e) { genExpr(e); }

// A condition: .AND. and .OR. evaluate their right side only when needed.
Value *Generator::genCond(const Expr &e) {
  Builder &b = *cur_.b;
  switch (e.kind) {
  case ExprKind::Logical: return b.boolean(static_cast<const LogicalExpr &>(e).value);
  case ExprKind::And:
  case ExprKind::Or: return genLogic(static_cast<const LogicExpr &>(e), true);
  case ExprKind::List: {
    auto &l = static_cast<const ListExpr &>(e);
    for (size_t k = 0; k + 1 < l.exprs.size(); ++k) genDiscard(*l.exprs[k]);
    return genCond(*l.exprs.back());
  }
  case ExprKind::Unary: // .NOT.: of a condition by its form, its negation; of anything else, the negated truth of the
                        // operand, whose class may overload .NOT. (truthOfNot: the operator's result is then tested)
    if (auto &u = static_cast<const UnaryExpr &>(e); u.op == UnOp::Not)
      return b.boolNot(logicalForm(*u.operand) ? genCond(*u.operand) : b.truthOfNot(genExpr(*u.operand)));
    break;
  default:
    break;
  }
  return b.truth(genExpr(e));
}

// AWAIT in an ASYNC function: a value that is no task, or a task that ended, goes on at once (no suspension, no
// allocation); otherwise the step ends (async.suspend, point k + 1) and the next one goes on after it, once the task
// ended. Elsewhere (the start procedure) it waits. AWAIT of a call to one of the module's ASYNC functions, or of a
// message (whose method may be one), asks it for its result itself when its first step does not suspend (await.fuse,
// await.fused): then no task is made at all.
Value *Generator::genAwait(const AwaitExpr &e) {
  Builder &b = *cur_.b;
  Value *v;
  if (Function *entry = fusedCallee(*e.operand)) {
    auto &c = static_cast<const CallExpr &>(*e.operand);
    std::vector<Value *> args = genArgs(c.args);
    Callee callee = calleeOf(c);
    b.setLoc(c.loc);
    b.awaitFuse(entry); // after the arguments: a call among them is no AWAIT's
    v = b.call(std::move(callee), args);
  } else if (e.operand->kind == ExprKind::Send && !static_cast<const SendExpr &>(*e.operand).messageText) {
    auto &m = static_cast<const SendExpr &>(*e.operand); // the method found when it runs: it may be an ASYNC one
    Value *object = genExpr(*m.object);
    std::vector<Value *> args = genArgs(m.args);
    b.setLoc(m.loc);
    b.awaitFuse(nullptr);
    v = sendFrom(m, nullptr, false, object, args);
  } else {
    return awaitTask(genExpr(*e.operand));
  }
  BasicBlock *done = cur_.fn->addBlock("await.done"), *task = cur_.fn->addBlock("await.task");
  Value *result = done->addParam(Type::Item);
  b.condBr(b.awaitFused(), done, task, {v}, {});
  b.setBlock(task);
  b.br(done, {awaitTask(v)});
  b.setBlock(done);
  return result;
}

// The callee's entry when `e` is a call of one of the module's ASYNC functions, else null.
Function *Generator::fusedCallee(const Expr &e) {
  if (e.kind != ExprKind::Call) return nullptr;
  auto &c = static_cast<const CallExpr &>(e);
  if (c.reference || c.callee || c.external) return nullptr;
  auto it = funcs_.find(c.name);
  return it != funcs_.end() && asyncEntries_.count(it->second) ? it->second : nullptr;
}

// AWAIT of the value `v`.
Value *Generator::awaitTask(Value *v) {
  Builder &b = *cur_.b;
  if (!cur_.async) return b.awaitWait(v);
  BasicBlock *suspend = cur_.fn->addBlock("await.suspend"), *resume = cur_.fn->addBlock("await.resume");
  BasicBlock *ready = cur_.fn->addBlock("await.ready");
  Value *awaited = ready->addParam(Type::Item);
  b.condBr(b.awaitReady(v), ready, suspend, {v}, {});
  b.setBlock(suspend);
  std::vector<std::pair<Var *, Value *>> setAside = setHandlersAside();
  cur_.resumes.push_back(resume);
  b.asyncSuspend(frameVar(0), v, resume, (uint32_t)cur_.resumes.size());
  b.setBlock(resume);
  takeHandlersBack(setAside);
  b.br(ready, {v});
  b.setBlock(ready);
  return b.awaitValue(awaited);
}

// The values of a list of arguments or elements, in order. `...`, the last, is
// an args.rest made right before the list's operation, which is then its one
// use in the same block.
std::vector<Value *> Generator::genArgs(const std::vector<ExprPtr> &exprs) {
  std::vector<Value *> values;
  for (auto &e : exprs) {
    if (e->kind != ExprKind::Spread) {
      values.push_back(genExpr(*e));
      continue;
    }
    values.push_back(cur_.b->argsRest());
    cur_.fn->usesRest = true;
  }
  return values;
}

// What a call (or a function reference) names: an EXTERN FUNCTION, another module's function (sema/Calls), or the
// module's own.
Callee Generator::calleeOf(const CallExpr &c) {
  Callee callee;
  if (c.callee || c.external) {
    callee.name = c.name;
    callee.native = c.callee && c.callee->native;
    if (c.callee) callee.library = c.callee->library;
    callee.readsCallerArgs = c.callee && c.callee->args;
    callee.fold = c.callee && c.callee->fold;
    if (c.callee) {
      callee.result = c.callee->result;
      callee.paramTypes = c.callee->paramTypes;
      callee.total = c.callee->total;
      callee.chooses = c.callee->chooses;
      callee.minArgs = c.callee->minArgs;
    }
    if (c.callee) callee.byref = c.callee->refMask();
    if (c.callee && c.callee->c) callee.c = std::make_shared<const CSignature>(*c.callee->c);
  } else {
    callee.function = funcs_.at(c.name);
  }
  return callee;
}

// The frame variable a LOCAL table (LocalDecl::table) is, when `e` reads one (a codeblock's frame holds none).
Var *Generator::tableOf(const Expr &e) {
  if (e.kind != ExprKind::Var) return nullptr;
  const auto &v = static_cast<const VarExpr &>(e);
  if (v.where != VarWhere::Frame) return nullptr;
  Var *var = frameVar(v.slot);
  return var->table ? var : nullptr;
}

Value *Generator::genCall(const CallExpr &c) {
  if (Var *table = runtimeLen(c) ? tableOf(*c.args[0]) : nullptr) {
    cur_.b->setLoc(c.loc);
    return cur_.b->tableLen(table, calleeOf(c));
  }
  std::vector<Value *> args = genArgs(c.args);
  Callee callee = calleeOf(c);
  cur_.b->setLoc(c.loc);
  return cur_.b->call(std::move(callee), args);
}

// x := v evaluates v, then stores; x op= v reads x, then evaluates v. The
// value of the expression is the value stored.
Value *Generator::genAssign(const AssignExpr &a) {
  if (a.target->kind == ExprKind::Index) return genIndexAssign(static_cast<const IndexExpr &>(*a.target), &a, nullptr);
  if (a.target->kind == ExprKind::Send) return genSendAssign(static_cast<const SendExpr &>(*a.target), &a, nullptr);
  if (a.target->kind == ExprKind::Macro) return genMacroAssign(static_cast<const MacroExpr &>(*a.target), &a, nullptr);
  if (a.target->kind == ExprKind::Field) return genFieldAssign(static_cast<const FieldExpr &>(*a.target), &a, nullptr);
  auto &target = static_cast<const VarExpr &>(*a.target);
  Value *value;
  if (a.compound) {
    Value *l = load(target);
    Value *r = genExpr(*a.value);
    value = cur_.b->binary(a.op, l, r);
    if (target.where != VarWhere::Field) markGrows(value);
  } else {
    value = genExpr(*a.value);
    if (appendsTo(target, *a.value)) markGrows(value);
  }
  store(target, value);
  // `x := NIL` lets go of what x held: values dead now must not keep it in their frame slots
  if (!a.compound && a.value->kind == ExprKind::Nil && target.where == VarWhere::Frame) {
    uint32_t param = 0; // the LOCAL standing for a parameter: the parameter's slot lets go too
    for (auto &[slot, local] : cur_.paramLocals)
      if (local == varOf(target)) param = slot + 1;
    cur_.b->frameRelease(param, cur_.fn);
  }
  return value;
}

Value *Generator::genIncDec(const IncDecExpr &e) {
  if (e.target->kind == ExprKind::Index) return genIndexAssign(static_cast<const IndexExpr &>(*e.target), nullptr, &e);
  if (e.target->kind == ExprKind::Send) return genSendAssign(static_cast<const SendExpr &>(*e.target), nullptr, &e);
  if (e.target->kind == ExprKind::Macro) return genMacroAssign(static_cast<const MacroExpr &>(*e.target), nullptr, &e);
  if (e.target->kind == ExprKind::Field) return genFieldAssign(static_cast<const FieldExpr &>(*e.target), nullptr, &e);
  auto &target = static_cast<const VarExpr &>(*e.target);
  Value *old = load(target);
  Value *now = cur_.b->stepByOne(e.increment, old);
  store(target, now);
  return e.prefix ? now : old;
}

// Element assignment, in Clipper's evaluation order, each operand once:
//   a[i] := v          v, then a, then i, then the store;
//   a[i] op= v, a[i]++ a, then i, then the element, then v.
Value *Generator::genIndexAssign(const IndexExpr &target, const AssignExpr *assign, const IncDecExpr *incdec) {
  Builder &b = *cur_.b;
  if (assign && !assign->compound) {
    Value *value = genExpr(*assign->value);
    if (appendsTo(target, *assign->value)) markGrows(value);
    Value *base = genExpr(*target.base);
    Value *idx = genExpr(*target.index);
    b.indexSet(base, idx, value);
    return value;
  }
  Value *base = genExpr(*target.base);
  Value *idx = genExpr(*target.index);
  Value *elem = b.index(base, idx);
  Value *now = assign ? b.binary(assign->op, elem, genExpr(*assign->value)) : b.stepByOne(incdec->increment, elem);
  if (assign) markGrows(now);
  b.indexSet(base, idx, now);
  return incdec && !incdec->prefix ? elem : now;
}

// Instance variable assignment, each operand once: the object first, then
//   o:x := v           v, then the message _X with it;
//   o:x op= v, o:x++   the message X, then v, then _X with the new value.
// A macro message's text (o:&c) is evaluated once, before the object.
// The expression's value is what _X returns (a variable may keep a converted
// value, or ignore it), except for o:x++ and o:x--, whose value is the old one.
Value *Generator::genSendAssign(const SendExpr &target, const AssignExpr *assign, const IncDecExpr *incdec) {
  Builder &b = *cur_.b;
  Value *text = target.messageText ? genExpr(*target.messageText) : nullptr;
  Value *object = genExpr(*target.object);
  if (assign && !assign->compound) {
    Value *value = genExpr(*assign->value);
    if (appendsTo(target, *assign->value)) markGrows(value);
    b.setLoc(target.loc);
    return sendFrom(target, text, true, object, {value});
  }
  b.setLoc(target.loc);
  Value *old = sendFrom(target, text, false, object, {});
  Value *now = assign ? b.binary(assign->op, old, genExpr(*assign->value)) : b.stepByOne(incdec->increment, old);
  if (assign) markGrows(now);
  b.setLoc(target.loc);
  Value *result = sendFrom(target, text, true, object, {now});
  return incdec && !incdec->prefix ? old : result;
}

// Macro assignment, the text evaluated once:
//   &x := v            v, then the text, then the store;
//   &x op= v, &x++     the text, then its value, then v, then the store.
Value *Generator::genMacroAssign(const MacroExpr &target, const AssignExpr *assign, const IncDecExpr *incdec) {
  Builder &b = *cur_.b;
  if (assign && !assign->compound) {
    Value *value = genExpr(*assign->value);
    Value *text = genExpr(*target.text);
    b.setLoc(target.loc);
    b.macro(Op::MacroSet, text, {value});
    return value;
  }
  Value *text = genExpr(*target.text);
  b.setLoc(target.loc);
  Value *old = b.macro(Op::MacroGet, text);
  Value *now = assign ? b.binary(assign->op, old, genExpr(*assign->value)) : b.stepByOne(incdec->increment, old);
  if (assign) markGrows(now);
  b.setLoc(target.loc);
  b.macro(Op::MacroSet, text, {now});
  return incdec && !incdec->prefix ? old : now;
}

// Field assignment, each operand once:
//   alias->x := v      v, then the work area's value (for (expr)->x), then the store;
//   alias->x op= v     the work area's value, then the field, then v, then the store.
Value *Generator::genFieldAssign(const FieldExpr &target, const AssignExpr *assign, const IncDecExpr *incdec) {
  Builder &b = *cur_.b;
  if (assign && !assign->compound) {
    Value *value = genExpr(*assign->value);
    Value *area = target.aliasExpr ? genExpr(*target.aliasExpr) : nullptr;
    b.setLoc(target.loc);
    b.field(target.alias, area, target.name, value);
    return value;
  }
  Value *area = target.aliasExpr ? genExpr(*target.aliasExpr) : nullptr;
  b.setLoc(target.loc);
  Value *old = b.field(target.alias, area, target.name);
  Value *now = assign ? b.binary(assign->op, old, genExpr(*assign->value)) : b.stepByOne(incdec->increment, old);
  b.setLoc(target.loc);
  b.field(target.alias, area, target.name, now);
  return incdec && !incdec->prefix ? old : now;
}

// A left side of .AND. or .OR. that is a condition by its form (a comparison, a negation, a logical literal, another
// .AND. or .OR.): it is tested as one, never asked for the operator.
bool Generator::logicalForm(const Expr &e) {
  switch (e.kind) {
  case ExprKind::Logical: case ExprKind::And: case ExprKind::Or: return true;
  case ExprKind::Unary: return static_cast<const UnaryExpr &>(e).op == UnOp::Not;
  case ExprKind::Binary: {
    BinOp op = static_cast<const BinaryExpr &>(e).op;
    return op == BinOp::Eq || op == BinOp::ExactEq || op == BinOp::NotEq || op == BinOp::Lt || op == BinOp::Le ||
           op == BinOp::Gt || op == BinOp::Ge || op == BinOp::In;
  }
  default: return false;
  }
}

// .AND. and .OR.: the left side decides (it must be logical) and, when it does not settle the result, the right side's
// value is the result as it is, whatever its type, as in Clipper (`.T. .AND. 5` is 5). A left side that is no
// logicalForm and is an object whose class overloads the operator (has.operator, which folding removes where the left
// side cannot be an object) receives the right side's value instead, evaluated once: the right side's block is shared,
// and the test, made before, says where its value goes. As a condition (`cond`), each value is tested where it is
// made (the right side's truth test right after it, as a logical element read wants: CodeGen's readAsLogical) and the
// result is a boolean.
Value *Generator::genLogic(const LogicExpr &l, bool cond) {
  Builder &b = *cur_.b;
  bool isAnd = l.kind == ExprKind::And;
  if (logicalForm(*l.lhs)) { // the left side settles it or not; the right side's value otherwise
    Value *decides = genCond(*l.lhs);
    BasicBlock *rhs = cur_.fn->addBlock(isAnd ? "and.rhs" : "or.rhs");
    BasicBlock *join = cur_.fn->addBlock(isAnd ? "and.end" : "or.end");
    Value *result = join->addParam(cond ? Type::Bool : Type::Item);
    Value *settled = cond ? b.boolean(!isAnd) : b.logical(!isAnd);
    if (isAnd) b.condBr(decides, rhs, join, {}, {settled});
    else b.condBr(decides, join, rhs, {settled}, {});
    b.setBlock(rhs);
    b.br(join, {cond ? genCond(*l.rhs) : genExpr(*l.rhs)});
    b.setBlock(join);
    return result;
  }
  const char *op = isAnd ? XB_OPERATOR_AND : XB_OPERATOR_OR;
  Value *lv = genExpr(*l.lhs);
  Value *has = b.hasOperator(lv, op);
  BasicBlock *test = cur_.fn->addBlock(isAnd ? "and.test" : "or.test");
  BasicBlock *rhs = cur_.fn->addBlock(isAnd ? "and.rhs" : "or.rhs");
  BasicBlock *plain = cur_.fn->addBlock(isAnd ? "and.plain" : "or.plain");
  BasicBlock *object = cur_.fn->addBlock(isAnd ? "and.object" : "or.object");
  BasicBlock *join = cur_.fn->addBlock(isAnd ? "and.end" : "or.end");
  Value *result = join->addParam(cond ? Type::Bool : Type::Item);
  auto settled = [&](bool v) -> Value * { return cond ? b.boolean(v) : b.logical(v); };
  auto as = [&](Value *v) { return cond ? b.truth(v) : v; };
  b.condBr(has, rhs, test);
  b.setBlock(test);
  Value *decides = b.truth(lv);
  if (isAnd) b.condBr(decides, rhs, join, {}, {settled(false)});
  else b.condBr(decides, join, rhs, {settled(true)}, {});
  b.setBlock(rhs);
  Value *rv = genExpr(*l.rhs);
  b.condBr(has, object, plain);
  b.setBlock(plain);
  b.br(join, {as(rv)});
  b.setBlock(object);
  b.br(join, {as(b.send(op, lv, {rv}))});
  b.setBlock(join);
  return result;
}

Value *Generator::genIIf(const IIfExpr &e) {
  Builder &b = *cur_.b;
  Value *c = genCond(*e.cond);
  BasicBlock *thenBB = cur_.fn->addBlock("iif.then");
  BasicBlock *elseBB = cur_.fn->addBlock("iif.else");
  BasicBlock *end = cur_.fn->addBlock("iif.end");
  Value *result = end->addParam(Type::Item);
  b.condBr(c, thenBB, elseBB);
  b.setBlock(thenBB);
  b.br(end, {genExpr(*e.then)});
  b.setBlock(elseBB);
  b.br(end, {genExpr(*e.otherwise)});
  b.setBlock(end);
  return result;
}

// Whether a block made here captures the function's slot `slot` by its value (FuncDecl::capturedByValue): in the
// function's own body, a LOCAL, or a parameter that holds no reference there (its LOCAL stands for it, or the
// function is resumable: its entry passes values).
bool Generator::capturesValue(uint32_t slot) const {
  const FuncDecl *f = cur_.decl;
  if (!f || slot >= f->capturedByValue.size() || !f->capturedByValue[slot]) return false;
  return slot >= f->params.size() || cur_.paramLocals.count(slot) || f->resumable();
}

// The block receives the cells it captures: the current function's shared
// variables (moved into cells if they are not yet), cells the current block
// itself captured, or cells of their own holding the values of the variables
// it captures by value.
Value *Generator::genCodeblock(const BlockExpr &blk) {
  Function *fn = genCodeblockFunction(blk);
  std::vector<Var *> captures;
  std::vector<Value *> values;
  std::vector<bool> valueCells;
  bool anyValue = false;
  for (const BlockExpr::Capture &cap : blk.captures) {
    bool byValue = !cap.fromParentCapture && capturesValue(cap.index);
    valueCells.push_back(byValue);
    anyValue |= byValue;
    if (byValue) {
      Var *v = frameVar(cap.index);
      values.push_back(cur_.b->load(v, accessOf(*v)));
    } else if (cap.fromParentCapture) {
      for (auto &v : cur_.fn->vars)
        if (v->kind == Var::Kind::Capture && v->index == cap.index) captures.push_back(v.get());
    } else {
      captures.push_back(frameVar(cap.index));
    }
  }
  if (!anyValue) valueCells.clear();
  cur_.b->setLoc(blk.loc);
  return cur_.b->makeBlock(fn, std::move(captures), values, std::move(valueCells));
}

} // namespace xb::xir
