// Changes to the shape of functions that passes share (see Transform.h).
#include "xir/Transform.h"

#include "xir/Builder.h"

#include <algorithm>
#include <functional>
#include <map>

namespace xb::xir {

Constant *copyConstant(Function &f, const Constant &c) {
  f.constants.push_back(std::make_unique<Constant>(c.lit, c.type()));
  Constant *n = f.constants.back().get();
  n->logical = c.logical;
  n->ival = c.ival;
  n->dval = c.dval;
  n->width = c.width;
  n->dec = c.dec;
  n->str = c.str;
  return n;
}


BasicBlock *splitAfter(Function &f, BasicBlock *b, size_t k) { return splitBefore(f, b, k + 1); }

BasicBlock *splitBefore(Function &f, BasicBlock *b, size_t k) {
  BasicBlock *tail = f.addBlock(b->name);
  tail->unwind = b->unwind;
  for (size_t j = k; j < b->insts.size(); ++j) {
    b->insts[j]->parent = tail;
    tail->insts.push_back(std::move(b->insts[j]));
  }
  b->insts.resize(k);
  Builder builder(&f);
  builder.setBlock(b);
  builder.br(tail);
  return tail;
}

BlockCopy copyBlocks(Function &f, const std::vector<BasicBlock *> &originals, const std::string &suffix,
                     const std::function<Value *(Value *)> &outside) {
  BlockCopy c;
  for (BasicBlock *b : originals) {
    BasicBlock *nb = f.addBlock(b->name + suffix);
    c.blocks[b] = nb;
    c.ends[b] = nb;
    c.order.push_back(b);
    for (auto &p : b->params) {
      c.values[p.get()] = nb->addParam(p->type());
      c.pairs.push_back({p.get(), c.values[p.get()]});
    }
  }
  for (BasicBlock *b : originals) // every instruction first: operands may come from later blocks
    for (auto &ip : b->insts) {
      const Instruction &i = *ip;
      auto ni = std::make_unique<Instruction>(i.op, i.type(), c.blocks[b]);
      ni->loc = i.loc;
      ni->copyData(i);
      c.values[&i] = ni.get();
      c.pairs.push_back({ip.get(), ni.get()});
      c.blocks[b]->insts.push_back(std::move(ni));
    }
  auto of = [&](Value *v) {
    auto it = c.values.find(v);
    return it != c.values.end() ? it->second : outside ? outside(v) : v;
  };
  for (BasicBlock *b : originals) {
    BasicBlock *nb = c.blocks[b];
    nb->unwind = b->unwind ? (c.blocks.count(b->unwind) ? c.blocks[b->unwind] : b->unwind) : nullptr;
    for (size_t k = 0; k < b->insts.size(); ++k) {
      const Instruction &i = *b->insts[k];
      Instruction &ni = *nb->insts[k];
      for (Value *v : i.operands()) ni.addOperand(of(v));
      for (size_t t = 0; t < i.targets.size(); ++t) {
        auto in = c.blocks.find(i.targets[t].block);
        ni.targets.push_back({in == c.blocks.end() ? i.targets[t].block : in->second, {}});
        for (Value *v : i.targets[t].args) ni.addTargetArg(t, of(v));
      }
    }
  }
  return c;
}

Value *undefinedValue(Function &f, Type t) {
  Builder b(&f);
  switch (t) {
  case Type::Bool: return b.boolean(false);
  case Type::I64: return b.i64(0);
  default: return b.nil();
  }
}

static size_t countEdges(const Instruction &t, const BasicBlock *b) {
  size_t n = 0;
  for (const Target &tg : t.targets) n += tg.block == b;
  return n;
}

Value *SSAUpdater::atEnd(BasicBlock *b) {
  auto it = atEnd_.find(b);
  return it != atEnd_.end() ? it->second : atStart(b);
}

Value *SSAUpdater::atStart(BasicBlock *b) {
  auto it = reaching_.find(b);
  if (it != reaching_.end()) return it->second;
  auto in = preds_.find(b);
  if (in == preds_.end() || in->second.empty()) return reaching_[b] = undefinedValue(f_, type_);
  const std::vector<Instruction *> &terms = in->second;
  if (terms.size() == 1 && countEdges(*terms[0], b) == 1) {
    Value *v = atEnd(terms[0]->parent);
    reaching_[b] = v;
    return v;
  }
  BlockParam *p = b->addParam(type_);
  placed_.push_back(p);
  reaching_[b] = p; // before the arguments: a loop's branch back passes the parameter itself
  for (Instruction *t : terms)
    for (size_t k = 0; k < t->targets.size(); ++k)
      if (t->targets[k].block == b) t->addTargetArg(k, atEnd(t->parent));
  return p;
}

void SSAUpdater::rewriteUse(Instruction *u, Value *from) {
  Value *v = atStart(u->parent);
  if (v != from) u->replaceUses(from, v);
}

void removeTrivialParams(std::vector<BlockParam *> &placed, const Predecessors &preds) {
  for (bool changed = true; changed;) {
    changed = false;
    for (BlockParam *&p : placed) {
      if (!p) continue;
      auto in = preds.find(p->block);
      if (in == preds.end()) continue;
      Value *same = nullptr;
      bool trivial = true;
      for (Instruction *t : in->second)
        for (const Target &tg : t->targets) {
          if (tg.block != p->block) continue;
          Value *a = tg.args[p->index];
          if (a == p || (same && sameValue(a, same))) continue;
          if (same) trivial = false;
          same = a;
        }
      if (!trivial || !same) continue;
      BasicBlock *b = p->block;
      size_t k = p->index;
      p->replaceAllUsesWith(same);
      b->removeArgs(k, in->second);
      b->eraseParam(k);
      p = nullptr;
      changed = true;
    }
  }
}

bool selfContained(const std::vector<BasicBlock *> &body, const Module &from, const Module &to) {
  auto isStatic = [](const Var *v) { return v && v->kind == Var::Kind::Static; };
  bool classes = !from.xblibrary.empty();
  for (const BasicBlock *b : body)
    for (auto &i : b->insts) {
      if (i->classIndex >= 0 || i->op == Op::ClassNew) {
        ClassRef r = classAt(from, i->classIndex);
        if (!classes || !r.module || classIndexIn(to, r.module, r.index) < 0) return false;
      }
      if (isStatic(i->var) || std::any_of(i->captures.begin(), i->captures.end(), isStatic) ||
          i->op == Op::MakeBlock ||
          (i->callee.function && (!i->callee.function->carried || !i->callee.function->paramTypes.empty() ||
                                  !i->callee.function->paramClasses.empty())))
        return false;
    }
  return true;
}

void remapClasses(const BlockCopy &copy, const Module &from, const Module &to) {
  for (auto [orig, made] : copy.pairs)
    if (made->kind() == Value::Kind::Instruction)
      if (auto *i = static_cast<Instruction *>(made); i->classIndex >= 0) {
        ClassRef r = classAt(from, i->classIndex);
        i->classIndex = classIndexIn(to, r.module, r.index);
      }
}

bool heldUnseen(const Value *v) { return asConstant(v) || asInstruction(v, Op::MakeBlock); }

void eraseInstruction(Instruction *i) {
  BasicBlock *b = i->parent;
  b->insts.erase(std::find_if(b->insts.begin(), b->insts.end(), [&](auto &p) { return p.get() == i; }));
}

bool plainVar(const Var *v) { return v && v->kind == Var::Kind::Frame && !mayBeInCell(*v); }

void copyVarFacts(Function &f, const Var &from, Var &to) {
  to.table = from.table;
  to.declared = from.declared;
  to.items.clear();
  for (const Constant *c : from.items) to.items.push_back(copyConstant(f, *c));
}

VarMap bodyVars(Function &f, const Function &callee, const std::vector<Value *> &args,
                const std::vector<Var *> &captures, uint32_t firstVar) {
  VarMap vars;
  for (auto &v : callee.vars) {
    if (v->kind == Var::Kind::Capture) {
      vars[v.get()] = captures.at(v->index);
      continue;
    }
    if (v->index < firstVar) continue;
    Var *nv = f.addFrameVar(v->name);
    size_t k = v->index - firstVar; // its argument, for a parameter
    nv->param = v->param && (v->index >= callee.numParams || (k < args.size() && isReference(args[k])));
    nv->shared = v->shared;
    copyVarFacts(f, *v, *nv);
    vars[v.get()] = nv;
  }
  return vars;
}

void useBodyVars(const BlockCopy &copy, const VarMap &vars) {
  auto varOf = [&](Var *v) { // the module's STATICs stay
    auto it = vars.find(v);
    return it == vars.end() ? v : it->second;
  };
  for (auto [orig, dup] : copy.pairs) {
    if (dup->kind() != Value::Kind::Instruction) continue;
    auto *ni = static_cast<Instruction *>(dup);
    if (ni->var) {
      ni->var = varOf(ni->var);
      if (plainVar(ni->var) && ni->access == Access::MaybeRef) ni->access = Access::Direct;
    }
    for (Var *&c : ni->captures) c = varOf(c);
  }
}

std::unordered_set<const Var *> aliasReferenceParams(const Function &f, const Function &callee,
                                                     const std::vector<Value *> &args, VarMap &vars) {
  std::unordered_set<const Var *> aliased;
  if (callee.readsArgs) return aliased;
  // The caller's variables that may hold a FOR EACH loop's reference, whose `@` passes a copy of it (the current
  // element, xb_ref_of): a parameter (its caller's copy), a loop's variable.
  std::unordered_set<const Var *> loops;
  for (auto &b : f.blocks)
    for (auto &i : b->insts)
      if (i->var && (i->access == Access::ThroughRef || i->op == Op::EachInCell || i->op == Op::EachEnter ||
                     i->op == Op::EachMove || i->op == Op::EachLeave))
        loops.insert(i->var);
  for (auto &v : callee.vars) {
    if (v->kind != Var::Kind::Frame || !v->param || v->index >= callee.numParams || v->index >= args.size()) continue;
    const Instruction *ref = asInstruction(args[v->index], Op::RefVar);
    if (ref && ref->var->kind == Var::Kind::Frame && !ref->var->param && !loops.count(ref->var))
      aliased.insert(v.get());
  }
  for (auto &b : callee.blocks)
    for (auto &i : b->insts) {
      if (i->op != Op::MakeBlock) // params.ref tests whether they hold references: the caller's variable holds none
        for (const Var *c : i->captures) aliased.erase(c);
      if (!i->var || !aliased.count(i->var)) continue;
      // `@` of it passes the cell the caller's variable is in, as of the reference it held
      bool through = (i->op == Op::Load || i->op == Op::Store || i->op == Op::Barrier) && i->access == Access::MaybeRef;
      if (!through && i->op != Op::RefVar) aliased.erase(i->var);
    }
  for (const Var *v : aliased) vars[v] = asInstruction(args[v->index], Op::RefVar)->var;
  return aliased;
}

void enterBody(Builder &b, const Function &callee, const VarMap &vars, const std::vector<Value *> &args,
               uint32_t firstVar, const std::unordered_set<const Var *> *aliased) {
  for (auto &v : callee.vars) {
    if (v->kind != Var::Kind::Frame || v->index < firstVar || (aliased && aliased->count(v.get()))) continue;
    size_t k = v->index - firstVar;
    bool given = v->param && v->index < callee.numParams && k < args.size();
    b.store(vars.at(v.get()), Access::Direct, given ? args[k] : b.nil());
  }
}

void leaveBody(Builder &b, const Function &callee, const VarMap &vars, const std::unordered_set<const Var *> *aliased) {
  for (auto &v : callee.vars)
    if (auto it = vars.find(v.get());
        v->kind == Var::Kind::Frame && it != vars.end() && !(aliased && aliased->count(v.get())))
      b.store(it->second, Access::Direct, b.nil());
}

BasicBlock *unwindBody(Function &f, const Function &callee, BlockCopy &copy, BasicBlock *handler) {
  if (!handler) return nullptr;
  Builder builder(&f);
  std::map<std::vector<const Function *>, BasicBlock *> pads; // the callee's bodies open -> the block leaving them
  std::function<BasicBlock *(std::vector<const Function *>)> padFor = [&](std::vector<const Function *> open) {
    if (auto it = pads.find(open); it != pads.end()) return it->second;
    BasicBlock *pad = f.addBlock("inline.unwind");
    pads[open] = pad;
    builder.setBlock(pad);
    builder.inlineLeave();
    if (open.empty()) {
      builder.br(handler);
    } else {
      open.pop_back();
      BasicBlock *next = padFor(open);
      builder.setBlock(pad);
      builder.br(next);
    }
    return pad;
  };
  CFG cfg(callee);
  InlineBodies at;
  openInlineBodies(cfg, at);
  for (const BasicBlock *orig : copy.order) { // in a stable order: the pieces and pads are new blocks
    std::vector<const Function *> open = at.count(orig) ? at.at(orig) : std::vector<const Function *>{};
    BasicBlock *piece = copy.blocks.at(orig);
    for (size_t k = 0; k < piece->insts.size();) {
      const Instruction &i = *piece->insts[k];
      bool enter = i.op == Op::InlineEnter, leave = i.op == Op::InlineLeave;
      if (!enter && !leave) {
        ++k;
        continue;
      }
      if (k > 0) { // what comes before runs with the bodies open so far
        piece->unwind = padFor(open);
        piece = splitBefore(f, piece, k);
        k = 0;
        continue;
      }
      if (enter) open.push_back(i.blockFn);
      else if (!open.empty()) open.pop_back();
      k = 1;
    }
    piece->unwind = padFor(open);
    copy.ends[orig] = piece;
  }
  return padFor({});
}

std::vector<BlockParam *> joinDefinitions(Function &f, const std::vector<Definitions> &defs,
                                         const std::unordered_set<const BasicBlock *> &inside) {
  CFG now(f);
  Predecessors preds;
  for (auto &[b, terms] : predecessorTerminators(f))
    for (Instruction *t : terms)
      if (now.reachable(t->parent)) preds[b].push_back(t);
  std::vector<BlockParam *> placed;
  for (const Definitions &d : defs) {
    Value *orig = d.front().second;
    std::vector<Instruction *> after;
    for (Instruction *u : orig->users())
      if (!inside.count(u->parent) && now.reachable(u->parent)) after.push_back(u);
    if (after.empty()) continue;
    SSAUpdater up(f, orig->type(), preds, placed);
    for (auto &[block, value] : d) up.addAvailable(block, value);
    std::unordered_set<Instruction *> done;
    for (Instruction *u : after)
      if (done.insert(u).second) up.rewriteUse(u, orig);
  }
  removeTrivialParams(placed, preds);
  placed.erase(std::remove(placed.begin(), placed.end(), nullptr), placed.end());
  return placed;
}

} // namespace xb::xir
