#pragma once

#include "xir/IR.h"

#include <functional>
#include <memory>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace xb::xir {

// The control flow graph of a function: blocks reachable from the entry in
// reverse postorder, their predecessors, and the dominator tree (dominance
// queries in constant time from the tree's entry and exit numbers).
class CFG {
public:
  explicit CFG(const Function &f);

  const std::vector<BasicBlock *> &order() const { return rpo_; }      // reachable blocks, reverse postorder
  bool reachable(const BasicBlock *b) const { return index_.count(b) != 0; }
  const std::vector<BasicBlock *> &preds(const BasicBlock *b) const { return preds_[index_.at(b)]; }
  bool dominates(const BasicBlock *a, const BasicBlock *b) const;
  BasicBlock *idom(const BasicBlock *b) const; // null for the entry
  const std::vector<BasicBlock *> &children(const BasicBlock *b) const { return children_[index_.at(b)]; }

private:
  std::vector<BasicBlock *> rpo_;
  std::unordered_map<const BasicBlock *, uint32_t> index_;   // position in rpo_
  std::vector<std::vector<BasicBlock *>> preds_;              // by position
  std::vector<uint32_t> idom_;                                // by position; the entry is its own
  std::vector<std::vector<BasicBlock *>> children_;           // in the dominator tree, by position
  std::vector<uint32_t> enter_, leave_;                       // dominator tree numbering, by position
};

// For every block, the blocks where its dominance ends: the joins it reaches
// without dominating them (where a definition in it meets other ones).
using Frontiers = std::unordered_map<const BasicBlock *, std::vector<BasicBlock *>>;
Frontiers dominanceFrontiers(const CFG &cfg);

// A natural loop: a header that dominates the source of an edge to it, with the blocks from which that source is
// reached without passing the header; the loops of one header are one. Unwind edges count: an unwind block reached
// from inside a loop that leads back to its header is in it.
class Loop {
public:
  BasicBlock *header = nullptr;
  std::vector<BasicBlock *> blocks; // in reverse postorder: the header first
  Loop *parent = nullptr;           // the innermost loop around it
  unsigned depth = 1;               // 1 for an outermost loop

  bool contains(const BasicBlock *b) const { return set_.count(b) != 0; }

private:
  friend class Loops;
  std::unordered_set<const BasicBlock *> set_;
};

// The natural loops of a function, outermost first (a loop before those inside it), and the innermost loop of each
// block.
class Loops {
public:
  explicit Loops(const CFG &cfg);
  const std::vector<std::unique_ptr<Loop>> &all() const { return loops_; }
  const Loop *innermost(const BasicBlock *b) const; // null outside every loop
  unsigned depth(const BasicBlock *b) const {       // the loops around it, 0 outside every loop
    const Loop *l = innermost(b);
    return l ? l->depth : 0;
  }

private:
  std::vector<std::unique_ptr<Loop>> loops_;
  std::unordered_map<const BasicBlock *, Loop *> innermost_;
};

// The LOCALs that are not shared, not parameters, and only loaded and stored
// directly (a FOR EACH variable is not: it holds the loop's reference): what
// only the function sees, through its own loads and stores.
std::vector<Var *> directLocals(const Function &f);

// Whether variable `v` of `f` is only read: loaded, never written, passed by reference or captured (not shared).
bool onlyLoaded(const Function &f, const Var *v);

// The blocks something unwinds to (BasicBlock::unwind): reached without a branch, from inside the blocks that unwind.
std::unordered_set<const BasicBlock *> unwindTargets(const Function &f);

// A resumable function (a generator's or an ASYNC function's resume function): one of its blocks ends in a
// suspension (gen.yield, async.suspend, async.yield). Its values live in its frame between steps (Resumable.cpp).
bool isResumable(const Function &f);

// Removes the blocks the entry cannot reach (code after RETURN, EXIT, LOOP).
bool removeUnreachableBlocks(Function &f); // true when it removed some

// The terminators that branch to each block, once per terminator however many
// of its edges go there; a pass that redirects edges keeps it up to date.
using Predecessors = std::unordered_map<const BasicBlock *, std::vector<Instruction *>>;
Predecessors predecessorTerminators(const Function &f);

// The module's functions that may run: those reached, through calls, references (a func.ref's callee) and the
// codeblocks they make, from the roots: each function `root` keeps, the module's initialization, its first program
// function (the program's entry), its INIT and EXIT procedures, and its classes' INIT values, destructors and methods.
std::unordered_set<const Function *> reachableFunctions(const Module &m,
                                                       const std::function<bool(const Function &)> &root);

// The functions of the inlined bodies open where each reachable block starts, outermost first: an inlined body is
// entered at its start (inline.enter) and left at its end (inline.leave). False when they do not nest so (a leave
// with none open, two paths into a block with different ones open, a return or yield with one open). Paths through
// two copies of one body (typed-continuations) have the same ones open.
using InlineBodies = std::unordered_map<const BasicBlock *, std::vector<const Function *>>;
bool openInlineBodies(const CFG &cfg, InlineBodies &at);

// Walks the reachable blocks with the inlined bodies open at each point, innermost last, one set of T each: the sets
// a block starts with join those of the paths into it, and the walk repeats until no set and nothing `visit` (which
// steps through a block, pushing a set at inline.enter and popping it at inline.leave) records changes.
template <class T, class Visit> void walkBodies(const CFG &cfg, Visit visit) {
  using Open = std::vector<std::unordered_set<T>>;
  std::unordered_map<const BasicBlock *, Open> at;
  for (bool changed = true; changed;) {
    changed = false;
    for (BasicBlock *b : cfg.order()) {
      Open open = at[b];
      changed |= visit(*b, open);
      for (size_t k = 0; k < b->numSuccessors(); ++k) {
        Open &next = at[b->successor(k)];
        if (next.size() < open.size()) next.resize(open.size());
        for (size_t d = 0; d < open.size(); ++d) {
          size_t before = next[d].size();
          next[d].insert(open[d].begin(), open[d].end());
          changed |= next[d].size() != before;
        }
      }
    }
  }
}

} // namespace xb::xir
