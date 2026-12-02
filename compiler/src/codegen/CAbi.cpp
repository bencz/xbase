// Structures and unions passed and returned by value (docs/ffi.md, Structures by value): how the target's C convention
// passes one, as its C compiler does (clang's lowering, target by target): in parts (registers, the struct's bytes as
// integers or floating-point values), on the stack whole (byval), as a pointer to a copy, or returned through a pointer
// the caller gives (sret). It is decided from the C declaration (every member of a union counts), not from the
// record's LLVM type, which keeps a union's most aligned member alone.
#include "codegen/CodeGen.h"

#include <llvm/IR/Constants.h>

using namespace llvm;

namespace xb {

namespace {

bool isFloating(CType t) { return t == CType::Float || t == CType::Double; }

} // namespace

// The FLOAT or DOUBLE a record of nothing else holds, alone (`{ float x; }`, `{ float x[1]; }`, nested so), which some
// conventions pass as that scalar; else null.
Type *CodeGen::cSingleFloating(const std::vector<CLeaf> &leaves, uint64_t size) {
  if (leaves.size() != 1 || !isFloating(leaves[0].type)) return nullptr;
  Type *t = cType(leaves[0].type);
  return dl_.getTypeAllocSize(t).getFixedValue() == size ? t : nullptr;
}

// The scalars of `t` at `base`, each with its offset (a union's members all from its start; a pointer a POINTER); no
// more than a record of kLeavesLimit bytes has (past them, no convention looks: a layout reported too large stops).
void CodeGen::cLeaves(const CTypeRef &t, uint64_t base, const CRecords &records, std::vector<CLeaf> &out) {
  if (out.size() > kLeavesLimit) return;
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: out.push_back({base, t.scalar}); return;
  case CTypeRef::Kind::Typed: out.push_back({base, CType::Pointer}); return;
  case CTypeRef::Kind::Array: { // as many elements as its layout has (one, for an array reported too large)
    auto *array = cast<ArrayType>(cMemType(t, records));
    uint64_t step = dl_.getTypeAllocSize(array->getElementType()).getFixedValue();
    for (uint64_t k = 0; k < array->getNumElements() && out.size() <= kLeavesLimit; ++k)
      cLeaves(t.of[0], base + k * step, records, out);
    return;
  }
  case CTypeRef::Kind::Record: break;
  }
  const CStructDef &d = *records.at(t.record);
  if (d.callback) { // a C function's address
    out.push_back({base, CType::Pointer});
    return;
  }
  auto *mem = cast<StructType>(cMemType(t, records));
  const StructLayout *layout = d.isUnion ? nullptr : dl_.getStructLayout(mem);
  for (size_t k = 0; k < d.fields.size(); ++k)
    cLeaves(d.fields[k].type, base + (layout ? layout->getElementOffset((unsigned)k).getFixedValue() : 0), records,
            out);
}

// The floating-point type of a homogeneous aggregate (every scalar the same FLOAT or DOUBLE, `max` of them at most,
// one after another, nothing else: AAPCS64's and ELFv2's), or null.
Type *CodeGen::cHomogeneous(const std::vector<CLeaf> &leaves, uint64_t size, unsigned max, unsigned &count) {
  if (leaves.empty() || !isFloating(leaves[0].type)) return nullptr;
  CType t = leaves[0].type;
  uint64_t step = dl_.getTypeAllocSize(cType(t)).getFixedValue();
  std::vector<bool> seen(size / step + 1, false);
  for (const CLeaf &l : leaves) {
    if (l.type != t || l.offset % step) return nullptr;
    seen[l.offset / step] = true;
  }
  count = (unsigned)(size / step);
  if (size % step || count == 0 || count > max) return nullptr;
  for (unsigned k = 0; k < count; ++k)
    if (!seen[k]) return nullptr;
  return cType(t);
}

// x86-64 System V: a record of up to 16 bytes in parts, an eightbyte each: INTEGER (an integer of the bytes it holds)
// when an integer or a pointer lies in it, else SSE (a DOUBLE, a FLOAT, two FLOATs as <2 x float>). Null for MEMORY.
bool CodeGen::cSysVParts(const std::vector<CLeaf> &leaves, uint64_t size, CPass &pass) {
  if (size > 16) return false;
  for (uint64_t at = 0; at < size; at += 8) {
    uint64_t bytes = std::min<uint64_t>(8, size - at);
    bool integer = false;
    unsigned floats = 0, doubles = 0;
    for (const CLeaf &l : leaves) {
      if (l.offset < at || l.offset >= at + 8) continue;
      if (l.type == CType::Float) ++floats;
      else if (l.type == CType::Double) ++doubles;
      else integer = true;
    }
    Type *part;
    if (integer || (!floats && !doubles)) part = IntegerType::get(ctx_, (unsigned)(8 * bytes));
    else if (doubles) part = Type::getDoubleTy(ctx_);
    else if (floats == 2 || bytes > 4) part = FixedVectorType::get(Type::getFloatTy(ctx_), 2);
    else part = Type::getFloatTy(ctx_);
    pass.parts.push_back(part);
    pass.offsets.push_back(at);
    (integer || (!floats && !doubles) ? pass.gprs : pass.sses) += 1;
  }
  return true;
}

// How a record passes as an argument. `regs` counts the System V registers left (general, SSE): a record whose parts
// do not fit them goes on the stack whole, as C passes it.
CodeGen::CPass CodeGen::cPassParam(const CTypeRef &t, const CRecords &records, CRegs &regs) {
  const Triple &triple = mod_.getTargetTriple();
  Type *mem = cMemType(t, records);
  uint64_t size = dl_.getTypeAllocSize(mem).getFixedValue();
  std::vector<CLeaf> leaves;
  if (size <= kLeavesLimit) cLeaves(t, 0, records, leaves);
  CPass pass;
  pass.memType = mem;
  auto integers = [&](unsigned max) { // the bytes as integers: one of their size up to `max`, else words of 64 bits
    pass.kind = CPass::Kind::Parts;
    pass.offsets = {0};
    pass.parts = {size <= max ? static_cast<Type *>(IntegerType::get(ctx_, (unsigned)(8 * size)))
                              : static_cast<Type *>(ArrayType::get(i64_, (size + 7) / 8))};
  };
  switch (triple.getArch()) {
  case Triple::x86_64:
    if (triple.isOSWindowsOrUEFI()) {
      if (size == 1 || size == 2 || size == 4 || size == 8) integers(8);
      else pass.kind = CPass::Kind::Indirect;
      return pass;
    }
    if (cSysVParts(leaves, size, pass) && pass.gprs <= regs.gprs && pass.sses <= regs.sses) {
      pass.kind = CPass::Kind::Parts;
      regs.gprs -= pass.gprs;
      regs.sses -= pass.sses;
    } else {
      pass = CPass{};
      pass.memType = mem;
      pass.kind = CPass::Kind::ByVal;
      pass.align = std::max<uint64_t>(8, dl_.getABITypeAlign(mem).value());
    }
    return pass;
  case Triple::x86:
    pass.kind = CPass::Kind::ByVal;
    pass.align = 4;
    return pass;
  case Triple::aarch64: case Triple::aarch64_be: {
    unsigned count = 0;
    if (Type *e = cHomogeneous(leaves, size, 4, count)) {
      pass.kind = CPass::Kind::Parts;
      pass.parts = {ArrayType::get(e, count)};
      pass.offsets = {0};
      pass.alignStack = !triple.isOSDarwin() && !triple.isOSWindows(); // AAPCS64's, not Apple's or Windows'
    } else if (size <= 16) {
      pass.kind = CPass::Kind::Parts;
      pass.parts = {size <= 8 ? static_cast<Type *>(i64_) : static_cast<Type *>(ArrayType::get(i64_, 2))};
      pass.offsets = {0};
    } else {
      pass.kind = CPass::Kind::Indirect;
    }
    return pass;
  }
  case Triple::ppc64: case Triple::ppc64le: { // a FLOAT or DOUBLE alone as the scalar in a register, ELFv1's too
    if (triple.isOSAIX()) { // AIX's convention, which xbase does not lower
      pass.kind = CPass::Kind::Unsupported;
      return pass;
    }
    unsigned count = 0;
    if (Type *e = cSingleFloating(leaves, size)) {
      pass.kind = CPass::Kind::Parts;
      pass.parts = {e};
      pass.offsets = {0};
      pass.inReg = true;
    } else if (Type *h = cElfV2(triple) ? cHomogeneous(leaves, size, 8, count) : nullptr) {
      pass.kind = CPass::Kind::Parts;
      pass.parts = {ArrayType::get(h, count)};
      pass.offsets = {0};
    } else if (size <= kPpc64MaxWords * 8) {
      integers(8);
    } else {
      pass.kind = CPass::Kind::ByVal;
      pass.align = std::max<uint64_t>(8, dl_.getABITypeAlign(mem).value());
    }
    return pass;
  }
  default: pass.kind = CPass::Kind::Unsupported; return pass;
  }
}

// How a record returns: in parts (`result` the type the call gives), or through a pointer the caller gives (sret).
CodeGen::CPass CodeGen::cPassReturn(const CTypeRef &t, const CRecords &records) {
  const Triple &triple = mod_.getTargetTriple();
  Type *mem = cMemType(t, records);
  uint64_t size = dl_.getTypeAllocSize(mem).getFixedValue();
  std::vector<CLeaf> leaves;
  if (size <= kLeavesLimit) cLeaves(t, 0, records, leaves);
  CPass pass;
  pass.memType = mem;
  pass.kind = CPass::Kind::Sret;
  pass.align = dl_.getABITypeAlign(mem).value();
  auto single = [&](Type *type) {
    pass.kind = CPass::Kind::Parts;
    pass.result = type;
  };
  auto exact = [&] { return IntegerType::get(ctx_, (unsigned)(8 * size)); };
  switch (triple.getArch()) {
  case Triple::x86_64: {
    if (triple.isOSWindowsOrUEFI()) {
      if (size == 1 || size == 2 || size == 4 || size == 8) single(exact());
      return pass;
    }
    CPass parts;
    if (cSysVParts(leaves, size, parts))
      single(parts.parts.size() == 1 ? parts.parts[0] : static_cast<Type *>(StructType::get(ctx_, parts.parts)));
    return pass;
  }
  case Triple::x86: { // small ones in EAX (and EDX) but on Linux and NetBSD; a FLOAT or DOUBLE alone in ST0 but MSVC's
    if (!(triple.isOSWindows() || triple.isOSDarwin() || triple.isOSFreeBSD() || triple.isOSOpenBSD() ||
          triple.isOSDragonFly()))
      return pass;
    if (!cRegisterSized(t, records)) return pass;
    Type *floating = triple.isWindowsMSVCEnvironment() ? nullptr : cSingleFloating(leaves, size);
    single(floating ? floating : static_cast<Type *>(exact()));
    return pass;
  }
  case Triple::aarch64: case Triple::aarch64_be: {
    unsigned count = 0;
    if (Type *e = cHomogeneous(leaves, size, 4, count))
      single(StructType::get(ctx_, std::vector<Type *>(count, e)));
    else if (size <= 8) // its bytes in x0's low ones; in a big-endian one's high ones, as a 64-bit word gives them
      single(dl_.isLittleEndian() ? static_cast<Type *>(exact()) : static_cast<Type *>(i64_));
    else if (size <= 16)
      single(ArrayType::get(i64_, 2));
    return pass;
  }
  case Triple::ppc64: case Triple::ppc64le: {
    if (triple.isOSAIX()) {
      pass.kind = CPass::Kind::Unsupported;
      return pass;
    }
    if (!cElfV2(triple)) return pass; // ELFv1: through memory
    unsigned count = 0;
    if (Type *e = cHomogeneous(leaves, size, 8, count)) single(ArrayType::get(e, count));
    else if (size <= 8) single(exact());
    else if (size <= 16) single(StructType::get(ctx_, {i64_, i64_}));
    return pass;
  }
  default: pass.kind = CPass::Kind::Unsupported; return pass;
  }
}

// Whether 32-bit x86 returns `t` in registers where small records go there: of 1, 2, 4 or 8 bytes, and so each field
// of a record (a union's too) and the element of an array, all the way down (`{ { char a, b, c; } s; char d; }`, of 4
// bytes, goes through memory).
bool CodeGen::cRegisterSized(const CTypeRef &t, const CRecords &records) {
  uint64_t size = dl_.getTypeAllocSize(cMemType(t, records)).getFixedValue();
  if (size != 1 && size != 2 && size != 4 && size != 8) return false;
  switch (t.kind) {
  case CTypeRef::Kind::Scalar: case CTypeRef::Kind::Typed: return true;
  case CTypeRef::Kind::Array: return cRegisterSized(t.of[0], records);
  case CTypeRef::Kind::Record: break;
  }
  if (records.at(t.record)->callback) return true; // an address
  for (const CFieldDef &f : records.at(t.record)->fields)
    if (!cRegisterSized(f.type, records)) return false;
  return true;
}

// 64-bit PowerPC's ELFv2 convention: little-endian, or big-endian on FreeBSD, OpenBSD or musl; else ELFv1.
bool CodeGen::cElfV2(const Triple &triple) {
  return triple.getArch() == Triple::ppc64le || triple.isOSFreeBSD() || triple.isOSOpenBSD() || triple.isMusl();
}

} // namespace xb
