// C types laid out for the target (docs/ffi.md, Structures): the LLVM type of each C type the FFI and the STRUCTUREs
// use, whose sizes, alignments and offsets the target's DataLayout gives as its C compiler lays them out, and the
// descriptor of each (xb_ctype in xbrt.h), which the runtime reads (rtl/cstruct.c).
#include "codegen/CodeGen.h"

#include "xbrt.h" // XB_CTYPE_*

#include <llvm/IR/Constants.h>

using namespace llvm;

namespace xb {

CodeGen::CRecords CodeGen::recordsOf(const CSignature &sig) {
  CRecords records;
  for (const CStructDef &d : sig.records) records.emplace(d.name, &d);
  return records;
}

// The variant of record `d` this module lays out: its index among the declarations of its name seen (one, unless two
// libraries' bodies declare it otherwise: the runtime then reports the clash when both meet).
size_t CodeGen::recordVariant(const CStructDef &d) {
  std::vector<CStructDef> &seen = cRecordDefs_[d.name];
  for (size_t k = 0; k < seen.size(); ++k)
    if (seen[k] == d) return k;
  seen.push_back(d);
  return seen.size() - 1;
}

// A key that tells C types apart, for the module's caches.
std::string CodeGen::cTypeKey(const CTypeRef &t, const CRecords &records) {
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: return "S" + std::to_string((int)t.scalar);
  case CTypeRef::Kind::Record: return "R" + t.record + "#" + std::to_string(recordVariant(*records.at(t.record)));
  case CTypeRef::Kind::Array: return "A" + std::to_string(t.count) + "(" + cTypeKey(t.of[0], records) + ")";
  case CTypeRef::Kind::Typed: return "P(" + cTypeKey(t.of[0], records) + ")";
  }
  return "";
}

// The LLVM type of a C type in memory (null for an OPAQUE record's: no size). A UNION is its most aligned field and
// bytes up to its size (the largest field's, rounded up to that alignment).
Type *CodeGen::cMemType(const CTypeRef &t, const CRecords &records) {
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: return cType(t.scalar);
  case CTypeRef::Kind::Typed: return ptrTy_;
  case CTypeRef::Kind::Array: {
    Type *e = cMemType(t.of[0], records);
    if (!e) return nullptr;
    uint64_t step = dl_.getTypeAllocSize(e).getFixedValue();
    if (step && t.count > cMaxObjectSize() / step) {
      cTooLarge("a C array of " + std::to_string(t.count) + " elements of " + std::to_string(step) + " bytes");
      return ArrayType::get(e, 1);
    }
    return ArrayType::get(e, t.count);
  }
  case CTypeRef::Kind::Record: break;
  }
  std::string key = cTypeKey(t, records);
  if (auto it = cRecordTypes_.find(key); it != cRecordTypes_.end()) return it->second;
  const CStructDef &d = *records.at(t.record);
  Type *type = d.callback ? ptrTy_ : nullptr; // a CALLBACK's value: a C function's address
  if (!d.opaque && !d.callback) {
    std::vector<Type *> fields;
    uint64_t most = 0; // its size at most: each field's and the padding before it (no sum overflows past the limit)
    for (const CFieldDef &f : d.fields) {
      fields.push_back(cMemType(f.type, records));
      most += dl_.getTypeAllocSize(fields.back()).getFixedValue() + dl_.getABITypeAlign(fields.back()).value();
      if (most > cMaxObjectSize()) {
        cTooLarge("STRUCTURE " + d.name);
        fields.assign(d.fields.size(), i8_); // a byte a field: a layout of as many, for what reads it after the error
        break;
      }
    }
    if (!d.isUnion) {
      type = StructType::get(ctx_, fields);
    } else {
      Type *widest = nullptr;
      uint64_t size = 0;
      for (Type *f : fields) {
        size = std::max<uint64_t>(size, dl_.getTypeAllocSize(f));
        if (!widest || dl_.getABITypeAlign(f) > dl_.getABITypeAlign(widest)) widest = f;
      }
      if (!widest) widest = i8_;
      size = alignTo(size, dl_.getABITypeAlign(widest));
      uint64_t rest = size - dl_.getTypeAllocSize(widest);
      std::vector<Type *> parts{widest};
      if (rest) parts.push_back(ArrayType::get(i8_, rest));
      type = StructType::get(ctx_, parts);
    }
  }
  cRecordTypes_.emplace(key, type);
  return type;
}

// The largest object of the target, as C's PTRDIFF_MAX: no array or structure is larger.
uint64_t CodeGen::cMaxObjectSize() { return (uint64_t(1) << (dl_.getPointerSizeInBits() - 1)) - 1; }

// A C type larger than that: the error, once per type (its layout is asked again).
void CodeGen::cTooLarge(const std::string &what) {
  if (cTooLarge_.insert(what).second)
    diag_.error({}, what + ": larger than the " + std::to_string(cMaxObjectSize()) + " bytes an object of " +
                        mod_.getTargetTriple().str() + " holds at most");
}

// The descriptor of a C type (xb_ctype): a variable of the module, one per type (the runtime writes a record's `cls`
// when the module registers its records, cRecordDescs_).
Constant *CodeGen::cDescriptor(const CTypeRef &t, const CRecords &records) {
  std::string key = cTypeKey(t, records);
  if (auto it = cDescs_.find(key); it != cDescs_.end()) return it->second;
  // xb_ctype: kind, flags, size, count, element, fields, name, cls, code, slots; xb_cfield: name, offset, type.
  StructType *descTy = StructType::get(ctx_, {i32_, i32_, i64_, i64_, ptrTy_, ptrTy_, ptrTy_, ptrTy_, ptrTy_, i64_});
  StructType *fieldTy = StructType::get(ctx_, {ptrTy_, i64_, ptrTy_});
  auto *global = new GlobalVariable(mod_, descTy, false, GlobalValue::PrivateLinkage, nullptr, "xb.ctype");
  cDescs_.emplace(key, global); // first: a record's fields may point back at it
  Constant *none = ConstantPointerNull::get(ptrTy_);
  Type *mem = cMemType(t, records);
  uint64_t size = mem ? dl_.getTypeAllocSize(mem).getFixedValue() : 0;
  uint32_t kind = 0, flags = 0;
  uint64_t count = 0, slots = 0;
  Constant *element = none, *fields = none, *name = none, *code = none;
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: kind = (uint32_t)t.scalar; break;
  case CTypeRef::Kind::Array:
    kind = XB_CTYPE_ARRAY;
    count = t.count;
    element = cDescriptor(t.of[0], records);
    break;
  case CTypeRef::Kind::Typed:
    kind = XB_CTYPE_TYPED;
    element = cDescriptor(t.of[0], records);
    break;
  case CTypeRef::Kind::Record: {
    const CStructDef &d = *records.at(t.record);
    kind = d.callback ? XB_CTYPE_CALLBACK : XB_CTYPE_RECORD;
    cRecordDescs_.push_back(global);
    flags = (d.isUnion ? XB_CTYPE_UNION : 0) | (d.opaque ? XB_CTYPE_OPAQUE : 0) | (d.stdcall ? XB_CTYPE_STDCALL : 0);
    count = d.fields.size();
    name = b_.CreateGlobalString(d.name, ".xb.crecord", 0, &mod_);
    if (d.callback) { // its slots, its result, its trampolines; its parameters in cells of XB_CALLBACK_CELL bytes
      slots = d.slots;
      if (!d.result.is(CType::Void)) element = cDescriptor(d.result, records);
      code = cTrampolines(global, d);
    }
    if (!d.fields.empty()) {
      const StructLayout *layout = d.isUnion || d.callback ? nullptr : dl_.getStructLayout(cast<StructType>(mem));
      std::vector<Constant *> items;
      for (size_t k = 0; k < d.fields.size(); ++k) {
        uint64_t offset = d.callback ? XB_CALLBACK_CELL * k
                          : layout   ? layout->getElementOffset((unsigned)k).getFixedValue()
                                     : 0;
        Constant *fieldName = b_.CreateGlobalString(d.fields[k].name, ".xb.cfield", 0, &mod_);
        items.push_back(ConstantStruct::get(
            fieldTy, {fieldName, ConstantInt::get(i64_, offset), cDescriptor(d.fields[k].type, records)}));
      }
      auto *arrayTy = ArrayType::get(fieldTy, items.size());
      fields = new GlobalVariable(mod_, arrayTy, true, GlobalValue::PrivateLinkage, ConstantArray::get(arrayTy, items),
                                  "xb.cfields");
    }
    break;
  }
  }
  global->setInitializer(ConstantStruct::get(descTy, {ConstantInt::get(i32_, kind), ConstantInt::get(i32_, flags),
                                                      ConstantInt::get(i64_, size), ConstantInt::get(i64_, count),
                                                      element, fields, name, none, code,
                                                      ConstantInt::get(i64_, slots)}));
  return global;
}

} // namespace xb
