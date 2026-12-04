#pragma once

#include <llvm/IR/PassManager.h>

namespace xb {

// Loops without slow paths. Every inline fast path of the lowering keeps a
// call to the runtime for the other cases, behind a cold edge (a branch
// weighted unlikely), so every loop holds calls, and LLVM neither moves loads
// out of a loop that contains a call that may write memory nor keeps a type
// it has proven. Each loop with cold edges (a nest whole, when its fast copy
// would make no call; else its inner loops) is cloned twice: in the original
// every cold edge goes to the same block of a generic copy, which ends the
// iteration generically and goes back to the loop again, the second copy (an
// inner loop's iteration to the same inner loop there), whose cold edges go to
// the generic copy too. The original and the loop again, left without their
// slow paths' calls, are then optimized as fast loops. Loops too large to clone
// cheaply are left as they are. Returns whether the function changed.
bool splitColdLoopPaths(llvm::Function &f);

// Cold exits on values a loop does not change, tested once. In an innermost
// fast loop, a branch whose condition can be computed on entry (from what LLVM
// moved out of the loop: the type and bounds of an invariant array and index;
// and in a loop that makes no call, from the sharing states and array forms of
// the objects of items it does not change, read on entry: kStateLoad, or kItemState
// where LLVM dropped it) and whose cold side leaves the loop (into the generic copy
// above), or a test of an array's form (kFormTest), is tested in the preheader
// instead, all of them at once: when any would leave, an exact copy of the loop
// runs, which leaves where the loop would have; otherwise the loop runs with those
// branches gone. The conditions are frozen first: one the loop never reaches
// may be poison on entry. The exact copies' form tests are versioned next on the
// arrays' other forms (kCompactSide). Runs on the functions the default pipeline
// has optimized; returns whether the function changed.
bool versionInvariantColdExits(llvm::Function &f, llvm::FunctionAnalysisManager &fam);

// The metadata the lowering puts on a load of the state byte of an object an item holds, for
// versionInvariantColdExits: the offset of the item's header word from its pointer word, and the shift of the type in
// the header word. A loop that makes no call reads such a state on entry, once the item holds an array, a hash, a cell
// or a reference: without a call, no object this thread alone reaches becomes shared.
inline constexpr const char *kStateLoad = "xb.state";
// The module's named metadata that describes such a load where LLVM dropped its kStateLoad (merging two equal loads
// keeps only the metadata kinds LLVM knows): its operand the item's layout as kStateLoad gives it (the header word's
// offset from the pointer word, the type's shift). A load of the byte XB_GC_STATE_BACK bytes before a pointer read
// at a constant offset no smaller than that into an object or a frame is taken for the state of the object an item
// there holds: the test on entry reads the item's type, within that object, before its state.
inline constexpr const char *kItemState = "xb.item.state";

// The metadata the lowering puts on the branch between a local array of items and one of a compact form (its second
// successor), on the array's state byte: weighted as likely for the path of items, but no cold path (a compact array
// is no rare case: splitColdLoopPaths does not leave the fast loop for it), and invariant as the sharing state is.
// versionInvariantColdExits takes it as it takes a cold exit: the loop runs with the path of items alone when the
// array holds items on entry, its exact copy otherwise.
inline constexpr const char *kFormTest = "xb.form";

// Form tests out of loops. An innermost loop whose header is such a test (kFormTest), on a condition the loop does
// not change, is versioned on it: the loop runs with the path of items alone when the test holds on entry, its exact
// copy otherwise (whose test is a plain branch from then on). The test of an array the loop reads then no longer
// stands between the guards before it and the ones after it (LoopGuards.h), which go out of the loop in turn. Runs
// with the guards' rounds; returns whether the function changed.
bool unswitchFormTests(llvm::Function &f, llvm::FunctionAnalysisManager &fam);
// A form test in the exact copy of a loop versioned on its arrays holding items (by this pass or by
// versionInvariantColdExits), which both passes end by versioning on the arrays' other forms: first on none of them
// holding items on entry, the version taking the tests' other sides alone (the paths of compact forms, which a shared
// or a NIL-form array leaves by a call); in that version's copy, one array at a time, its version's own copy then
// marking the array's tests kItemsSide: versioned on the path of items in turn (arrays of different forms).
inline constexpr const char *kCompactSide = "xb.form.compact";
inline constexpr const char *kItemsSide = "xb.form.items";

// The function attribute of the runtime's write barriers (xb_gc_write_item, xb_gc_remember): they
// record what changed for the collector, run no code of the program and share nothing, so the loop passes above do
// not count a call to one as a call.
inline constexpr const char *kBarrierAttr = "xb-barrier";

// The metadata the lowering puts on a branch weighted for the layout alone, whose unlikely side is no cold path either
// (the older ways of a send's cache, which a send that sees several classes takes on most passes): splitColdLoopPaths
// does not leave the fast loop for it.
inline constexpr const char *kWarmEdge = "xb.warm";

} // namespace xb
