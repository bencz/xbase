#pragma once

#include <llvm/IR/Module.h>
#include <llvm/IR/PassManager.h>

namespace xb {

// A number item (an integer or a double) read as a double where its type is known only at run time goes through a call
// of this marker, double( i64 bits, i64 header ) (the item's header word shifted to its type, whose low 32 bits are the
// type), which LLVM may move and merge freely (no memory, speculatable). lowerDoubleMarks, after the last pass, makes
// each call `type == XB_T_DOUBLE ? bits as a double : bits converted from an integer`: an
// operation that LLVM moved above the item's type test (loop-invariant code motion into the preheader of a loop copy
// the integer then leaves at once, speculation of both paths) never reads an integer's bits as a double. Those would be
// a subnormal, which the hardware computes with microcode assists of about a hundred cycles each. The test is made
// after the passes that would fold it under the branch that guards the double's path, so it stays where the operation
// moved; its other value is no constant, which the instruction selection would fold the operation into (an operation
// on a select of a constant becomes a select of the operation's results, the operation again on the raw bits).
llvm::FunctionCallee doubleMarker(llvm::Module &m);
void lowerDoubleMarks(llvm::Module &m);
// Whether `i` is a call of the marker, which stands for a few instructions, not a call: the passes that look for calls
// (LoopSplit, LoopPolls, FrameSetup) pass over it.
bool isDoubleMarker(const llvm::Instruction &i);

// In the pipeline: a marker whose bits are a double's (a double the code computed, stored in an item and read again)
// is that double, which no integer's bits can be (an item holding them is a double); one whose header is known a
// double's is its bits as a double. So the passes that follow see through them (store-to-load forwarding, folding).
struct FoldDoubleMarks : llvm::PassInfoMixin<FoldDoubleMarks> {
  llvm::PreservedAnalyses run(llvm::Function &f, llvm::FunctionAnalysisManager &fam);
};

} // namespace xb
