// EXTERN C FUNCTION (docs/ffi.md): each C function a module calls gets a thunk of the xBase convention, xb.ffi.NAME,
// which finds the C function (LIBRARY: once, through the runtime), turns the arguments into C values (rtl/ffi.c),
// calls it with the target's C convention, and turns the result, and what C left in the `@` parameters, into xBase
// values. Its body is made after the module's functions, apart from their line and frame state.
#include "codegen/CodeGen.h"

#include "xbrt.h" // type tags

#include <llvm/Analysis/TargetLibraryInfo.h>
#include <llvm/IR/Constants.h>

#include <string>
#include <string_view>

using namespace llvm;

namespace xb {

// One thunk per name and signature: a library's body run in the program may call a C function of the name the
// program declares otherwise (another type, another library), which gets a thunk of its own (xb.ffi.NAME.1, ...).
Function *CodeGen::cFunction(const xir::Callee &c) {
  for (auto &[f, sig] : cThunks_[c.name])
    if (*sig == *c.c) return f;
  Function *f = Function::Create(xbFuncTy_, GlobalValue::InternalLinkage, "xb.ffi." + c.name, mod_);
  addAbiAttributes(f);
  cThunks_[c.name].push_back({f, c.c});
  cPending_.push_back({f, c.name, c.c});
  return f;
}

void CodeGen::genCFunctions() {
  line_ = 0;
  while (!cPending_.empty()) {
    CPending p = cPending_.back();
    cPending_.pop_back();
    genCThunk(p.thunk, p.name, *p.sig);
  }
}

// The machine type of a C type on the target: INT is 32 bits, LONG the pointer's width but on Windows (32; Cygwin's is
// LP64), SIZE_T and the INTPTR types the pointer's.
Type *CodeGen::cType(CType t) {
  Type *word = dl_.getIntPtrType(ctx_);
  switch (t) {
  case CType::Void: return Type::getVoidTy(ctx_);
  case CType::Int8: case CType::UInt8: case CType::Boolean: return i8_;
  case CType::Int16: case CType::UInt16: case CType::Short: case CType::UShort: return i16_;
  case CType::Int32: case CType::UInt32: case CType::Int: case CType::UInt: case CType::Bool: return i32_;
  case CType::Int64: case CType::UInt64: case CType::LongLong: case CType::ULongLong: return i64_;
  case CType::Long: case CType::ULong: {
    const Triple &triple = mod_.getTargetTriple();
    return (triple.isOSWindows() && !triple.isWindowsCygwinEnvironment()) || triple.isUEFI() ? i32_ : word;
  }
  case CType::SizeT: case CType::SSizeT: case CType::IntPtr: case CType::UIntPtr: return word;
  case CType::Float: return Type::getFloatTy(ctx_);
  case CType::Double: return Type::getDoubleTy(ctx_);
  case CType::CString: case CType::WString: case CType::Buffer: case CType::Pointer: case CType::Count_: break;
  }
  return ptrTy_;
}

// STDCALL is 32-bit x86 Windows' convention; elsewhere it is the C one (64-bit Windows has one convention).
CallingConv::ID CodeGen::cConvention(bool stdcall) {
  const Triple &triple = mod_.getTargetTriple();
  return stdcall && triple.getArch() == Triple::x86 && triple.isOSWindows() ? CallingConv::X86_StdCall : CallingConv::C;
}

// The extension of an integer of C type `c` narrower than 64 bits, passed as `type`, an argument or a result
// (`result`): by the side that gives it (`relied` false: a thunk's argument, a trampoline's result), or relied on by
// the side that gets it (a trampoline's argument, codegen/CCallback.cpp). 8 and 16 bits are given extended everywhere,
// harmless where the convention does not ask it, and relied on as clang does: not on AArch64 (Apple's but) nor 64-bit
// Windows, whose side that uses the value extends it; 32 bits as the target's convention has it (ppc64, RISC-V, ...).
Attribute::AttrKind CodeGen::cExtension(Type *type, CType c, bool result, bool relied) {
  auto *it = dyn_cast<IntegerType>(type);
  if (!it || it->getBitWidth() >= 64) return Attribute::None;
  const Triple &triple = mod_.getTargetTriple();
  bool isSigned = !isCUnsigned(c) && c != CType::Boolean;
  if (it->getBitWidth() < 32) {
    bool userExtends = (triple.isAArch64() && !triple.isOSDarwin()) ||
                       (triple.getArch() == Triple::x86_64 && triple.isOSWindowsOrUEFI());
    return relied && userExtends ? Attribute::None : isSigned ? Attribute::SExt : Attribute::ZExt;
  }
  return result ? TargetLibraryInfo::getExtAttrForI32Return(triple, isSigned)
                : TargetLibraryInfo::getExtAttrForI32Param(triple, isSigned);
}

// The extensions of a call's arguments (cExtension).
void CodeGen::cExtensions(CallInst *call, const std::vector<std::optional<CType>> &params,
                          const std::vector<Type *> &types) {
  for (unsigned k = 0; k < types.size(); ++k) {
    if (!params[k]) continue; // a structure's part: its bits, extended by none
    Attribute::AttrKind ext = cExtension(types[k], *params[k], false, false);
    if (ext != Attribute::None) call->addParamAttr(k, ext);
  }
}

// The module's slot that keeps a LIBRARY function's address: named by its files (a NUL between two) and its symbol,
// each part its length then `:` then its bytes, so that two declarations share a slot only when both are the same.
static std::string slotName(const std::string &file, const std::string &symbol) {
  std::string name = "xb.ffi.slot.";
  auto add = [&name](std::string_view part) {
    name += std::to_string(part.size());
    name += ':';
    name += part;
  };
  for (size_t from = 0;;) {
    size_t end = file.find('\0', from);
    add(std::string_view(file).substr(from, end == std::string::npos ? std::string::npos : end - from));
    if (end == std::string::npos) break;
    from = end + 1;
  }
  add(symbol);
  return name;
}

// The address of a C function: a LIBRARY's, from the module's slot for it (the runtime finds it the first time: on
// failure the error is raised and the code goes to `fail`), else the symbol the linker resolves.
Value *CodeGen::cAddress(const std::string &symbol, const std::string &file, FunctionType *ty, bool stdcall,
                         uint64_t argBytes, Value *ctx, Value *ret, Value *fnName, Value *argc, Value *argv,
                         BasicBlock *fail) {
  if (file.empty()) {
    FunctionCallee callee = mod_.getOrInsertFunction(symbol, ty);
    if (auto *f = dyn_cast<Function>(callee.getCallee()); f && f->getFunctionType() == ty)
      f->setCallingConv(cConvention(stdcall));
    return callee.getCallee();
  }
  std::string name = slotName(file, symbol);
  GlobalVariable *slot = mod_.getNamedGlobal(name);
  if (!slot)
    slot =
        new GlobalVariable(mod_, ptrTy_, false, GlobalValue::InternalLinkage, ConstantPointerNull::get(ptrTy_), name);
  // The names to look for (xb_ffi_symbol): a STDCALL function of 32-bit x86 Windows may be exported decorated with
  // its arguments' bytes (`argBytes`: each C argument's, a structure by value whole, rounded up to 4; no hidden
  // pointer a structure returns through), by MinGW (name@8) or by MSVC (_name@8); the system's libraries export the
  // plain name.
  std::string names = symbol + '\0';
  if (cConvention(stdcall) == CallingConv::X86_StdCall) {
    std::string decorated = symbol + "@" + std::to_string(argBytes);
    names += decorated + '\0' + "_" + decorated + '\0';
  }
  LoadInst *kept = b_.CreateAlignedLoad(ptrTy_, slot, dl_.getPointerABIAlignment(0), "c.kept");
  kept->setAtomic(AtomicOrdering::Acquire);
  BasicBlock *from = b_.GetInsertBlock();
  BasicBlock *find = newBlock("c.find"), *found = newBlock("c.found");
  b_.CreateCondBr(b_.CreateIsNull(kept), find, found);
  b_.SetInsertPoint(find);
  // The files to load, in order, each ended by a NUL, the list by an empty one, as the names.
  Value *files = b_.CreateGlobalString(file + '\0', ".xb.cfile", 0, &mod_);
  Value *symbols = b_.CreateGlobalString(names, ".xb.csym", 0, &mod_);
  Value *looked = b_.CreateCall(rtFfiSymbol_, {ctx, ret, slot, files, symbols, fnName, argc, argv});
  BasicBlock *lookedEnd = b_.GetInsertBlock();
  b_.CreateCondBr(b_.CreateIsNull(looked), fail, found);
  b_.SetInsertPoint(found);
  PHINode *address = b_.CreatePHI(ptrTy_, 2, "c.address");
  address->addIncoming(kept, from);
  address->addIncoming(looked, lookedEnd);
  return address;
}

// xb.ffi.release.OWNER( p ): calls OWNED BY's function on the pointer, for the runtime (xb_ffi_release); a BLOCKING
// owner from a function of its own that xb_ffi_blocking runs. A LIBRARY's address is in the module's slot already: the
// thunk that made the owned pointer found it first.
Function *CodeGen::cRelease(const COwner &o) {
  for (auto &[owner, f] : cReleases_)
    if (owner == o) return f;
  auto *ty = FunctionType::get(Type::getVoidTy(ctx_), {ptrTy_}, false);
  Function *f = Function::Create(ty, GlobalValue::InternalLinkage, "xb.ffi.release." + o.name, mod_);
  f->addFnAttr(Attribute::NoUnwind);
  cReleases_.push_back({o, f});
  IRBuilderBase::InsertPointGuard guard(b_);
  Function *body = f; // what calls the owner
  if (o.blocking) {
    body = Function::Create(ty, GlobalValue::InternalLinkage, f->getName() + ".run", mod_);
    body->addFnAttr(Attribute::NoUnwind);
    b_.SetInsertPoint(BasicBlock::Create(ctx_, "entry", f));
    b_.CreateCall(rtFfiBlocking_, {body, f->getArg(0)});
    b_.CreateRetVoid();
  }
  b_.SetInsertPoint(BasicBlock::Create(ctx_, "entry", body));
  Value *address;
  if (o.file.empty()) {
    address = mod_.getOrInsertFunction(o.symbol, ty).getCallee();
  } else {
    GlobalVariable *slot = mod_.getNamedGlobal(slotName(o.file, o.symbol));
    LoadInst *kept = b_.CreateAlignedLoad(ptrTy_, slot, dl_.getPointerABIAlignment(0));
    kept->setAtomic(AtomicOrdering::Acquire);
    address = kept;
  }
  CallInst *call = b_.CreateCall(ty, address, {body->getArg(0)});
  call->setCallingConv(cConvention(o.stdcall));
  b_.CreateRetVoid();
  return f;
}

// The call itself; with BLOCKING, from a function of its own that xb_blocking_run runs (other threads, and the
// collector, go on meanwhile), its address, arguments and result in a frame on the thunk's stack.
Value *CodeGen::cCall(const CSignature &sig, FunctionType *ty, const std::vector<std::optional<CType>> &passedTypes,
                      Value *address,
                      const std::vector<Value *> &args, const std::function<void(CallInst *)> &decorate) {
  CallingConv::ID cc = cConvention(sig.stdcall);
  std::vector<Type *> paramTys(ty->param_begin(), ty->param_end());
  if (!sig.blocking) {
    CallInst *call = b_.CreateCall(ty, address, args);
    call->setCallingConv(cc);
    cExtensions(call, passedTypes, paramTys);
    decorate(call);
    return call;
  }
  std::vector<Type *> fields{ptrTy_};
  fields.insert(fields.end(), paramTys.begin(), paramTys.end());
  bool gives = !ty->getReturnType()->isVoidTy();
  if (gives) fields.push_back(ty->getReturnType());
  StructType *frameTy = StructType::get(ctx_, fields);
  Function *run = Function::Create(FunctionType::get(Type::getVoidTy(ctx_), {ptrTy_}, false),
                                   GlobalValue::InternalLinkage, b_.GetInsertBlock()->getParent()->getName() + ".run",
                                   mod_);
  run->addFnAttr(Attribute::NoUnwind);
  BasicBlock &entry = fn_->getEntryBlock();
  Value *frame = IRBuilder<>(&entry, entry.getFirstInsertionPt()).CreateAlloca(frameTy, nullptr, "c.frame");
  b_.CreateStore(address, b_.CreateStructGEP(frameTy, frame, 0));
  for (unsigned k = 0; k < args.size(); ++k) b_.CreateStore(args[k], b_.CreateStructGEP(frameTy, frame, k + 1));
  {
    IRBuilderBase::InsertPointGuard guard(b_);
    b_.SetInsertPoint(BasicBlock::Create(ctx_, "entry", run));
    Value *in = run->getArg(0);
    std::vector<Value *> loaded;
    for (unsigned k = 0; k < args.size(); ++k)
      loaded.push_back(b_.CreateLoad(paramTys[k], b_.CreateStructGEP(frameTy, in, k + 1)));
    CallInst *call = b_.CreateCall(ty, b_.CreateLoad(ptrTy_, b_.CreateStructGEP(frameTy, in, 0)), loaded);
    call->setCallingConv(cc);
    cExtensions(call, passedTypes, paramTys);
    decorate(call);
    if (gives) b_.CreateStore(call, b_.CreateStructGEP(frameTy, in, (unsigned)args.size() + 1));
    b_.CreateRetVoid();
  }
  b_.CreateCall(rtFfiBlocking_, {run, frame});
  return gives ? b_.CreateLoad(ty->getReturnType(), b_.CreateStructGEP(frameTy, frame, (unsigned)args.size() + 1))
               : nullptr;
}

// The xBase value of the C value `v` of type `t`, into the item at `to`: a pointer with an owner (its release function
// and address, else null) an owned pointer, a typed pointer an object of what it points at (`records` lays it out).
void CodeGen::cGive(Value *ctx, Value *to, const CTypeRef &t, Value *v, Value *release, Value *owner,
                    const CRecords &records) {
  Constant *none = ConstantPointerNull::get(ptrTy_);
  if (t.isPointer()) {
    Value *pointee = t.kind == CTypeRef::Kind::Typed ? cDescriptor(t.of[0], records) : none;
    b_.CreateCall(rtFfiGivePointer_, {ctx, to, v, pointee, release ? release : none, owner ? owner : none});
    return;
  }
  switch (t.scalar) {
  case CType::Void: setNil(to); return;
  case CType::Float: case CType::Double:
    b_.CreateCall(rtFfiGiveDouble_, {ctx, to, b_.CreateFPExt(v, Type::getDoubleTy(ctx_))});
    return;
  case CType::Bool: case CType::Boolean: b_.CreateCall(rtFfiGiveBool_, {to, b_.CreateZExt(v, i32_)}); return;
  case CType::CString: case CType::Buffer: b_.CreateCall(rtFfiGiveCString_, {to, v}); return;
  case CType::WString: b_.CreateCall(rtFfiGiveWString_, {ctx, to, v}); return;
  default: {
    Value *wide = isCUnsigned(t.scalar) ? b_.CreateZExt(v, i64_) : b_.CreateSExt(v, i64_);
    b_.CreateCall(rtFfiGiveInt_, {to, wide, ConstantInt::get(i32_, cGivesUnsigned(t.scalar))});
    return;
  }
  }
}

void CodeGen::genCThunk(Function *thunk, const std::string &declared, const CSignature &sig) {
  thunk->setUWTableKind(UWTableKind::Async);
  fn_ = thunk;
  fnExit_ = nullptr;
  BasicBlock *entry = BasicBlock::Create(ctx_, "entry", thunk);
  b_.SetInsertPoint(entry);
  // The thunk's memory, in its entry block (static).
  auto local = [&](Type *t, const char *name, uint64_t align = 0) {
    IRBuilder<> at(entry, entry->getFirstInsertionPt());
    AllocaInst *a = at.CreateAlloca(t, nullptr, name);
    if (align) a->setAlignment(Align(align));
    return a;
  };
  Value *ctx = thunk->getArg(0), *ret = thunk->getArg(1), *argc = thunk->getArg(2), *argv = thunk->getArg(3);
  CRecords records = recordsOf(sig);
  auto recordOf = [](const std::string &name) {
    CTypeRef r;
    r.kind = CTypeRef::Kind::Record;
    r.record = name;
    return r;
  };
  if (!sig.structure.empty()) { // NAME() of a STRUCTURE: a new object of it
    b_.CreateCall(rtCStructNew_, {ctx, ret, cDescriptor(recordOf(sig.structure), records)});
    b_.CreateRetVoid();
    return;
  }
  Value *fnName = b_.CreateGlobalString(declared, ".xb.cname", 0, &mod_);
  const Triple &triple = mod_.getTargetTriple();
  bool sysv = triple.getArch() == Triple::x86_64 && !triple.isOSWindowsOrUEFI();
  bool reported = false;
  auto unsupported = [&] { // once per function
    if (std::exchange(reported, true)) return;
    diag_.error({}, "EXTERN C FUNCTION " + declared + ": a STRUCTURE passed or returned by value, which xbase does not "
                    "lower for " + triple.str() + " (pass a POINTER TO it)");
  };
  // The machine type each scalar parameter passes: its own, a pointer (POINTER TO, an `@` parameter's cell, a CALLBACK:
  // a C function's address). A structure by value (byValue) passes as the target's convention has it.
  auto passed = [&](const CTypeRef &t) -> CType {
    return t.isPointer() || cCallback(t, records) ? CType::Pointer : t.scalar;
  };
  auto byValue = [&](const CTypeRef &t) { return t.kind == CTypeRef::Kind::Record && !cCallback(t, records); };
  // The C function's type: a structure returned through memory takes a hidden first pointer; one passed in parts takes
  // an argument per part; one passed whole or by a copy, a pointer. `argBytes`: STDCALL's decoration.
  CRegs regs;
  bool recordResult = byValue(sig.result);
  CPass resultPass = recordResult ? cPassReturn(sig.result, records) : CPass{};
  if (recordResult && resultPass.kind == CPass::Kind::Unsupported) unsupported();
  bool sret = recordResult && resultPass.kind == CPass::Kind::Sret;
  std::vector<Type *> paramTys;
  std::vector<std::optional<CType>> passedTypes; // per argument: a scalar's type, for its extension (none: a structure)
  if (sret) {
    paramTys.push_back(ptrTy_);
    passedTypes.push_back(std::nullopt);
    if (regs.gprs) --regs.gprs;
  }
  std::vector<CPass> passes(sig.params.size());
  uint64_t argBytes = 0;
  for (size_t k = 0; k < sig.params.size(); ++k) {
    const CTypeRef &t = sig.params[k];
    if (byValue(t)) {
      passes[k] = cPassParam(t, records, regs);
      argBytes += alignTo(dl_.getTypeAllocSize(passes[k].memType).getFixedValue(), 4);
      if (passes[k].kind == CPass::Kind::Unsupported) unsupported();
      if (passes[k].kind == CPass::Kind::Parts) {
        for (Type *part : passes[k].parts) {
          paramTys.push_back(part);
          passedTypes.push_back(std::nullopt);
        }
      } else {
        paramTys.push_back(ptrTy_);
        passedTypes.push_back(std::nullopt);
      }
      continue;
    }
    bool cell = sig.out[k] && !t.is(CType::Buffer);
    Type *type = cell ? ptrTy_ : cType(passed(t));
    paramTys.push_back(type);
    passedTypes.push_back(cell ? CType::Pointer : passed(t));
    argBytes += alignTo(dl_.getTypeAllocSize(type).getFixedValue(), 4);
    if (sysv) { // the registers a scalar takes (structures after it get what is left)
      unsigned &left = type->isFloatingPointTy() ? regs.sses : regs.gprs;
      if (left) --left;
    }
  }
  Type *resultTy = recordResult ? (resultPass.kind == CPass::Kind::Parts ? resultPass.result : Type::getVoidTy(ctx_))
                                : cType(passed(sig.result));
  auto *ty = FunctionType::get(resultTy, paramTys, false);

  BasicBlock *fail = newBlock("c.fail");
  // Memory the conversions made (copies of strings), freed after the call or the failure: null until then.
  std::vector<Value *> scratch(sig.params.size(), nullptr);
  // Likewise the slots codeblocks passed for CALLBACK parameters take for the call (xb_ffi_callback_done).
  std::vector<Value *> slots(sig.params.size(), nullptr);
  for (size_t k = 0; k < sig.params.size(); ++k) {
    Value **at = sig.params[k].is(CType::CString) || sig.params[k].is(CType::Buffer) ||
                         sig.params[k].is(CType::WString) ? &scratch[k]
                 : cCallback(sig.params[k], records) ? &slots[k]
                                                     : nullptr;
    if (!at) continue;
    *at = local(ptrTy_, "c.scratch");
    b_.CreateStore(ConstantPointerNull::get(ptrTy_), *at);
  }
  Value *address = cAddress(sig.symbol, sig.file, ty, sig.stdcall, argBytes, ctx, ret, fnName, argc, argv, fail);
  // The owners' addresses before anything is converted or called: a missing one fails the call first.
  auto *releaseTy = FunctionType::get(Type::getVoidTy(ctx_), {ptrTy_}, false);
  auto ownerOf = [&](const COwner &o) -> std::pair<Value *, Value *> {
    if (o.name.empty()) return {nullptr, nullptr};
    Value *at = cAddress(o.symbol, o.file, releaseTy, o.stdcall, alignTo(dl_.getPointerSize(), 4), ctx, ret, fnName,
                         argc, argv, fail);
    return {cRelease(o), at};
  };
  std::vector<std::pair<Value *, Value *>> owners;
  for (size_t k = 0; k < sig.params.size(); ++k) owners.push_back(ownerOf(sig.owners[k]));
  auto resultOwner = ownerOf(sig.resultOwner);
  auto checked = [&](Value *status) { // a conversion's status: 0 fails the call
    BasicBlock *next = newBlock("c.arg");
    b_.CreateCondBr(b_.CreateICmpEQ(status, ConstantInt::get(i32_, 0)), fail, next);
    b_.SetInsertPoint(next);
  };
  // A structure's bytes in a buffer of the thunk's, zeroed (NIL is a structure of zeros), padded to whole 64-bit words:
  // a part reads one word at most past the bytes (AArch64's 3 bytes as an i64), never past the buffer.
  auto buffer = [&](Type *mem, const char *name) {
    uint64_t room = alignTo(dl_.getTypeAllocSize(mem).getFixedValue(), 8);
    Align align(std::max<uint64_t>(8, dl_.getABITypeAlign(mem).value()));
    Value *b = local(ArrayType::get(i8_, room), name, align.value());
    b_.CreateMemSet(b, b_.getInt8(0), room, align);
    return b;
  };

  std::vector<Value *> args, cells(sig.params.size(), nullptr), values(sig.params.size(), nullptr);
  Value *resultBuffer = recordResult ? buffer(resultPass.memType, "c.return") : nullptr;
  if (sret) args.push_back(resultBuffer);
  for (size_t k = 0; k < sig.params.size(); ++k) {
    const CTypeRef &t = sig.params[k];
    Value *index = ConstantInt::get(i32_, k);
    if (cCallback(t, records)) { // a C function's address: a trampoline's (a callback object's, or a slot for the call)
      Value *tmp = local(ptrTy_, "c.callback");
      checked(b_.CreateCall(rtFfiCallback_, {ctx, ret, fnName, argc, argv, index, cDescriptor(t, records), tmp,
                                             slots[k]}));
      values[k] = b_.CreateLoad(ptrTy_, tmp);
      args.push_back(values[k]);
      continue;
    }
    if (byValue(t)) { // its object's bytes, copied, then passed as the target passes them
      Value *tmp = local(ptrTy_, "c.record");
      checked(b_.CreateCall(rtFfiPointer_, {ctx, ret, fnName, argc, argv, index, cDescriptor(t, records),
                                            ConstantPointerNull::get(ptrTy_), tmp}));
      const CPass &pass = passes[k];
      Value *copy = buffer(pass.memType, "c.value");
      Value *from = b_.CreateLoad(ptrTy_, tmp);
      b_.CreateMemMove(copy, Align(1), b_.CreateSelect(b_.CreateIsNull(from), copy, from), Align(1),
                       dl_.getTypeAllocSize(pass.memType).getFixedValue());
      if (pass.kind == CPass::Kind::Parts) {
        for (size_t p = 0; p < pass.parts.size(); ++p)
          args.push_back(b_.CreateLoad(pass.parts[p], b_.CreateConstGEP1_64(i8_, copy, pass.offsets[p])));
      } else {
        args.push_back(copy);
      }
      continue;
    }
    CType c = passed(t);
    Type *cty = cType(c);
    Value *value, *status;
    if (c == CType::Float || c == CType::Double) {
      Value *tmp = local(Type::getDoubleTy(ctx_), "c.double");
      status = b_.CreateCall(rtFfiDouble_, {ctx, ret, fnName, argc, argv, index, tmp});
      value = b_.CreateFPTrunc(b_.CreateLoad(Type::getDoubleTy(ctx_), tmp), cty);
    } else if (c == CType::Bool || c == CType::Boolean) {
      Value *tmp = local(i32_, "c.bool");
      status = b_.CreateCall(rtFfiBool_, {ctx, ret, fnName, argc, argv, index, tmp});
      value = b_.CreateTrunc(b_.CreateLoad(i32_, tmp), cty);
    } else if (cty != ptrTy_) {
      Value *tmp = local(i64_, "c.int");
      status = b_.CreateCall(rtFfiInt_, {ctx, ret, fnName, argc, argv, index, ConstantInt::get(i32_, isCUnsigned(c)),
                                         tmp});
      value = b_.CreateTrunc(b_.CreateLoad(i64_, tmp), cty);
    } else {
      Value *tmp = local(ptrTy_, "c.pointer");
      if (c == CType::Pointer) {
        Value *pointee = t.kind == CTypeRef::Kind::Typed ? cDescriptor(t.of[0], records)
                                                         : static_cast<Value *>(ConstantPointerNull::get(ptrTy_));
        status = b_.CreateCall(rtFfiPointer_, {ctx, ret, fnName, argc, argv, index, pointee, address, tmp});
      } else if (c == CType::CString) {
        status = b_.CreateCall(rtFfiCString_, {ctx, ret, fnName, argc, argv, index,
                                               ConstantInt::get(i32_, sig.blocking || sig.out[k]), tmp});
      } else {
        status = b_.CreateCall(c == CType::Buffer ? rtFfiBuffer_ : rtFfiWString_, {ctx, ret, fnName, argc, argv,
                                                                                   index, tmp});
      }
      value = b_.CreateLoad(ptrTy_, tmp);
      if (scratch[k])
        b_.CreateStore(b_.CreateSelect(b_.CreateICmpEQ(status, ConstantInt::get(i32_, 2)), value,
                                       ConstantPointerNull::get(ptrTy_)),
                       scratch[k]);
    }
    checked(status);
    if (sig.out[k] && c != CType::Buffer) { // C gets the address of a cell holding the value, and may change it
      cells[k] = local(cty, "c.cell");
      b_.CreateStore(value, cells[k]);
      value = cells[k];
    }
    values[k] = value;
    args.push_back(value);
  }

  // The attributes the target's convention gives the structures' arguments: whole on the stack (byval), the hidden
  // pointer a structure returns through (sret), a homogeneous aggregate's stack slot (AArch64), a lone floating-point
  // value's register (PowerPC 64). On the call; for a STDCALL function the linker resolves, on its declaration too,
  // from which LLVM decorates its name (`name@N`), when it is of this signature's type (another declaration of the
  // symbol keeps its own).
  auto decorate = [&](auto *call) {
    unsigned at = 0;
    if (sret) {
      call->addParamAttr(0, Attribute::getWithStructRetType(ctx_, resultPass.memType));
      call->addParamAttr(0, Attribute::getWithAlignment(ctx_, Align(resultPass.align)));
      at = 1;
    }
    for (size_t k = 0; k < sig.params.size(); ++k) {
      const CPass &pass = passes[k];
      if (!byValue(sig.params[k])) {
        ++at;
        continue;
      }
      if (pass.kind == CPass::Kind::ByVal) {
        call->addParamAttr(at, Attribute::getWithByValType(ctx_, pass.memType));
        call->addParamAttr(at, Attribute::getWithAlignment(ctx_, Align(pass.align)));
      } else if (pass.kind == CPass::Kind::Parts && pass.alignStack) {
        call->addParamAttr(at, Attribute::getWithStackAlignment(ctx_, Align(8)));
      } else if (pass.kind == CPass::Kind::Parts && pass.inReg) {
        call->addParamAttr(at, Attribute::InReg);
      }
      at += pass.kind == CPass::Kind::Parts ? (unsigned)pass.parts.size() : 1;
    }
  };
  auto *declaration = dyn_cast<Function>(address);
  if (declaration && declaration->getFunctionType() == ty &&
      cConvention(sig.stdcall) == CallingConv::X86_StdCall)
    decorate(declaration);
  // The call, its context the one callbacks on this thread run in meanwhile. An unwind one of them left (an error, a
  // BREAK, a QUIT) stays pending past what C gave, given as always (an owned pointer then has its owner), for the
  // caller to see.
  Value *previous = b_.CreateCall(rtFfiEnter_, {ctx});
  Value *result = cCall(sig, ty, passedTypes, address, args, [&](CallInst *call) { decorate(call); });
  b_.CreateCall(rtFfiLeave_, {previous});
  Value *item = local(itemTy_, "c.out"); // what each `@` parameter's value goes through to its variable
  Constant *none = ConstantPointerNull::get(ptrTy_);
  for (size_t k = 0; k < sig.params.size(); ++k) {
    if (!sig.out[k]) continue;
    const CTypeRef &t = sig.params[k];
    Value *index = ConstantInt::get(i32_, k);
    if (t.is(CType::Buffer)) {
      b_.CreateCall(rtFfiOutBuffer_, {ctx, argc, argv, index, values[k]});
      continue;
    }
    Value *left = b_.CreateLoad(cType(passed(t)), cells[k]);
    if (t.isPointer()) { // what the variable holds stays when C left its address (xb_ffi_out_pointer)
      Value *pointee = t.kind == CTypeRef::Kind::Typed ? cDescriptor(t.of[0], records) : none;
      b_.CreateCall(rtFfiOutPointer_, {ctx, argc, argv, index, left, pointee, owners[k].first ? owners[k].first : none,
                                       owners[k].second ? owners[k].second : none});
      continue;
    }
    cGive(ctx, item, t, left, nullptr, nullptr, records);
    b_.CreateCall(rtFfiOut_, {ctx, argc, argv, index, item});
  }
  if (recordResult) { // a new object of the structure, its memory a copy of the bytes C gave
    if (resultPass.kind == CPass::Kind::Parts) b_.CreateStore(result, resultBuffer);
    b_.CreateCall(rtCStructCopy_, {ctx, ret, cDescriptor(sig.result, records), resultBuffer});
  } else {
    cGive(ctx, ret, cCallback(sig.result, records) ? cScalar(CType::Pointer) : sig.result, result, resultOwner.first,
          resultOwner.second, records);
  }
  auto freeScratch = [&] {
    for (Value *s : scratch)
      if (s) b_.CreateCall(rtFfiFree_, {b_.CreateLoad(ptrTy_, s)});
    for (Value *s : slots)
      if (s) b_.CreateCall(rtFfiCallbackDone_, {b_.CreateLoad(ptrTy_, s)});
  };
  freeScratch();
  b_.CreateRetVoid();
  b_.SetInsertPoint(fail); // the error raised, its result (a substituted value) in `ret`
  freeScratch();
  b_.CreateRetVoid();
}

} // namespace xb
