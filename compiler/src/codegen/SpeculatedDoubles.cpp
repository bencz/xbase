#include "codegen/SpeculatedDoubles.h"
#include "codegen/Branches.h"

#include <llvm/Analysis/ValueTracking.h>
#include <llvm/IR/Constants.h>
#include <llvm/IR/Dominators.h>
#include <llvm/IR/Instructions.h>
#include <llvm/IR/PatternMatch.h>

#include "xbrt.h"

#include <algorithm>
#include <memory>
#include <vector>

using namespace llvm;

namespace xb {

namespace {

constexpr const char *kMarkerName = "xb.double.of";

// The depth of the conditions looked into (ands of ands, ...).
constexpr unsigned kMaxConditionDepth = 8;

// Whether `a` and `b` compute the same value: the same instruction, or two shifts of the same word by the same amount.
bool same(const Value *a, const Value *b) {
  if (a == b) return true;
  const auto *x = dyn_cast<BinaryOperator>(a), *y = dyn_cast<BinaryOperator>(b);
  return x && y && x->getOpcode() == Instruction::LShr && y->getOpcode() == Instruction::LShr &&
         x->getOperand(0) == y->getOperand(0) && x->getOperand(1) == y->getOperand(1);
}

// Whether `v` is the type that `header` (a header word shifted to its type) holds: its low 32 bits, truncated or
// masked.
bool typeOfHeader(const Value *v, const Value *header) {
  using namespace PatternMatch;
  const Value *word = nullptr;
  if (match(v, m_Trunc(m_Value(word))) && v->getType()->isIntegerTy(32)) return same(word, header);
  if (match(v, m_And(m_Value(word), m_SpecificInt(0xFFFFFFFFu)))) return same(word, header);
  return false;
}

// Whether condition `c`, holding (`holds`) or not, proves the type of `header` a double.
bool provesDouble(const Value *c, bool holds, const Value *header, unsigned depth) {
  using namespace PatternMatch;
  if (depth > kMaxConditionDepth) return false;
  const Value *a = nullptr, *b = nullptr;
  if (holds && match(c, m_LogicalAnd(m_Value(a), m_Value(b))))
    return provesDouble(a, true, header, depth + 1) || provesDouble(b, true, header, depth + 1);
  if (!holds && match(c, m_LogicalOr(m_Value(a), m_Value(b))))
    return provesDouble(a, false, header, depth + 1) || provesDouble(b, false, header, depth + 1);
  if (!holds && match(c, m_Not(m_Value(a)))) return provesDouble(a, true, header, depth + 1);
  CmpPredicate pred;
  const Value *x = nullptr;
  ConstantInt *k = nullptr;
  if (!match(c, m_ICmp(pred, m_Value(x), m_ConstantInt(k)))) return false;
  bool equal = holds ? pred == ICmpInst::ICMP_EQ : pred == ICmpInst::ICMP_NE;
  return equal && k->getZExtValue() == XB_T_DOUBLE && typeOfHeader(x, header);
}

// Whether `call`'s header is known a double's (a header the code made).
bool knownDouble(const CallInst &call) {
  KnownBits type = computeKnownBits(call.getArgOperand(1), call.getDataLayout()).trunc(32);
  return type.isConstant() && type.getConstant() == XB_T_DOUBLE;
}

// Whether `call`'s item is surely a double: its header is known a double's, or a branch that dominates `call` proves it
// a double (then `call` is where its operation was put, under the test).
bool surelyDouble(const CallInst &call, const DominatorTree &dt) {
  const Value *header = call.getArgOperand(1);
  if (knownDouble(call)) return true;
  for (const DomTreeNode *n = dt.getNode(call.getParent()); n && n->getIDom(); n = n->getIDom()) {
    BasicBlock *dom = n->getIDom()->getBlock();
    if (auto *sw = dyn_cast<SwitchInst>(dom->getTerminator())) { // SimplifyCFG's form of a chain of type tests
      if (!typeOfHeader(sw->getCondition(), header)) continue;
      auto *doubleTag = ConstantInt::get(cast<IntegerType>(sw->getCondition()->getType()), XB_T_DOUBLE);
      BasicBlock *to = sw->findCaseValue(doubleTag)->getCaseSuccessor();
      if (to != sw->getDefaultDest() && sw->findCaseDest(to) && dt.dominates(BasicBlockEdge(dom, to), call.getParent()))
        return true;
      continue;
    }
    const auto *br = condBranch(dom->getTerminator());
    if (!br || br->getSuccessor(0) == br->getSuccessor(1)) continue;
    for (unsigned k = 0; k < 2; ++k)
      if (dt.dominates(BasicBlockEdge(dom, br->getSuccessor(k)), call.getParent()) &&
          provesDouble(br->getCondition(), k == 0, header, 0))
        return true;
  }
  return false;
}

} // namespace

FunctionCallee doubleMarker(Module &m) {
  LLVMContext &ctx = m.getContext();
  FunctionCallee c = m.getOrInsertFunction(
      kMarkerName,
      FunctionType::get(Type::getDoubleTy(ctx), {Type::getInt64Ty(ctx), Type::getInt64Ty(ctx)}, false));
  if (auto *f = dyn_cast<Function>(c.getCallee())) {
    f->setDoesNotAccessMemory();
    f->setDoesNotThrow();
    f->setWillReturn();
    f->setNoSync();
    f->setDoesNotFreeMemory();
    f->setSpeculatable();
  }
  return c;
}

bool isDoubleMarker(const Instruction &i) {
  const auto *call = dyn_cast<CallInst>(&i);
  const Function *callee = call ? call->getCalledFunction() : nullptr;
  return callee && callee->getName() == kMarkerName;
}

PreservedAnalyses FoldDoubleMarks::run(Function &f, FunctionAnalysisManager &) {
  Function *marker = f.getParent()->getFunction(kMarkerName);
  if (!marker) return PreservedAnalyses::all();
  std::vector<CallInst *> calls;
  for (User *u : marker->users())
    if (auto *call = dyn_cast<CallInst>(u); call && call->getFunction() == &f) calls.push_back(call);
  bool changed = false;
  for (CallInst *call : calls) {
    Value *bits = call->getArgOperand(0), *value = nullptr;
    if (auto *cast = dyn_cast<BitCastInst>(bits); cast && cast->getSrcTy()->isDoubleTy()) value = cast->getOperand(0);
    else if (knownDouble(*call)) value = new BitCastInst(bits, call->getType(), "", call->getIterator());
    if (!value) continue;
    value->takeName(call);
    call->replaceAllUsesWith(value);
    call->eraseFromParent();
    changed = true;
  }
  return changed ? PreservedAnalyses::none() : PreservedAnalyses::all();
}

void lowerDoubleMarks(Module &m) {
  Function *marker = m.getFunction(kMarkerName);
  if (!marker) return;
  std::vector<CallInst *> calls;
  for (User *u : marker->users())
    if (auto *call = dyn_cast<CallInst>(u)) calls.push_back(call);
  std::sort(calls.begin(), calls.end(),
            [](const CallInst *a, const CallInst *b) { return a->getFunction() < b->getFunction(); });
  LLVMContext &ctx = m.getContext();
  std::unique_ptr<DominatorTree> dt;
  const Function *of = nullptr;
  for (CallInst *call : calls) {
    if (call->getFunction() != of) {
      of = call->getFunction();
      dt = std::make_unique<DominatorTree>(*call->getFunction());
    }
    Value *value = new BitCastInst(call->getArgOperand(0), call->getType(), "", call->getIterator());
    if (!surelyDouble(*call, *dt)) {
      auto *type = new TruncInst(call->getArgOperand(1), Type::getInt32Ty(ctx), "", call->getIterator());
      auto *isDouble = new ICmpInst(call->getIterator(), ICmpInst::ICMP_EQ, type,
                                    ConstantInt::get(Type::getInt32Ty(ctx), XB_T_DOUBLE));
      auto *integer = new SIToFPInst(call->getArgOperand(0), call->getType(), "", call->getIterator());
      value = SelectInst::Create(isDouble, value, integer, call->getName(), call->getIterator());
    }
    call->replaceAllUsesWith(value);
    call->eraseFromParent();
  }
  if (marker->use_empty()) marker->eraseFromParent();
}

} // namespace xb
