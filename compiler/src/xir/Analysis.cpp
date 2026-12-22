// Control flow analyses of xIR functions.
#include "xir/Analysis.h"

#include <algorithm>
#include <unordered_set>

namespace xb::xir {

CFG::CFG(const Function &f) {
  // Depth-first postorder with an explicit stack (functions can be large).
  // Successors are visited last first, so that in reverse postorder a block's
  // first successor (the loop body, the THEN branch) comes right after it and
  // the exits come later: the order is also the layout of the code.
  std::vector<BasicBlock *> post;
  std::unordered_set<const BasicBlock *> seen;
  std::vector<std::pair<BasicBlock *, size_t>> stack;
  BasicBlock *entry = f.entry();
  stack.push_back({entry, 0});
  seen.insert(entry);
  while (!stack.empty()) {
    auto &[b, next] = stack.back();
    size_t count = b->numSuccessors();
    if (next < count) {
      BasicBlock *s = b->successor(count - 1 - next++);
      if (seen.insert(s).second) stack.push_back({s, 0});
      continue;
    }
    post.push_back(b);
    stack.pop_back();
  }
  rpo_.assign(post.rbegin(), post.rend());
  const uint32_t n = (uint32_t)rpo_.size();
  for (uint32_t i = 0; i < n; ++i) index_[rpo_[i]] = i;
  preds_.resize(n);
  for (BasicBlock *b : rpo_)
    for (size_t k = 0; k < b->numSuccessors(); ++k) {
      auto &p = preds_[index_[b->successor(k)]];
      if (std::find(p.begin(), p.end(), b) == p.end()) p.push_back(b);
    }

  // Dominators: the iterative algorithm of Cooper, Harvey and Kennedy over
  // reverse postorder positions.
  constexpr uint32_t none = UINT32_MAX;
  idom_.assign(n, none);
  idom_[0] = 0;
  auto intersect = [&](uint32_t a, uint32_t b) {
    while (a != b) {
      while (a > b) a = idom_[a];
      while (b > a) b = idom_[b];
    }
    return a;
  };
  for (bool changed = true; changed;) {
    changed = false;
    for (uint32_t i = 1; i < n; ++i) {
      uint32_t nd = none;
      for (BasicBlock *p : preds_[i]) {
        uint32_t pi = index_[p];
        if (idom_[pi] == none) continue;
        nd = nd == none ? pi : intersect(pi, nd);
      }
      if (nd != idom_[i]) {
        idom_[i] = nd;
        changed = true;
      }
    }
  }
  // Number the dominator tree depth first: a dominates b exactly when b's
  // numbers fall within a's.
  children_.assign(n, {});
  for (uint32_t i = 1; i < n; ++i) children_[idom_[i]].push_back(rpo_[i]);
  enter_.assign(n, 0);
  leave_.assign(n, 0);
  uint32_t clock = 0;
  std::vector<std::pair<uint32_t, size_t>> walk{{0, 0}};
  enter_[0] = clock++;
  while (!walk.empty()) {
    auto &[node, next] = walk.back();
    if (next < children_[node].size()) {
      uint32_t c = index_[children_[node][next++]];
      enter_[c] = clock++;
      walk.push_back({c, 0});
      continue;
    }
    leave_[node] = clock++;
    walk.pop_back();
  }
}

BasicBlock *CFG::idom(const BasicBlock *b) const {
  uint32_t i = index_.at(b);
  return i == 0 ? nullptr : rpo_[idom_[i]];
}

// Cooper, Harvey and Kennedy: from each predecessor of a join, up the
// dominator tree to the join's immediate dominator.
Frontiers dominanceFrontiers(const CFG &cfg) {
  Frontiers df;
  for (BasicBlock *b : cfg.order()) {
    const auto &preds = cfg.preds(b);
    if (preds.size() < 2) continue;
    BasicBlock *stop = cfg.idom(b);
    for (BasicBlock *p : preds) {
      for (BasicBlock *runner = p; runner != stop; runner = cfg.idom(runner)) {
        auto &set = df[runner];
        if (set.empty() || set.back() != b) set.push_back(b); // b is handled once per runner, in this loop
      }
    }
  }
  return df;
}

Loops::Loops(const CFG &cfg) {
  std::unordered_map<const BasicBlock *, Loop *> byHeader;
  for (BasicBlock *b : cfg.order())
    for (size_t k = 0; k < b->numSuccessors(); ++k) {
      BasicBlock *head = b->successor(k);
      if (!cfg.dominates(head, b)) continue;
      Loop *&loop = byHeader[head];
      if (!loop) {
        loops_.push_back(std::make_unique<Loop>());
        loop = loops_.back().get();
        loop->header = head;
        loop->set_.insert(head);
      }
      std::vector<const BasicBlock *> work{b};
      while (!work.empty()) {
        const BasicBlock *x = work.back();
        work.pop_back();
        if (!loop->set_.insert(x).second) continue;
        for (const BasicBlock *p : cfg.preds(x)) work.push_back(p);
      }
    }
  // Blocks in reverse postorder; a loop's parent is the smallest other loop holding its header.
  std::unordered_map<const BasicBlock *, size_t> position;
  for (size_t i = 0; i < cfg.order().size(); ++i) position[cfg.order()[i]] = i;
  for (auto &l : loops_) {
    for (BasicBlock *b : cfg.order())
      if (l->set_.count(b)) l->blocks.push_back(b);
  }
  for (auto &l : loops_)
    for (auto &other : loops_)
      if (other != l && other->contains(l->header) && (!l->parent || l->parent->blocks.size() > other->blocks.size()))
        l->parent = other.get();
  // Outermost first: by depth, then by the header's position.
  for (auto &l : loops_)
    for (Loop *p = l->parent; p; p = p->parent) ++l->depth;
  std::stable_sort(loops_.begin(), loops_.end(), [&](const std::unique_ptr<Loop> &a, const std::unique_ptr<Loop> &b) {
    return a->depth != b->depth ? a->depth < b->depth : position.at(a->header) < position.at(b->header);
  });
  for (auto &l : loops_) // a deeper loop comes later and wins
    for (BasicBlock *b : l->blocks) innermost_[b] = l.get();
}

const Loop *Loops::innermost(const BasicBlock *b) const {
  auto it = innermost_.find(b);
  return it == innermost_.end() ? nullptr : it->second;
}

bool CFG::dominates(const BasicBlock *a, const BasicBlock *b) const {
  uint32_t ia = index_.at(a), ib = index_.at(b);
  return enter_[ia] <= enter_[ib] && leave_[ib] <= leave_[ia];
}

std::unordered_set<const Function *> reachableFunctions(const Module &m,
                                                       const std::function<bool(const Function &)> &root) {
  std::unordered_set<const Function *> reached;
  std::vector<const Function *> work;
  auto reach = [&](const Function *g) {
    if (g && reached.insert(g).second) work.push_back(g);
  };
  for (auto &g : m.functions)
    if (root(*g)) reach(g.get());
  reach(m.init);
  reach(firstProgramFunction(m));
  for (const Function *g : m.initProcs) reach(g);
  for (const Function *g : m.exitProcs) reach(g);
  for (auto &c : m.classes) {
    reach(c.init);
    reach(c.destructor);
    reach(c.attributes);
    for (auto &method : c.methods) reach(method.fn);
  }
  while (!work.empty()) {
    const Function *g = work.back();
    work.pop_back();
    for (auto &b : g->blocks)
      for (auto &i : b->insts) {
        reach(i->callee.function);
        reach(i->blockFn);
      }
  }
  return reached;
}

Predecessors predecessorTerminators(const Function &f) {
  Predecessors preds;
  for (auto &b : f.blocks) {
    Instruction *t = b->terminator();
    if (!t) continue;
    for (size_t k = 0; k < t->targets.size(); ++k) {
      bool seen = false;
      for (size_t j = 0; j < k; ++j) seen |= t->targets[j].block == t->targets[k].block;
      if (!seen) preds[t->targets[k].block].push_back(t);
    }
  }
  return preds;
}

bool onlyLoaded(const Function &f, const Var *v) {
  if (v->shared) return false;
  for (auto &b : f.blocks)
    for (auto &i : b->insts)
      if (i->var == v && i->op != Op::Load) return false;
  return true;
}

std::unordered_set<const BasicBlock *> unwindTargets(const Function &f) {
  std::unordered_set<const BasicBlock *> out;
  for (auto &b : f.blocks)
    if (b->unwind) out.insert(b->unwind);
  return out;
}

bool isResumable(const Function &f) {
  for (auto &b : f.blocks)
    if (Instruction *t = b->terminator(); t && isSuspension(t->op)) return true;
  return false;
}

bool removeUnreachableBlocks(Function &f) {
  CFG cfg(f);
  if (cfg.order().size() == f.blocks.size()) return false;
  // Uses of values from dead blocks only occur in dead blocks (dominance), so
  // dropping the dead instructions' operands first leaves no dangling user.
  for (auto &b : f.blocks)
    if (!cfg.reachable(b.get()))
      for (auto &i : b->insts) i->dropOperands();
  f.blocks.erase(std::remove_if(f.blocks.begin(), f.blocks.end(),
                                [&](const std::unique_ptr<BasicBlock> &b) { return !cfg.reachable(b.get()); }),
                 f.blocks.end());
  return true;
}

std::vector<Var *> directLocals(const Function &f) {
  std::unordered_map<const Var *, bool> ok;
  for (auto &v : f.vars)
    if (v->kind == Var::Kind::Frame && !v->shared && !v->param) ok[v.get()] = true;
  std::unordered_set<const Var *> used;
  for (auto &b : f.blocks)
    for (auto &i : b->insts) {
      for (const Var *c : i->captures) ok[c] = false;
      if (!i->var) continue;
      used.insert(i->var);
      bool direct = (i->op == Op::Load || i->op == Op::Store) && i->access == Access::Direct;
      if (!direct) ok[i->var] = false;
    }
  std::vector<Var *> out;
  for (auto &v : f.vars)
    if (ok[v.get()] && used.count(v.get())) out.push_back(v.get());
  return out;
}

bool openInlineBodies(const CFG &cfg, InlineBodies &at) {
  at.clear();
  bool nested = true;
  for (const BasicBlock *b : cfg.order()) {
    std::vector<const Function *> open = at[b]; // the entry's: none
    for (auto &i : b->insts) {
      if (i->op == Op::InlineEnter) open.push_back(i->blockFn);
      else if (i->op == Op::InlineLeave && open.empty()) nested = false;
      else if (i->op == Op::InlineLeave) open.pop_back();
      else if ((i->op == Op::Ret || isSuspension(i->op)) && !open.empty()) nested = false;
    }
    for (size_t k = 0; k < b->numSuccessors(); ++k)
      if (auto [it, first] = at.try_emplace(b->successor(k), open); !first && it->second != open) nested = false;
  }
  return nested;
}

} // namespace xb::xir
