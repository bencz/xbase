#include "sema/Sema.h"

#include "common/Text.h"
#include "xbrt.h" // type tags, xb_type_class_name

#include <algorithm>
#include <cctype>
#include <set>

namespace xb {

struct Sema::Scope {
  uint32_t next = 0;
  unsigned loopDepth = 0;
  unsigned switchDepth = 0;
  unsigned blockDepth = 0;       // nesting inside a statement's body
  bool seenExecutable = false;   // declarations must precede executable statements
  // Inside a part RETURN, EXIT and LOOP may not leave (a BEGIN SEQUENCE's body, the Clipper rule; ALWAYS and
  // FINALLY, which run while a request may wait to go on): its name, and the loops and SWITCHes around it.
  const char *fence = nullptr;
  unsigned fenceLoops = 0, fenceSwitches = 0;
  bool inBlock = false;          // the statements of an extended codeblock
  bool inAlways = false;         // any part of a BEGIN SEQUENCE with ALWAYS or a TRY with FINALLY: YIELD cannot
                                 // suspend there, since a generator left before its end would never run that code
  bool inAwaitEach = false;      // the body of an AWAIT FOR EACH: YIELD there only in an asynchronous generator
};

static void literalStrings(ExprPtr &e);

// Calls `visit` with each argument of the attributes a class's ClassDecl::attributeValues returns (sema/Classes: one
// RETURN of an array of lists of { cName, { args } }).
template <typename Visit> static void forEachAttributeArgument(FuncDecl &values, Visit visit) {
  static std::vector<ExprPtr> none;
  auto elements = [](const ExprPtr &e) -> std::vector<ExprPtr> & {
    return e && e->kind == ExprKind::ArrayLit ? static_cast<ArrayLitExpr &>(*e).elems : none;
  };
  if (values.body.size() != 1 || values.body[0]->kind != StmtKind::Return) return;
  for (ExprPtr &list : elements(static_cast<ReturnStmt &>(*values.body[0]).value))
    for (ExprPtr &entry : elements(list)) {
      std::vector<ExprPtr> &pair = elements(entry);
      if (pair.size() == 2)
        for (ExprPtr &arg : elements(pair[1])) visit(arg);
    }
}

void Sema::run(Module &m) {
  module_ = &m;
  frames_.push_back({{}, {}, {}, {}, nullptr, nullptr}); // the file's STATICs and MEMVARs
  Scope fileScope;
  for (LocalDecl &d : m.fileStatics) declare(d, true, fileScope);
  for (const LocalDecl &d : m.fileMemvars) declareMemvar(d);
  for (const auto &st : m.fileFields)
    for (const LocalDecl &d : st->decls) declareField(d, st->fieldAlias);
  for (const LocalDecl &d : m.fileAreas) declareArea(d);
  for (auto &c : m.classes) // a string of an attribute's argument is as written, as a STATIC's initializer's
    if (c->attributeValues) forEachAttributeArgument(*c->attributeValues, [](ExprPtr &e) { literalStrings(e); });
  std::unordered_map<std::string, SourceLoc> seen;
  for (auto &f : m.funcs) {
    // INIT and EXIT procedures have names of their own: nothing calls them.
    auto [it, fresh] = f->startup == FuncDecl::Startup::None ? seen.emplace(f->name, f->loc)
                                                             : std::pair{seen.end(), true};
    if (!fresh) {
      diag_.error(f->loc, "function '" + f->name + "' is already defined");
      diag_.note(it->second, "previous definition is here");
    }
    func(*f);
  }
  for (auto &c : m.classes)
    if (c->attributeValues) attributeArguments(*c->attributeValues);
  frames_.pop_back();
}

// The arguments of the attributes `values` (a class's ClassDecl::attributeValues) returns, resolved: each must be a
// constant, as a STATIC's initializer.
void Sema::attributeArguments(FuncDecl &values) {
  forEachAttributeArgument(values, [&](ExprPtr &e) {
    if (!constantInit(*e, 0))
      diag_.error(e->loc, "an attribute's argument must be constant: a literal, an array or hash of constants, a "
                          "codeblock or a function reference");
  });
}

// A STATIC is initialized once, before the program starts, so its initializer
// must be constant after folding: literals, arrays of constants, codeblocks
// whose variables are their parameters and STATICs (Clipper rule).
// Where a constant is required (a STATIC's initializer, a CASE of SWITCH), a
// string with `&name` in it is the string as written: nothing is substituted
// there, as in Clipper (a STATIC gets its value before any memory variable
// exists). Codeblocks keep theirs: they run later.
static void literalStrings(ExprPtr &e) {
  switch (e->kind) {
  case ExprKind::MacroText:
    e = std::make_unique<StringExpr>(e->loc, static_cast<MacroTextExpr &>(*e).value);
    break;
  case ExprKind::ArrayLit:
    for (auto &el : static_cast<ArrayLitExpr &>(*e).elems) literalStrings(el);
    break;
  case ExprKind::HashLit: {
    auto &h = static_cast<HashLitExpr &>(*e);
    for (size_t k = 0; k < h.keys.size(); ++k) {
      literalStrings(h.keys[k]);
      literalStrings(h.values[k]);
    }
    break;
  }
  default:
    break;
  }
}

bool Sema::constantInit(const Expr &e, unsigned blockDepth) const {
  switch (e.kind) {
  case ExprKind::Nil: case ExprKind::Logical: case ExprKind::Number: case ExprKind::String:
    return true;
  case ExprKind::ArrayLit:
    for (auto &el : static_cast<const ArrayLitExpr &>(e).elems)
      if (!constantInit(*el, blockDepth)) return false;
    return true;
  case ExprKind::HashLit: {
    auto &h = static_cast<const HashLitExpr &>(e);
    for (size_t k = 0; k < h.keys.size(); ++k)
      if (!constantInit(*h.keys[k], blockDepth) || !constantInit(*h.values[k], blockDepth)) return false;
    return true;
  }
  case ExprKind::Block:
    if (static_cast<const BlockExpr &>(e).extended) return false; // statements: they may do anything
    for (auto &b : static_cast<const BlockExpr &>(e).body)
      if (!constantInit(*b, blockDepth + 1)) return false;
    return true;
  case ExprKind::Ref: { // @name(), a function reference; @x only inside a codeblock
    const Expr &target = *static_cast<const RefExpr &>(e).target;
    return (target.kind == ExprKind::Call && static_cast<const CallExpr &>(target).reference) || blockDepth > 0;
  }
  case ExprKind::Var: // a codeblock's own parameters and STATICs; a captured LOCAL has no value yet
    return blockDepth > 0 && static_cast<const VarExpr &>(e).where != VarWhere::Capture;
  default: // anything else runs code: allowed only inside a codeblock body
    return blockDepth > 0;
  }
}

// LOCAL and STATIC declarations. A LOCAL's initializer is resolved before
// its name is visible; a STATIC is visible in its own initializer, so a
// codeblock stored in it can call itself.
namespace {

// The type tag of a literal (a constant, an array, hash or codeblock literal), or -1 for another expression.
int literalTag(const Expr &e) {
  switch (e.kind) {
  case ExprKind::Logical: return XB_T_LOGICAL;
  case ExprKind::Number: {
    const auto &n = static_cast<const NumberExpr &>(e);
    return n.isUnsigned ? XB_T_UINT : n.isInt ? XB_T_INT : XB_T_DOUBLE;
  }
  case ExprKind::String: return XB_T_STRING;
  case ExprKind::ArrayLit: return XB_T_ARRAY;
  case ExprKind::HashLit: return XB_T_HASH;
  case ExprKind::Block: return XB_T_BLOCK;
  default: return -1;
  }
}

} // namespace

void Sema::declare(LocalDecl &d, bool isStatic, Scope &s) {
  if (!isStatic && d.init) expr(*d.init, s);
  if (int tag = d.init && d.declared.tags ? literalTag(*d.init) : -1; tag >= 0 && !(d.declared.tags & (1u << tag)))
    diag_.warning(d.init->loc, "'" + d.name + "' is declared with another type than its initializer's, " +
                                   (tag == XB_T_UINT ? "UNSIGNED" : xb_type_class_name((uint32_t)tag)) +
                                   " (AS is a hint: the value is kept)");
  bool duplicate = frames_.back().names.count(d.name) != 0 || frames_.back().memvars.count(d.name) != 0 ||
                   frames_.back().fields.count(d.name) != 0 || frames_.back().areas.count(d.name) != 0;
  if (duplicate) {
    diag_.error(d.loc, "'" + d.name + "' is already declared");
  } else if (isStatic) {
    d.slot = (uint32_t)module_->statics.size();
    module_->statics.push_back(&d);
    frames_.back().names.emplace(d.name, Binding{VarWhere::Static, d.slot});
  } else {
    d.slot = s.next++;
    frames_.back().names.emplace(d.name, Binding{VarWhere::Frame, d.slot});
  }
  if (isStatic && d.init) {
    literalStrings(d.init);
    expr(*d.init, s);
    if (!constantInit(*d.init, 0))
      diag_.error(d.init->loc, "illegal initializer for STATIC '" + d.name + "': it must be constant");
  }
}

// MEMVAR: the name is a memory variable in the frame (the file, or a
// function); it cannot also be one of the frame's LOCALs, parameters or
// STATICs.
void Sema::declareMemvar(const LocalDecl &d) {
  if (frames_.back().names.count(d.name) || frames_.back().fields.count(d.name) || frames_.back().areas.count(d.name))
    diag_.error(d.loc, "'" + d.name + "' is already declared");
  frames_.back().memvars.insert(d.name);
}

// FIELD: the name is a field of the work area of `alias` (the current one for "") in the frame, as MEMVAR makes one
// a memory variable.
void Sema::declareField(const LocalDecl &d, const std::string &alias) {
  if (frames_.back().names.count(d.name) || frames_.back().memvars.count(d.name) || frames_.back().areas.count(d.name))
    diag_.error(d.loc, "'" + d.name + "' is already declared");
  frames_.back().fields[d.name] = alias;
}

// AREA: the name is the WorkArea object of the open area of that alias in the frame (docs/data.md), read only.
void Sema::declareArea(const LocalDecl &d) {
  Frame &f = frames_.back();
  if (f.names.count(d.name) || f.memvars.count(d.name) || f.fields.count(d.name))
    diag_.error(d.loc, "'" + d.name + "' is already declared");
  f.areas.insert(d.name);
}

// PRIVATE, PUBLIC and PARAMETERS create memory variables: the name cannot be a
// LOCAL or parameter of the function, and is no longer undeclared there.
void Sema::createdMemvar(const LocalDecl &d) {
  if (frames_.back().names.count(d.name)) diag_.error(d.loc, "'" + d.name + "' is already declared");
  frames_.back().created.insert(d.name);
}

bool Sema::memvarCreated(const std::string &name) const {
  for (const Frame &f : frames_)
    if (f.created.count(name)) return true;
  return false;
}

// A function that may start the program (the driver's choice): a public MAIN, or the first function of its module.
bool Sema::mayStart(const FuncDecl &f) const {
  if (f.startup != FuncDecl::Startup::None || f.member != FuncDecl::Member::None) return false;
  if (f.name == "MAIN" && !f.isStatic) return true;
  for (const auto &g : module_->funcs)
    if (g->startup == FuncDecl::Startup::None && g->member == FuncDecl::Member::None) return g.get() == &f;
  return false;
}

void Sema::func(FuncDecl &f) {
  curFunc_ = &f;
  Scope s;
  // The task an ASYNC function runs for, the enumerator a generator runs for.
  if (f.async) f.params.insert(f.params.begin(), Param{f.loc, "(TASK)", {}});
  else if (f.generator) f.params.insert(f.params.begin(), Param{f.loc, "(GENERATOR)", {}});
  frames_.push_back({{}, {}, {}, {}, &f.boxed, nullptr});
  for (const Param &p : f.params) {
    if (!frames_.back().names.emplace(p.name, Binding{VarWhere::Frame, s.next}).second)
      diag_.error(p.loc, "duplicate parameter '" + p.name + "'");
    else ++s.next;
  }
  block(f.body, s);
  const char *what = f.async ? "an ASYNC function" : "a generator";
  if (f.resumable() && f.variadic) diag_.error(f.loc, std::string(what) + " cannot take '...'");
  if (f.resumable() && f.readsArgs) // its frame is the resume function's, whose argument is the enumerator or task
    diag_.error(f.loc, std::string(what) + " cannot read its arguments as received (PCount(), PValue(), PARAMETERS)");
  f.numLocals = s.next;
  f.boxed.resize(f.numLocals);
  frames_.pop_back();
  curFunc_ = nullptr;
}

void Sema::markBoxed(Frame &f, uint32_t slot) {
  std::vector<bool> &boxed = *f.boxed;
  if (boxed.size() <= slot) boxed.resize(slot + 1);
  boxed[slot] = true;
}

// A STATIC passed by reference or made a FOR EACH variable: its storage may hold a cell (Module::staticsInCell).
void Sema::markStaticInCell(uint32_t slot) {
  std::vector<bool> &inCell = module_->staticsInCell;
  if (inCell.size() <= slot) inCell.resize(slot + 1);
  inCell[slot] = true;
}

// Whether `name` is a LOCAL, STATIC or parameter where the code is (a MEMVAR
// declaration of the name wins, as in resolve).
bool Sema::declaredVariable(const std::string &name) const {
  for (size_t fi = frames_.size(); fi-- > 0;) {
    if (frames_[fi].names.count(name)) return true;
    if (frames_[fi].memvars.count(name)) return false;
  }
  return false;
}

// Finds a variable in the current frame or an enclosing one. A variable of the
// enclosing function is captured: it is marked shared in its frame, and every codeblock
// between there and here gets a capture that passes its cell along. Parameters
// of an enclosing codeblock cannot be captured.
bool Sema::resolve(VarExpr &v) {
  if (v.memvarAlias) {
    v.where = VarWhere::Memvar;
    return true;
  }
  for (size_t fi = frames_.size(); fi-- > 0;) {
    auto it = frames_[fi].names.find(v.name);
    if (it == frames_[fi].names.end()) {
      if (auto field = frames_[fi].fields.find(v.name); field != frames_[fi].fields.end()) {
        v.where = VarWhere::Field; // FIELD in this frame, as MEMVAR
        v.alias = field->second;
        return true;
      }
      if (frames_[fi].areas.count(v.name)) {
        v.where = VarWhere::Area; // AREA in this frame, as MEMVAR
        return true;
      }
      if (!frames_[fi].memvars.count(v.name)) continue;
      v.where = VarWhere::Memvar; // MEMVAR in this frame: before a STATIC of an enclosing one
      return true;
    }
    uint32_t slot = it->second.index;
    if (it->second.where == VarWhere::Static) { // module storage: no capture needed
      v.where = VarWhere::Static;
      v.slot = slot;
      return true;
    }
    if (fi + 1 == frames_.size()) {
      v.where = VarWhere::Frame;
      v.slot = slot;
      return true;
    }
    markBoxed(frames_[fi], slot); // a codeblock's parameters and LOCALs too (Clipper reaches only a function's)
    BlockExpr::Capture cap{false, slot};
    for (size_t k = fi + 1; k < frames_.size(); ++k) {
      auto &caps = frames_[k].block->captures;
      auto pos = std::find(caps.begin(), caps.end(), cap);
      uint32_t index = (uint32_t)(pos - caps.begin());
      if (pos == caps.end()) caps.push_back(cap);
      cap = {true, index};
    }
    v.where = VarWhere::Capture;
    v.slot = cap.index;
    return true;
  }
  return false;
}

// Super:message, in a method where no variable is named Super, and
// Self:Super:message (::Super:message) in a method, send the ancestors'
// member to Self; elsewhere they are ordinary sends.
void Sema::superSend(SendExpr &m) {
  bool inMethod = curFunc_ && curFunc_->ofClass;
  if (m.object->kind == ExprKind::Var) {
    auto &object = static_cast<VarExpr &>(*m.object);
    if (!inMethod || resolve(object) || memvarCreated(object.name)) {
      m.super = false;
      return;
    }
    auto self = std::make_unique<VarExpr>(object.loc, "SELF");
    self->methodSelf = true;
    m.object = std::move(self);
    return;
  }
  if (!inMethod) {
    m.super = false;
    return;
  }
  m.object = std::move(static_cast<SendExpr &>(*m.object).object);
}

// A codeblock's frame: its parameters, then an extended codeblock's LOCALs, which inner codeblocks capture and
// references reach like a function's (BlockExpr::boxed).
void Sema::codeblock(BlockExpr &b, Scope &s) {
  frames_.push_back({{}, {}, {}, {}, &b.boxed, &b});
  uint32_t n = 0;
  for (const Param &p : b.params) {
    if (!frames_.back().names.emplace(p.name, Binding{VarWhere::Frame, n}).second)
      diag_.error(p.loc, "duplicate parameter '" + p.name + "'");
    else ++n;
  }
  for (auto &e : b.body) expr(*e, s);
  if (b.extended) { // its statements, a frame of their own after the parameters
    Scope inner;
    inner.next = n;
    inner.inBlock = true;
    block(b.statements, inner);
    n = inner.next;
  }
  b.numLocals = n;
  b.boxed.resize(n);
  frames_.pop_back();
}

void Sema::block(Block &b, Scope &s) {
  for (auto &st : b) {
    // PARAMETERS may come before the LOCALs, as the reference accepts.
    if (st->kind != StmtKind::Local && st->kind != StmtKind::Static && st->kind != StmtKind::Memvar &&
        st->kind != StmtKind::Field && st->kind != StmtKind::Area && st->kind != StmtKind::Parameters)
      s.seenExecutable = true;
    stmt(*st, s);
  }
}

void Sema::nestedBlock(Block &b, Scope &s) {
  ++s.blockDepth;
  block(b, s);
  --s.blockDepth;
}

void Sema::stmt(Stmt &st, Scope &s) {
  switch (st.kind) {
  case StmtKind::Expr:
    expr(*static_cast<ExprStmt &>(st).expr, s);
    break;
  case StmtKind::Local:
  case StmtKind::Static: {
    bool isStatic = st.kind == StmtKind::Static;
    if (isStatic && s.inBlock) diag_.error(st.loc, "STATIC is not allowed in a codeblock");
    if (s.seenExecutable || s.blockDepth)
      diag_.error(st.loc, std::string(isStatic ? "STATIC" : "LOCAL") + " declaration follows executable statement");
    for (LocalDecl &d : static_cast<LocalStmt &>(st).decls) declare(d, isStatic, s);
    break;
  }
  case StmtKind::Memvar:
    if (s.inBlock) diag_.error(st.loc, "MEMVAR is not allowed in a codeblock");
    if (s.seenExecutable || s.blockDepth) diag_.error(st.loc, "MEMVAR declaration follows executable statement");
    for (const LocalDecl &d : static_cast<LocalStmt &>(st).decls) declareMemvar(d);
    break;
  case StmtKind::Area:
    if (s.inBlock) diag_.error(st.loc, "AREA is not allowed in a codeblock");
    if (s.seenExecutable || s.blockDepth) diag_.error(st.loc, "AREA declaration follows executable statement");
    for (const LocalDecl &d : static_cast<LocalStmt &>(st).decls) declareArea(d);
    break;
  case StmtKind::Field: {
    if (s.inBlock) diag_.error(st.loc, "FIELD is not allowed in a codeblock");
    if (s.seenExecutable || s.blockDepth) diag_.error(st.loc, "FIELD declaration follows executable statement");
    auto &decl = static_cast<LocalStmt &>(st);
    for (const LocalDecl &d : decl.decls) declareField(d, decl.fieldAlias);
    break;
  }
  case StmtKind::Private:
  case StmtKind::Public:
    if (s.inBlock) diag_.error(st.loc, "PRIVATE and PUBLIC are not allowed in a codeblock");
    // a generator's steps run in its caller's environment; an asynchronous one's body has its own, as an ASYNC function
    if (curFunc_->generator && !curFunc_->async)
      diag_.error(st.loc, "PRIVATE and PUBLIC are not allowed in a generator");
    for (LocalDecl &d : static_cast<LocalStmt &>(st).decls) {
      if (d.init) expr(*d.init, s); // before the variable exists: it reads the one visible
      if (d.macro) expr(*d.macro, s);
      else createdMemvar(d);
    }
    break;
  case StmtKind::Parameters: // PRIVATEs holding the arguments received
    if (s.inBlock) diag_.error(st.loc, "PARAMETERS is not allowed in a codeblock");
    if (curFunc_->resumable()) // reported here alone: not as reading the arguments as received too
      diag_.error(st.loc, std::string("PARAMETERS is not allowed in ") +
                              (curFunc_->async ? "an ASYNC function" : "a generator"));
    else curFunc_->readsArgs = true;
    for (const LocalDecl &d : static_cast<LocalStmt &>(st).decls) createdMemvar(d);
    break;
  case StmtKind::ForEach: {
    auto &f = static_cast<ForEachStmt &>(st);
    auto loopVar = [&](Expr &v) {
      expr(v, s);
      VarWhere where = v.kind == ExprKind::Var ? static_cast<const VarExpr &>(v).where : VarWhere::Frame;
      if (where == VarWhere::Field)
        diag_.error(v.loc, "a field cannot be the variable of FOR EACH");
      if (where == VarWhere::Static) markStaticInCell(static_cast<const VarExpr &>(v).slot);
    };
    if (f.key) loopVar(*f.key);
    for (auto &v : f.vars) loopVar(*v);
    for (auto &c : f.collections) expr(*c, s);
    ++s.loopDepth;
    nestedBlock(f.body, s);
    --s.loopDepth;
    break;
  }
  case StmtKind::Switch: {
    auto &w = static_cast<SwitchStmt &>(st);
    expr(*w.value, s);
    ++s.switchDepth;
    std::set<int64_t> ints;
    std::set<std::string> strings;
    for (auto &c : w.cases) {
      if (c.value) {
        literalStrings(c.value);
        expr(*c.value, s);
        ExprKind k = c.value->kind;
        bool fresh = true;
        if (k == ExprKind::Number && static_cast<NumberExpr &>(*c.value).isUnsigned) { // SWITCH compares integers
          auto &n = static_cast<NumberExpr &>(*c.value);
          if (n.ival < 0) diag_.error(n.loc, "CASE value past the integers (an unsigned one above 2^63 - 1)");
          n.isUnsigned = false;
        }
        if (k == ExprKind::Number && static_cast<const NumberExpr &>(*c.value).isInt)
          fresh = ints.insert(static_cast<const NumberExpr &>(*c.value).ival).second;
        else if (k == ExprKind::String)
          fresh = strings.insert(static_cast<const StringExpr &>(*c.value).value).second;
        else
          diag_.error(c.value->loc, "CASE requires either numeric or string constant");
        if (!fresh) diag_.error(c.value->loc, "duplicate CASE value");
      }
      nestedBlock(c.body, s);
    }
    --s.switchDepth;
    break;
  }
  case StmtKind::Return: {
    auto &r = static_cast<ReturnStmt &>(st);
    if (s.fence) diag_.error(r.loc, std::string("RETURN cannot leave ") + s.fence);
    if (r.value && curFunc_->generator && !s.inBlock)
      diag_.error(r.loc, "a generator cannot RETURN a value: YIELD gives its elements");
    if (r.value) {
      if (curFunc_->isProcedure && !curFunc_->implicit && !s.inBlock)
        diag_.error(r.loc, "PROCEDURE '" + curFunc_->name + "' cannot return a value");
      expr(*r.value, s);
    }
    break;
  }
  case StmtKind::If: {
    auto &i = static_cast<IfStmt &>(st);
    for (auto &arm : i.arms) {
      expr(*arm.cond, s);
      nestedBlock(arm.body, s);
    }
    nestedBlock(i.elseBody, s);
    break;
  }
  case StmtKind::While: {
    auto &w = static_cast<WhileStmt &>(st);
    expr(*w.cond, s);
    ++s.loopDepth;
    nestedBlock(w.body, s);
    --s.loopDepth;
    break;
  }
  case StmtKind::For: {
    auto &f = static_cast<ForStmt &>(st);
    expr(*f.var, s);
    expr(*f.start, s);
    expr(*f.limit, s);
    if (f.step) expr(*f.step, s);
    ++s.loopDepth;
    nestedBlock(f.body, s);
    --s.loopDepth;
    break;
  }
  case StmtKind::Yield:
    expr(*static_cast<YieldStmt &>(st).value, s);
    if (s.inAwaitEach && !curFunc_->async) // a synchronous generator's step would wait inside it (the start procedure)
      diag_.error(st.loc, "YIELD cannot be inside AWAIT FOR EACH");
    else if (s.inAlways)
      diag_.error(st.loc, "YIELD cannot be inside a BEGIN SEQUENCE with ALWAYS, a TRY with FINALLY or a USING");
    break;
  case StmtKind::WithObject: {
    auto &w = static_cast<WithObjectStmt &>(st);
    expr(*w.object, s);
    declare(w.hidden, false, s);
    nestedBlock(w.body, s);
    break;
  }
  case StmtKind::Using: {
    auto &u = static_cast<UsingStmt &>(st);
    expr(*u.value, s);
    declare(u.hidden, false, s);
    block(u.seq, s);
    break;
  }
  case StmtKind::AwaitEach: { // its AWAITs are the statement's (AwaitExpr::generated): one error for it where an AWAIT
    // is not valid; the body is checked anyway
    auto &a = static_cast<AwaitEachStmt &>(st);
    if (frames_.back().block || s.inBlock)
      diag_.error(a.loc, "AWAIT FOR EACH cannot be inside a codeblock");
    else if (curFunc_ && !curFunc_->async && !mayStart(*curFunc_))
      diag_.error(a.loc,
                  "AWAIT FOR EACH is valid only in an ASYNC function or in the procedure that starts the program");
    for (size_t k = 0; k < a.hidden.size(); ++k) {
      expr(*a.hidden[k].init, s);
      // the loop variables (x, then k), whose values the hidden variables after the enumerator keep: no fields
      if (k == 0) continue;
      const Expr &v = *a.hidden[k].init;
      if (v.kind == ExprKind::Var && static_cast<const VarExpr &>(v).where == VarWhere::Field)
        diag_.error(v.loc, "a field cannot be the variable of AWAIT FOR EACH");
    }
    for (LocalDecl &h : a.hidden) declare(h, false, s);
    bool wasInAwaitEach = s.inAwaitEach;
    s.inAwaitEach = true;
    block(a.seq, s);
    s.inAwaitEach = wasInAwaitEach;
    break;
  }
  case StmtKind::Sequence: {
    auto &q = static_cast<SequenceStmt &>(st);
    if (q.handler) expr(*q.handler, s);
    bool wasInAlways = s.inAlways;
    s.inAlways = s.inAlways || (q.hasAlways && !q.restoresOnly);
    auto fenced = [&](Block &b, const char *fence) { // b, which RETURN, EXIT and LOOP may not leave
      Scope inner = s;
      inner.fence = fence;
      inner.fenceLoops = s.loopDepth;
      inner.fenceSwitches = s.switchDepth;
      nestedBlock(b, inner);
      s.next = inner.next;
      s.seenExecutable = inner.seenExecutable;
    };
    if (q.leavable) nestedBlock(q.body, s);
    else fenced(q.body, "a BEGIN SEQUENCE");
    if (q.usingVar) expr(*q.usingVar, s);
    nestedBlock(q.recover, s);
    if (q.hasAlways) fenced(q.always, q.isTry ? "FINALLY" : "ALWAYS");
    s.inAlways = wasInAlways;
    break;
  }
  case StmtKind::Exit: // leaves the innermost loop or SWITCH
    if (!s.loopDepth && !s.switchDepth) diag_.error(st.loc, "EXIT outside of a loop");
    else if (s.fence && s.loopDepth == s.fenceLoops && s.switchDepth == s.fenceSwitches)
      diag_.error(st.loc, std::string("EXIT cannot leave ") + s.fence);
    break;
  case StmtKind::Loop:
    if (!s.loopDepth) diag_.error(st.loc, "LOOP outside of a loop");
    else if (s.fence && s.loopDepth == s.fenceLoops) diag_.error(st.loc, std::string("LOOP cannot leave ") + s.fence);
    break;
  }
}

// The function or codeblock being checked keeps the arguments it received in its frame: something it runs reads them.
// With `params`, it also reads and writes its parameters there, which then stay there as written (a codeblock's own
// parameters always do).
void Sema::keepsArgs(bool params) {
  if (Frame &f = frames_.back(); f.block) {
    f.block->readsArgs = true;
    f.block->readsParams |= params;
  } else if (f.boxed) {
    curFunc_->readsArgs = true;
    curFunc_->readsParams |= params;
    if (params)
      for (uint32_t k = 0; k < curFunc_->params.size(); ++k) markBoxed(f, k);
  }
}

// An AREA name is read only: its value is the area's object.
void Sema::areaAssigned(const Expr &target) {
  if (target.kind == ExprKind::Var && static_cast<const VarExpr &>(target).where == VarWhere::Area)
    diag_.error(target.loc, "an AREA name cannot be assigned");
}

void Sema::expr(Expr &e, Scope &s) {
  switch (e.kind) {
  case ExprKind::Nil: case ExprKind::Logical: case ExprKind::Number: case ExprKind::String:
    break;
  case ExprKind::Spread: // the arguments the function received past its parameters
    if (frames_.back().block)
      diag_.error(e.loc, "'...' cannot be used inside a codeblock");
    else if (!frames_.back().boxed || !curFunc_->variadic)
      diag_.error(e.loc, "'...' is valid only in a function declared with '...' after its parameters");
    break;
  case ExprKind::Var: {
    auto &v = static_cast<VarExpr &>(e);
    if (v.methodSelf && !(curFunc_ && curFunc_->ofClass)) { // even where a variable is named Self
      diag_.error(v.loc, "'::' is valid only in a method");
      break;
    }
    if (resolve(v)) break;
    v.where = VarWhere::Memvar; // looked up by name when it runs, as in Clipper: read, a field first
    v.fieldFirst = true;
    if (memvarCreated(v.name) || undeclared_ == Undeclared::Ignore) break;
    std::string text = "'" + v.name + "' is not declared: a field or memory variable found by name at run time " +
                       "(FIELD, MEMVAR or M->" + v.name + " declares one)";
    if (undeclared_ == Undeclared::Error) diag_.error(v.loc, text);
    else diag_.warning(v.loc, text);
    break;
  }
  case ExprKind::Field:
    if (auto &f = static_cast<FieldExpr &>(e); f.aliasExpr) expr(*f.aliasExpr, s);
    break;
  case ExprKind::ArrayLit:
    for (auto &el : static_cast<ArrayLitExpr &>(e).elems) expr(*el, s);
    break;
  case ExprKind::HashLit: {
    auto &h = static_cast<HashLitExpr &>(e);
    for (size_t k = 0; k < h.keys.size(); ++k) {
      expr(*h.keys[k], s);
      expr(*h.values[k], s);
    }
    break;
  }
  case ExprKind::Index: {
    auto &ix = static_cast<IndexExpr &>(e);
    expr(*ix.base, s);
    expr(*ix.index, s);
    break;
  }
  case ExprKind::Block:
    codeblock(static_cast<BlockExpr &>(e), s);
    break;
  case ExprKind::Call: {
    auto &c = static_cast<CallExpr &>(e);
    for (auto &a : c.args) expr(*a, s);
    if (c.reference) break; // @name(): Eval(), Do() or :Exec() runs it later, as Do( "name" ) would
    if (c.callee && c.callee->privates) {
      if (Frame &f = frames_.back(); f.block) f.block->callsPrivates = true;
      else if (curFunc_) curFunc_->callsPrivates = true;
    }
    if (!c.callee || !c.callee->args) break;
    keepsArgs(c.callee->params);
    break;
  }
  case ExprKind::Send: {
    auto &m = static_cast<SendExpr &>(e);
    if (m.super) superSend(m);
    if (m.messageText) expr(*m.messageText, s);
    expr(*m.object, s);
    for (auto &a : m.args) expr(*a, s);
    break;
  }
  case ExprKind::Unary:
    expr(*static_cast<UnaryExpr &>(e).operand, s);
    break;
  case ExprKind::Await:
    expr(*static_cast<AwaitExpr &>(e).operand, s);
    if (!curFunc_ || static_cast<AwaitExpr &>(e).generated) break; // a file-wide STATIC's initializer, which must be
                                                                   // constant: reported as such; a statement's own
    if (frames_.back().block || s.inBlock) diag_.error(e.loc, "AWAIT cannot be inside a codeblock");
    else if (!curFunc_->async && !mayStart(*curFunc_))
      diag_.error(e.loc, "AWAIT is valid only in an ASYNC function or in the procedure that starts the program");
    break;
  case ExprKind::Binary: {
    auto &b = static_cast<BinaryExpr &>(e);
    expr(*b.lhs, s);
    expr(*b.rhs, s);
    break;
  }
  case ExprKind::And: case ExprKind::Or: {
    auto &b = static_cast<LogicExpr &>(e);
    expr(*b.lhs, s);
    expr(*b.rhs, s);
    break;
  }
  case ExprKind::Assign: {
    auto &a = static_cast<AssignExpr &>(e);
    expr(*a.value, s);
    expr(*a.target, s);
    areaAssigned(*a.target);
    break;
  }
  case ExprKind::IncDec:
    expr(*static_cast<IncDecExpr &>(e).target, s);
    areaAssigned(*static_cast<IncDecExpr &>(e).target);
    break;
  case ExprKind::Ref: {
    // A variable passed by reference is shared with the callee: a function's
    // or a codeblock's LOCAL or parameter is marked boxed, a STATIC in cells
    // (markStaticInCell); captured variables are reached with a run-time test
    // anyway.
    Expr &target = *static_cast<RefExpr &>(e).target;
    expr(target, s);
    if (target.kind == ExprKind::Var) {
      auto &v = static_cast<VarExpr &>(target);
      if (v.where == VarWhere::Frame) markBoxed(frames_.back(), v.slot);
      if (v.where == VarWhere::Static) markStaticInCell(v.slot);
      if (v.where == VarWhere::Field) diag_.error(v.loc, "a field cannot be passed by reference");
      if (v.where == VarWhere::Area) diag_.error(v.loc, "an AREA name cannot be passed by reference");
    }
    break;
  }
  case ExprKind::List:
    for (auto &x : static_cast<ListExpr &>(e).exprs) expr(*x, s);
    break;
  case ExprKind::IIf: {
    auto &i = static_cast<IIfExpr &>(e);
    expr(*i.cond, s);
    expr(*i.then, s);
    expr(*i.otherwise, s);
    break;
  }
  case ExprKind::MacroText: // the names are memory variables: a LOCAL or STATIC would never be seen
    for (std::string_view written : MacroTextExpr::names(static_cast<MacroTextExpr &>(e).value)) {
      std::string name = upperCase(written);
      if (declaredVariable(name))
        diag_.error(e.loc, "'&" + name + "' names a LOCAL, STATIC or parameter, which a macro's text cannot see");
    }
    break;
  case ExprKind::Macro: // the text is evaluated here; what it names, when it runs (never this function's LOCALs)
    expr(*static_cast<MacroExpr &>(e).text, s);
    keepsArgs(true); // the text may call PCount(), PValue(): the arguments and parameters of this function or block
    break;
  case ExprKind::MacroCall: {
    auto &m = static_cast<MacroCallExpr &>(e);
    expr(*m.text, s);
    keepsArgs(true);
    for (auto &a : m.args) expr(*a, s);
    break;
  }
  }
}

} // namespace xb
