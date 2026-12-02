#include "common/CTypes.h"

#include <set>

namespace xb {

std::string kindOf(const CStructDef &d) {
  return d.callback ? "CALLBACK " : d.isUnion ? "UNION " : d.opaque ? "OPAQUE STRUCTURE " : "STRUCTURE ";
}

namespace {

// Whether `t` is a structure or union by value (a CALLBACK's type is a pointer).
bool recordValue(const CTypeRef &t, const CRecordsByName &byName) {
  auto it = t.kind == CTypeRef::Kind::Record ? byName.find(t.record) : byName.end();
  return it != byName.end() && !it->second->callback;
}

} // namespace

bool checkCType(const CTypeRef &t, bool byValue, const CRecordsByName &byName, const CFault &fault) {
  switch (t.kind) {
  case CTypeRef::Kind::Scalar:
    if (!t.is(CType::Void)) return true;
    fault("VOID is no value's type");
    return false;
  case CTypeRef::Kind::Array:
    if (t.of.size() != 1 || t.count == 0) {
      fault("an array of no element");
      return false;
    }
    return checkCType(t.of[0], true, byName, fault);
  case CTypeRef::Kind::Typed:
    if (t.of.size() != 1) {
      fault("POINTER TO no type");
      return false;
    }
    return checkCType(t.of[0], false, byName, fault);
  case CTypeRef::Kind::Record: break;
  }
  auto it = byName.find(t.record);
  if (it == byName.end()) {
    fault("no STRUCTURE or UNION " + t.record + " (and no C type of that name)");
    return false;
  }
  if (byValue && it->second->opaque) {
    fault("OPAQUE STRUCTURE " + t.record + " is no value: a POINTER TO it is");
    return false;
  }
  return true;
}

bool checkCRecords(const CRecordsByName &byName,
                   const std::function<void(const std::string &record, const std::string &message)> &fault) {
  bool ok = true;
  for (const auto &[name, d] : byName) {
    auto here = [&, name = name](const std::string &message) {
      fault(name, message);
      ok = false;
    };
    if (d->opaque) {
      if (!d->fields.empty()) here("OPAQUE STRUCTURE " + name + " has fields");
      continue;
    }
    if (d->callback) { // what a C function gives and takes back: no structure by value, no buffer, no string back
      std::set<std::string> names;
      for (const CFieldDef &f : d->fields) {
        if (!names.insert(f.name).second) here("CALLBACK " + name + " has two parameters named " + f.name);
        if (checkCType(f.type, true, byName, here) && (recordValue(f.type, byName) || f.type.is(CType::Buffer)))
          here("CALLBACK " + name + "'s parameter " + f.name + " is a structure by value or a BUFFER: a POINTER TO "
               "it is what a callback takes");
      }
      if (!d->result.is(CType::Void) && checkCType(d->result, true, byName, here) &&
          (recordValue(d->result, byName) || d->result.is(CType::Buffer) || d->result.is(CType::CString) ||
           d->result.is(CType::WString)))
        here("CALLBACK " + name + " returns a structure by value or a string, which no memory would hold for C: a "
             "POINTER is what it returns");
      if (d->slots < 1 || d->slots > kCallbackSlotsMax)
        here("CALLBACK " + name + ": SLOTS from 1 to " + std::to_string(kCallbackSlotsMax));
      continue;
    }
    if (d->fields.empty())
      here(kindOf(*d) + name + " has no fields (OPAQUE STRUCTURE declares one known by its address only)");
    std::set<std::string> names;
    for (const CFieldDef &f : d->fields) {
      if (!names.insert(f.name).second) here(kindOf(*d) + name + " has two fields named " + f.name);
      checkCType(f.type, true, byName, here);
    }
  }
  if (!ok) return false;
  // A record held within itself by value (directly, or through a field's), which no memory holds.
  std::set<std::string> done, open;
  std::function<void(const std::string &)> cycles = [&](const std::string &name) {
    if (done.count(name)) return;
    if (!open.insert(name).second) {
      fault(name, kindOf(*byName.at(name)) + name + " holds itself (a POINTER TO it may)");
      ok = false;
      return;
    }
    for (const CFieldDef &f : byName.at(name)->fields) {
      const CTypeRef *t = &f.type;
      while (t->kind == CTypeRef::Kind::Array) t = &t->of[0];
      if (recordValue(*t, byName)) cycles(t->record);
    }
    open.erase(name);
    done.insert(name);
  };
  for (const auto &[name, d] : byName) cycles(name);
  return ok;
}

} // namespace xb
