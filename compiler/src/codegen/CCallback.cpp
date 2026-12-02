// Callbacks (docs/ffi.md, Callbacks): the trampolines of an EXTERN C CALLBACK, C functions of its type, one per slot
// of its class, which C calls back. Each stores its arguments into cells of XB_CALLBACK_CELL bytes (an argument in the
// first bytes of its cell, as its C type), calls xb_callback_invoke with its slot, and returns what that wrote into the
// result's cell. The runtime binds a slot to its target (rtl/callback.c); no code is made while the program runs.
#include "codegen/CodeGen.h"

#include "xbrt.h" // XB_CALLBACK_CELL

#include <llvm/IR/Constants.h>

using namespace llvm;

namespace xb {

// The CALLBACK a type names, or null (a scalar, a pointer, a structure).
const CStructDef *CodeGen::cCallback(const CTypeRef &t, const CRecords &records) {
  if (t.kind != CTypeRef::Kind::Record) return nullptr;
  auto it = records.find(t.record);
  return it != records.end() && it->second->callback ? it->second : nullptr;
}

// The machine type a value of `t` passes as, to or from a C function, when it is no structure by value: a scalar's
// own, an address for the rest (a typed pointer, a CALLBACK).
Type *CodeGen::cArgType(const CTypeRef &t) { return t.kind == CTypeRef::Kind::Scalar ? cType(t.scalar) : ptrTy_; }

Constant *CodeGen::cTrampolines(Constant *desc, const CStructDef &d) {
  std::vector<Type *> params;
  for (const CFieldDef &f : d.fields) params.push_back(cArgType(f.type));
  Type *result = d.result.is(CType::Void) ? Type::getVoidTy(ctx_) : cArgType(d.result);
  auto *ty = FunctionType::get(result, params, false);
  auto *cellsTy = ArrayType::get(i8_, XB_CALLBACK_CELL * std::max<size_t>(1, params.size()));
  auto *cellTy = ArrayType::get(i8_, XB_CALLBACK_CELL);
  std::vector<Constant *> code;
  IRBuilderBase::InsertPointGuard guard(b_);
  for (uint32_t slot = 0; slot < d.slots; ++slot) {
    Function *f = Function::Create(ty, GlobalValue::InternalLinkage, "xb.callback." + d.name, mod_);
    f->setCallingConv(cConvention(d.stdcall));
    f->addFnAttr(Attribute::NoUnwind);
    for (unsigned k = 0; k < params.size(); ++k) // what the caller extended, as the convention has it
      if (d.fields[k].type.kind == CTypeRef::Kind::Scalar) {
        Attribute::AttrKind ext = cExtension(params[k], d.fields[k].type.scalar, false, true);
        if (ext != Attribute::None) f->addParamAttr(k, ext);
      }
    if (d.result.kind == CTypeRef::Kind::Scalar) {
      Attribute::AttrKind ext = cExtension(result, d.result.scalar, true, false);
      if (ext != Attribute::None) f->addRetAttr(ext);
    }
    b_.SetInsertPoint(BasicBlock::Create(ctx_, "entry", f));
    AllocaInst *cells = b_.CreateAlloca(cellsTy, nullptr, "cb.args");
    cells->setAlignment(Align(XB_CALLBACK_CELL));
    AllocaInst *out = b_.CreateAlloca(cellTy, nullptr, "cb.result");
    out->setAlignment(Align(XB_CALLBACK_CELL));
    for (unsigned k = 0; k < params.size(); ++k)
      b_.CreateStore(f->getArg(k), b_.CreateConstGEP1_64(i8_, cells, XB_CALLBACK_CELL * k));
    b_.CreateCall(rtCallbackInvoke_, {desc, ConstantInt::get(i32_, slot), cells, out});
    if (result->isVoidTy()) b_.CreateRetVoid();
    else b_.CreateRet(b_.CreateLoad(result, out));
    code.push_back(f);
  }
  auto *arrayTy = ArrayType::get(ptrTy_, code.size());
  return new GlobalVariable(mod_, arrayTy, true, GlobalValue::PrivateLinkage, ConstantArray::get(arrayTy, code),
                            "xb.callback." + d.name + ".code");
}

} // namespace xb
