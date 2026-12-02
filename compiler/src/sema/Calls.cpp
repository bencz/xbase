// Call resolution against the module's functions and EXTERN FUNCTION declarations.
#include "sema/Calls.h"

#include "common/Text.h"
#include "parser/Walk.h"

#include <map>
#include <set>
#include <utility>

namespace xb {

// OWNED BY's C functions, from the module's declarations: each one an EXTERN C FUNCTION of one POINTER parameter.
void CallResolver::resolveOwners(Module &m) {
  for (ExternDecl &d : m.externs) {
    if (!d.c) continue;
    auto resolve = [&](COwner &o) {
      if (o.name.empty()) return;
      auto it = externs_.find(o.name);
      const ExternDecl *f = it == externs_.end() ? nullptr : it->second;
      if (!f || !f->c || f->c->params.size() != 1 || !f->c->params[0].isPointer() || f->c->out[0]) {
        diag_.error(d.loc, "OWNED BY " + o.name + ": no EXTERN C FUNCTION " + o.name +
                               " that takes one POINTER (the pointer to free)");
        return;
      }
      o.symbol = f->c->symbol;
      o.file = f->c->file;
      o.stdcall = f->c->stdcall;
      o.blocking = f->c->blocking;
    };
    for (COwner &o : d.c->owners) resolve(o);
    resolve(d.c->resultOwner);
  }
}

// The module's STRUCTUREs and UNIONs (docs/ffi.md): one declaration of a name (the same again is the same one), each
// type a field or a C function names declared (by value, not OPAQUE, and no structure within itself), every C
// signature given the structures its types reach (CSignature::records: what lays them out), and NAME() of each
// structure that is no field of another a C signature of its own that makes an object of it.
void CallResolver::declareStructures(Module &m) {
  std::map<std::string, const StructDecl *> byName;
  for (const StructDecl &s : m.structs) {
    auto [it, fresh] = byName.emplace(s.def.name, &s);
    const CStructDef &was = it->second->def;
    bool completes = was.opaque && !s.def.opaque && !s.def.callback; // the full declaration of an OPAQUE one
    bool opaqueAgain = s.def.opaque && !was.callback;                  // an OPAQUE one after its declaration
    if (!fresh && !(was == s.def) && !completes && !opaqueAgain) {
      diag_.error(s.loc, kindOf(s.def) + s.def.name + " is declared otherwise before");
      diag_.note(it->second->loc, "previous declaration is here");
    } else if (!fresh && completes) {
      it->second = &s;
    }
  }
  CRecordsByName defs;
  for (const auto &[name, s] : byName) defs.emplace(name, &s->def);
  checkCRecords(defs, [&](const std::string &record, const std::string &message) {
    diag_.error(byName.at(record)->loc, message);
  });
  // The structures `t` reaches, each once, into `out`.
  std::function<void(const CTypeRef &, std::vector<CStructDef> &, std::set<std::string> &)> reach =
      [&](const CTypeRef &t, std::vector<CStructDef> &out, std::set<std::string> &seen) {
        if (t.kind == CTypeRef::Kind::Array || t.kind == CTypeRef::Kind::Typed) return reach(t.of[0], out, seen);
        if (t.kind != CTypeRef::Kind::Record || !seen.insert(t.record).second) return;
        auto it = byName.find(t.record);
        if (it == byName.end()) return;
        out.push_back(it->second->def);
        for (const CFieldDef &f : it->second->def.fields) reach(f.type, out, seen);
        if (it->second->def.callback) reach(it->second->def.result, out, seen);
      };
  for (ExternDecl &d : m.externs) {
    if (!d.c) continue;
    std::set<std::string> seen;
    auto fault = [&](const std::string &message) { diag_.error(d.loc, message); };
    auto callback = [&](const CTypeRef &t) { // a type of a CALLBACK: a C function's address
      auto it = t.kind == CTypeRef::Kind::Record ? defs.find(t.record) : defs.end();
      return it != defs.end() && it->second->callback;
    };
    for (size_t k = 0; k < d.c->params.size(); ++k) {
      const CTypeRef &t = d.c->params[k];
      if (checkCType(t, true, defs, fault)) reach(t, d.c->records, seen);
      if (d.c->out[k] && callback(t))
        fault("`@` before a CALLBACK: C gets the address of a C function, and gives none back that way");
      else if (d.c->out[k] && t.kind == CTypeRef::Kind::Record) // C changes a structure it gets by value in its copy
        fault("`@` before a STRUCTURE by value: declare it POINTER TO the structure for C to change it");
    }
    if (!d.c->result.is(CType::Void) && checkCType(d.c->result, true, defs, fault)) {
      reach(d.c->result, d.c->records, seen);
      if (callback(d.c->result)) d.result = ValueType{(1u << XB_T_POINTER) | (1u << XB_T_NIL)};
    }
  }
  for (const auto &[name, s] : byName) {
    if (s->def.opaque || name.find('.') != std::string::npos) continue; // a nested one has no NAME()
    ExternDecl d;
    d.loc = s->loc;
    d.name = name;
    d.checked = true;
    CSignature c;
    c.structure = name;
    std::set<std::string> seen;
    CTypeRef self;
    self.kind = CTypeRef::Kind::Record;
    self.record = name;
    reach(self, c.records, seen);
    d.result.tags = 1u << XB_T_OBJECT;
    d.c = std::move(c);
    m.externs.push_back(std::move(d));
  }
}

void CallResolver::run(Module &m) {
  declareStructures(m);
  for (const ExternDecl &d : m.externs) {
    auto [it, fresh] = externs_.emplace(d.name, &d);
    if (!fresh) {
      const ExternDecl &p = *it->second;
      if (p.minArgs != d.minArgs || p.maxArgs != d.maxArgs || p.native != d.native || p.reserved != d.reserved ||
          p.checked != d.checked || p.fold != d.fold || p.args != d.args || p.params != d.params ||
          p.privates != d.privates || p.abbrev != d.abbrev || !(p.result == d.result) || p.paramTypes != d.paramTypes ||
          p.total != d.total || p.chooses != d.chooses || p.byRef != d.byRef || p.restByRef != d.restByRef ||
          p.library != d.library || p.c != d.c) {
        diag_.error(d.loc, "EXTERN FUNCTION '" + d.name + "' conflicts with an earlier declaration");
        diag_.note(p.loc, "previous declaration is here");
      }
      continue;
    }
    if (d.abbrev) abbreviable_.push_back(&d);
    if (d.fold && !foldable_(d.name))
      diag_.error(d.loc, "FOLD: the compiler cannot evaluate '" + d.name + "'");
  }
  resolveOwners(m);
  for (auto &f : m.funcs) {
    const ExternDecl *d = findExtern(f->name, f->loc);
    if (d && d->reserved && !runtimeLibrary_)
      diag_.error(f->loc, "redefinition of predefined function " + d->name + " as '" + f->name + "'");
    if (d && d->c && d->name == f->name)
      diag_.error(f->loc, "'" + f->name + "' is declared an EXTERN C FUNCTION: a C function has no xBase body");
    if (f->startup == FuncDecl::Startup::None) funcs_.insert(f->name); // INIT and EXIT names are their own
  }
  // EXTERNAL names: the module's own functions and the runtime's (all of them are linked in) need nothing; a name
  // given twice is kept once.
  std::vector<Request> requests;
  std::unordered_set<std::string> requested;
  for (Request &r : m.requests) {
    if (funcs_.count(r.name)) continue;
    const ExternDecl *d = findExtern(r.name, r.loc);
    if (d && (d->native || d->c)) continue; // the runtime's, or a C function's thunk (each module makes its own)
    if (d) {
      r.name = d->name;
      r.library = d->library;
    }
    if (requested.insert(r.name).second) requests.push_back(std::move(r));
  }
  m.requests = std::move(requests);
  for (LocalDecl &d : m.fileStatics)
    if (d.init) expr(*d.init);
  for (auto &f : m.funcs) block(f->body);
}

// The declaration a name designates: the exact name, or an abbreviation of a
// declaration that allows one (at least `abbrev` letters), as keywords are.
// An abbreviation that fits several declarations is reported at `loc`.
const ExternDecl *CallResolver::findExtern(const std::string &name, SourceLoc loc) const {
  auto it = externs_.find(name);
  if (it != externs_.end()) return it->second;
  const ExternDecl *found = nullptr;
  for (const ExternDecl *d : abbreviable_) {
    if (!keywordMatches(name, d->name, d->abbrev)) continue;
    if (found) {
      diag_.error(loc, "'" + name + "' abbreviates both " + found->name + " and " + d->name);
      return found;
    }
    found = d;
  }
  return found;
}

void CallResolver::call(CallExpr &c) {
  const ExternDecl *d = findExtern(c.name, c.loc);
  if (!c.declaredOnly && funcs_.count(c.name)) { // the module's own functions come first
    if (d && d->name == c.name && !c.reference) checkArgs(c, *d); // a CHECKED name keeps its count when redefined
    return;
  }
  if (!d) { // as in Clipper, the linker finds it in another module
    c.external = true;
    return;
  }
  c.name = d->name;
  c.callee = d;
  if (c.reference) return; // @name(): no call, no arguments to check
  checkArgs(c, *d);
  // A native function that does not take a reference at that position
  // receives the value (`...` comes last: every other argument's position is
  // known).
  for (size_t k = 0; k < c.args.size(); ++k) {
    if (c.args[k]->kind != ExprKind::Ref || d->takesRef(k)) continue;
    if (static_cast<RefExpr &>(*c.args[k]).target->kind == ExprKind::Call) continue; // @name(): a value
    ExprPtr target = std::move(static_cast<RefExpr &>(*c.args[k]).target);
    c.args[k] = std::move(target);
  }
}

// With `...` as the last argument, only the others are known: too many of them
// is an error, too few may not be.
void CallResolver::checkArgs(const CallExpr &c, const ExternDecl &d) {
  bool spread = !c.args.empty() && c.args.back()->kind == ExprKind::Spread;
  size_t n = c.args.size() - (spread ? 1 : 0);
  if (d.checked && ((!spread && n < d.minArgs) || (d.maxArgs != ExternDecl::kUnlimited && n > d.maxArgs))) {
    std::string expected = d.minArgs == d.maxArgs ? std::to_string(d.minArgs)
                           : d.maxArgs == ExternDecl::kUnlimited
                               ? "at least " + std::to_string(d.minArgs)
                               : "from " + std::to_string(d.minArgs) + " to " + std::to_string(d.maxArgs);
    diag_.error(c.loc, "incorrect number of arguments in " + d.name + ": passed " + std::to_string(n) +
                           ", expected " + expected);
  }
}

void CallResolver::expr(Expr &e) {
  forEachChildExpr(e, [&](ExprPtr &c) { expr(*c); });
  forEachChildBlock(e, [&](Block &x) { block(x); });
  if (e.kind == ExprKind::Call) call(static_cast<CallExpr &>(e));
}

void CallResolver::block(Block &b) {
  for (auto &st : b) forEachPart(*st, [&](ExprPtr &e) { expr(*e); }, [&](Block &x) { block(x); });
}

} // namespace xb
