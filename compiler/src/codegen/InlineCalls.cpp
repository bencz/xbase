// Calls to a few runtime functions done in place when their arguments allow
// it, with the functions' own rules (rtl/lang.c, rtl/strings.c, rtl/numbers.c, types/array.c):
// Len() of a string or an array, Asc() of a string, Chr() of a number and
// SubStr( c, n, 1 ) with n within c, n and 1 any numbers (both give the shared one-byte string,
// xb_str_bytes), Asc( SubStr( c, n, 1 ) ) right after each other (the byte
// itself, without a string), and the number functions Int, Abs, Max, Min,
// Round, Sqrt, Exp, Log and Mod of numbers (Max and Min of dates too), and
// AAdd() into a local array with room for the element, of items or of a
// compact form that holds the value.
// Anything else calls the function, which raises the errors. Also shareString,
// which ends the in-place growth of a string an `append` made.
#include "codegen/CodeGen.h"

#include "xbrt.h" // type tags, xb_str_bytes, XB_DBL_INTEGRAL

#include <llvm/IR/Constants.h>

#include <algorithm>
#include <cfloat>
#include <cstdint>
#include <vector>

using namespace llvm;

namespace xb {

namespace {

enum class Inline {
  None, Len, Asc, Chr, SubStr, SubStrFrom, Left, Right, PCount, PValue, Int, ValType, Abs, Max, Min, Round, Sqrt, Exp,
  Log, Mod, AAdd
};

// The powers of ten Round() scales by, exact as doubles up to 10^22 (pow( 10, n ) gives the same).
constexpr int kRoundPlaces = 22;

Inline inlineKind(const xir::Instruction &i) {
  if (i.op != xir::Op::Call || i.callee.function || !i.callee.native || i.hasRest()) return Inline::None;
  static const struct {
    const char *name;
    size_t argc;
    Inline kind;
  } table[] = {
      {"LEN", 1, Inline::Len},       {"ASC", 1, Inline::Asc},          {"CHR", 1, Inline::Chr},
      {"SUBSTR", 3, Inline::SubStr}, {"PCOUNT", 0, Inline::PCount}, {"PVALUE", 1, Inline::PValue},
      {"SUBSTR", 2, Inline::SubStrFrom}, {"LEFT", 2, Inline::Left}, {"RIGHT", 2, Inline::Right},
      {"INT", 1, Inline::Int},       {"VALTYPE", 1, Inline::ValType}, {"ABS", 1, Inline::Abs},
      {"MAX", 2, Inline::Max},       {"MIN", 2, Inline::Min},          {"ROUND", 2, Inline::Round},
      {"SQRT", 1, Inline::Sqrt},     {"EXP", 1, Inline::Exp},          {"LOG", 1, Inline::Log},
      {"MOD", 2, Inline::Mod},       {"AADD", 2, Inline::AAdd},
  };
  for (const auto &e : table)
    if (i.callee.name == e.name && i.operands().size() == e.argc) return e.kind;
  return Inline::None;
}

// A load whose value goes only to Len() and Asc() calls, which read a string
// in place and keep nothing: it need not end a string's growth.
bool readOnly(const xir::Instruction &load) {
  return !load.users().empty() && std::all_of(load.users().begin(), load.users().end(), [](const xir::Instruction *u) {
    Inline k = inlineKind(*u);
    return k == Inline::Len || k == Inline::Asc;
  });
}

} // namespace

// An Asc() call right after the SubStr() call that is its only argument and
// the SubStr() result's only use, and an Int() call right after the division
// that is its only argument and the quotient's only use: each pair is lowered
// as one.
void CodeGen::findFusedCalls(const xir::BasicBlock &b) {
  fusedCalls_.clear();
  for (size_t k = 0; k + 1 < b.insts.size(); ++k) {
    const xir::Instruction &i = *b.insts[k], &next = *b.insts[k + 1];
    if (!i.hasOneUse() || i.users().front() != &next) continue;
    if ((inlineKind(i) == Inline::SubStr && inlineKind(next) == Inline::Asc) ||
        (i.op == xir::Op::Binary && i.binop == BinOp::Div && inlineKind(next) == Inline::Int))
      fusedCalls_.insert(&next);
  }
}

// The division fused with the Int() call that takes its quotient (findFusedCalls): lowered there.
bool CodeGen::fusedDivision(const xir::Instruction &i) const {
  return i.binop == BinOp::Div && i.hasOneUse() && fusedCalls_.count(i.users().front()) != 0;
}

// The width field, in place in a header word, of a number that has no width of its own (xb_num_dbl_width,
// xb_num_int_width): XB_NUM_WIDE_WIDTH when `wide` (past XB_NUM_FITS_MAX or XB_NUM_FITS_MIN), else XB_NUM_WIDTH.
Value *CodeGen::defaultWidth(Value *wide) {
  auto word = [&](uint64_t w) { return ConstantInt::get(i64_, w << headerShift(FWidth)); };
  return b_.CreateSelect(wide, word(XB_NUM_WIDE_WIDTH), word(XB_NUM_WIDTH), "width");
}

// Int( x / y ) of two integers in [-2^52, 2^52), y not 0: the truncated integer quotient, which the
// double quotient truncated gives too (both are exact doubles, and the quotient's rounding error, below |x / y| *
// 2^-53, is below 1 / |y|, its distance to the next integer, as |x| < 2^53), with the width Int() gives that double
// (defaultWidth), stored in `d`, then on to `join`. A
// quotient that is one of those bounds (the double then may lie past it), other operands and other values take the
// division as it is (emitDivMod), then Int() as for any number from where this leaves off.
void CodeGen::emitIntOfQuotient(const xir::Instruction &div, Value *d, BasicBlock *join) {
  Value *a = addr(div.operand(0)), *bv = addr(div.operand(1));
  BasicBlock *general = newBlock("idiv.general");
  xir::TypeSet ints = xir::kIntType;
  if (plan_->types().exactQuotient(div)) { // the ranges rule the other values out (TypeInfo::exactQuotient)
    Value *q = b_.CreateSDiv(intValue(a), intValue(bv), "q");
    storeWords(d, b_.CreateOr(headerWord(XB_T_INT, 0, 0), defaultWidth(b_.getFalse())), q);
    b_.CreateBr(join);
  } else if ((plan_->types().of(div.operand(0)) & ints) && (plan_->types().of(div.operand(1)) & ints)) {
    BasicBlock *both = newBlock("idiv.ints"), *divide = newBlock("idiv"), *quotient = newBlock("idiv.q");
    branchLikely(bothInts(typeOf(div.operand(0), a), typeOf(div.operand(1), bv)), both, general);
    b_.SetInsertPoint(both);
    Value *x = intValue(a), *y = intValue(bv);
    Value *limit = ConstantInt::get(i64_, (uint64_t)1 << XB_DBL_EXACT_BITS);
    Value *half = ConstantInt::get(i64_, (uint64_t)1 << (XB_DBL_EXACT_BITS - 1));
    Value *small = b_.CreateAnd(b_.CreateICmpULT(b_.CreateAdd(x, half), limit),
                                b_.CreateICmpULT(b_.CreateAdd(y, half), limit));
    branchLikely(b_.CreateAnd(small, b_.CreateICmpNE(y, ConstantInt::get(i64_, 0))), divide, general);
    b_.SetInsertPoint(divide);
    Value *q = b_.CreateSDiv(x, y, "q");
    Value *max = ConstantInt::get(i64_, (uint64_t)XB_NUM_FITS_MAX);
    Value *min = ConstantInt::getSigned(i64_, XB_NUM_FITS_MIN);
    branchLikely(b_.CreateAnd(b_.CreateICmpNE(q, max), b_.CreateICmpNE(q, min)), quotient, general);
    b_.SetInsertPoint(quotient);
    Value *wide = b_.CreateOr(b_.CreateICmpSGT(q, max), b_.CreateICmpSLT(q, min));
    storeWords(d, b_.CreateOr(headerWord(XB_T_INT, 0, 0), defaultWidth(wide)), q);
    b_.CreateBr(join);
  } else {
    b_.CreateBr(general);
  }
  b_.SetInsertPoint(general);
  emitDivMod(div, a, bv, dest(div));
  cacheWords(&div); // the quotient's words read here, where it is known (those read where the division stood are not)
}

Value *CodeGen::strLength(Value *str) {
  StructType *ty = strType(ArrayType::get(i8_, 0));
  return b_.CreateZExtOrTrunc(loadFrom(intPtrTy_, b_.CreateStructGEP(ty, str, StrLen), Mem::String, "len"), i64_);
}

// The bytes of a string, as xb_str_data reads them: after the header, or for
// a view (XB_STR_VIEW) in its buffer, whose address is where the bytes would be.
Value *CodeGen::strData(Value *str) {
  StructType *ty = strType(ArrayType::get(i8_, 0));
  Value *own = b_.CreateStructGEP(ty, str, StrBytes);
  Value *flags = loadFrom(i32_, b_.CreateStructGEP(ty, str, StrFlags), Mem::String, "flags");
  Value *isView = b_.CreateICmpNE(b_.CreateAnd(flags, ConstantInt::get(i32_, XB_STR_VIEW)), ConstantInt::get(i32_, 0));
  BasicBlock *plain = b_.GetInsertBlock(), *view = newBlock("str.view"), *done = newBlock("str.bytes");
  branchLikely(b_.CreateNot(isView), done, view);
  b_.SetInsertPoint(view);
  Value *buf = loadFrom(ptrTy_, own, Mem::String, "buf");
  Value *shared = b_.CreateStructGEP(strBufType(), buf, StrBufBytes);
  b_.CreateBr(done);
  b_.SetInsertPoint(done);
  PHINode *bytes = b_.CreatePHI(ptrTy_, 2, "bytes");
  bytes->addIncoming(own, plain);
  bytes->addIncoming(shared, view);
  return bytes;
}

// The byte at 0-based `pos` (i64) of a string, as an i64 from 0 to 255; `mayBeView` false for one too short to be a
// view (XB_STR_VIEW_MIN in types/types.h), whose bytes follow its header.
Value *CodeGen::strByte(Value *str, Value *pos, bool mayBeView) {
  Value *data = mayBeView ? strData(str) : b_.CreateStructGEP(strType(ArrayType::get(i8_, 0)), str, StrBytes);
  Value *at = b_.CreateInBoundsGEP(i8_, data, b_.CreateZExtOrTrunc(pos, intPtrTy_));
  return b_.CreateZExt(loadFrom(i8_, at, Mem::String, "byte"), i64_);
}

// The shared string of the byte `c` (an i64 from 0 to 255).
Value *CodeGen::byteString(Value *c) {
  ArrayType *table = ArrayType::get(strType(ArrayType::get(i8_, 2)), 256);
  if (!strBytes_)
    strBytes_ = new GlobalVariable(mod_, table, true, GlobalValue::ExternalLinkage, nullptr, "xb_str_bytes");
  return b_.CreateInBoundsGEP(table, strBytes_, {ConstantInt::get(i64_, 0), c});
}

Value *CodeGen::isGrowing(Value *flags) {
  return b_.CreateICmpNE(b_.CreateAnd(flags, ConstantInt::get(i32_, XB_STR_APPEND)), ConstantInt::get(i32_, 0));
}

// A string an `append` made may grow in place only while its variable is
// the one holding it: when the item is such a string (XB_STR_APPEND), the
// flag goes and `hash`, which held the room, is 0 again (not computed), as
// xb_str_share does; the string is immutable from then on.
void CodeGen::shareString(Value *item) {
  BasicBlock *str = newBlock("share.str"), *clear = newBlock("share"), *done = newBlock("share.done");
  b_.CreateCondBr(b_.CreateICmpEQ(itemType(item), ConstantInt::get(i32_, XB_T_STRING)), str, done);
  b_.SetInsertPoint(str);
  StructType *ty = strType(ArrayType::get(i8_, 0));
  Value *s = itemPointer(item, "str");
  Value *flagsAt = b_.CreateStructGEP(ty, s, StrFlags);
  Value *flags = loadFrom(i32_, flagsAt, Mem::String, "flags");
  b_.CreateCondBr(isGrowing(flags), clear, done);
  b_.SetInsertPoint(clear);
  tag(b_.CreateStore(b_.CreateAnd(flags, ConstantInt::get(i32_, ~XB_STR_APPEND)), flagsAt), Mem::String);
  tag(b_.CreateStore(ConstantInt::get(i32_, 0), b_.CreateStructGEP(ty, s, StrHash)), Mem::String);
  b_.CreateBr(done);
  b_.SetInsertPoint(done);
}

// `append`: a string the variable grows (XB_STR_APPEND) takes a string's
// bytes in place when they fit its room (`hash`), as xb_op_append does;
// anything else calls it. The variable is a plain LOCAL (xir.md: append).
// `n` bytes (an i64) from `src` to `dst`, which do not overlap, then on to `done`: up to 16 with two loads and two
// stores of 8, 4, 2 or 1 bytes, overlapping in the middle (the first and the last of each size), with no call; more
// through memcpy, which then pays for itself.
void CodeGen::copyBytes(Value *dst, Value *src, Value *n, BasicBlock *done) {
  BasicBlock *small = newBlock("copy.small"), *large = newBlock("copy.large");
  branchLikely(b_.CreateICmpULE(n, ConstantInt::get(i64_, 16)), small, large);
  b_.SetInsertPoint(large);
  b_.CreateMemCpy(dst, MaybeAlign(1), src, MaybeAlign(1), b_.CreateZExtOrTrunc(n, intPtrTy_));
  b_.CreateBr(done);
  b_.SetInsertPoint(small);
  for (unsigned size : {8u, 4u, 2u, 1u}) {
    BasicBlock *these = newBlock("copy.words"), *next = newBlock("copy.next");
    b_.CreateCondBr(b_.CreateICmpUGE(n, ConstantInt::get(i64_, size)), these, next);
    b_.SetInsertPoint(these);
    Type *word = IntegerType::get(ctx_, size * 8);
    Value *lastAt = b_.CreateZExtOrTrunc(b_.CreateSub(n, ConstantInt::get(i64_, size)), intPtrTy_);
    LoadInst *first = loadFrom(word, src, Mem::String, "first");
    LoadInst *last = loadFrom(word, b_.CreateInBoundsGEP(i8_, src, lastAt), Mem::String, "last");
    first->setAlignment(Align(1));
    last->setAlignment(Align(1));
    tag(b_.CreateAlignedStore(first, dst, Align(1)), Mem::String);
    tag(b_.CreateAlignedStore(last, b_.CreateInBoundsGEP(i8_, dst, lastAt), Align(1)), Mem::String);
    b_.CreateBr(done);
    b_.SetInsertPoint(next);
  }
  b_.CreateBr(done); // none
}

void CodeGen::emitAppend(const xir::Instruction &i) {
  Value *var = rawAddress(*i.var);
  Value *y = addr(i.operand(0));
  BasicBlock *join = newBlock("join");
  StructType *ty = strType(ArrayType::get(i8_, 0));
  BasicBlock *strings = newBlock("append.strings"), *fits = newBlock("append.fits"), *one = newBlock("append.byte");
  BasicBlock *many = newBlock("append.bytes"), *end = newBlock("append.end"), *slow = newBlock("append.call");
  Value *str = ConstantInt::get(i32_, XB_T_STRING);
  branchLikely(b_.CreateAnd(b_.CreateICmpEQ(itemType(var), str), b_.CreateICmpEQ(typeOf(i.operand(0), y), str)),
               strings, slow);
  b_.SetInsertPoint(strings);
  Value *s = itemPointer(var, "str"), *t = itemPointer(y, "str");
  Value *flags = loadFrom(i32_, b_.CreateStructGEP(ty, s, StrFlags), Mem::String, "flags");
  Value *room = b_.CreateZExt(loadFrom(i32_, b_.CreateStructGEP(ty, s, StrHash), Mem::String, "room"), i64_);
  Value *len = strLength(s), *more = strLength(t);
  branchLikely(b_.CreateAnd(isGrowing(flags), b_.CreateICmpULE(more, b_.CreateSub(room, len))), fits, slow);
  b_.SetInsertPoint(fits);
  Value *data = b_.CreateStructGEP(ty, s, StrBytes);
  Value *tail = b_.CreateInBoundsGEP(i8_, data, b_.CreateZExtOrTrunc(len, intPtrTy_));
  Value *from = strData(t); // the variable's own string grows (never a view); the operand may be one
  b_.CreateCondBr(b_.CreateICmpEQ(more, ConstantInt::get(i64_, 1)), one, many);
  b_.SetInsertPoint(one);
  tag(b_.CreateStore(loadFrom(i8_, from, Mem::String, "byte"), tail), Mem::String);
  b_.CreateBr(end);
  b_.SetInsertPoint(many);
  copyBytes(tail, from, more, end);
  b_.SetInsertPoint(end);
  Value *newLen = b_.CreateAdd(len, more);
  tag(b_.CreateStore(b_.CreateZExtOrTrunc(newLen, intPtrTy_), b_.CreateStructGEP(ty, s, StrLen)), Mem::String);
  Value *nul = b_.CreateInBoundsGEP(i8_, data, b_.CreateZExtOrTrunc(newLen, intPtrTy_));
  tag(b_.CreateStore(ConstantInt::get(i8_, 0), nul), Mem::String);
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  b_.CreateCall(rtAppend_, {fnCtx_, var, y});
  checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The loads that must end the growth: those an `append` of their variable
// reaches with no load in between (one that did has ended it already). A
// forward data flow over the blocks; a block that operations unwind to may
// be entered from the middle of another, so every variable may be growing
// there. A load whose value only Len() and Asc() read keeps the growth. A
// block reached growing along some of its edges only, from which every path
// ends the growth before any append (a loop that reads what a loop before it
// built), ends it on those edges instead (shareOnEdge_), once, rather than at
// every load: ending it earlier is safe, and costs nothing there.
void CodeGen::findSharingLoads(const xir::Function &f, const xir::CFG &cfg) {
  sharingLoads_.clear();
  shareOnEdge_.clear();
  std::unordered_map<const xir::Var *, size_t> bit;
  std::unordered_set<const xir::BasicBlock *> unwinds = xir::unwindTargets(f);
  for (const auto &b : f.blocks) {
    for (const auto &i : b->insts)
      if (i->op == xir::Op::Append && !bit.count(i->var)) bit.emplace(i->var, bit.size());
  }
  if (bit.empty()) return;
  using Growing = std::vector<bool>;
  std::unordered_map<const xir::BasicBlock *, Growing> out;
  auto transfer = [&](const xir::BasicBlock &b, Growing g, bool record) {
    for (const auto &i : b.insts) {
      auto it = i->var ? bit.find(i->var) : bit.end();
      if (it == bit.end()) continue;
      if (i->op == xir::Op::Append) {
        g[it->second] = true;
      } else if (i->op == xir::Op::Load && g[it->second] && !readOnly(*i)) {
        if (record) sharingLoads_.insert(i.get());
        g[it->second] = false;
      }
    }
    return g;
  };
  auto in = [&](const xir::BasicBlock *b) {
    Growing g(bit.size(), unwinds.count(b) != 0);
    for (const xir::BasicBlock *p : cfg.preds(b)) {
      auto o = out.find(p);
      if (o == out.end()) continue;
      Growing along = o->second;
      auto edge = shareOnEdge_.find({p, b});
      if (edge != shareOnEdge_.end())
        for (const xir::Var *v : edge->second) along[bit.at(v)] = false;
      for (size_t k = 0; k < g.size(); ++k) g[k] = g[k] || along[k];
    }
    return g;
  };
  auto settle = [&] {
    out.clear();
    for (bool changed = true; changed;) { // the sets only grow
      changed = false;
      for (const xir::BasicBlock *b : cfg.order()) {
        Growing g = transfer(*b, in(b), false);
        auto &o = out[b];
        if (o != g) {
          o = std::move(g);
          changed = true;
        }
      }
    }
  };
  settle();
  // Whether, from a block's start, every path ends the growth of each variable (a load that is not read-only) or
  // leaves the function before an append grows it: there, ending it earlier costs nothing. A backward data flow, from
  // "everywhere" down to the fixpoint; an unwind edge counts as a path.
  std::unordered_map<const xir::BasicBlock *, Growing> ends;
  auto endsAt = [&](const xir::BasicBlock &b) {
    Growing e(bit.size(), true);
    for (size_t k = 0; k < b.numSuccessors(); ++k) {
      auto it = ends.find(b.successor(k));
      if (it != ends.end())
        for (size_t v = 0; v < e.size(); ++v) e[v] = e[v] && it->second[v];
    }
    for (auto i = b.insts.rbegin(); i != b.insts.rend(); ++i) {
      auto it = (*i)->var ? bit.find((*i)->var) : bit.end();
      if (it == bit.end()) continue;
      if ((*i)->op == xir::Op::Append) e[it->second] = false;
      else if ((*i)->op == xir::Op::Load && !readOnly(**i)) e[it->second] = true;
    }
    return e;
  };
  for (const xir::BasicBlock *b : cfg.order()) ends[b] = Growing(bit.size(), true);
  for (bool changed = true; changed;) { // the sets only shrink
    changed = false;
    for (auto b = cfg.order().rbegin(); b != cfg.order().rend(); ++b) {
      Growing e = endsAt(**b);
      if (e != ends[*b]) {
        ends[*b] = std::move(e);
        changed = true;
      }
    }
  }
  for (const xir::BasicBlock *b : cfg.order()) {
    if (unwinds.count(b) || cfg.preds(b).size() < 2) continue;
    Growing g = in(b);
    for (const auto &[var, k] : bit) {
      if (!g[k] || !ends.at(b)[k]) continue;
      bool someNot = std::any_of(cfg.preds(b).begin(), cfg.preds(b).end(), [&](const xir::BasicBlock *p) {
        auto o = out.find(p);
        return o != out.end() && !o->second[k];
      });
      if (!someNot) continue;
      for (const xir::BasicBlock *p : cfg.preds(b)) {
        auto o = out.find(p);
        if (o != out.end() && o->second[k]) shareOnEdge_[{p, b}].push_back(var);
      }
    }
  }
  if (!shareOnEdge_.empty()) settle();
  for (const xir::BasicBlock *b : cfg.order()) transfer(*b, in(b), true);
}

// The growth ends on the edge `from` -> `to` (findSharingLoads).
void CodeGen::shareOnEdge(const xir::BasicBlock *from, const xir::BasicBlock *to) {
  auto edge = shareOnEdge_.find({from, to});
  if (edge == shareOnEdge_.end()) return;
  for (const xir::Var *v : edge->second) shareString(rawAddress(*v));
}

bool CodeGen::emitInlineCall(const xir::Instruction &i) {
  Inline kind = inlineKind(i);
  // In an inlined body, the arguments are its frame's: the runtime reads them (PValue(), whose function keeps its
  // parameters in its frame slots, is never inlined).
  if (kind == Inline::None || (!inlineOpen_.empty() && kind == Inline::PCount)) return false;
  if (kind == Inline::Asc && fusedCalls_.count(&i)) return true; // lowered with its SubStr()
  const xir::Instruction *asc = nullptr;                        // the Asc() lowered with this SubStr()
  if (kind == Inline::SubStr && i.hasOneUse() && fusedCalls_.count(i.users().front()))
    asc = static_cast<const xir::Instruction *>(i.users().front());
  Value *d = dest(i);
  Value *ascDest = asc ? dest(*asc) : nullptr; // computed here, where both paths start
  auto arg = [&](unsigned n) { return addr(i.operand(n)); }; // read in place: the argument group is for the call
  auto argType = [&](unsigned n) { return typeOf(i.operand(n), arg(n)); };
  auto isType = [&](Value *type, uint32_t tag) { return b_.CreateICmpEQ(type, ConstantInt::get(i32_, tag)); };
  // A string with no width of its own: not a memo field's value, which a result of all of it keeps (the function's)
  auto plainString = [&](Value *item) { return b_.CreateICmpEQ(loadHeader(item), headerWord(XB_T_STRING, 0, 0)); };
  BasicBlock *slow = newBlock("call"), *join = newBlock("join");
  switch (kind) {
  case Inline::Len: {
    BasicBlock *str = newBlock("len.str"), *other = newBlock("len.other"), *arr = newBlock("len.array");
    Value *t = argType(0);
    b_.CreateCondBr(isType(t, XB_T_STRING), str, other);
    b_.SetInsertPoint(str);
    storeInt(d, strLength(itemPointer(arg(0), "str")));
    b_.CreateBr(join);
    b_.SetInsertPoint(other);
    branchLikely(isType(t, XB_T_ARRAY), arr, slow);
    b_.SetInsertPoint(arr);
    Value *array = itemPointer(arg(0), "arr");
    BasicBlock *local = newBlock("len.local"); // a shared array's length is the runtime's to read
    branchLikely(isLocal(array), local, slow);
    b_.SetInsertPoint(local);
    storeInt(d, arrayLength(array));
    break;
  }
  case Inline::ValType: { // the shared one-byte string of the tag's letter (XB_TYPE_LETTERS); a reference or a memo
    BasicBlock *fast = newBlock("valtype"); // field's value (XB_STR_MEMO): the runtime
    Value *t = argType(0);
    Value *known = b_.CreateICmpULT(t, ConstantInt::get(i32_, XB_T_COUNT_));
    Value *width = b_.CreateTrunc(b_.CreateLShr(loadHeader(arg(0)), headerShift(FWidth)), i16_, "width");
    Value *memo = b_.CreateAnd(isType(t, XB_T_STRING), b_.CreateICmpEQ(width, ConstantInt::get(i16_, XB_STR_MEMO)));
    branchLikely(b_.CreateAnd(b_.CreateAnd(known, b_.CreateNot(memo)), b_.CreateNot(holdsRef(arg(0)))), fast, slow);
    b_.SetInsertPoint(fast);
    auto *letters = ConstantDataArray::getString(ctx_, XB_TYPE_LETTERS, false);
    GlobalVariable *table = mod_.getNamedGlobal("xb.type.letters");
    if (!table)
      table = new GlobalVariable(mod_, letters->getType(), true, GlobalValue::PrivateLinkage, letters,
                                 "xb.type.letters");
    Value *letter = b_.CreateLoad(i8_, b_.CreateInBoundsGEP(letters->getType(), table,
                                                            {ConstantInt::get(i64_, 0), b_.CreateZExt(t, i64_)}));
    storeTagged(d, XB_T_STRING, byteString(b_.CreateZExt(letter, i64_)));
    break;
  }
  case Inline::Asc: { // an empty string reads its terminating NUL: 0; a FOR EACH variable's byte of its string, there
    BasicBlock *item = newBlock("asc.item");
    if (Value *byte = elementByte(i, i.operand(0), item)) {
      storeInt(d, byte);
      b_.CreateBr(join);
    } else {
      b_.CreateBr(item);
    }
    b_.SetInsertPoint(item);
    BasicBlock *fast = newBlock("asc");
    branchLikely(isType(argType(0), XB_T_STRING), fast, slow);
    b_.SetInsertPoint(fast);
    storeInt(d, strByte(itemPointer(arg(0), "str"), ConstantInt::get(i64_, 0)));
    break;
  }
  case Inline::Chr: { // the number's low byte, as xb_num_to_i64 takes it
    BasicBlock *fast = newBlock("chr");
    Value *t = argType(0);
    branchLikely(isNumberType(t), fast, slow);
    b_.SetInsertPoint(fast);
    storeTagged(d, XB_T_STRING, byteString(b_.CreateAnd(numberAsInteger(arg(0), t), ConstantInt::get(i64_, 0xFF))));
    break;
  }
  case Inline::SubStr: { // SubStr( c, n, 1 ) with 1 <= n <= Len( c ); numbers as xb_num_to_i64 takes them (a double
                         // that `%` or `/` made, as integers)
    BasicBlock *check = newBlock("substr.check"), *fast = newBlock("substr");
    Value *nType = argType(1), *countType = argType(2);
    Value *numbers = b_.CreateAnd(isNumberType(nType), isNumberType(countType));
    Value *ok = b_.CreateAnd(isType(argType(0), XB_T_STRING), numbers);
    branchLikely(ok, check, slow);
    b_.SetInsertPoint(check);
    Value *s = itemPointer(arg(0), "str");
    Value *pos = b_.CreateSub(numberAsInteger(arg(1), nType), ConstantInt::get(i64_, 1));
    Value *one = b_.CreateICmpEQ(numberAsInteger(arg(2), countType), ConstantInt::get(i64_, 1));
    BasicBlock *other = asc ? slow : newBlock("substr.other"), *typed = asc ? slow : newBlock("substr.typed");
    branchLikely(b_.CreateAnd(one, b_.CreateICmpULT(pos, strLength(s))), fast, other);
    b_.SetInsertPoint(fast);
    Value *byte = strByte(s, pos);
    if (asc) storeInt(ascDest, byte);
    else storeTagged(d, XB_T_STRING, byteString(byte));
    if (!asc) { // another count, or a position outside: the bytes, through the typed entry (a plain string's)
      b_.CreateBr(join);
      b_.SetInsertPoint(other);
      branchLikely(plainString(arg(0)), typed, slow);
      b_.SetInsertPoint(typed);
      Value *count = numberAsInteger(arg(2), countType);
      storeTagged(d, XB_T_STRING, b_.CreateCall(rtStrSub_, {s, numberAsInteger(arg(1), nType), b_.getInt32(1), count}));
    }
    break;
  }
  case Inline::SubStrFrom: // SubStr( c, n ), Left( c, n ), Right( c, n ) of a plain string (a memo field's value keeps
  case Inline::Left:       // its item when the result is all of it: the function's) and a number: the typed entry
  case Inline::Right: {
    BasicBlock *fast = newBlock("substring");
    Value *nType = argType(1);
    branchLikely(b_.CreateAnd(plainString(arg(0)), isNumberType(nType)), fast, slow);
    b_.SetInsertPoint(fast);
    Value *s = itemPointer(arg(0), "str"), *n = numberAsInteger(arg(1), nType), *r;
    if (kind == Inline::SubStrFrom) r = b_.CreateCall(rtStrSub_, {s, n, b_.getInt32(0), ConstantInt::get(i64_, 0)});
    else r = b_.CreateCall(kind == Inline::Left ? rtStrLeft_ : rtStrRight_, {s, n});
    storeTagged(d, XB_T_STRING, r);
    break;
  }
  case Inline::PCount: { // the function's own count (the slow path is never taken); a method always has Self
    storeInt(d, b_.CreateSub(b_.CreateZExt(fn_->getArg(2), i64_), ConstantInt::get(i64_, fnSkip_)));
    break;
  }
  case Inline::PValue: { // PValue( n ), n an integer: the parameter's slot or the argument as passed, NIL outside
    BasicBlock *check = newBlock("pvalue.check"), *in = newBlock("pvalue.in"), *nil = newBlock("pvalue.nil");
    BasicBlock *copy = newBlock("pvalue.copy");
    branchLikely(isType(argType(0), XB_T_INT), check, slow);
    b_.SetInsertPoint(check);
    Value *n = intValue(arg(0));
    Value *k = b_.CreateAdd(b_.CreateSub(n, ConstantInt::get(i64_, 1)), ConstantInt::get(i64_, fnSkip_));
    branchLikely(b_.CreateAnd(b_.CreateICmpSGE(n, ConstantInt::get(i64_, 1)),
                              b_.CreateICmpULT(k, b_.CreateZExt(fn_->getArg(2), i64_))),
                 in, nil);
    b_.SetInsertPoint(nil);
    setNil(d);
    b_.CreateBr(join);
    b_.SetInsertPoint(in);
    Value *param = b_.CreateICmpULT(k, ConstantInt::get(i64_, fnParams_));
    Value *src = b_.CreateSelect(param, b_.CreateInBoundsGEP(itemTy_, fnBase_, k),
                                 b_.CreateInBoundsGEP(itemTy_, fn_->getArg(3), k), "pvalue.src");
    Value *t = itemType(src);
    branchLikely(b_.CreateAnd(b_.CreateICmpNE(t, ConstantInt::get(i32_, XB_T_CELL)),
                              b_.CreateICmpNE(t, ConstantInt::get(i32_, XB_T_REF))),
                 copy, slow); // through a reference: the runtime reads it
    b_.SetInsertPoint(copy);
    copyItem(d, src);
    break;
  }
  case Inline::Int: { // an integer as it is; a double truncated, an integer when it fits 64 bits (xb_dbl_fits_i64)
    // with the double's width, its own or else the default one (xb_num_dbl_width); the rest (NaN too): the runtime
    if (fusedCalls_.count(&i)) emitIntOfQuotient(*static_cast<const xir::Instruction *>(i.operand(0)), d, join);
    BasicBlock *isInt = newBlock("int.int"), *other = newBlock("int.other"), *dbl = newBlock("int.double");
    BasicBlock *fits = newBlock("int.fits");
    Value *t = argType(0);
    branchLikely(isType(t, XB_T_INT), isInt, other);
    b_.SetInsertPoint(isInt);
    copyItem(d, arg(0));
    b_.CreateBr(join);
    b_.SetInsertPoint(other);
    Value *widthMask = ConstantInt::get(i64_, (uint64_t)0xFFFF << headerShift(FWidth));
    Value *own = b_.CreateAnd(loadHeader(arg(0)), widthMask, "width");
    branchLikely(isType(t, XB_T_DOUBLE), dbl, slow);
    b_.SetInsertPoint(dbl);
    Type *f64 = b_.getDoubleTy();
    Value *v = numberAsDouble(arg(0), t);
    Value *wide = b_.CreateOr(b_.CreateFCmpOGT(v, ConstantFP::get(f64, (double)XB_NUM_FITS_MAX)),
                              b_.CreateFCmpOLT(v, ConstantFP::get(f64, (double)XB_NUM_FITS_MIN)));
    Value *width = b_.CreateSelect(b_.CreateICmpNE(own, ConstantInt::get(i64_, 0)), own, defaultWidth(wide));
    // A double in [-2^63, 2^63) converts truncated, as trunc() then the conversion would (no double lies between
    // -2^63 - 1 and -2^63).
    Value *inRange = b_.CreateAnd(b_.CreateFCmpOGE(v, ConstantFP::get(f64, -9223372036854775808.0)),
                                  b_.CreateFCmpOLT(v, ConstantFP::get(f64, 9223372036854775808.0)));
    branchLikely(inRange, fits, slow); // NaN and the rest: the runtime keeps them doubles
    b_.SetInsertPoint(fits);
    storeWords(d, b_.CreateOr(headerWord(XB_T_INT, 0, 0), width), b_.CreateFPToSI(v, i64_));
    break;
  }
  case Inline::Abs: { // an integer not below 0 as it is; a negative one negated (computed width), not INT64_MIN; a
    // double's magnitude with its decimals (xbf_ABS)
    BasicBlock *isInt = newBlock("abs.int"), *neg = newBlock("abs.neg"), *keep = newBlock("abs.keep");
    BasicBlock *other = newBlock("abs.other"), *dbl = newBlock("abs.double");
    Value *t = argType(0);
    branchLikely(isType(t, XB_T_INT), isInt, other);
    b_.SetInsertPoint(isInt);
    Value *v = intValue(arg(0));
    b_.CreateCondBr(b_.CreateICmpSLT(v, ConstantInt::get(i64_, 0)), neg, keep);
    b_.SetInsertPoint(keep);
    copyItem(d, arg(0));
    b_.CreateBr(join);
    b_.SetInsertPoint(neg);
    BasicBlock *negate = newBlock("abs.negate");
    branchLikely(b_.CreateICmpNE(v, ConstantInt::getSigned(i64_, INT64_MIN)), negate, slow);
    b_.SetInsertPoint(negate);
    storeInt(d, b_.CreateNeg(v));
    b_.CreateBr(join);
    b_.SetInsertPoint(other);
    branchLikely(isType(t, XB_T_DOUBLE), dbl, slow);
    b_.SetInsertPoint(dbl);
    Value *x = numberAsDouble(arg(0), t);
    storeDouble(d, b_.CreateUnaryIntrinsic(Intrinsic::fabs, x), numberDec(arg(0), ConstantInt::get(i32_, XB_T_DOUBLE)));
    break;
  }
  case Inline::Max:
  case Inline::Min: { // two numbers compared exactly (two integers as integers, else as doubles: xb_num_compare), or
    // two dates: the first when it wins or ties, as is
    BasicBlock *ints = newBlock("minmax.int"), *nums = newBlock("minmax.num"), *other = newBlock("minmax.other");
    BasicBlock *dates = newBlock("minmax.date"), *pick = newBlock("minmax.pick");
    Value *ta = argType(0), *tb = argType(1);
    branchLikely(b_.CreateAnd(isType(ta, XB_T_INT), isType(tb, XB_T_INT)), ints, nums); // no conversion for the usual
    b_.SetInsertPoint(ints);
    Value *ia = intValue(arg(0)), *ib = intValue(arg(1));
    Value *firstInt = kind == Inline::Max ? b_.CreateICmpSGE(ia, ib) : b_.CreateICmpSLE(ia, ib);
    b_.CreateBr(pick);
    b_.SetInsertPoint(nums);
    BasicBlock *doubles = newBlock("minmax.double");
    branchLikely(b_.CreateAnd(isNumberType(ta), isNumberType(tb)), doubles, other);
    b_.SetInsertPoint(doubles);
    Value *x = numberAsDouble(arg(0), ta), *y = numberAsDouble(arg(1), tb);
    Value *firstNum = kind == Inline::Max ? b_.CreateFCmpOGE(x, y) : b_.CreateFCmpOLE(x, y);
    b_.CreateBr(pick);
    b_.SetInsertPoint(other);
    branchLikely(b_.CreateAnd(isType(ta, XB_T_DATE), isType(tb, XB_T_DATE)), dates, slow);
    b_.SetInsertPoint(dates);
    Value *da = intValue(arg(0)), *db = intValue(arg(1));
    Value *firstDate = kind == Inline::Max ? b_.CreateICmpSGE(da, db) : b_.CreateICmpSLE(da, db);
    b_.CreateBr(pick);
    b_.SetInsertPoint(pick);
    PHINode *first = b_.CreatePHI(b_.getInt1Ty(), 3, "first");
    first->addIncoming(firstInt, ints);
    first->addIncoming(firstNum, doubles);
    first->addIncoming(firstDate, dates);
    BasicBlock *takeFirst = newBlock("minmax.first"), *takeSecond = newBlock("minmax.second");
    b_.CreateCondBr(first, takeFirst, takeSecond); // a copy each (a select of addresses keeps items in memory)
    b_.SetInsertPoint(takeFirst);
    copyItem(d, arg(0));
    b_.CreateBr(join);
    b_.SetInsertPoint(takeSecond);
    copyItem(d, arg(1));
    break;
  }
  case Inline::Round: { // Round( n, d ), d an integer within 22 places: xbf_ROUND's formula; any other: the runtime
    BasicBlock *check = newBlock("round.check"), *fast = newBlock("round");
    Value *t = argType(0);
    branchLikely(b_.CreateAnd(isNumberType(t), isType(argType(1), XB_T_INT)), check, slow);
    b_.SetInsertPoint(check);
    Value *places = intValue(arg(1));
    Value *within = b_.CreateICmpULE(b_.CreateAdd(places, ConstantInt::get(i64_, kRoundPlaces)),
                                     ConstantInt::get(i64_, 2 * kRoundPlaces));
    branchLikely(within, fast, slow);
    b_.SetInsertPoint(fast);
    Type *f64 = b_.getDoubleTy();
    auto fp = [&](double c) { return ConstantFP::get(f64, c); };
    std::vector<Constant *> powers;
    double ten = 1.0;
    for (int k = 0; k <= kRoundPlaces; ++k, ten *= 10.0) powers.push_back(ConstantFP::get(f64, ten));
    auto *tableTy = ArrayType::get(f64, powers.size());
    GlobalVariable *table = mod_.getNamedGlobal("xb.round.powers");
    if (!table)
      table = new GlobalVariable(mod_, tableTy, true, GlobalValue::PrivateLinkage, ConstantArray::get(tableTy, powers),
                                 "xb.round.powers");
    Value *up = b_.CreateICmpSGE(places, ConstantInt::get(i64_, 0));
    Value *k = b_.CreateSelect(up, places, b_.CreateNeg(places));
    Value *p = b_.CreateLoad(f64, b_.CreateInBoundsGEP(tableTy, table, {ConstantInt::get(i64_, 0), k}));
    Value *v = numberAsDouble(arg(0), t);
    Value *scaled = b_.CreateSelect(up, b_.CreateFMul(v, p), b_.CreateFDiv(v, p));
    Value *tenfold = b_.CreateFMul(scaled, fp(10.0));
    tenfold = b_.CreateFAdd(tenfold, b_.CreateSelect(b_.CreateFCmpOLT(tenfold, fp(0.0)), fp(-5.0), fp(5.0)));
    Value *back = b_.CreateFDiv(tenfold, fp(10.0));
    Value *r = truncDouble(b_.CreateIntrinsic(Intrinsic::fma, {f64}, {back, fp(DBL_EPSILON), back}));
    r = b_.CreateSelect(up, b_.CreateFDiv(r, p), b_.CreateFMul(r, p));
    // 0 for 0; a number whose scaled value reaches 2^52 as it is (its own nearest rounding)
    Value *coarse = b_.CreateAnd(up, b_.CreateFCmpOGE(b_.CreateFMul(b_.CreateUnaryIntrinsic(Intrinsic::fabs, v), p),
                                                      fp(XB_DBL_INTEGRAL)));
    r = b_.CreateSelect(coarse, v, r);
    r = b_.CreateSelect(b_.CreateFCmpOEQ(v, fp(0.0)), fp(0.0), r);
    // an integer for no decimals when it fits 64 bits, else a double with d decimals (0 for fewer)
    BasicBlock *asInt = newBlock("round.int"), *asDouble = newBlock("round.double");
    Value *fits = b_.CreateAnd(b_.CreateFCmpOGE(r, fp(-9223372036854775808.0)),
                               b_.CreateFCmpOLT(r, fp(9223372036854775808.0)));
    b_.CreateCondBr(b_.CreateAnd(b_.CreateNot(b_.CreateICmpSGT(places, ConstantInt::get(i64_, 0))), fits), asInt,
                    asDouble);
    b_.SetInsertPoint(asInt);
    storeInt(d, b_.CreateFPToSI(r, i64_));
    b_.CreateBr(join);
    b_.SetInsertPoint(asDouble);
    storeDouble(d, r, b_.CreateTrunc(b_.CreateSelect(up, places, ConstantInt::get(i64_, 0)), i16_));
    break;
  }
  case Inline::Sqrt:
  case Inline::Exp:
  case Inline::Log: { // of a number, with SET DECIMALS decimals; outside the reals as Clipper (math_sqrt, ...)
    BasicBlock *fast = newBlock("math");
    Value *t = argType(0);
    branchLikely(isNumberType(t), fast, slow);
    b_.SetInsertPoint(fast);
    Type *f64 = b_.getDoubleTy();
    Value *v = numberAsDouble(arg(0), t);
    Value *negative = b_.CreateFCmpOLT(v, ConstantFP::get(f64, 0.0));
    Value *r;
    if (kind == Inline::Sqrt) { // a negative number: 0
      r = b_.CreateSelect(negative, ConstantFP::get(f64, 0.0), b_.CreateUnaryIntrinsic(Intrinsic::sqrt, v));
    } else if (kind == Inline::Exp) { // an overflow: 0
      Value *e = b_.CreateCall(rtExp_, {v}); // xbmath.h, not the system's exp(): the same result everywhere
      r = b_.CreateSelect(b_.CreateFCmpOEQ(e, ConstantFP::getInfinity(f64)), ConstantFP::get(f64, 0.0), e);
    } else { // a negative number: minus infinity, as Log( 0 )
      r = b_.CreateSelect(negative, ConstantFP::getInfinity(f64, true), b_.CreateCall(rtLog_, {v}));
    }
    storeDouble(d, r, setDecimals());
    break;
  }
  case Inline::Mod: { // dBase's modulus of two numbers, a base other than 0: fmod, moved to the base's sign
    BasicBlock *check = newBlock("mod.check"), *fast = newBlock("mod");
    Value *ta = argType(0), *tb = argType(1);
    branchLikely(b_.CreateAnd(isNumberType(ta), isNumberType(tb)), check, slow);
    b_.SetInsertPoint(check);
    Type *f64 = b_.getDoubleTy();
    Value *n = numberAsDouble(arg(0), ta), *base = numberAsDouble(arg(1), tb);
    branchLikely(b_.CreateFCmpUNE(base, ConstantFP::get(f64, 0.0)), fast, slow);
    b_.SetInsertPoint(fast);
    Value *r = doubleRemainder(n, base);
    Value *zero = ConstantFP::get(f64, 0.0);
    Value *otherSign = b_.CreateSelect(b_.CreateFCmpOGT(n, zero), b_.CreateFCmpOLT(base, zero),
                                       b_.CreateFCmpOGT(base, zero));
    Value *move = b_.CreateAnd(b_.CreateFCmpUNE(r, zero), otherSign);
    storeDouble(d, b_.CreateSelect(move, b_.CreateFAdd(r, base), r), setDecimals());
    break;
  }
  case Inline::AAdd: { // the element past the length, then the length (xb_array_append's local path); the value back
    BasicBlock *arr = newBlock("aadd.array"), *ofItems = newBlock("aadd.items.local");
    BasicBlock *ofCompact = newBlock("aadd.compact.local"), *items = newBlock("aadd.items");
    BasicBlock *compact = newBlock("aadd.compact"), *put = newBlock("aadd.put");
    branchLikely(isType(argType(0), XB_T_ARRAY), arr, slow);
    b_.SetInsertPoint(arr);
    Value *array = itemPointer(arg(0), "arr");
    uint8_t form = compactFormFor(i.operand(1));
    branchOnForm(objectState(array), form, ofItems, ofCompact, slow);
    auto room = [&](BasicBlock *to) { // read past the test: a shared array's length is the runtime's to read
      Value *len = arrayLength(array);
      Value *cap = loadFrom(intPtrTy_, b_.CreateStructGEP(arrayTy_, array, ArrayCap), Mem::ArrayHeader, "cap");
      branchLikely(b_.CreateICmpULT(len, b_.CreateZExtOrTrunc(cap, i64_)), to, slow);
      return len;
    };
    auto grow = [&](Value *len) {
      Value *next = b_.CreateAdd(len, ConstantInt::get(i64_, 1), "len.next");
      tag(b_.CreateStore(b_.CreateZExtOrTrunc(next, intPtrTy_), b_.CreateStructGEP(arrayTy_, array, ArrayLen)),
          Mem::ArrayHeader);
    };
    b_.SetInsertPoint(ofItems);
    Value *len = room(items);
    b_.SetInsertPoint(items);
    copyItem(arrayElement(array, len), arg(1));
    grow(len);
    elementBarrier(i.operand(1), arg(1), array, len);
    if (!i.users().empty()) copyItem(d, arg(1)); // mostly a statement: the value back only when it is read
    b_.CreateBr(join);
    b_.SetInsertPoint(ofCompact);
    len = room(compact);
    b_.SetInsertPoint(compact);
    storeCompact(form, arg(1), array, len, put, slow);
    grow(len);
    if (!i.users().empty()) copyItem(d, arg(1));
    break;
  }
  case Inline::None: break;
  }
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  Value *argv = operandGroup(i);
  setNil(d);
  b_.CreateCall(xbFuncTy_, externFunction(i.callee), {fnCtx_, d, ConstantInt::get(i32_, i.operands().size()), argv});
  checkPending(unwind_);
  if (asc) {
    Value *ascArgv = operandGroup(*asc);
    setNil(ascDest);
    b_.CreateCall(xbFuncTy_, externFunction(asc->callee), {fnCtx_, ascDest, ConstantInt::get(i32_, 1), ascArgv});
    checkPending(unwind_);
  }
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
  return true;
}

} // namespace xb
