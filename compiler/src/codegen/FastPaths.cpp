// Inline fast paths of operators, of element access and of the bit
// functions: the number cases of xb_op_add, xb_op_sub, xb_op_mul, xb_op_div,
// xb_op_mod, xb_op_neg, the bit operators, the comparisons (with NIL too) and xb_for_test
// (core/ops.c), xb_op_index and xb_op_index_set (types/array.c) and
// xb_bit_apply, done in place; every other case, an integer overflow and an
// index out of bounds included, calls the runtime, which raises the errors.
#include "codegen/CodeGen.h"
#include "codegen/Branches.h"
#include "codegen/LoopSplit.h"

#include "common/BitFunctions.h"
#include "opt/Fold.h"

#include "xbrt.h" // constants only (type tags)

#include <llvm/IR/Constants.h>
#include <llvm/IR/Intrinsics.h>
#include <llvm/IR/MDBuilder.h>

using namespace llvm;

namespace xb {

Value *CodeGen::isInt(Value *item) { return isIntType(itemType(item)); }

Value *CodeGen::isIntType(Value *type) { return b_.CreateICmpEQ(type, ConstantInt::get(i32_, XB_T_INT)); }

// The pointer an item of a heap type holds (a string, an array, a cell, ...).
Value *CodeGen::itemPointer(Value *item, const char *name) {
  return loadFrom(ptrTy_, b_.CreateStructGEP(itemTy_, item, FValue), itemMemory(item), name);
}

// An array's length, as an i64.
Value *CodeGen::arrayLength(Value *array) {
  return b_.CreateZExtOrTrunc(loadFrom(intPtrTy_, b_.CreateStructGEP(arrayTy_, array, ArrayLen), Mem::ArrayHeader),
                              i64_);
}

// An array's storage: read where its element's bounds test reads its length (inlineIndex), else here.
Value *CodeGen::arrayData(Value *array) {
  if (auto it = arrayData_.find(array); it != arrayData_.end()) return it->second;
  return loadFrom(ptrTy_, b_.CreateStructGEP(arrayTy_, array, ArrayData), Mem::ArrayHeader, "data");
}

// The address of 0-based element `pos0` of an array of items (XB_ELEMS_ITEMS, within its length).
Value *CodeGen::arrayElement(Value *array, Value *pos0) {
  return heapItem(b_.CreateInBoundsGEP(itemTy_, arrayData(array), b_.CreateZExtOrTrunc(pos0, intPtrTy_), "elem"));
}

// The address of 0-based element `pos0` of an array of a compact form, whose elements are of type `ty`. Its accesses
// are tagged as heap items: the storage is the one items take when the array turns.
Value *CodeGen::compactElement(Value *array, Type *ty, Value *pos0) {
  return b_.CreateInBoundsGEP(ty, arrayData(array), b_.CreateZExtOrTrunc(pos0, intPtrTy_), "elem");
}

Value *CodeGen::intValue(Value *item) {
  if (auto w = wordsAt_.find(item); w != wordsAt_.end()) return w->second.payload;
  return loadFrom(i64_, b_.CreateStructGEP(itemTy_, item, FValue), itemMemory(item), "int");
}

// A computed integer: no display width or decimals of its own (they come
// from the value when it is shown), as xb_set_int makes it.
void CodeGen::storeInt(Value *dst, Value *v) { storeTagged(dst, XB_T_INT, v); }

// A double with `dec` decimals (i16) and no width of its own, as
// xb_set_double makes it.
void CodeGen::storeDouble(Value *dst, Value *v, Value *dec) {
  Value *header =
      b_.CreateOr(headerWord(XB_T_DOUBLE, 0, 0), b_.CreateShl(b_.CreateZExt(dec, i64_), headerShift(FDec)));
  storeWords(dst, header, payloadWord(v));
}

// Branches to `fast` when `cond` holds (likely), else to `slow`. The edge to
// `slow` is cold: splitColdLoopPaths moves it out of loops. Edges to runtime
// calls are weighted so; a choice between two inline paths is a plain branch
// unless one of them is rare.
void CodeGen::branchLikely(Value *cond, BasicBlock *fast, BasicBlock *slow) {
  MDBuilder md(ctx_);
  b_.CreateCondBr(cond, fast, slow, md.createLikelyBranchWeights());
}

// A signed integer comparison as an LLVM predicate (in the order of IntPred).
CmpInst::Predicate CodeGen::llvmPredicate(xir::IntPred p) {
  static const CmpInst::Predicate preds[] = {CmpInst::ICMP_EQ,  CmpInst::ICMP_NE,  CmpInst::ICMP_SLT,
                                             CmpInst::ICMP_SLE, CmpInst::ICMP_SGT, CmpInst::ICMP_SGE};
  return preds[(int)p];
}

// The comparisons that have an integer fast path, as integer predicates.
static bool intPredicate(BinOp op, xir::IntPred &pred) {
  switch (op) {
  case BinOp::Eq: case BinOp::ExactEq: pred = xir::IntPred::Eq; return true;
  case BinOp::NotEq: pred = xir::IntPred::Ne; return true;
  case BinOp::Lt: pred = xir::IntPred::Lt; return true;
  case BinOp::Le: pred = xir::IntPred::Le; return true;
  case BinOp::Gt: pred = xir::IntPred::Gt; return true;
  case BinOp::Ge: pred = xir::IntPred::Ge; return true;
  default: return false;
  }
}

static Intrinsic::ID overflowIntrinsic(BinOp op) {
  switch (op) {
  case BinOp::Add: return Intrinsic::sadd_with_overflow;
  case BinOp::Sub: return Intrinsic::ssub_with_overflow;
  case BinOp::Mul: return Intrinsic::smul_with_overflow;
  default: return Intrinsic::not_intrinsic;
  }
}

// The comparisons and element reads of a block whose only use is the truth test right after them: the test takes the
// comparison's boolean, or the logical a compact element holds, without the logical item in between (its slot is
// written on the other paths only). Found once per block, before its instructions are lowered.
void CodeGen::findFusedComparisons(const xir::BasicBlock &b) {
  fusedComparisons_.clear();
  for (size_t k = 0; k + 1 < b.insts.size(); ++k) {
    const xir::Instruction &i = *b.insts[k], &next = *b.insts[k + 1];
    xir::IntPred pred;
    bool fusable = (i.op == xir::Op::Binary && intPredicate(i.binop, pred)) || i.op == xir::Op::Index;
    if (fusable && i.hasOneUse() && i.users().front() == &next && next.op == xir::Op::Truth)
      fusedComparisons_.insert(&i);
  }
}

Value *CodeGen::isNumberType(Value *type) {
  return b_.CreateOr(b_.CreateICmpEQ(type, ConstantInt::get(i32_, XB_T_INT)),
                     b_.CreateICmpEQ(type, ConstantInt::get(i32_, XB_T_DOUBLE)));
}

// A number item that converts to a double exactly: a double, or an integer
// of at most 2^53 in magnitude. Larger integers go to the runtime, which
// converts them, so that the result does not depend on how a target keeps
// doubles in its registers.
Value *CodeGen::exactAsDouble(Value *item, Value *type) {
  Value *small = b_.CreateICmpULE(b_.CreateAdd(intValue(item), ConstantInt::get(i64_, 1ull << XB_DBL_EXACT_BITS)),
                                  ConstantInt::get(i64_, 1ull << (XB_DBL_EXACT_BITS + 1)));
  return b_.CreateOr(b_.CreateICmpNE(type, ConstantInt::get(i32_, XB_T_INT)), small);
}

Value *CodeGen::bothInts(Value *ta, Value *tb) { return b_.CreateAnd(isIntType(ta), isIntType(tb)); }

// Two numbers that convert to doubles exactly (the operands of the double
// paths), of types `ta` and `tb`.
Value *CodeGen::exactNumbers(Value *a, Value *ta, Value *b, Value *tb) {
  return b_.CreateAnd(b_.CreateAnd(isNumberType(ta), isNumberType(tb)),
                      b_.CreateAnd(exactAsDouble(a, ta), exactAsDouble(b, tb)));
}

// The decimals of a number item of type `type` (an integer has none).
Value *CodeGen::numberDec(Value *item, Value *type) {
  Value *dec = b_.CreateTrunc(b_.CreateLShr(loadHeader(item), headerShift(FDec)), i16_, "dec");
  return b_.CreateSelect(b_.CreateICmpEQ(type, ConstantInt::get(i32_, XB_T_DOUBLE)), dec, b_.getInt16(0));
}

// The header of `+` or `-` (`*` with `product`) of two doubles of headers `ha`, `hb`: no width, the larger decimals
// (the sum for `*`, wrapping at 16 bits as the runtime's does), computed on the header words as they are, not on the
// decimals taken out and put back (a double's header read from an element goes straight into the result's). Both type
// fields are the double's and the widths are cleared, so the larger word holds the larger decimals, and the sum of the
// words less one type field holds their sum; where the decimals are the word's top field (little-endian targets), the
// larger of the words as they are holds the larger decimals too, and the sum's carry leaves the word, else it goes into
// the cleared width.
Value *CodeGen::doublesHeader(bool product, Value *ha, Value *hb) {
  Value *keep = ConstantInt::get(i64_, ~((uint64_t)0xFFFF << headerShift(FWidth)));
  bool decTop = headerShift(FDec) + 16 == 64;
  if (!product && decTop) return b_.CreateAnd(b_.CreateBinaryIntrinsic(Intrinsic::umax, ha, hb), keep);
  ha = b_.CreateAnd(ha, keep);
  hb = b_.CreateAnd(hb, keep);
  if (!product) return b_.CreateBinaryIntrinsic(Intrinsic::umax, ha, hb);
  Value *sum = b_.CreateSub(b_.CreateAdd(ha, hb), headerWord(XB_T_DOUBLE, 0, 0));
  return decTop ? sum : b_.CreateAnd(sum, keep);
}

// A number item of type `type` (an integer or a double) as a double: an integer's value converted, a double's bits as
// they are. Where `type` is known only at run time, through the marker that keeps an integer's bits from being
// computed on as a double where LLVM moves the operation (SpeculatedDoubles.h); it takes the header word shifted to its
// type, not the type: under the branch that tests the type LLVM replaces the type by the constant it was tested equal
// to, which the marker would then carry wherever it moves.
Value *CodeGen::numberAsDouble(Value *item, Value *type) {
  Value *bits = intValue(item);
  if (auto *known = dyn_cast<ConstantInt>(type))
    return known->getZExtValue() == XB_T_INT ? b_.CreateSIToFP(bits, b_.getDoubleTy())
                                             : b_.CreateBitCast(bits, b_.getDoubleTy());
  return b_.CreateCall(doubleMarker_, {bits, b_.CreateLShr(loadHeader(item), headerShift(FType))});
}

// A comparison of two numbers that are not both integers, as xb_compare and
// xb_order_is make it: IEEE 754's, every comparison with NaN false but `!=`.
static Value *doubleCompare(IRBuilderBase &b, xir::IntPred pred, Value *x, Value *y) {
  switch (pred) {
  case xir::IntPred::Eq: return b.CreateFCmpOEQ(x, y);
  case xir::IntPred::Ne: return b.CreateFCmpUNE(x, y);
  case xir::IntPred::Lt: return b.CreateFCmpOLT(x, y);
  case xir::IntPred::Le: return b.CreateFCmpOLE(x, y);
  case xir::IntPred::Gt: return b.CreateFCmpOGT(x, y);
  case xir::IntPred::Ge: return b.CreateFCmpOGE(x, y);
  }
  return nullptr;
}

// A step of a chain of `+` (join-strings): inline, the pending mark while its pieces are strings (their types tested,
// unless known); else, and for the chain's last step, xb_op_join with the pieces' addresses (their homes: frame slots
// the collector updates, constants, a variable's item), in one array of the function (joinPieces), filled before
// each call.
void CodeGen::emitJoin(const xir::Instruction &i) {
  const auto &ops = i.operands();
  bool end = i.op == xir::Op::JoinEnd, first = ops.size() == 2;
  size_t from = first ? 0 : 1;
  auto n = static_cast<uint32_t>(ops.size() - from);
  Value *d = dest(i);
  Constant *mark = headerWord(XB_T_NIL, XB_JOIN_PENDING, 0);
  BasicBlock *done = nullptr;
  if (!end) {
    auto isString = [&](const xir::Value *v) -> Value * {
      if (plan_->types().of(v) == xir::typeBit(XB_T_STRING)) return b_.getTrue();
      return b_.CreateICmpEQ(typeOf(v, addr(v)), ConstantInt::get(i32_, XB_T_STRING));
    };
    Value *pending = first ? isString(ops[0]) : b_.CreateICmpEQ(loadHeader(addr(ops[0])), mark);
    BasicBlock *fast = newBlock("join.pending"), *slow = newBlock("join.slow");
    done = newBlock("join.done");
    branchLikely(b_.CreateAnd(pending, isString(ops.back())), fast, slow);
    b_.SetInsertPoint(fast);
    storeWords(d, mark, ConstantInt::get(i64_, 0));
    b_.CreateBr(done);
    b_.SetInsertPoint(slow);
  }
  if (!joinPieces_) {
    IRBuilder<> entry(&fn_->getEntryBlock(), fn_->getEntryBlock().begin());
    joinPieces_ = entry.CreateAlloca(ptrTy_, ConstantInt::get(i32_, xir::kMaxJoinPieces), "join.pieces");
  }
  Value *list = joinPieces_;
  for (uint32_t k = 0; k < n; ++k)
    b_.CreateStore(callArg(addr(ops[from + k]), k + 2), b_.CreateConstInBoundsGEP1_32(ptrTy_, list, k));
  Value *prev = first ? static_cast<Value *>(ConstantPointerNull::get(ptrTy_)) : callArg(addr(ops[0]), 1);
  CallResult r = callResult(d, 0);
  b_.CreateCall(rtJoin_, {fnCtx_, r.arg, prev, ConstantInt::get(i32_, n), list, ConstantInt::get(i32_, end)});
  callDone(r);
  checkPending(unwind_);
  if (done) {
    b_.CreateBr(done);
    b_.SetInsertPoint(done);
  }
}

// +, -, * and the comparisons: two integers (no overflow) and two numbers of
// which one is a double are done here, with xb_op_add's, xb_op_sub's,
// xb_op_mul's and xb_compare's rules; everything else calls the operator.
void CodeGen::emitBinary(const xir::Instruction &i) {
  if (fusedDivision(i)) return; // with the Int() of its quotient
  if (const xb_bit_function *f = bitOperator(i.binop)) {
    emitBitOperator(i, *f);
    return;
  }
  Value *a = addr(i.operand(0));
  Value *bv = addr(i.operand(1));
  Value *d = dest(i);
  xir::IntPred pred;
  Intrinsic::ID arith = overflowIntrinsic(i.binop);
  bool compare = intPredicate(i.binop, pred);
  if (i.binop == BinOp::Div || i.binop == BinOp::Mod) {
    emitDivMod(i, a, bv, d);
    return;
  }
  if (arith == Intrinsic::not_intrinsic && !compare) {
    callItemOp(binaryOp(i), d, {a, bv});
    checkPending(unwind_);
    return;
  }
  bool fused = fusedComparisons_.count(&i) != 0;
  // The paths the operands' types allow (what type inference knows of them): two integers, two doubles, a double
  // with an integer, two strings for an equality; the others are not emitted.
  xir::TypeSet typesA = plan_->types().of(i.operand(0)), typesB = plan_->types().of(i.operand(1));
  auto both = [&](xb_type x, xb_type y) { return (typesA & xir::typeBit(x)) && (typesB & xir::typeBit(y)); };
  bool mayInt = both(XB_T_INT, XB_T_INT);
  bool mayDouble = both(XB_T_DOUBLE, XB_T_DOUBLE);
  bool mayMixed = both(XB_T_INT, XB_T_DOUBLE) || both(XB_T_DOUBLE, XB_T_INT);
  bool equality = i.binop == BinOp::Eq || i.binop == BinOp::ExactEq || i.binop == BinOp::NotEq;
  bool mayStrings = equality && both(XB_T_STRING, XB_T_STRING);
  BasicBlock *intBB = mayInt ? newBlock("int") : nullptr;
  BasicBlock *dblBB = mayDouble ? newBlock("double") : nullptr;
  BasicBlock *numBB = mayMixed ? newBlock("num") : nullptr;
  BasicBlock *slow = newBlock("op"), *join = newBlock("join");
  Value *ta = typeOf(i.operand(0), a);
  Value *tb = typeOf(i.operand(1), bv);
  if (mayInt) { // both paths are fast: neither is cold
    BasicBlock *notInt = newBlock("not.int");
    b_.CreateCondBr(bothInts(ta, tb), intBB, notInt);
    b_.SetInsertPoint(notInt);
  }
  Value *isDouble = ConstantInt::get(i32_, XB_T_DOUBLE);
  if (mayDouble) {
    // Operands read from memory or computed that may be two integers and may be two doubles are rarely one of each:
    // the path of an integer with a double is then cold (a loop's generic copy ends such an iteration, LoopSplit.h),
    // which keeps its conversions and bounds out of the fast loop. It stays as fast where it is the only way to a
    // double, where strings may come, for a block parameter (a value carried around a loop changes from an integer
    // to a double once: s := 0, then s := s + x of doubles; every entry of the loop would leave it), and for a call's
    // result (its loop makes the call: no fast loop to keep, only code to add).
    BasicBlock *mixed = newBlock("mixed");
    Value *doubles = b_.CreateAnd(b_.CreateICmpEQ(ta, isDouble), b_.CreateICmpEQ(tb, isDouble));
    auto flowing = [](const xir::Value *v) {
      const auto *made =
          v->kind() == xir::Value::Kind::Instruction ? static_cast<const xir::Instruction *>(v) : nullptr;
      return xir::asParam(v) || (made && xir::makesCall(*made));
    };
    if (mayInt && !mayStrings && !flowing(i.operand(0)) && !flowing(i.operand(1))) branchLikely(doubles, dblBB, mixed);
    else b_.CreateCondBr(doubles, dblBB, mixed);
    b_.SetInsertPoint(mixed);
  }
  // Both operands are read before `d`, which may be one of them, is written.
  std::vector<std::pair<Value *, BasicBlock *>> bools; // the comparison's result on each fast path
  if (mayStrings) { // two one-character strings (ValType( x ) == "C"): their bytes, for = and == alike
    // A FOR EACH variable's byte of its string and a one-character literal: the byte (elementByte).
    for (unsigned k = 0; k < 2; ++k) {
      const auto *lit = xir::asConstant(i.operand(1 - k));
      if (!lit || lit->lit != xir::Constant::Lit::String || lit->str.size() != 1) continue;
      BasicBlock *item = newBlock("str1.item");
      if (Value *byte = elementByte(i, i.operand(k), item)) {
        Value *same = b_.CreateICmpEQ(byte, ConstantInt::get(i64_, static_cast<unsigned char>(lit->str[0])));
        Value *r = i.binop == BinOp::NotEq ? b_.CreateNot(same) : same;
        if (!fused) storeLogical(d, r);
        bools.push_back({r, b_.GetInsertBlock()});
        b_.CreateBr(join);
      } else {
        b_.CreateBr(item);
      }
      b_.SetInsertPoint(item);
      break;
    }
    BasicBlock *strBB = newBlock("str1"), *notStr = newBlock("not.str1");
    Value *isStr = ConstantInt::get(i32_, XB_T_STRING);
    BasicBlock *strings = newBlock("strings");
    b_.CreateCondBr(b_.CreateAnd(b_.CreateICmpEQ(ta, isStr), b_.CreateICmpEQ(tb, isStr)), strings, notStr);
    b_.SetInsertPoint(strings);
    Value *sa = itemPointer(a, "sa"), *sb = itemPointer(bv, "sb");
    Value *one = ConstantInt::get(i64_, 1);
    b_.CreateCondBr(b_.CreateAnd(b_.CreateICmpEQ(strLength(sa), one), b_.CreateICmpEQ(strLength(sb), one)), strBB,
                    slow);
    b_.SetInsertPoint(strBB);
    Value *zero = ConstantInt::get(i64_, 0);
    Value *same = b_.CreateICmpEQ(strByte(sa, zero, false), strByte(sb, zero, false)); // one byte: never views
    Value *r = i.binop == BinOp::NotEq ? b_.CreateNot(same) : same;
    if (!fused) storeLogical(d, r);
    bools.push_back({r, b_.GetInsertBlock()});
    b_.CreateBr(join);
    b_.SetInsertPoint(notStr);
  }
  if (mayMixed) branchLikely(exactNumbers(a, ta, bv, tb), numBB, slow); // an integer with a double: when exact
  else b_.CreateBr(slow);
  if (mayInt) {
    b_.SetInsertPoint(intBB);
    Value *x = intValue(a), *y = intValue(bv);
    if (compare) {
      Value *r = b_.CreateICmp(llvmPredicate(pred), x, y);
      if (!fused) storeLogical(d, r);
      bools.push_back({r, b_.GetInsertBlock()});
    } else {
      Value *r = b_.CreateBinaryIntrinsic(arith, x, y);
      BasicBlock *done = newBlock("int.done");
      MDBuilder md(ctx_);
      b_.CreateCondBr(b_.CreateExtractValue(r, 1), slow, done, md.createUnlikelyBranchWeights()); // overflow
      b_.SetInsertPoint(done);
      storeInt(d, b_.CreateExtractValue(r, 0));
    }
    b_.CreateBr(join);
  }

  auto arithmetic = [&](Value *fx, Value *fy) {
    return i.binop == BinOp::Add   ? b_.CreateFAdd(fx, fy)
           : i.binop == BinOp::Sub ? b_.CreateFSub(fx, fy)
                                   : b_.CreateFMul(fx, fy);
  };
  // The operation on two numbers as doubles `fx`, `fy` with decimals `da`, `db`.
  auto doubles = [&](Value *fx, Value *fy, Value *da, Value *db) {
    if (compare) {
      Value *r = doubleCompare(b_, pred, fx, fy);
      if (!fused) storeLogical(d, r);
      bools.push_back({r, b_.GetInsertBlock()});
    } else {
      Value *dec = i.binop == BinOp::Mul ? b_.CreateAdd(da, db) // wraps at 16 bits, as the runtime's does
                                         : b_.CreateSelect(b_.CreateICmpUGT(da, db), da, db);
      storeDouble(d, arithmetic(fx, fy), dec);
    }
    b_.CreateBr(join);
  };
  if (mayDouble) { // two doubles, the usual case of the double paths: their bits and decimals as they are
    b_.SetInsertPoint(dblBB);
    if (compare) {
      doubles(numberAsDouble(a, ta), numberAsDouble(bv, tb), numberDec(a, isDouble), numberDec(bv, isDouble));
    } else {
      Value *r = arithmetic(numberAsDouble(a, ta), numberAsDouble(bv, tb));
      storeWords(d, doublesHeader(i.binop == BinOp::Mul, loadHeader(a), loadHeader(bv)), payloadWord(r));
      b_.CreateBr(join);
    }
  }
  if (mayMixed) {
    b_.SetInsertPoint(numBB);
    doubles(numberAsDouble(a, ta), numberAsDouble(bv, tb), numberDec(a, ta), numberDec(bv, tb));
  }

  b_.SetInsertPoint(slow);
  if (equality && (typesA == xir::typeBit(XB_T_NIL) || typesB == xir::typeBit(XB_T_NIL))) {
    // =, == or != with NIL (x == NIL, x != NIL: an operand surely NIL; one that may be NIL among other types is left to
    // the call, whose path stays a call where loops keep it cold) and the left one no object (whose class may define
    // the operator): the rule of constants (compareNil, xb_fold_nil), as the runtime has it, without the call.
    BasicBlock *nil = newBlock("nil"), *call = newBlock("op");
    Value *aNil = b_.CreateICmpEQ(ta, ConstantInt::get(i32_, XB_T_NIL));
    Value *bNil = b_.CreateICmpEQ(tb, ConstantInt::get(i32_, XB_T_NIL));
    Value *notObject = b_.CreateICmpNE(ta, ConstantInt::get(i32_, XB_T_OBJECT));
    b_.CreateCondBr(b_.CreateAnd(b_.CreateOr(aNil, bNil), notObject), nil, call);
    b_.SetInsertPoint(nil);
    auto result = [&](bool x, bool y) { return b_.getInt1(compareNil(i.binop, x, y).value_or(false)); };
    Value *r = b_.CreateSelect(aNil, b_.CreateSelect(bNil, result(true, true), result(true, false)),
                               result(false, true));
    if (!fused) storeLogical(d, r);
    bools.push_back({r, b_.GetInsertBlock()});
    b_.CreateBr(join);
    b_.SetInsertPoint(call);
  }
  if (i.byOne) callItemOp(i.binop == BinOp::Add ? rtInc_ : rtDec_, d, {a}); // ++ or --: their own error
  else callItemOp(binaryOp(i), d, {a, bv});
  if (!plan_->types().cannotFail(i)) checkPending(unwind_); // else no request can come of it (an overflow's double)
  if (fused) { // a logical, unless an error's handler substituted something else
    Value *r = testTruth(d, unwind_, itemType(d), i.users().front()->index != 0);
    bools.push_back({r, b_.GetInsertBlock()});
  }
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
  if (fused) {
    PHINode *phi = b_.CreatePHI(b_.getInt1Ty(), (unsigned)bools.size(), "cmp");
    for (auto &[v, from] : bools) phi->addIncoming(v, from);
    fusedTruth_[i.users().front()] = phi;
  }
}

// .NOT. of a logical inline; any other value (an object whose class may overload it, an error) through the runtime.
void CodeGen::emitNot(const xir::Instruction &i) {
  Value *a = addr(i.operand(0));
  Value *d = dest(i);
  BasicBlock *logical = newBlock("not.logical"), *slow = newBlock("op"), *join = newBlock("join");
  branchLikely(b_.CreateICmpEQ(typeOf(i.operand(0), a), ConstantInt::get(i32_, XB_T_LOGICAL)), logical, slow);
  b_.SetInsertPoint(logical);
  storeLogical(d, b_.CreateNot(logicalValue(a)));
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  callItemOp(rtNot_, d, {a});
  if (!plan_->types().cannotFail(i)) checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// Unary minus: an integer other than INT64_MIN, and a double (keeping its
// decimals), are negated in place, as xb_op_neg does; anything else calls it
// (an object's class may overload it).
void CodeGen::emitNeg(const xir::Instruction &i) {
  Value *a = addr(i.operand(0));
  Value *d = dest(i);
  Value *ta = typeOf(i.operand(0), a);
  BasicBlock *intBB = newBlock("int"), *intDone = newBlock("int.done"), *notInt = newBlock("not.int");
  BasicBlock *dblBB = newBlock("dbl"), *slow = newBlock("op"), *join = newBlock("join");
  b_.CreateCondBr(b_.CreateICmpEQ(ta, ConstantInt::get(i32_, XB_T_INT)), intBB, notInt);
  b_.SetInsertPoint(intBB);
  Value *r = b_.CreateBinaryIntrinsic(Intrinsic::ssub_with_overflow, ConstantInt::get(i64_, 0), intValue(a));
  MDBuilder md(ctx_);
  b_.CreateCondBr(b_.CreateExtractValue(r, 1), slow, intDone, md.createUnlikelyBranchWeights()); // INT64_MIN
  b_.SetInsertPoint(intDone);
  storeInt(d, b_.CreateExtractValue(r, 0));
  b_.CreateBr(join);
  b_.SetInsertPoint(notInt);
  branchLikely(b_.CreateICmpEQ(ta, ConstantInt::get(i32_, XB_T_DOUBLE)), dblBB, slow);
  b_.SetInsertPoint(dblBB);
  Value *dec = numberDec(a, ta); // read before `d`, which may be `a`, is written
  storeDouble(d, b_.CreateFNeg(numberAsDouble(a, ta)), dec);
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  callItemOp(rtNeg_, d, {a});
  if (!plan_->types().cannotFail(i)) checkPending(unwind_); // -INT64_MIN: a double
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// A number item of type `type` as an integer, as the runtime takes it
// (xb_dbl_to_i64): llvm.fptosi.sat truncates, saturates and gives 0 for NaN.
Value *CodeGen::numberAsInteger(Value *item, Value *type) {
  Value *bits = intValue(item);
  Value *fromDouble = b_.CreateIntrinsic(Intrinsic::fptosi_sat, {i64_, b_.getDoubleTy()}, {numberAsDouble(item, type)});
  return b_.CreateSelect(b_.CreateICmpEQ(type, ConstantInt::get(i32_, XB_T_INT)), bits, fromDouble);
}

// xb_bit_apply's operation on machine integers (`y` unused by XB_BIT_NOT).
Value *CodeGen::bitApply(xb_bit_op op, Value *x, Value *y) {
  auto shift = [&](Instruction::BinaryOps kind, Value *outOfRange) { // a count outside 0..63 shifts every bit out
    Value *inRange = b_.CreateICmpULT(y, ConstantInt::get(i64_, 64));
    Value *count = b_.CreateAnd(y, ConstantInt::get(i64_, 63));
    return b_.CreateSelect(inRange, b_.CreateBinOp(kind, x, count), outOfRange);
  };
  switch (op) {
  case XB_BIT_AND: return b_.CreateAnd(x, y);
  case XB_BIT_OR: return b_.CreateOr(x, y);
  case XB_BIT_XOR: return b_.CreateXor(x, y);
  case XB_BIT_NOR: return b_.CreateNot(b_.CreateOr(x, y));
  case XB_BIT_NOT: return b_.CreateNot(x);
  case XB_BIT_SHL: return shift(Instruction::Shl, ConstantInt::get(i64_, 0));
  case XB_BIT_SHR: return shift(Instruction::LShr, ConstantInt::get(i64_, 0));
  case XB_BIT_SAR: return shift(Instruction::AShr, b_.CreateAShr(x, 63));
  }
  return nullptr;
}

// Bit operation `op` on the items `x` and `y` (null for one operand), of
// types `tx` and `ty`, into `d`: numbers are the machine operation, in place;
// for anything else `slow` emits the runtime call, which raises the error.
void CodeGen::emitBitOp(xb_bit_op op, Value *x, Value *tx, Value *y, Value *ty, Value *d,
                        function_ref<void()> slow) {
  Value *ints = y ? bothInts(tx, ty) : isIntType(tx);
  Value *numbers = y ? b_.CreateAnd(isNumberType(tx), isNumberType(ty)) : isNumberType(tx);
  BasicBlock *intBB = newBlock("bits.int"), *notInt = newBlock("bits.not_int"), *numBB = newBlock("bits.num");
  BasicBlock *other = newBlock("bits.other"), *join = newBlock("join");
  // Integers, the usual operands, take two instructions; a double is converted on a path of its own.
  branchLikely(ints, intBB, notInt);
  b_.SetInsertPoint(intBB);
  Value *ix = intValue(x); // both operands are read before `d`, which may be one of them, is written
  storeInt(d, bitApply(op, ix, y ? intValue(y) : nullptr));
  b_.CreateBr(join);
  b_.SetInsertPoint(notInt);
  branchLikely(numbers, numBB, other);
  b_.SetInsertPoint(numBB);
  Value *nx = numberAsInteger(x, tx);
  Value *ny = y ? numberAsInteger(y, ty) : nullptr;
  storeInt(d, bitApply(op, nx, ny));
  b_.CreateBr(join);
  b_.SetInsertPoint(other);
  slow();
  checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// A bit operator (& | ^^ << >> ~); anything but numbers calls the operator.
void CodeGen::emitBitOperator(const xir::Instruction &i, const xb_bit_function &f) {
  bool binary = f.arity > 1;
  Value *a = addr(i.operand(0));
  Value *bv = binary ? addr(i.operand(1)) : nullptr;
  Value *d = dest(i);
  emitBitOp(f.op, a, typeOf(i.operand(0), a), bv, binary ? typeOf(i.operand(1), bv) : nullptr, d, [&] {
    if (binary) callItemOp(binaryOp(i), d, {a, bv});
    else callItemOp(rtBitNot_, d, {a});
  });
}

// A call to one of xbase's bit functions (xb_bit_function in xbrt.h): number
// arguments are the machine operation; others call the runtime function.
// Returns false for any other call.
bool CodeGen::emitBitCall(const xir::Instruction &i) {
  if (i.callee.function || !i.callee.native || i.hasRest()) return false;
  const xb_bit_function *f = findBitFunction(i.callee.name);
  if (!f || i.operands().size() != f->arity) return false;
  Value *d = dest(i);
  bool binary = f->arity > 1;
  Value *x = addr(i.operand(0)); // read in place: the argument group is built only for the call
  Value *y = binary ? addr(i.operand(1)) : nullptr;
  emitBitOp(f->op, x, typeOf(i.operand(0), x), y, binary ? typeOf(i.operand(1), y) : nullptr, d, [&] {
    Value *argv = operandGroup(i);
    setNil(d);
    b_.CreateCall(xbFuncTy_, externFunction(i.callee), {fnCtx_, d, ConstantInt::get(i32_, f->arity), argv});
  });
  return true;
}

// A send whose inline cache holds the class of the object it goes to performs the member in place, as the runtime
// does on that hit (xb_op_send_from; perform in types/class.c): an object sent to as itself (type XB_T_OBJECT, width
// 0: no cast), the ways compared newest first and the one found read under the cache's sequence lock (an odd or
// changed version, a class none holds: the runtime). An instance variable read (XB_SEND_GET) or written
// (XB_SEND_SET, with one argument) of a local object is copied in place, a write followed by the barrier; a method is
// called, unless an AWAIT fused the send (the runtime then tells the method to the AWAIT: xb_fuse_target): through
// its function (XB_SEND_METHOD), or its direct entry (XB_SEND_DIRECT, XB_SEND_DIRECT_WORDS: as many parameters as the
// send's arguments, which it tests for references itself) with the arguments' words, which ends a loan (`lent`) as
// the function would (takeLent). Anything else, and every miss, makes the call (`slowSend`), which fills the cache. A
// `dispatched` send is compact (sendCompact).
void CodeGen::sendInPlace(const xir::Instruction &i, Value *argv, Value *d, GlobalVariable *cache, bool lent,
                          const std::function<void()> &slowSend) {
  if (i.dispatched) { // the cache was made compact (Op::Send)
    sendCompact(i, argv, d, cache, slowSend);
    return;
  }
  bool fused = fusedSends_.count(&i) != 0;
  size_t argc = i.operands().size();
  BasicBlock *object = newBlock("send.object"), *hit = newBlock("send.hit");
  BasicBlock *slow = newBlock("send.slow"), *join = newBlock("send.done");
  // A written value's words are read before the cache's acquiring loads, past which they could not be forwarded from
  // the stores that just made them (the copy would then wait for those stores to reach memory).
  Value *arg = argc == 2 ? b_.CreateConstInBoundsGEP1_32(itemTy_, argv, 1) : nullptr;
  Words value = arg ? loadWords(arg) : Words{nullptr, nullptr};

  branchLikely(objectAsItself(argv), object, slow);

  b_.SetInsertPoint(object);
  Value *obj = itemPointer(argv, "obj");
  Value *cls = b_.CreatePtrToInt(loadFrom(ptrTy_, b_.CreateStructGEP(objectTy_, obj, ObjectCls), Mem::ObjectHeader),
                                 intPtrTy_, "cls");
  auto word = [&](Value *k, AtomicOrdering order, const char *name) {
    auto *w = b_.CreateAlignedLoad(intPtrTy_, b_.CreateInBoundsGEP(intPtrTy_, cache, k), dl_.getABITypeAlign(intPtrTy_),
                                   name);
    w->setAtomic(order);
    return w;
  };
  auto at = [&](uint64_t k) { return ConstantInt::get(intPtrTy_, k); };
  Value *version = word(at(0), AtomicOrdering::Acquire, "version");
  Value *even = b_.CreateICmpEQ(b_.CreateAnd(version, at(1)), at(0));
  // Way `k` read whole, then the version again: whether the cache was even and unchanged meanwhile.
  auto readWay = [&](Value *k, Value *ways[3]) {
    ways[0] = word(b_.CreateAdd(k, at(XB_SEND_CACHE_KIND)), AtomicOrdering::Monotonic, "way.kind");
    ways[1] = word(b_.CreateAdd(k, at(XB_SEND_CACHE_SLOT)), AtomicOrdering::Monotonic, "way.slot");
    ways[2] = word(b_.CreateAdd(k, at(XB_SEND_CACHE_FN)), AtomicOrdering::Monotonic, "way.fn");
    b_.CreateFence(AtomicOrdering::Acquire);
    return b_.CreateAnd(even, b_.CreateICmpEQ(word(at(0), AtomicOrdering::Monotonic, "version"), version));
  };
  // The newest way here, its test one branch (a send that sees one class hits at once); the others out of line
  // (sendWay), the way found read then.
  Value *newest[3], *older[3];
  Value *newestCls = word(at(XB_SEND_CACHE_CLS), AtomicOrdering::Monotonic, "way.cls");
  Value *steady = readWay(at(0), newest);
  BasicBlock *fromNewest = b_.GetInsertBlock(), *others = newBlock("send.ways"), *olderWay = newBlock("send.way");
  CondBranch *newestHit = b_.CreateCondBr(b_.CreateAnd(b_.CreateICmpEQ(newestCls, cls), steady), hit, others,
                                          MDBuilder(ctx_).createLikelyBranchWeights());
  newestHit->setMetadata(kWarmEdge, MDNode::get(ctx_, {})); // a send that sees several classes takes the other side
  b_.SetInsertPoint(others);
  Value *index = b_.CreateCall(sendWay(), {cache, cls}, "way");
  b_.CreateCondBr(b_.CreateICmpULT(index, at(XB_SEND_CACHE_WAYS)), olderWay, slow);
  b_.SetInsertPoint(olderWay);
  Value *olderSteady = readWay(index, older);
  BasicBlock *fromOlder = b_.GetInsertBlock();
  b_.CreateCondBr(olderSteady, hit, slow);

  b_.SetInsertPoint(hit);
  Value *way[3];
  const char *names[3] = {"kind", "slot", "fn"};
  for (int f = 0; f < 3; ++f) {
    PHINode *phi = b_.CreatePHI(intPtrTy_, 2, names[f]);
    phi->addIncoming(newest[f], fromNewest);
    phi->addIncoming(older[f], fromOlder);
    way[f] = phi;
  }
  Value *kind = way[0], *slot = way[1], *fn = way[2];
  SwitchInst *sw = b_.CreateSwitch(kind, slow, 5);
  // Weighted: a variable, a few instructions, kept on the straight path; a method, a call already, laid out after; the
  // default (a member the runtime performs) is the cold call.
  std::vector<uint32_t> weights{1};
  auto when = [&](uint64_t k, const char *name) {
    BasicBlock *bb = newBlock(name);
    sw->addCase(cast<ConstantInt>(at(k)), bb);
    weights.push_back(k == XB_SEND_GET || k == XB_SEND_SET ? 1000 : 100);
    b_.SetInsertPoint(bb);
  };
  Value *state = nullptr;
  when(XB_SEND_GET, "send.get");
  copyObjectVariable(d, objectVariable(obj, slot, slow, state)); // arguments are ignored, as the runtime does
  b_.CreateBr(join);
  if (argc == 2 && !xir::isReference(i.operand(1))) { // a reference's value: the runtime's (xb_args_values)
    when(XB_SEND_SET, "send.set");
    Value *var = objectVariable(obj, slot, slow, state);
    storeObjectVariable(obj, var, state, i.operand(1), value);
    storeWords(d, value.header, value.payload);
    b_.CreateBr(join);
  }
  if (!fused) {
    when(XB_SEND_METHOD, "send.method");
    b_.CreateCall(xbFuncTy_, b_.CreateIntToPtr(fn, ptrTy_), {fnCtx_, d, ConstantInt::get(i32_, argc), argv});
    b_.CreateBr(join);
    for (bool words : {false, true}) { // its direct entry tests its parameters for references itself
      when(words ? XB_SEND_DIRECT_WORDS : XB_SEND_DIRECT, "send.direct");
      std::vector<Words> passed;
      for (uint32_t k = 0; k < argc; ++k) passed.push_back(loadWords(b_.CreateConstInBoundsGEP1_32(itemTy_, argv, k)));
      if (lent) { // the method alone holds what only they held, as its function's takeLent leaves them
        endLend();
        clearArgs(argv, uint32_t(argc));
      }
      callDirect(b_.CreateIntToPtr(fn, ptrTy_), words, d,
                 directArgs(false, words ? nullptr : d, innermostFrame(), nullptr, passed));
      b_.CreateBr(join);
    }
  }

  sw->setMetadata(LLVMContext::MD_prof, MDBuilder(ctx_).createBranchWeights(weights));

  b_.SetInsertPoint(slow);
  slowSend();
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The object's function that finds, among a send cache's ways past the newest, the first that holds class `cls`: its
// index, or XB_SEND_CACHE_WAYS (each way's class read alone, as sendInPlace reads the newest: its caller then reads the
// way and checks the cache's version).
Function *CodeGen::sendWay() {
  if (sendWay_) return sendWay_;
  sendWay_ = Function::Create(FunctionType::get(intPtrTy_, {ptrTy_, intPtrTy_}, false), GlobalValue::InternalLinkage,
                              "xb.send.way", mod_);
  sendWay_->addFnAttr(Attribute::NoInline);
  sendWay_->addFnAttr(Attribute::NoUnwind);
  IRBuilder<> b(BasicBlock::Create(ctx_, "entry", sendWay_));
  Value *cache = sendWay_->getArg(0), *cls = sendWay_->getArg(1);
  BasicBlock *none = BasicBlock::Create(ctx_, "none", sendWay_);
  for (uint64_t k = 1; k < XB_SEND_CACHE_WAYS; ++k) {
    auto *w = b.CreateAlignedLoad(intPtrTy_, b.CreateConstInBoundsGEP1_64(intPtrTy_, cache, XB_SEND_CACHE_CLS + k),
                                  dl_.getABITypeAlign(intPtrTy_), "way.cls");
    w->setAtomic(AtomicOrdering::Monotonic);
    BasicBlock *here = BasicBlock::Create(ctx_, "found", sendWay_);
    BasicBlock *next = k + 1 < XB_SEND_CACHE_WAYS ? BasicBlock::Create(ctx_, "way", sendWay_) : none;
    b.CreateCondBr(b.CreateICmpEQ(w, cls), here, next);
    b.SetInsertPoint(here);
    b.CreateRet(ConstantInt::get(intPtrTy_, k));
    b.SetInsertPoint(next);
  }
  b.CreateRet(ConstantInt::get(intPtrTy_, XB_SEND_CACHE_WAYS));
  return sendWay_;
}

// A compact send (xb_send_cache.flags, XB_SEND_COMPACT): the newest way alone, a method through its function. A send
// a version on its receiver's class left for the other classes (`dispatched`) is one: the code the full form adds
// would sit in the guarded loop it leaves, whose registers it changes (a few percent of the time measured).
void CodeGen::sendCompact(const xir::Instruction &i, Value *argv, Value *d, GlobalVariable *cache,
                          const std::function<void()> &slowSend) {
  bool fused = fusedSends_.count(&i) != 0;
  size_t argc = i.operands().size();
  BasicBlock *object = newBlock("send.object"), *hit = newBlock("send.hit"), *slow = newBlock("send.slow");
  BasicBlock *join = newBlock("send.done");
  // A written value's words are read before the cache's acquiring loads, past which they could not be forwarded from
  // the stores that just made them (the copy would then wait for those stores to reach memory).
  Value *arg = argc == 2 ? b_.CreateConstInBoundsGEP1_32(itemTy_, argv, 1) : nullptr;
  Words value = arg ? loadWords(arg) : Words{nullptr, nullptr};

  branchLikely(objectAsItself(argv), object, slow);

  b_.SetInsertPoint(object);
  Value *obj = itemPointer(argv, "obj");
  Value *cls = b_.CreatePtrToInt(loadFrom(ptrTy_, b_.CreateStructGEP(objectTy_, obj, ObjectCls), Mem::ObjectHeader),
                                 intPtrTy_, "cls");
  auto word = [&](unsigned k, AtomicOrdering order, const char *name) {
    auto *w = b_.CreateAlignedLoad(intPtrTy_, b_.CreateConstInBoundsGEP1_32(intPtrTy_, cache, k),
                                   dl_.getABITypeAlign(intPtrTy_), name);
    w->setAtomic(order);
    return w;
  };
  Value *version = word(0, AtomicOrdering::Acquire, "version");
  Value *wayCls = word(XB_SEND_CACHE_CLS, AtomicOrdering::Monotonic, "way.cls");
  Value *kind = word(XB_SEND_CACHE_KIND, AtomicOrdering::Monotonic, "way.kind");
  Value *slot = word(XB_SEND_CACHE_SLOT, AtomicOrdering::Monotonic, "way.slot");
  Value *fn = word(XB_SEND_CACHE_FN, AtomicOrdering::Monotonic, "way.fn");
  b_.CreateFence(AtomicOrdering::Acquire);
  Value *again = word(0, AtomicOrdering::Monotonic, "version");
  Value *even = b_.CreateICmpEQ(b_.CreateAnd(version, ConstantInt::get(intPtrTy_, 1)), ConstantInt::get(intPtrTy_, 0));
  Value *same = b_.CreateAnd(b_.CreateICmpEQ(wayCls, cls), b_.CreateICmpEQ(again, version));
  branchLikely(b_.CreateAnd(even, same), hit, slow);

  b_.SetInsertPoint(hit);
  // Weighted: a hit is performed in place, the default (a member the runtime performs) is the cold call.
  SwitchInst *sw = b_.CreateSwitch(kind, slow, 3);
  Value *state = nullptr;
  BasicBlock *get = newBlock("send.get");
  b_.SetInsertPoint(get);
  copyObjectVariable(d, objectVariable(obj, slot, slow, state)); // arguments are ignored, as the runtime does
  b_.CreateBr(join);
  sw->addCase(ConstantInt::get(cast<IntegerType>(intPtrTy_), XB_SEND_GET), get);
  if (argc == 2 && !xir::isReference(i.operand(1))) { // a reference's value: the runtime's (xb_args_values)
    BasicBlock *set = newBlock("send.set");
    b_.SetInsertPoint(set);
    Value *var = objectVariable(obj, slot, slow, state);
    storeObjectVariable(obj, var, state, i.operand(1), value);
    storeWords(d, value.header, value.payload);
    b_.CreateBr(join);
    sw->addCase(ConstantInt::get(cast<IntegerType>(intPtrTy_), XB_SEND_SET), set);
  }
  if (!fused) {
    BasicBlock *method = newBlock("send.method");
    sw->addCase(ConstantInt::get(cast<IntegerType>(intPtrTy_), XB_SEND_METHOD), method);
    b_.SetInsertPoint(method);
    b_.CreateCall(xbFuncTy_, b_.CreateIntToPtr(fn, ptrTy_), {fnCtx_, d, ConstantInt::get(i32_, argc), argv});
    b_.CreateBr(join);
  }

  std::vector<uint32_t> weights(sw->getNumSuccessors(), 1000);
  weights[0] = 1;
  sw->setMetadata(LLVMContext::MD_prof, MDBuilder(ctx_).createBranchWeights(weights));

  b_.SetInsertPoint(slow);
  slowSend();
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// Variable `slot` (an integer of any width) of object `obj` when the object is local, in a block that follows; a shared
// one goes to `shared`. `state` is its state byte, read once for both sharing and the write barrier's test (as
// xb_object_put reads it).
Value *CodeGen::objectVariable(Value *obj, Value *slot, BasicBlock *shared, Value *&state) {
  BasicBlock *local = newBlock("object.local");
  state = stateByte(obj, AtomicOrdering::Monotonic);
  branchLikely(isLocalState(state), local, shared);
  b_.SetInsertPoint(local);
  Value *vars = b_.CreateStructGEP(objectTy_, obj, ObjectVars);
  return b_.CreateInBoundsGEP(itemTy_, vars, b_.CreateZExtOrTrunc(slot, i64_), "var");
}

// Stores the words of `v` (`value`) into a local object's variable, then the write barrier on its state byte when `v`
// may refer to a young heap object.
void CodeGen::storeObjectVariable(Value *obj, Value *var, Value *state, const xir::Value *v, const Words &value) {
  storeWords(var, value.header, value.payload);
  if (mayReferToHeap(v)) recordIfOld(obj, state, &value);
}

// Copies a local object's variable into `d` as copyItem copies an item, word by word: an assignment's two 8-byte
// stores are then forwarded to the loads, which a 16-byte copy would wait for.
void CodeGen::copyObjectVariable(Value *d, Value *var) { copyItem(d, var); }

// object.get and object.set (a send resolved for the object's known class): a local object's variable in place, a
// shared one through the runtime, which takes its lock.
void CodeGen::emitObjectAccess(const xir::Instruction &i) {
  Value *objItem = addr(i.operand(0));
  Value *d = dest(i);
  Value *slot = ConstantInt::get(i32_, i.index);
  Words value{nullptr, nullptr};
  Value *valueItem = nullptr;
  if (i.op == xir::Op::ObjectSet) {
    valueItem = addr(i.operand(1));
    value = itemWords(valueItem);
  }
  BasicBlock *shared = newBlock("object.shared"), *join = newBlock("object.done");
  Value *obj = itemPointer(objItem, "obj");
  Value *state = nullptr;
  Value *var = objectVariable(obj, slot, shared, state);
  if (i.op == xir::Op::ObjectGet) {
    copyObjectVariable(d, var);
  } else {
    storeObjectVariable(obj, var, state, i.operand(1), value);
    storeWords(d, value.header, value.payload);
  }
  b_.CreateBr(join);
  b_.SetInsertPoint(shared);
  if (i.op == xir::Op::ObjectGet) b_.CreateCall(rtObjectGet_, {d, objItem, slot});
  else b_.CreateCall(rtObjectSet_, {d, objItem, slot, valueItem});
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The sends an AWAIT fused: right after `await.fuse` (the runtime hands the method the send reaches to the AWAIT).
void CodeGen::findFusedSends(const xir::BasicBlock &b) {
  fusedSends_.clear();
  for (size_t k = 1; k < b.insts.size(); ++k)
    if (b.insts[k - 1]->op == xir::Op::AwaitFuse) fusedSends_.insert(b.insts[k].get());
}

// trunc( v ) without a call (CodeGen.h).
Value *CodeGen::truncDouble(Value *v) {
  // Below 2^52 in magnitude through an integer (the sign kept: trunc( -0.5 ) is -0.0); a larger magnitude, an
  // infinity or NaN is integral already, or stays itself.
  Type *f64 = b_.getDoubleTy();
  Value *small = b_.CreateFCmpOLT(b_.CreateUnaryIntrinsic(Intrinsic::fabs, v), ConstantFP::get(f64, XB_DBL_INTEGRAL));
  Value *whole = b_.CreateFPToSI(b_.CreateSelect(small, v, ConstantFP::get(f64, 0.0)), i64_);
  Value *t = b_.CreateBinaryIntrinsic(Intrinsic::copysign, b_.CreateSIToFP(whole, f64), v);
  return b_.CreateSelect(small, t, v);
}

// fmod( x, y ) (y not 0, else anything): for two integers below 2^63 in
// magnitude (doubles that hold integers convert to int64 exactly), their
// integer remainder with x's sign, which is fmod's exactly (fmod's result is a
// double exactly, so converting it back loses nothing), without calling it;
// fmod otherwise.
Value *CodeGen::doubleRemainder(Value *x, Value *y) {
  Type *f64 = b_.getDoubleTy();
  auto integral = [&](Value *v) {
    Value *whole = b_.CreateFCmpOEQ(v, truncDouble(v));
    return b_.CreateAnd(whole, b_.CreateFCmpOLT(b_.CreateUnaryIntrinsic(Intrinsic::fabs, v),
                                                ConstantFP::get(f64, 9223372036854775808.0)));
  };
  BasicBlock *ints = newBlock("fmod.int"), *call = newBlock("fmod"), *done = newBlock("fmod.done");
  branchLikely(b_.CreateAnd(integral(x), integral(y)), ints, call);
  b_.SetInsertPoint(ints);
  Value *yi = b_.CreateFPToSI(y, i64_);
  Value *safe = b_.CreateSelect(b_.CreateICmpEQ(yi, ConstantInt::get(i64_, 0)), ConstantInt::get(i64_, 1), yi);
  Value *ir = b_.CreateSIToFP(b_.CreateSRem(b_.CreateFPToSI(x, i64_), safe), f64);
  Value *exact = b_.CreateBinaryIntrinsic(Intrinsic::copysign, ir, x); // fmod's zero has x's sign too
  BasicBlock *intsEnd = b_.GetInsertBlock();
  b_.CreateBr(done);
  b_.SetInsertPoint(call);
  Value *f = b_.CreateFRem(x, y);
  BasicBlock *callEnd = b_.GetInsertBlock();
  b_.CreateBr(done);
  b_.SetInsertPoint(done);
  PHINode *phi = b_.CreatePHI(f64, 2, "fmod");
  phi->addIncoming(exact, intsEnd);
  phi->addIncoming(f, callEnd);
  return phi;
}

// SET DECIMALS as an item's decimals (16 bits), read from the context's head.
Value *CodeGen::setDecimals() {
  return b_.CreateTrunc(loadFrom(i32_, b_.CreateStructGEP(ctxHeadTy_, fnCtx_, CtxDecimals), Mem::Ctx), i16_);
}

// `/` and `%` of two numbers and a divisor other than 0 (-0 included): a
// double with SET DECIMALS decimals, as xb_op_div and xb_op_mod make it, but
// `%` of two integers: their remainder, an integer (0 for a divisor of -1).
// Anything else calls the operator, which raises the errors, integers past
// 2^53 among them: a path of their own in the loop would count against LLVM's
// full unrolling of it, which bitlookup's 4-pass loops then miss (2.5 times
// the instructions).
void CodeGen::emitDivMod(const xir::Instruction &i, Value *a, Value *bv, Value *d) {
  BasicBlock *dblBB = newBlock("double"), *other = newBlock("other"), *numBB = newBlock("num");
  BasicBlock *slow = newBlock("op"), *join = newBlock("join");
  Value *ta = typeOf(i.operand(0), a), *tb = typeOf(i.operand(1), bv);
  Value *isDouble = ConstantInt::get(i32_, XB_T_DOUBLE);
  b_.CreateCondBr(b_.CreateAnd(b_.CreateICmpEQ(ta, isDouble), b_.CreateICmpEQ(tb, isDouble)), dblBB, other);
  b_.SetInsertPoint(other);
  branchLikely(exactNumbers(a, ta, bv, tb), numBB, slow);
  // The quotient or remainder `r` of a non-zero divisor `fy`, with SET DECIMALS decimals.
  auto finish = [&](Value *r, Value *fy) {
    BasicBlock *done = newBlock("num.done");
    Value *dec = setDecimals();
    branchLikely(b_.CreateFCmpUNE(fy, ConstantFP::get(b_.getDoubleTy(), 0.0)), done, slow);
    b_.SetInsertPoint(done);
    storeDouble(d, r, dec);
    b_.CreateBr(join);
  };
  b_.SetInsertPoint(dblBB); // two doubles: their bits as they are
  Value *gx = numberAsDouble(a, ta), *gy = numberAsDouble(bv, tb);
  finish(i.binop == BinOp::Div ? b_.CreateFDiv(gx, gy) : doubleRemainder(gx, gy), gy);
  b_.SetInsertPoint(numBB);
  Value *fx = numberAsDouble(a, ta), *fy = numberAsDouble(bv, tb);
  Value *r;
  if (i.binop == BinOp::Div) {
    r = b_.CreateFDiv(fx, fy);
  } else { // two integers: their remainder, an integer (0 for a divisor of -1); else the doubles'
    BasicBlock *ints = newBlock("rem.int"), *nonzero = newBlock("rem.int.nonzero"), *dbls = newBlock("rem.double");
    b_.CreateCondBr(bothInts(ta, tb), ints, dbls);
    b_.SetInsertPoint(ints);
    Value *xi = intValue(a), *yi = intValue(bv);
    branchLikely(b_.CreateICmpNE(yi, ConstantInt::get(i64_, 0)), nonzero, slow);
    b_.SetInsertPoint(nonzero);
    Value *minus1 = b_.CreateICmpEQ(yi, ConstantInt::getSigned(i64_, -1));
    Value *safe = b_.CreateSelect(minus1, ConstantInt::get(i64_, 1), yi); // srem must not trap where it is not used
    storeInt(d, b_.CreateSelect(minus1, ConstantInt::get(i64_, 0), b_.CreateSRem(xi, safe)));
    b_.CreateBr(join);
    b_.SetInsertPoint(dbls);
    r = doubleRemainder(fx, fy);
  }
  finish(r, fy);
  b_.SetInsertPoint(slow);
  callItemOp(binaryOp(i), d, {a, bv});
  checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// FOR's test: a negative step counts down (xb_for_test). An integer counter, limit and step inline; past it, an
// integer counter and step with a double limit, compared as doubles (as xb_compare does: a NaN ends the loop), on a
// branch of its own, so the integers' loop keeps the shape LLVM analyses; xb_for_test for the rest.
void CodeGen::emitForTest(const xir::Instruction &i) {
  Value *counter = addr(i.operand(0)), *limit = addr(i.operand(1)), *step = addr(i.operand(2));
  BasicBlock *fast = newBlock("int"), *other = newBlock("for.other"), *dbl = newBlock("double");
  BasicBlock *slow = newBlock("op"), *join = newBlock("join");
  Value *limitType = typeOf(i.operand(1), limit);
  Value *ints = b_.CreateAnd(isInt(counter), isInt(step));
  branchLikely(b_.CreateAnd(ints, isIntType(limitType)), fast, other);
  b_.SetInsertPoint(fast);
  Value *c = intValue(counter), *l = intValue(limit);
  Value *down = b_.CreateICmpSLT(intValue(step), ConstantInt::get(i64_, 0));
  Value *fastGo = b_.CreateSelect(down, b_.CreateICmpSGE(c, l), b_.CreateICmpSLE(c, l));
  BasicBlock *fastEnd = b_.GetInsertBlock();
  b_.CreateBr(join);
  b_.SetInsertPoint(other);
  b_.CreateCondBr(b_.CreateAnd(ints, b_.CreateICmpEQ(limitType, ConstantInt::get(i32_, XB_T_DOUBLE))), dbl, slow);
  b_.SetInsertPoint(dbl);
  Value *cd = b_.CreateSIToFP(intValue(counter), b_.getDoubleTy());
  Value *ld = numberAsDouble(limit, limitType);
  Value *dblBack = b_.CreateICmpSLT(intValue(step), ConstantInt::get(i64_, 0));
  Value *dblGo = b_.CreateSelect(dblBack, doubleCompare(b_, xir::IntPred::Ge, cd, ld),
                                 doubleCompare(b_, xir::IntPred::Le, cd, ld));
  BasicBlock *dblEnd = b_.GetInsertBlock();
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  Value *go = b_.CreateCall(rtForTest_, {fnCtx_, callArg(counter, 0), callArg(limit, 1), callArg(step, 2)});
  checkPending(unwind_);
  Value *slowGo = b_.CreateICmpNE(go, ConstantInt::get(i32_, 0));
  BasicBlock *slowEnd = b_.GetInsertBlock();
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
  PHINode *phi = b_.CreatePHI(b_.getInt1Ty(), 3, "go");
  phi->addIncoming(fastGo, fastEnd);
  phi->addIncoming(dblGo, dblEnd);
  phi->addIncoming(slowGo, slowEnd);
  values_[&i] = phi;
}

// The 0-based position of index `idx` (of type `idxType`) where `ok` holds: an integer's, less one, or a double's from
// 1 to 2^63 (excluded), truncated, as xb_num_to_i64 does; the builder is left where it is known, after a branch to
// `slow` for any other index (NaN included) or where `ok` does not hold. Its bounds are the caller's to test. An
// integer index is the usual one: a loop indexing with doubles runs in the generic copy of splitColdLoopPaths, which
// keeps the double path inline.
Value *CodeGen::indexPosition(Value *idx, Value *idxType, Value *ok, BasicBlock *slow) {
  BasicBlock *intIdx = newBlock("index.int"), *notInt = newBlock("index.other"), *dblIdx = newBlock("index.double");
  BasicBlock *at = newBlock("index.at");
  branchLikely(b_.CreateAnd(ok, b_.CreateICmpEQ(idxType, ConstantInt::get(i32_, XB_T_INT))), intIdx, notInt);
  b_.SetInsertPoint(notInt);
  branchLikely(b_.CreateAnd(ok, b_.CreateICmpEQ(idxType, ConstantInt::get(i32_, XB_T_DOUBLE))), dblIdx, slow);
  Value *one = ConstantInt::get(i64_, 1);

  b_.SetInsertPoint(intIdx);
  Value *intPos = b_.CreateSub(intValue(idx), one);
  b_.CreateBr(at);

  b_.SetInsertPoint(dblIdx);
  Type *f64 = b_.getDoubleTy();
  Value *d = numberAsDouble(idx, idxType);
  Value *fits = b_.CreateAnd(b_.CreateFCmpOGE(d, ConstantFP::get(f64, 1.0)),
                             b_.CreateFCmpOLT(d, ConstantFP::get(f64, 0x1p63)));
  Value *dblPos = b_.CreateSub(b_.CreateFPToSI(b_.CreateSelect(fits, d, ConstantFP::get(f64, 1.0)), i64_), one);
  branchLikely(fits, at, slow);

  b_.SetInsertPoint(at);
  PHINode *p = b_.CreatePHI(i64_, 2, "pos");
  p->addIncoming(intPos, intIdx);
  p->addIncoming(dblPos, dblIdx);
  return p;
}

// The element base[idx] when base is an array and idx a number within it (1-based, indexPosition) and the array is
// local: branches to `items` for an array of items, to `compact` for one of a compact form, with the array, the 0-based
// position and the array's state byte; any other case (a shared array included, whose items the runtime reads and
// writes whole, and one of a compact form other than `form`, any of them when `compact` is null) branches to `slow`. A
// shared array goes to the runtime first: its length, read meanwhile, decides nothing. The state byte tells a local
// array of items from the others in one test; one on an invariant array leaves a fast loop with the tests
// versionInvariantColdExits makes once, before it.
void CodeGen::inlineIndex(const xir::Instruction &i, Value *base, Value *idx, BasicBlock *slow, BasicBlock *items,
                          BasicBlock *compact, uint8_t form, Value *&array, Value *&pos, Value *&state) {
  Value *baseType = typeOf(i.operand(0), base);
  Value *isArray = b_.CreateICmpEQ(baseType, ConstantInt::get(i32_, XB_T_ARRAY));
  pos = indexPosition(idx, typeOf(i.operand(1), idx), isArray, slow);
  array = itemPointer(base, "arr");
  state = objectState(array);
  // The storage read with the state, before the form and bounds tests, which leave a fast loop: run on every pass of a
  // loop whose tests on an invariant array went out of it (LoopGuards), it goes out too (LICM), where it would stay
  // read after a test that leaves the loop (a load LLVM may not move before its guard). The array is one: reading its
  // storage pointer is safe whatever its form or sharing (unused but on the paths that take it).
  arrayData_[array] = loadFrom(ptrTy_, b_.CreateStructGEP(arrayTy_, array, ArrayData), Mem::ArrayHeader, "data");
  BasicBlock *ofItems = newBlock("index.items.local");
  if (!compact) {
    branchLikely(isLocalItems(state), ofItems, slow);
    b_.SetInsertPoint(ofItems);
    branchLikely(b_.CreateICmpULT(pos, arrayLength(array)), items, slow);
    return;
  }
  BasicBlock *local = newBlock("index.compact.local");
  branchOnForm(state, form, ofItems, local, slow);
  b_.SetInsertPoint(ofItems);
  branchLikely(b_.CreateICmpULT(pos, arrayLength(array)), items, slow); // 1 <= idx <= len
  b_.SetInsertPoint(local);
  branchLikely(b_.CreateICmpULT(pos, arrayLength(array)), compact, slow);
}

// The test of an array's state byte `state` for a local array of items: to `items`, else to `other`. Weighted for the
// path of items, but no cold edge (kFormTest): an array of a compact form takes the other side on every pass.
void CodeGen::branchOnItems(Value *state, BasicBlock *items, BasicBlock *other) {
  MDBuilder md(ctx_);
  CondBranch *test = b_.CreateCondBr(isLocalItems(state), items, other, md.createLikelyBranchWeights());
  test->setMetadata(kFormTest, MDNode::get(ctx_, {}));
}

// The test of an array's state byte `state` before its elements are accessed in place: to `items` for a local array of
// items, to `compact` for one of compact form `form`, else to `slow`. A shared array holds items: a compact form is a
// local array's, so one test of the form says both. The path of items is the likely one, for the layout and the
// registers; but an array of a compact form is no cold path (kFormTest: splitColdLoopPaths does not leave the fast loop
// for it, a loop on an invariant array keeps one path, LoopSplit.h).
void CodeGen::branchOnForm(Value *state, uint8_t form, BasicBlock *items, BasicBlock *compact, BasicBlock *slow) {
  BasicBlock *other = newBlock("not.items");
  branchOnItems(state, items, other);
  b_.SetInsertPoint(other);
  branchLikely(b_.CreateICmpEQ(elemsOf(state), ConstantInt::get(i8_, form)), compact, slow);
}

// Whether element read `i` is tested as a logical (a condition, .NOT.).
static bool readAsLogical(const xir::Instruction &i) {
  for (const xir::Instruction *u : i.users())
    if (u->op == xir::Op::Truth || (u->op == xir::Op::Unary && u->unop == UnOp::Not)) return true;
  return false;
}

// Whether every use of element read `i` indexes it (a row of an array of arrays): an element of a compact form, never
// an array, would be an error there.
static bool onlyIndexed(const xir::Instruction &i) {
  for (const xir::Instruction *u : i.users())
    if ((u->op != xir::Op::Index && u->op != xir::Op::IndexSet) || u->operand(0) != &i) return false;
  return !i.users().empty();
}

// A compact element becomes an item (emitCompactRead). A read that only indexes the element takes the runtime's path
// for a compact array: its error.
void CodeGen::emitIndex(const xir::Instruction &i) {
  Value *base = addr(i.operand(0)), *idx = addr(i.operand(1)), *d = dest(i);
  BasicBlock *slow = newBlock("index.call"), *join = newBlock("index.end"), *items = newBlock("index.items");
  Value *array, *pos, *state;
  bool rows = onlyIndexed(i), logical = readAsLogical(i), fused = fusedComparisons_.count(&i) != 0;
  BasicBlock *compact = rows ? nullptr : newBlock("index.compact");
  std::vector<std::pair<Value *, BasicBlock *>> bools; // fused: the truth test's answer on each path
  // A .NOT.'s operand is tested once, after the paths of items and of the runtime: its test's other side comes back
  // into a loop (xb_cond_not), each such edge a cold one LoopSplit counts.
  bool ofNot = fused && i.users().front()->index != 0;
  BasicBlock *tested = ofNot ? newBlock("index.test") : nullptr;
  auto test = [&] { // the item read into d, tested as the truth test would, then the end
    if (ofNot) {
      b_.CreateBr(tested);
      return;
    }
    if (fused) bools.push_back({testTruth(d, unwind_, typeOf(&i, d), false), b_.GetInsertBlock()});
    b_.CreateBr(join);
  };
  // base and idx are read before d is written
  inlineIndex(i, base, idx, slow, items, compact, logical ? XB_ELEMS_LOGICAL : XB_ELEMS_INT, array, pos, state);
  b_.SetInsertPoint(items);
  copyItem(d, arrayElement(array, pos));
  test();
  if (!rows) emitCompactRead(logical, fused ? nullptr : d, array, pos, compact, slow, join, fused ? &bools : nullptr);
  b_.SetInsertPoint(slow);
  callItemOp(rtIndex_, d, {base, idx});
  checkPending(unwind_);
  test();
  if (ofNot) {
    b_.SetInsertPoint(tested);
    bools.push_back({testTruth(d, unwind_, typeOf(&i, d), true), b_.GetInsertBlock()});
    b_.CreateBr(join);
  }
  b_.SetInsertPoint(join);
  if (fused) {
    PHINode *phi = b_.CreatePHI(b_.getInt1Ty(), (unsigned)bools.size(), "elem.true");
    for (auto &[v, from] : bools) phi->addIncoming(v, from);
    fusedTruth_[i.users().front()] = phi;
  }
}

// An element of a table STATIC (xir::Var::items): a number within it (indexPosition) reads the constant data while
// the table holds. Any other index (out of bounds, no number) reads the STATIC's array through the runtime, whose error
// gives the error block the array itself (its arguments), which code may then change: the table breaks first (its
// flag, tableData), and every read of it from then on is the runtime's. The flag is a relaxed byte: the code that
// could change the array runs after its store on this thread, and another thread's change reaches a reader through
// the synchronization that orders the two, which orders the store before it too.
void CodeGen::emitTableIndex(const xir::Instruction &i) {
  if (i.var->kind == xir::Var::Kind::Frame) {
    emitLocalTableIndex(i);
    return;
  }
  Value *idx = addr(i.operand(0)), *d = dest(i);
  GlobalVariable *table = tableData(*i.var), *broken = tableBroken(*i.var);
  BasicBlock *holds = newBlock("table.holds"), *at = newBlock("table.at"), *slow = newBlock("table.call");
  BasicBlock *join = newBlock("table.end");
  LoadInst *flag = b_.CreateLoad(i8_, broken, "table.broken");
  flag->setAtomic(AtomicOrdering::Monotonic);
  branchLikely(b_.CreateICmpEQ(flag, ConstantInt::get(i8_, 0)), holds, slow);
  b_.SetInsertPoint(holds);
  Value *pos = indexPosition(idx, typeOf(i.operand(0), idx), b_.getTrue(), slow);
  branchLikely(b_.CreateICmpULT(pos, ConstantInt::get(i64_, i.var->items.size())), at, slow);
  b_.SetInsertPoint(at);
  copyItem(d, b_.CreateInBoundsGEP(table->getValueType(), table, {ConstantInt::get(i64_, 0), pos}));
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  b_.CreateStore(ConstantInt::get(i8_, 1), broken)->setAtomic(AtomicOrdering::Monotonic);
  Value *base = loadVar(*i.var, i.access, scratchItem(3), unwind_);
  callItemOp(rtIndex_, d, {base, idx});
  checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// An element of a LOCAL table (xir::Var::table of a frame variable): while its slot holds NIL, a number within it reads
// the constant data; any other index makes the call's own array of the items in the slot (xb_array_new) and reads it
// through the runtime, whose error gives the error block that array, which it may change; and once the slot holds the
// array, every read of the call is the runtime's of it, as each call's own array would be read.
void CodeGen::emitLocalTableIndex(const xir::Instruction &i) {
  Value *idx = addr(i.operand(0)), *d = dest(i);
  Value *own = rawAddress(*i.var);
  GlobalVariable *table = tableData(*i.var);
  BasicBlock *holds = newBlock("table.holds"), *at = newBlock("table.at"), *make = newBlock("table.own.make");
  BasicBlock *read = newBlock("table.own"), *join = newBlock("table.end");
  branchLikely(b_.CreateICmpEQ(itemType(own), ConstantInt::get(i32_, XB_T_NIL)), holds, read);
  b_.SetInsertPoint(holds);
  Value *pos = indexPosition(idx, typeOf(i.operand(0), idx), b_.getTrue(), make);
  branchLikely(b_.CreateICmpULT(pos, ConstantInt::get(i64_, i.var->items.size())), at, make);
  b_.SetInsertPoint(at);
  copyItem(d, b_.CreateInBoundsGEP(table->getValueType(), table, {ConstantInt::get(i64_, 0), pos}));
  b_.CreateBr(join);
  b_.SetInsertPoint(make);
  b_.CreateCall(rtArrayNew_, {fnCtx_, own, ConstantInt::get(i32_, i.var->items.size()), table});
  b_.CreateBr(read);
  b_.SetInsertPoint(read);
  callItemOp(rtIndex_, d, {own, idx});
  checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The length of a LOCAL table: its items' count while its slot holds NIL, else Len() of the call's own array (which
// the error block may have resized, or shared).
void CodeGen::emitTableLen(const xir::Instruction &i) {
  Value *d = dest(i), *own = rawAddress(*i.var);
  BasicBlock *holds = newBlock("table.len"), *read = newBlock("table.own.len"), *join = newBlock("table.len.end");
  branchLikely(b_.CreateICmpEQ(itemType(own), ConstantInt::get(i32_, XB_T_NIL)), holds, read);
  b_.SetInsertPoint(holds);
  storeInt(d, ConstantInt::get(i64_, i.var->items.size()));
  b_.CreateBr(join);
  b_.SetInsertPoint(read);
  setNil(d);
  b_.CreateCall(xbFuncTy_, externFunction(i.callee), {fnCtx_, d, ConstantInt::get(i32_, 1), own});
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The path of a read of an array of a compact form, from block `compact` into `d`, then to `join`: one form inline,
// the logicals' for a read tested as a logical, the integers' for any other (each inline path joins the path of items
// and costs it registers), which inlineIndex tested. The other forms go to the runtime, as cold paths: an array of
// NILs (a new one, which its first store gives a form), and a NIL among logicals or integers (0, XB_ELEMS_INT_NIL),
// rare where speed counts, so that the inline path gives a value of one type.
void CodeGen::emitCompactRead(bool logical, Value *d, Value *array, Value *pos, BasicBlock *compact, BasicBlock *slow,
                              BasicBlock *join, std::vector<std::pair<Value *, BasicBlock *>> *bools) {
  BasicBlock *one = newBlock("index.compact.one");
  b_.SetInsertPoint(compact);
  if (logical) {
    Value *byte = tag(b_.CreateLoad(i8_, compactElement(array, i8_, pos), "byte"), Mem::HeapItem);
    branchLikely(b_.CreateICmpNE(byte, ConstantInt::get(i8_, 0)), one, slow);
    b_.SetInsertPoint(one);
    Value *truth = b_.CreateICmpEQ(byte, ConstantInt::get(i8_, XB_ELEMS_TRUE));
    if (bools) bools->push_back({truth, one}); // the truth test's answer: no item
    else storeLogical(d, truth);
  } else {
    Value *n = tag(b_.CreateLoad(i64_, compactElement(array, i64_, pos), "n"), Mem::HeapItem);
    branchLikely(b_.CreateICmpNE(n, ConstantInt::get(i64_, (uint64_t)XB_ELEMS_INT_NIL)), one, slow);
    b_.SetInsertPoint(one);
    storeInt(d, n);
  }
  b_.CreateBr(join);
}

// The store in place needs the write barrier only for a value that refers to
// a heap object (xb_type_is_heap). An array of a compact form takes in place
// a value whose header word it holds (NIL's, or a logical's or an integer's
// with no width or decimals), one form inline: the logicals' for a value that
// can only be a logical or NIL, the integers' for any other. Any other case
// (another form, the first store into an array of NILs, a value the form does
// not hold) goes to the runtime, as a cold path, which gives the array the form
// that holds it: no fast loop changes an array's form, so a loop on one it does
// not change is versioned on it (LoopSplit.h).
void CodeGen::emitIndexSet(const xir::Instruction &i) {
  Value *base = addr(i.operand(0)), *idx = addr(i.operand(1)), *v = addr(i.operand(2));
  BasicBlock *slow = newBlock("index.set.call"), *join = newBlock("index.set.end");
  BasicBlock *items = newBlock("index.set.items"), *compact = newBlock("index.set.compact");
  BasicBlock *put = newBlock("index.set.put");
  Value *array, *pos, *state;
  uint8_t form = compactFormFor(i.operand(2));
  inlineIndex(i, base, idx, slow, items, compact, form, array, pos, state);
  b_.SetInsertPoint(compact);
  storeCompact(form, v, array, pos, put, slow);
  b_.CreateBr(join);

  b_.SetInsertPoint(items);
  copyItem(arrayElement(array, pos), v);
  elementBarrier(i.operand(2), v, array, pos);
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  b_.CreateCall(rtIndexSet_, {fnCtx_, callArg(base, 0), callArg(idx, 1), callArg(v, 2)});
  checkPending(unwind_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The compact form a store of `value` tries when the array has one: logicals when its types are a logical and perhaps
// NIL, integers otherwise.
uint8_t CodeGen::compactFormFor(const xir::Value *value) {
  xir::TypeSet t = plan_->types().of(value);
  xir::TypeSet logicals = xir::typeBit(XB_T_LOGICAL) | xir::typeBit(XB_T_NIL);
  bool logical = t != 0 && (t & ~logicals) == 0 && (t & xir::typeBit(XB_T_LOGICAL));
  return logical ? XB_ELEMS_LOGICAL : XB_ELEMS_INT;
}

// Item `v` into element `pos0` of a local array of compact form `form` (XB_ELEMS_LOGICAL or XB_ELEMS_INT), in block
// `put`, when the form holds it (NIL, or a value of the form: an integer not XB_ELEMS_INT_NIL); else on to `slow`.
void CodeGen::storeCompact(uint8_t form, Value *v, Value *array, Value *pos0, BasicBlock *put, BasicBlock *slow) {
  Value *header = loadHeader(v);
  Value *isNil = b_.CreateICmpEQ(header, headerWord(XB_T_NIL, 0, 0));
  if (form == XB_ELEMS_LOGICAL) {
    branchLikely(b_.CreateOr(isNil, b_.CreateICmpEQ(header, headerWord(XB_T_LOGICAL, 0, 0))), put, slow);
    b_.SetInsertPoint(put);
    Value *byte = b_.CreateSelect(isNil, ConstantInt::get(i8_, 0),
                                  b_.CreateSelect(logicalValue(v), ConstantInt::get(i8_, XB_ELEMS_TRUE),
                                                  ConstantInt::get(i8_, XB_ELEMS_FALSE)));
    tag(b_.CreateStore(byte, compactElement(array, i8_, pos0)), Mem::HeapItem);
    return;
  }
  Value *n = intValue(v);
  Value *fits = b_.CreateAnd(b_.CreateICmpEQ(header, headerWord(XB_T_INT, 0, 0)),
                             b_.CreateICmpNE(n, ConstantInt::get(i64_, (uint64_t)XB_ELEMS_INT_NIL)));
  branchLikely(b_.CreateOr(isNil, fits), put, slow);
  b_.SetInsertPoint(put);
  Value *word = b_.CreateSelect(isNil, ConstantInt::get(i64_, (uint64_t)XB_ELEMS_INT_NIL), n);
  tag(b_.CreateStore(word, compactElement(array, i64_, pos0)), Mem::HeapItem);
}

// The barrier (xb_gc_write_item) after `value` (in item `v`) was stored into element `pos0` of a local array of items,
// within its length: for a heap value stored into an old array not recorded whole yet, the value's type first, then
// the state byte read again there (cache-hot; the one read before the store, kept live this far, cost the loop a
// register); none when the value's types refer to no heap object.
void CodeGen::elementBarrier(const xir::Value *value, Value *v, Value *array, Value *pos0) {
  if (!mayReferToHeap(value)) return;
  Value *type = typeOf(value, v);
  Value *heap = b_.CreateICmpULE(b_.CreateSub(type, ConstantInt::get(i32_, XB_T_HEAP_FIRST)),
                                 ConstantInt::get(i32_, XB_T_HEAP_LAST - XB_T_HEAP_FIRST));
  BasicBlock *heapJoin = beginUnlikely(heap, "barrier.heap");
  BasicBlock *barrierJoin = beginUnlikely(needsRecord(objectState(array, false)), "barrier");
  b_.CreateCall(rtWriteItem_, {array, b_.CreateZExtOrTrunc(pos0, intPtrTy_)});
  endUnlikely(barrierJoin);
  endUnlikely(heapJoin);
}

// The frame of a local enumerator `gen` (its object) whose length is at least savedSize (every step after the first
// YIELD, and a first step whose arguments fill the slots), its GC state byte in `state`; a shared enumerator or a
// shorter frame goes to `slow`.
Value *CodeGen::genFrame(Value *gen, BasicBlock *slow, Value *&state) {
  Value *var = objectVariable(gen, ConstantInt::get(i32_, XB_GEN_FRAME), slow, state);
  Value *frame = itemPointer(var, "frame"); // always an array (xbrt.h)
  BasicBlock *whole = newBlock("gen.frame");
  branchLikely(b_.CreateICmpUGE(arrayLength(frame), ConstantInt::get(i64_, plan_->savedSize())), whole, slow);
  b_.SetInsertPoint(whole);
  return frame;
}

// Slots 1 .. n - 1 of the step and of a local enumerator's frame, copied into the step (`restore`) or into the frame:
// item by item, in place, for a few (no call of the C library's copy), else as one block.
void CodeGen::copyFrame(Value *frame, uint32_t n, bool restore) {
  constexpr uint32_t kItemByItem = 16;
  if (n <= 1) return;
  if (n - 1 > kItemByItem) {
    Value *saved = arrayElement(frame, ConstantInt::get(i64_, 1));
    Value *dst = restore ? slot(1) : saved, *src = restore ? saved : slot(1);
    b_.CreateMemCpy(dst, MaybeAlign(itemAlign_), src, MaybeAlign(itemAlign_), (uint64_t)(n - 1) * itemSize_);
    return;
  }
  for (uint32_t k = 1; k < n; ++k) {
    Value *saved = arrayElement(frame, ConstantInt::get(i64_, k));
    if (restore) copyItem(slot(k), saved);
    else copyItem(saved, slot(k));
  }
}

// gen.restore: a local enumerator's frame copied into the step's slots after its own (slot 0), and the state to resume
// in, the state then XB_GEN_ENDED until the step yields, as xb_gen_restore does; the rest (a frame shorter than the
// slots, a shared enumerator) through it.
void CodeGen::emitGenRestore(const xir::Instruction &i) {
  uint32_t n = plan_->savedSize();
  Value *genItem = rawAddress(*i.var);
  Value *gen = itemPointer(genItem, "gen");
  BasicBlock *slow = newBlock("gen.restore"), *join = newBlock("gen.restored");
  Value *state;
  Value *frame = genFrame(gen, slow, state);
  copyFrame(frame, n, true);
  Value *stateVar = b_.CreateInBoundsGEP(itemTy_, b_.CreateStructGEP(objectTy_, gen, ObjectVars),
                                         ConstantInt::get(i64_, XB_GEN_STATE), "gen.state");
  Value *fast = b_.CreateSExt(b_.CreateTrunc(intValue(stateVar), i32_), i64_);
  storeInt(stateVar, ConstantInt::getSigned(i64_, XB_GEN_ENDED)); // an integer: no barrier
  BasicBlock *fastEnd = b_.GetInsertBlock();
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  Value *called = b_.CreateSExt(
      b_.CreateCall(rtGenRestore_, {fnCtx_, genItem, fnBase_, ConstantInt::get(i32_, n)}), i64_);
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
  PHINode *r = b_.CreatePHI(i64_, 2, "gen.resume.state");
  r->addIncoming(fast, fastEnd);
  r->addIncoming(called, slow);
  values_[&i] = r;
}

// gen.yield: the step's slots after the enumerator's own copied into a local enumerator's frame (then the frame's
// barrier: xb_gc_write_items when it is old and not recorded), its element and the state to resume in stored, as
// xb_gen_yield does; the rest through it.
void CodeGen::emitGenYield(const xir::Instruction &i) {
  uint32_t n = plan_->savedSize();
  Value *genItem = rawAddress(*i.var);
  Value *gen = itemPointer(genItem, "gen");
  Value *value = addr(i.operand(0));
  BasicBlock *slow = newBlock("gen.yield"), *join = newBlock("gen.yielded");
  Value *state;
  Value *frame = genFrame(gen, slow, state);
  if (n > 1) {
    copyFrame(frame, n, false);
    Value *bits = b_.CreateAnd(stateByte(frame, AtomicOrdering::Monotonic),
                               ConstantInt::get(i8_, XB_GC_STATE_OLD | XB_GC_STATE_RECORDED));
    BasicBlock *done = beginUnlikely(b_.CreateICmpEQ(bits, ConstantInt::get(i8_, XB_GC_STATE_OLD)), "gen.frame.old");
    b_.CreateCall(rtWriteItems_, {frame, ConstantInt::get(intPtrTy_, 1), ConstantInt::get(intPtrTy_, n)});
    endUnlikely(done);
  }
  Value *vars = b_.CreateStructGEP(objectTy_, gen, ObjectVars);
  copyItem(b_.CreateInBoundsGEP(itemTy_, vars, ConstantInt::get(i64_, XB_GEN_CURRENT), "gen.current"), value);
  storeInt(b_.CreateInBoundsGEP(itemTy_, vars, ConstantInt::get(i64_, XB_GEN_STATE), "gen.state"),
           ConstantInt::get(i64_, i.index));
  recordIfOld(gen, state);
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  b_.CreateCall(rtGenYield_, {fnCtx_, genItem, fnBase_, ConstantInt::get(i32_, n), ConstantInt::get(i32_, i.index),
                              value});
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
}

// The object of `coll`, an object item, when it is a local generator's enumerator; any other object goes to `other`.
Value *CodeGen::localGenerator(Value *coll, BasicBlock *other) {
  if (!generatorClass_)
    generatorClass_ = new GlobalVariable(mod_, i8_, true, GlobalValue::ExternalLinkage, nullptr, "xb_generator_class");
  Value *obj = itemPointer(coll, "obj");
  Value *cls = loadFrom(ptrTy_, b_.CreateStructGEP(objectTy_, obj, ObjectCls), Mem::Unknown, "cls");
  BasicBlock *gen = newBlock("gen");
  b_.CreateCondBr(b_.CreateICmpEQ(cls, generatorClass_), gen, other);
  b_.SetInsertPoint(gen);
  BasicBlock *local = newBlock("gen.local");
  branchLikely(isLocal(obj), local, other);
  b_.SetInsertPoint(local);
  return obj;
}

// enum.len, as xb_enum_len gives it: a string's length, a local array's or hash's, and of a local generator's
// enumerator that has not ended its next step run here, its resume function called as xb_gen_move_next calls it
// (INT64_MAX when the step yields, else 0; a step that fails ends the generator); the rest through xb_enum_len. A
// collection of a known type (a loop versioned for it) takes its own path only.
void CodeGen::emitEnumLen(const xir::Instruction &i) {
  Value *item = addr(i.operand(0));
  BasicBlock *object = newBlock("enum.object"), *slow = newBlock("enum.len"), *join = newBlock("enum.len.end");
  BasicBlock *str = newBlock("enum.string"), *arr = newBlock("enum.array"), *arrLocal = newBlock("enum.array.local");
  BasicBlock *hash = newBlock("enum.hash"), *hashLocal = newBlock("enum.hash.local");
  SwitchInst *sw = b_.CreateSwitch(typeOf(i.operand(0), item), slow, 4);
  sw->addCase(ConstantInt::get(i32_, XB_T_OBJECT), object);
  sw->addCase(ConstantInt::get(i32_, XB_T_STRING), str);
  sw->addCase(ConstantInt::get(i32_, XB_T_ARRAY), arr);
  sw->addCase(ConstantInt::get(i32_, XB_T_HASH), hash);
  b_.SetInsertPoint(str);
  Value *strLen = strLength(itemPointer(item, "str"));
  b_.CreateBr(join);
  b_.SetInsertPoint(arr);
  Value *array = itemPointer(item, "arr");
  branchLikely(isLocal(array), arrLocal, slow); // a shared array's length is the runtime's to read
  b_.SetInsertPoint(arrLocal);
  Value *arrLen = arrayLength(array);
  b_.CreateBr(join);
  b_.SetInsertPoint(hash);
  Value *h = itemPointer(item, "hash");
  branchLikely(isLocal(h), hashLocal, slow); // a shared hash's length is the runtime's to read
  b_.SetInsertPoint(hashLocal);
  Value *hashLen = hashLength(h);
  b_.CreateBr(join);
  b_.SetInsertPoint(object);
  Value *coll = callArg(item, 0);
  Value *gen = localGenerator(coll, slow);
  Value *vars = b_.CreateStructGEP(objectTy_, gen, ObjectVars);
  auto var = [&](uint32_t k) { return b_.CreateInBoundsGEP(itemTy_, vars, ConstantInt::get(i64_, k)); };
  BasicBlock *step = newBlock("gen.step");
  branchLikely(b_.CreateICmpSGE(intValue(var(XB_GEN_STATE)), ConstantInt::get(i64_, 0)), step, slow);
  b_.SetInsertPoint(step);
  Value *resume = b_.CreateIntToPtr(intValue(var(XB_GEN_RESUME)), ptrTy_, "resume");
  Value *ret = scratchItem(1);
  setNil(ret);
  b_.CreateCall(xbFuncTy_, resume, {fnCtx_, ret, ConstantInt::get(i32_, 1), coll});
  Value *pending = loadFrom(i32_, b_.CreateStructGEP(ctxHeadTy_, fnCtx_, CtxPending), Mem::Ctx, "pending");
  cast<LoadInst>(pending)->setAtomic(AtomicOrdering::Monotonic);
  Value *failed = b_.CreateICmpNE(b_.CreateAnd(pending, ConstantInt::get(i32_, XB_PENDING_UNWIND)),
                                  ConstantInt::get(i32_, 0));
  BasicBlock *ended = beginUnlikely(failed, "gen.failed");
  b_.CreateCall(rtGenDone_, {fnCtx_, coll});
  endUnlikely(ended);
  Value *yielded = b_.CreateAnd(b_.CreateNot(failed),
                                b_.CreateAnd(b_.CreateICmpEQ(itemType(ret), ConstantInt::get(i32_, XB_T_LOGICAL)),
                                             logicalValue(ret)));
  Value *stepped = b_.CreateSelect(yielded, ConstantInt::get(i64_, INT64_MAX), ConstantInt::get(i64_, 0));
  BasicBlock *steppedEnd = b_.GetInsertBlock();
  b_.CreateBr(join);
  b_.SetInsertPoint(slow);
  Value *called = b_.CreateCall(rtEnumLen_, {fnCtx_, callArg(item, 0)});
  b_.CreateBr(join);
  b_.SetInsertPoint(join);
  PHINode *n = b_.CreatePHI(i64_, 5, "enum.len");
  n->addIncoming(stepped, steppedEnd);
  n->addIncoming(called, slow);
  n->addIncoming(strLen, str);
  n->addIncoming(arrLen, arrLocal);
  n->addIncoming(hashLen, hashLocal);
  values_[&i] = n;
}

} // namespace xb
