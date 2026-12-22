#pragma once

#include "codegen/FramePlan.h"
#include "common/Diagnostics.h"
#include "xir/IR.h"

#include <llvm/IR/DataLayout.h>
#include <llvm/IR/IRBuilder.h>
#include <llvm/IR/LLVMContext.h>
#include <llvm/IR/Module.h>

#include <functional>
#include <initializer_list>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace xb {

// Lowers an xIR module into an in-memory LLVM module (docs/xir.md, phase 1).
//
// Execution model (see docs/runtime.md):
//  * every item lives in the function's item frame, an alloca linked into
//    the context's chain (GC roots); FramePlan decides which item goes where;
//  * operations call the runtime;
//  * after an operation that can fail, and on each loop's back edge,
//    ctx->pending is tested (requests of other threads arrive there too) and
//    the function leaves through the operation's unwind block (its exit) when
//    it must unwind.
class CodeGen {
public:
  CodeGen(llvm::LLVMContext &ctx, llvm::Module &mod, Diagnostics &diag);
  // Modules of the runtime (xbc --runtime): public functions are runtime functions (xbf_NAME, in the runtime's
  // symbol table already, so not registered), and their frames keep line 0, as the runtime's C functions show.
  void setRuntimeLibrary(bool on) { runtimeLibrary_ = on; }
  // Modules of xbase library `name` (xbc --library): their public functions are xbx_LIBRARY$NAME (where another module
  // of it calls them too: the driver's qualifyLibraryCalls names the library in those calls), the others
  // xbx_LIBRARY$MODULE$NAME; `stamp` its sources' and bodies' (defined, sourceStamp); `level` the modules'
  // (XB_LEVEL_PROGRAM in xbrt.h).
  void setLibrary(const std::string &name, uint64_t stamp, uint32_t level);
  // The stamps of the xbase libraries the program is compiled with, which it references (keepReferences).
  void requireLibraries(std::vector<std::pair<std::string, uint64_t>> stamps) { libraryStamps_ = std::move(stamps); }
  static std::string librarySymbol(const std::string &module, const std::string &name);
  static std::string xblibSymbol(const std::string &library, const std::string &name);
  // A library's function that is not public (a STATIC function, a method, a typed copy, a resume function): its
  // module's scope in the library, so that a program running one of the library's bodies in place calls it.
  static std::string xblibInternalSymbol(const std::string &library, const std::string &module,
                                         const std::string &name);
  // The stamp of sources (a module of the runtime's, prefix XB_LIBRARY_FUNC_PREFIX, or a library's): PREFIX SCOPE
  // $source$ and the hash in 16 hexadecimal digits.
  static std::string sourceStamp(const char *prefix, const std::string &scope, uint64_t hash);
  // Adds one module of the program to the LLVM module; several modules may
  // share it (one object for several sources), each adding its own functions,
  // STATICs and registration.
  void run(const xir::Module &m);
  // Then: the program entry calling `start` (none without one), and the check
  // of the LLVM module.
  bool finish(const xir::Function *start);
  // The xIR function an LLVM function lowers (its entry, its direct body), null for none.
  const xir::Function *sourceOf(const llvm::Function *f) const;

private:
  // Fields of xb_item, xb_frame and the head of xb_ctx, in the LLVM structs
  // that mirror them.
  enum ItemField : unsigned { FType = 0, FWidth = 1, FDec = 2, FValue = 3 };
  enum FrameField : unsigned {
    FramePrev = 0,
    FrameProc = 1,
    FrameCount = 2,
    FrameLine = 3,
    FrameArgv = 4,
    FrameArgc = 5,
    FrameSlots = 6
  };
  enum CtxField : unsigned {
    CtxPending = 0,
    CtxDecimals = 1,
    CtxFrames = 2,
    CtxStackLimit = 3,
    CtxLent = 4,
    CtxTlab = 5
  };
  enum TlabField : unsigned { TlabCursor = 0, TlabLimit = 1, TlabAllocated = 2, TlabBirth = 3 }; // xb_tlab
  enum ClassDefField : unsigned { ClassDefRuntime = 18, ClassDefMake = 19 };                   // xb_class_def
  enum MethodDefField : unsigned { MethodDefDirect = 4 }; // xb_class_method_def
  enum ClassMakeField : unsigned { // xb_class_make
    ClassMakeCls = 0,
    ClassMakeModel = 1,
    ClassMakeVars = 2,
    ClassMakeEmpties = 3,
    ClassMakeEmpty = 4
  };
  enum GcHdrField : unsigned { GcHdrSize = 0, GcHdrKind = 1, GcHdrState = 2, GcHdrFlags = 3 }; // xb_gc_hdr
  enum ArrayField : unsigned { ArrayLen = 0, ArrayCap = 1, ArrayData = 2 };
  enum ObjectField : unsigned { ObjectCls = 0, ObjectNvars = 1, ObjectVars = 2 }; // xb_object
  // xb_block
  enum BlockField : unsigned { BlockFn = 0, BlockDirect = 1, BlockParams = 2, BlockNcells = 3, BlockCells = 4 };
  enum RefField : unsigned { RefColl = 0, RefIndex = 1, RefValue = 2, RefKey = 3 };     // xb_ref
  enum HashField : unsigned { HashLen = 0, HashUsed = 1, HashEntries = 6 };           // xb_hash
  enum HEntryField : unsigned { HEntryKey = 0, HEntryValue = 1 };                     // xb_hentry
  enum StrField : unsigned { StrFlags = 0, StrHash = 1, StrLen = 2, StrBytes = 3 }; // xb_str
  enum StrBufField : unsigned { StrBufBytes = 2 };                                    // xb_strbuf
  // Classes of memory compiled code reaches, which never overlap (TBAA):
  // items outside the heap (frames, Local and scratch items, STATIC storage,
  // literals), items in the heap (elements, cells, reference targets), array
  // headers, codeblocks' cell pointers, the context's head and the thread's
  // allocation hole, frame links, the
  // collector's state bytes, strings and views' buffers (compiled code reads
  // them, and writes the strings an `append` grows: bytes, length, flags,
  // room), objects' class pointers, and FOR EACH references' positions.
  // Unknown memory is not tagged.
  enum class Mem : uint8_t {
    Unknown, Item, HeapItem, ArrayHeader, BlockCells, Ctx, FrameLink, GcState, String, ObjectHeader, RefIndex, Count_
  };

  // CodeGen.cpp: types, runtime declarations, the module, functions and
  // their frames, item and basic block helpers.
  void initTypes();
  llvm::StructType *frameType(uint32_t nslots);
  void pushFrame(uint32_t nslots, uint32_t nparams, llvm::Value *argc, llvm::Value *argv, llvm::Constant *proc,
                 bool keepArgs);
  void directEntries(const xir::Module &m);
  void genThunk(const xir::Function &f);
  void genBlockEntry(const xir::Function &f);
  void takeLent(const xir::Function &f, llvm::Function *thunk, llvm::Value *argc, llvm::Value *argv);
  bool lends(const xir::Instruction &i, size_t first) const;
  void lend(llvm::Value *argv);
  void endLend();
  void cacheWords(const xir::Value *v);
  llvm::Value *argItem(llvm::Value *argc, llvm::Value *argv, uint32_t k);
  llvm::Constant *procOf(const xir::Function &f);
  void markLine(llvm::Instruction *i);
  llvm::Value *innermostFrame() const;
  bool showsLines() const;
  uint32_t lineValue(size_t depth, uint32_t line);
  void openInlineInstances(const xir::CFG &cfg);
  void finishProcs();
  void placeLines();
  // `prev`: the frame the chain has now, when known (else it is read from the context).
  void linkFrame(llvm::Value *frame, llvm::Value *nslots, llvm::Value *proc, llvm::Value *prev = nullptr);
  void checkStack(llvm::Value *frame, llvm::BasicBlock *exit, llvm::Value *stackSave);
  void unlinkFrame(llvm::Value *frame, llvm::Value *prev = nullptr);
  llvm::FunctionCallee rt(const char *name, llvm::Type *ret, std::initializer_list<llvm::Type *> params);
  void addAbiAttributes(llvm::Function *f);
  void stampSources(const xir::Module &m);
  void keepReferences(const std::vector<llvm::Constant *> &symbols, const std::string &name);
  llvm::Function *functionOf(const xir::Function *f);
  llvm::Function *declare(const xir::Function &f);
  llvm::Function *externFunction(const xir::Callee &c);
  // EXTERN C FUNCTION's thunks (codegen/Ffi.cpp).
  llvm::Function *cFunction(const xir::Callee &c);
  void genCFunctions();
  void genCThunk(llvm::Function *thunk, const std::string &declared, const CSignature &sig);
  llvm::Type *cType(CType t);
  llvm::CallingConv::ID cConvention(bool stdcall);
  llvm::Attribute::AttrKind cExtension(llvm::Type *type, CType c, bool result, bool relied);
  void cExtensions(llvm::CallInst *call, const std::vector<std::optional<CType>> &params,
                   const std::vector<llvm::Type *> &types);
  llvm::Value *cAddress(const std::string &symbol, const std::string &file, llvm::FunctionType *ty, bool stdcall,
                        uint64_t argBytes, llvm::Value *ctx, llvm::Value *ret, llvm::Value *fnName, llvm::Value *argc,
                        llvm::Value *argv, llvm::BasicBlock *fail);
  llvm::Function *cRelease(const COwner &o);
  llvm::Value *cCall(const CSignature &sig, llvm::FunctionType *ty,
                     const std::vector<std::optional<CType>> &passedTypes,
                     llvm::Value *address, const std::vector<llvm::Value *> &args,
                     const std::function<void(llvm::CallInst *)> &decorate);
  // The structures a signature reaches, by name; their types laid out and described (codegen/CLayout.cpp).
  using CRecords = std::unordered_map<std::string, const CStructDef *>;
  void cGive(llvm::Value *ctx, llvm::Value *to, const CTypeRef &t, llvm::Value *v, llvm::Value *release,
             llvm::Value *owner, const CRecords &records);
  CRecords recordsOf(const CSignature &sig);
  size_t recordVariant(const CStructDef &d);
  std::string cTypeKey(const CTypeRef &t, const CRecords &records);
  llvm::Type *cMemType(const CTypeRef &t, const CRecords &records);
  llvm::Constant *cDescriptor(const CTypeRef &t, const CRecords &records);
  uint64_t cMaxObjectSize();
  const CStructDef *cCallback(const CTypeRef &t, const CRecords &records);
  llvm::Type *cArgType(const CTypeRef &t);
  llvm::Constant *cTrampolines(llvm::Constant *desc, const CStructDef &d);
  void cTooLarge(const std::string &what);
  // A structure by value (codegen/CAbi.cpp): its scalars by offset; how it passes as an argument or returns.
  struct CLeaf {
    uint64_t offset;
    CType type;
  };
  struct CPass {
    enum class Kind { Parts, ByVal, Indirect, Sret, Unsupported };
    Kind kind = Kind::Unsupported;
    std::vector<llvm::Type *> parts; // Parts: the arguments, each the value at its offset
    std::vector<uint64_t> offsets;
    llvm::Type *result = nullptr;    // a returned Parts: the type the call gives
    llvm::Type *memType = nullptr;   // the record's type in memory
    uint64_t align = 0;              // ByVal, Sret
    bool alignStack = false;         // AArch64 (not Apple's): a homogeneous aggregate's stack slot of 8 bytes
    bool inReg = false;              // PowerPC 64: a FLOAT or DOUBLE alone, in a floating-point register
    unsigned gprs = 0, sses = 0;     // x86-64 System V: the registers its parts take
  };
  struct CRegs { // x86-64 System V: the argument registers left
    unsigned gprs = 6, sses = 8;
  };
  void cLeaves(const CTypeRef &t, uint64_t base, const CRecords &records, std::vector<CLeaf> &out);
  llvm::Type *cHomogeneous(const std::vector<CLeaf> &leaves, uint64_t size, unsigned max, unsigned &count);
  llvm::Type *cSingleFloating(const std::vector<CLeaf> &leaves, uint64_t size);
  bool cRegisterSized(const CTypeRef &t, const CRecords &records);
  static constexpr uint64_t kLeavesLimit = 64; // no convention looks into the members of a larger record
  static constexpr uint64_t kPpc64MaxWords = 8; // PowerPC 64: a record of more 64-bit words passes whole (byval)
  bool cSysVParts(const std::vector<CLeaf> &leaves, uint64_t size, CPass &pass);
  CPass cPassParam(const CTypeRef &t, const CRecords &records, CRegs &regs);
  CPass cPassReturn(const CTypeRef &t, const CRecords &records);
  static bool cElfV2(const llvm::Triple &triple);
  void genFunction(const xir::Function &f);
  void genModuleRegistration(const xir::Module &m);
  void genRequests(const xir::Module &m);
  void collectMemvars(const xir::Module &m);
  void genEntry(const xir::Function &start);
  void emitAbiCheck();
  llvm::BasicBlock *newBlock(const char *name);
  unsigned headerShift(ItemField f);
  unsigned valueShift(unsigned bits);
  llvm::Constant *headerWord(uint32_t tag, uint16_t width, uint16_t dec);
  llvm::Value *heapItem(llvm::Value *addr);
  Mem itemMemory(llvm::Value *addr);
  // The alias information of a load or store of memory class `m`.
  template <class Access> Access *tag(Access *access, Mem m) {
    if (llvm::MDNode *t = tbaa_[(size_t)m]) access->setMetadata(llvm::LLVMContext::MD_tbaa, t);
    return access;
  }
  llvm::LoadInst *loadFrom(llvm::Type *t, llvm::Value *addr, Mem m, const llvm::Twine &name = "");
  llvm::Value *loadHeader(llvm::Value *item);
  // Whether the item at `item` is an object seen as itself: of type XB_T_OBJECT, its width 0 (no cast).
  llvm::Value *objectAsItself(llvm::Value *item);
  llvm::Value *itemType(llvm::Value *item);
  llvm::Value *typeOf(const xir::Value *v, llvm::Value *item);
  llvm::Value *payloadWord(llvm::Value *v);
  void storeWords(llvm::Value *dst, llvm::Value *header, llvm::Value *payload);
  struct Words {
    llvm::Value *header, *payload; // the two words of an item
  };
  Words loadWords(llvm::Value *item);
  Words itemWords(llvm::Value *item);
  struct DirectArg {
    enum Kind { Ctx, Ret, Frame, Self, Header, Value } kind;
    uint32_t param; // of a Header or Value
  };
  static std::vector<DirectArg> directLayout(bool block, bool ret, uint32_t nparams);
  std::vector<llvm::Value *> directArgs(bool block, llvm::Value *ret, llvm::Value *frame, llvm::Value *self,
                                        const std::vector<Words> &words);
  llvm::Argument *directArg(DirectArg::Kind kind, uint32_t param = 0);
  void callDirect(llvm::Value *entry, bool words, llvm::Value *d, const std::vector<llvm::Value *> &args);
  llvm::StructType *wordsType();
  void clearArgs(llvm::Value *argv, uint32_t n);
  void copyItem(llvm::Value *dst, llvm::Value *src);
  void setNil(llvm::Value *dst);
  void storeTagged(llvm::Value *dst, uint32_t tag, llvm::Value *v);
  void storeLogical(llvm::Value *dst, llvm::Value *bit);
  void checkPending(llvm::BasicBlock *unwind, bool collects = false);
  void pollOnBackEdge(const xir::BasicBlock *from, const xir::BasicBlock *to);

  // Literals.cpp
  llvm::StructType *strType(llvm::Type *data);
  llvm::StructType *strBufType();
  llvm::Constant *literalItem(uint32_t type, uint16_t width, uint16_t dec, llvm::Constant *payload);
  llvm::Constant *funcRef(const xir::Callee &c);
  llvm::Constant *constantPayloadWord(llvm::Constant *payload);
  llvm::Constant *literal(const xir::Constant &c);
  llvm::GlobalVariable *tableData(const xir::Var &table);
  llvm::GlobalVariable *tableBroken(const xir::Var &table);
  llvm::Constant *stringLiteral(const std::string &s);
  llvm::Constant *messageName(const std::string &message);
  llvm::Constant *aliasName(const std::string &alias);
  llvm::Constant *fieldCache();

  // Variables.cpp: where variables are, references, write barriers.
  llvm::Value *slot(uint32_t idx);
  llvm::Value *staticAddress(uint32_t idx);
  llvm::Value *capturedCellAddress(llvm::Value *block, uint32_t index);
  llvm::Value *capturedCell(const xir::Var &v);
  llvm::Value *rawAddress(const xir::Var &v);
  struct VarTarget {
    llvm::Value *local = nullptr;       // the item in place, or null
    llvm::BasicBlock *shared = nullptr; // the runtime's path, or null
    llvm::Value *type = nullptr, *ptr = nullptr;
  };
  llvm::LoadInst *stateByte(llvm::Value *obj, llvm::AtomicOrdering order);
  llvm::Value *storageLocal();
  llvm::Value *isLocalState(llvm::Value *state);
  llvm::Value *isLocalItems(llvm::Value *state);
  llvm::Value *elemsOf(llvm::Value *state);
  llvm::LoadInst *objectState(llvm::Value *obj, bool fromItem = true);
  llvm::MDNode *itemLayout();
  void recordIfOld(llvm::Value *obj, llvm::Value *state, const Words *value = nullptr);
  void elementBarrier(const xir::Value *value, llvm::Value *v, llvm::Value *array, llvm::Value *pos0);
  uint8_t compactFormFor(const xir::Value *value);
  void branchOnItems(llvm::Value *state, llvm::BasicBlock *items, llvm::BasicBlock *other);
  void branchOnForm(llvm::Value *state, uint8_t form, llvm::BasicBlock *items, llvm::BasicBlock *compact,
                    llvm::BasicBlock *slow);
  void storeCompact(uint8_t form, llvm::Value *v, llvm::Value *array, llvm::Value *pos0, llvm::BasicBlock *put,
                    llvm::BasicBlock *slow);
  llvm::Value *needsRecord(llvm::Value *state);
  bool mayReferToHeap(const xir::Value *v);
  llvm::Value *isLocal(llvm::Value *obj, bool fromItem = true);
  bool inItsCell(const xir::Var &v) const;
  VarTarget varTarget(const xir::Var &v, xir::Access a, bool load = false);
  llvm::Value *loadVar(const xir::Var &v, xir::Access a, llvm::Value *shadow, llvm::BasicBlock *unwind);
  void storeVar(const xir::Var &v, xir::Access a, llvm::Value *src, llvm::BasicBlock *unwind);
  llvm::Value *hashLength(llvm::Value *hash);
  void copyFrame(llvm::Value *frame, uint32_t n, bool restore);
  llvm::Value *inlineRefTarget(llvm::Value *ref, llvm::BasicBlock *miss, llvm::Value *coll = nullptr,
                               llvm::Value *collType = nullptr);
  llvm::Value *hashEntryAt(llvm::Value *hash, llvm::Value *pos0, llvm::BasicBlock *miss);
  llvm::BasicBlock *beginUnlikely(llvm::Value *cond, const char *name);
  void endUnlikely(llvm::BasicBlock *join);
  llvm::Value *holdsRef(llvm::Value *item);
  void cellStoreWritten(llvm::Value *cell, bool fromItem);
  void cellWritten(llvm::Value *cell);
  void writeBarrier(const xir::Var &v, xir::Access a);
  void refOf(const xir::Var &v, llvm::Value *dst);
  llvm::Value *isStaticArg(const xir::Var &v);
  llvm::Value *eachHow(const xir::Instruction &i);

  // FastPaths.cpp: integer cases of operators inline
  llvm::Value *isInt(llvm::Value *item);
  llvm::Value *isIntType(llvm::Value *type);
  llvm::Value *intValue(llvm::Value *item);
  llvm::Value *itemPointer(llvm::Value *item, const char *name);
  llvm::Value *arrayLength(llvm::Value *array);
  llvm::Value *arrayData(llvm::Value *array);
  llvm::Value *arrayElement(llvm::Value *array, llvm::Value *pos0);
  llvm::Value *compactElement(llvm::Value *array, llvm::Type *ty, llvm::Value *pos0);
  void storeInt(llvm::Value *dst, llvm::Value *v);
  void storeDouble(llvm::Value *dst, llvm::Value *v, llvm::Value *dec);
  llvm::Value *isNumberType(llvm::Value *type);
  llvm::Value *bothInts(llvm::Value *ta, llvm::Value *tb);
  llvm::Value *exactNumbers(llvm::Value *a, llvm::Value *ta, llvm::Value *b, llvm::Value *tb);
  llvm::Value *exactAsDouble(llvm::Value *item, llvm::Value *type);
  llvm::Value *numberDec(llvm::Value *item, llvm::Value *type);
  llvm::Value *doublesHeader(bool product, llvm::Value *ha, llvm::Value *hb);
  llvm::Value *numberAsDouble(llvm::Value *item, llvm::Value *type);
  void branchLikely(llvm::Value *cond, llvm::BasicBlock *fast, llvm::BasicBlock *slow);
  void findFusedComparisons(const xir::BasicBlock &b);
  static llvm::CmpInst::Predicate llvmPredicate(xir::IntPred p);
  void emitBinary(const xir::Instruction &i);
  void emitJoin(const xir::Instruction &i);
  void emitDivMod(const xir::Instruction &i, llvm::Value *a, llvm::Value *b, llvm::Value *d);
  llvm::Value *doubleRemainder(llvm::Value *x, llvm::Value *y);
  // trunc( v ) without a call: what llvm.trunc gives, which a target without the instruction (x86-64 before
  // SSE4.1) makes a call of the C library.
  llvm::Value *truncDouble(llvm::Value *v);
  void sendInPlace(const xir::Instruction &i, llvm::Value *argv, llvm::Value *d, llvm::GlobalVariable *cache, bool lent,
                   const std::function<void()> &slowSend);
  llvm::Function *sendWay();
  void sendCompact(const xir::Instruction &i, llvm::Value *argv, llvm::Value *d, llvm::GlobalVariable *cache,
                   const std::function<void()> &slowSend);
  llvm::Function *sendWay_ = nullptr; // the object's, every module added (sendWay)
  llvm::Value *objectVariable(llvm::Value *obj, llvm::Value *slot, llvm::BasicBlock *shared, llvm::Value *&state);
  void storeObjectVariable(llvm::Value *obj, llvm::Value *var, llvm::Value *state, const xir::Value *v,
                           const Words &value);
  void copyObjectVariable(llvm::Value *d, llvm::Value *var);
  void emitObjectAccess(const xir::Instruction &i);
  llvm::Value *genFrame(llvm::Value *gen, llvm::BasicBlock *slow, llvm::Value *&state);
  void emitGenRestore(const xir::Instruction &i);
  void emitGenYield(const xir::Instruction &i);
  llvm::Value *localGenerator(llvm::Value *coll, llvm::BasicBlock *other);
  void emitEnumLen(const xir::Instruction &i);
  llvm::Value *setDecimals();
  void emitForTest(const xir::Instruction &i);
  bool emitBitCall(const xir::Instruction &i);
  // InlineCalls.cpp: Len, Asc, Chr, SubStr( c, n, 1 ), Int, PCount and PValue( n ) in place.
  void findFusedCalls(const xir::BasicBlock &b);
  bool fusedDivision(const xir::Instruction &i) const;
  void emitIntOfQuotient(const xir::Instruction &div, llvm::Value *d, llvm::BasicBlock *join);
  llvm::Value *defaultWidth(llvm::Value *wide);
  void findFusedSends(const xir::BasicBlock &b);
  bool emitInlineCall(const xir::Instruction &i);
  llvm::Value *strLength(llvm::Value *str);
  llvm::Value *strData(llvm::Value *str);
  llvm::Value *strByte(llvm::Value *str, llvm::Value *pos, bool mayBeView = true);
  llvm::Value *byteString(llvm::Value *c);
  void shareString(llvm::Value *item);
  llvm::Value *isGrowing(llvm::Value *flags);
  void emitAppend(const xir::Instruction &i);
  void copyBytes(llvm::Value *dst, llvm::Value *src, llvm::Value *n, llvm::BasicBlock *done);
  void findSharingLoads(const xir::Function &f, const xir::CFG &cfg);
  llvm::Value *loadEachElement(const xir::Instruction &load, llvm::Value *own);
  llvm::Value *elementByte(const xir::Instruction &use, const xir::Value *v, llvm::BasicBlock *miss);
  void shareOnEdge(const xir::BasicBlock *from, const xir::BasicBlock *to);
  void emitBitOp(xb_bit_op op, llvm::Value *x, llvm::Value *tx, llvm::Value *y, llvm::Value *ty, llvm::Value *d,
                 llvm::function_ref<void()> slow);
  void emitBitOperator(const xir::Instruction &i, const xb_bit_function &f);
  void emitNeg(const xir::Instruction &i);
  llvm::Value *numberAsInteger(llvm::Value *item, llvm::Value *type);
  llvm::Value *bitApply(xb_bit_op op, llvm::Value *x, llvm::Value *y);
  void inlineIndex(const xir::Instruction &i, llvm::Value *base, llvm::Value *idx, llvm::BasicBlock *slow,
                   llvm::BasicBlock *items, llvm::BasicBlock *compact, uint8_t form, llvm::Value *&array,
                   llvm::Value *&pos, llvm::Value *&state);
  void emitIndex(const xir::Instruction &i);
  void emitTableIndex(const xir::Instruction &i);
  void emitLocalTableIndex(const xir::Instruction &i);
  void emitTableLen(const xir::Instruction &i);
  void emitNot(const xir::Instruction &i);
  llvm::Value *indexPosition(llvm::Value *idx, llvm::Value *idxType, llvm::Value *ok, llvm::BasicBlock *slow);
  // bools: a fused truth test's answers (the logical's path writes no item into d then)
  void emitCompactRead(bool logical, llvm::Value *d, llvm::Value *array, llvm::Value *pos, llvm::BasicBlock *compact,
                       llvm::BasicBlock *slow, llvm::BasicBlock *join,
                       std::vector<std::pair<llvm::Value *, llvm::BasicBlock *>> *bools = nullptr);
  void emitIndexSet(const xir::Instruction &i);
  void emitMakeBlock(const xir::Instruction &i);
  bool emitBlockInHole(const xir::Instruction &i, llvm::Value *function, llvm::Value *entry, uint32_t ncells,
                       llvm::BasicBlock *slow);
  void emitClassNew(const xir::Instruction &i);
  bool emitArrayLiteral(const xir::Instruction &i);
  llvm::Value *allocateInHole(llvm::Value *size, xb_gc_kind kind, uint8_t state, llvm::BasicBlock *slow,
                              llvm::Value *extra = nullptr, llvm::Value **birth = nullptr);
  llvm::Value *roundToAlign(llvm::Value *size);
  void writeGcHeader(llvm::Value *at, llvm::Value *size, xb_gc_kind kind, uint8_t state, llvm::Value *birth);
  uint64_t arrayItemsOffset() const;
  uint64_t objectBytes(uint64_t size) const;

  // Instructions.cpp
  void emit(const xir::Instruction &i);
  void emitDirectCall(const xir::Instruction &i, llvm::Value *d);
  void emitBranch(const xir::Target &t);
  llvm::Value *addr(const xir::Value *v);
  llvm::AllocaInst *entryAlloca(const char *name);
  llvm::Value *scratchItem(unsigned k);
  llvm::Value *callArg(llvm::Value *item, unsigned k);
  struct CallResult {
    llvm::Value *arg;   // what the call writes
    llvm::Value *local; // the Local home it is copied to after the call, or null
  };
  CallResult callResult(llvm::Value *item, unsigned k);
  void callDone(const CallResult &r);
  void callItemOp(llvm::FunctionCallee fn, llvm::Value *result, std::initializer_list<llvm::Value *> operands);
  llvm::FunctionCallee binaryOp(const xir::Instruction &i);
  llvm::Value *dest(const xir::Instruction &i);
  llvm::Value *value(const xir::Value *v);
  llvm::Value *testTruth(llvm::Value *item, llvm::BasicBlock *unwind, llvm::Value *type, bool ofNot);
  llvm::Value *logicalValue(llvm::Value *item);
  llvm::Value *operandGroup(const xir::Instruction &i);
  void withRest(const xir::Instruction &i, llvm::Value *group,
                llvm::function_ref<void(llvm::Value *argc, llvm::Value *argv)> emit);

  llvm::LLVMContext &ctx_;
  llvm::Module &mod_;
  const llvm::DataLayout &dl_;
  Diagnostics &diag_;
  // Every call it creates is marked with the source line of the xIR
  // instruction being lowered (lineKind_), for placeLines.
  llvm::IRBuilder<llvm::ConstantFolder, llvm::IRBuilderCallbackInserter> b_;
  unsigned lineKind_ = 0;

  llvm::MDNode *tbaa_[(size_t)Mem::Count_] = {}; // access tags, by class (none for Unknown)

  // types
  llvm::StructType *itemTy_ = nullptr;
  llvm::IntegerType *i8_, *i16_, *i32_, *i64_, *intPtrTy_;
  llvm::PointerType *ptrTy_;
  llvm::FunctionType *xbFuncTy_ = nullptr;
  llvm::FunctionType *blockFnTy_ = nullptr;
  llvm::FunctionType *initFnTy_ = nullptr;
  llvm::StructType *blockTy_ = nullptr;     // xb_block: { fn, direct, nparams, ncells, cells[] }
  llvm::StructType *arrayTy_ = nullptr;     // xb_array: { len, cap, data } (its items follow)
  llvm::StructType *objectTy_ = nullptr;    // xb_object: { cls, nvars, vars }
  llvm::StructType *tlabTy_ = nullptr;      // xb_tlab: { cursor, limit, allocated, birth }
  llvm::StructType *classDefTy_ = nullptr;  // xb_class_def
  llvm::StructType *classMakeTy_ = nullptr; // xb_class_make: { cls, model, nvars, nempty, empty }
  // xb_class_method_def: { message, fn, flags, nparams, direct, direct_kind, attributes, spelled, type, params,
  // nparamDefs, typeClasses, ntypeClasses }
  llvm::StructType *methodDefTy_ = nullptr;
  llvm::StructType *gcHdrTy_ = nullptr;     // xb_gc_hdr: { size, kind, state, flags }
  llvm::StructType *refTy_ = nullptr;       // xb_ref: { coll, index, value, key, loop }
  llvm::StructType *hashTy_ = nullptr;      // xb_hash: { len, used, cap, flags, imask, hint, entries }
  llvm::StructType *hentryTy_ = nullptr;    // xb_hentry: { key, value }
  llvm::StructType *ctxHeadTy_ = nullptr; // the first fields of xb_ctx: pending, decimals, frames, stack limit, lent
  llvm::GlobalVariable *nilItem_ = nullptr; // a NIL item: missing arguments
  llvm::GlobalVariable *strBytes_ = nullptr; // xb_str_bytes, declared when first used
  llvm::GlobalVariable *generatorClass_ = nullptr; // xb_generator_class, declared when first used
  uint64_t itemSize_ = 0;
  llvm::Align itemAlign_;
  uint64_t unionSize_ = 0;

  // runtime entry points
  llvm::FunctionCallee rtCondNot_; // xb_cond_not
  llvm::FunctionCallee rtCondError_, rtForTest_, rtAbiCheck_, rtStackOverflow_, rtStackDeep_;
  llvm::FunctionCallee rtStrLeft_, rtStrRight_, rtStrSub_; // typed substrings: xb_str_left, ... (xbrt.h)
  llvm::FunctionCallee rtInc_, rtDec_, rtNeg_, rtNot_, rtBitNot_, rtAppend_, rtNumDefaultDec_, rtPending_,
      rtPendingGc_;
  llvm::FunctionCallee rtHasOperator_; // xb_class_has_operator
  llvm::FunctionCallee doubleMarker_;  // SpeculatedDoubles.h
  llvm::FunctionCallee rtSeqCatch_, rtSeqValue_, rtSeqWith_, rtSeqRestore_, rtSeqSuspend_, rtSeqResume_;
  llvm::FunctionCallee rtHashNew_, rtEachKey_;
  llvm::FunctionCallee rtArgsRest_;
  llvm::FunctionCallee rtExp_, rtLog_; // xb_exp, xb_log: no memory touched
  llvm::FunctionCallee rtArrayNew_, rtIndex_, rtIndexSet_, rtWriteItem_, rtWriteItems_, rtCellOf_, rtCellNew_,
      rtBlockNew_, rtRootPush_, rtRootPop_;
  llvm::FunctionCallee rtEnumLen_, rtEachSource_, rtEachShared_, rtEachEnter_, rtEachMove_, rtEachLeave_, rtRefLoad_;
  llvm::FunctionCallee rtRefStore_;
  llvm::FunctionCallee rtSwitchCheck_;
  llvm::FunctionCallee rtSwitchMatch_;
  llvm::FunctionCallee rtModuleRegister_, rtProgramRun_, rtGcRemember_, rtRefOf_, rtRefElem_;
  llvm::FunctionCallee rtFfiSymbol_, rtFfiInt_, rtFfiDouble_, rtFfiBool_, rtFfiPointer_, rtFfiCString_, rtFfiBuffer_,
      rtFfiWString_, rtFfiFree_, rtFfiGiveInt_, rtFfiGiveDouble_, rtFfiGiveBool_, rtFfiGivePointer_, rtFfiGiveCString_,
      rtFfiGiveWString_, rtFfiOut_, rtFfiOutBuffer_, rtFfiOutPointer_, rtFfiBlocking_, rtCStructRegister_,
      rtBlockTreesRegister_, rtCStructNew_, rtCStructCopy_, rtFfiCallback_, rtFfiCallbackDone_, rtFfiEnter_,
      rtFfiLeave_, rtCallbackInvoke_;
  llvm::FunctionCallee rtMvMark_, rtMvRelease_, rtMvGet_, rtMvSet_, rtMvRef_, rtMvPrivate_, rtMvPublic_, rtMvParam_;
  llvm::FunctionCallee rtMvField_, rtFieldGet_, rtFieldSet_;
  llvm::FunctionCallee rtSendFrom_, rtClassInstance_, rtClassesRegister_, rtObjectGet_, rtObjectSet_;
  llvm::FunctionCallee rtGenNew_, rtGenRestore_, rtGenYield_, rtGenDone_;
  llvm::FunctionCallee rtAsyncNew_, rtAsyncRestore_, rtAsyncSuspend_, rtAwaitReady_, rtAwaitResult_, rtAwaitWait_;
  llvm::FunctionCallee rtAgenNew_, rtAsyncYield_;
  llvm::FunctionCallee rtAwaitFuse_, rtAwaitFused_;
  llvm::GlobalVariable *classTable_ = nullptr; // the module's xb_class_def array, or null
  const xir::Module *module_ = nullptr;        // the module being lowered
  void genClasses(const xir::Module &m);
  // The xb_class_def array of an xbase library's module (its symbol, xblibInternalSymbol "classes"), declared here.
  llvm::GlobalVariable *libraryClasses(const xir::Module &owner);
  // The variables an object of class `index` of module `m` has, when its line is that module's alone and single (each
  // class of at most one parent: the sum along it), else 0: class.new copies a model of that many at once.
  static uint32_t knownVarCount(const xir::Module &m, size_t index);
  // The xb_class_def of class `index` the module's code names (xir::classAt: its own, or a library's).
  llvm::Constant *classDef(int32_t index);
  llvm::FunctionCallee rtMacroGet_, rtMacroSet_, rtMacroCall_, rtMacroSend_, rtMacroRef_, rtMacroPrivate_;
  llvm::FunctionCallee rtMacroPublic_, rtMacroText_;
  std::map<BinOp, llvm::FunctionCallee> rtBin_;
  llvm::FunctionCallee rtAddGrow_; // xb_op_add_grow: a Binary add that `grows`
  llvm::FunctionCallee rtJoin_;    // xb_op_join: a JoinStep's slow path, a JoinEnd

  // state of the object (every module added)
  std::unordered_map<const xir::Function *, llvm::Function *> functions_;
  // The C functions' thunks by name, each with its signature; those whose bodies genCFunctions has to make; the
  // functions that call an owner, by owner.
  std::unordered_map<std::string, std::vector<std::pair<llvm::Function *, std::shared_ptr<const CSignature>>>>
      cThunks_;
  struct CPending {
    llvm::Function *thunk;
    std::string name;
    std::shared_ptr<const CSignature> sig;
  };
  std::vector<CPending> cPending_;
  std::vector<std::pair<COwner, llvm::Function *>> cReleases_;
  // The C types laid out: the declarations of each record name seen, the records' types and the descriptors, by key.
  std::unordered_map<std::string, std::vector<CStructDef>> cRecordDefs_;
  std::unordered_map<std::string, llvm::Type *> cRecordTypes_;
  std::unordered_map<std::string, llvm::Constant *> cDescs_;
  std::vector<llvm::Constant *> cRecordDescs_; // the records' descriptors, which the module registers
  std::set<std::string> cTooLarge_;             // the C types reported too large
  // Functions with a direct entry (directEntries): their body, which takes the parameters as items in registers
  // (header and value word of each); functions_ holds their dynamic entry, a thunk (genThunk), but for a NAME.plain
  // body, which has none.
  std::unordered_map<const xir::Function *, llvm::Function *> direct_;
  // Codeblocks with a body for arguments without references (Function::plainTwin): their function (xb_block.fn),
  // which goes to that body's direct entry or to their own body (genBlockEntry).
  std::unordered_map<const xir::Function *, llvm::Function *> blockEntries_;
  llvm::Function *blockFunction(const xir::Function *f) const;

  llvm::GlobalVariable *statics_ = nullptr;   // the STATICs of the module being added
  llvm::Constant *scalarReplaced_ = nullptr; // xb_scalar_replaced (xbrt.h)
  llvm::Constant *storageShared_ = nullptr;  // xb_storage_shared (xbrt.h)
  llvm::Constant *file_ = nullptr;            // its source file name (xb_proc.file), or null
  // Its memory variables: the table of their xb_memvar (numbered by the runtime when the module registers), and the
  // address of each name's entry.
  llvm::GlobalVariable *memvarTable_ = nullptr;
  std::unordered_map<std::string, llvm::Constant *> memvars_;
  std::unordered_map<std::string, llvm::Constant *> strLits_;
  std::unordered_map<std::string, llvm::Constant *> numLits_;
  std::unordered_map<std::string, llvm::Constant *> messages_;
  std::unordered_map<const llvm::Value *, llvm::Constant *> funcRefs_; // by function: the item of @name()
  // The words of each literal item whose value word is a constant (a string's only where its pointer fills the
  // word): a copy of the literal stores them instead of loading them.
  std::unordered_map<const llvm::Value *, std::pair<llvm::Constant *, llvm::Constant *>> literalWords_;
  // Each table STATIC's elements and flag (tableData).
  std::unordered_map<const xir::Var *, std::pair<llvm::GlobalVariable *, llvm::GlobalVariable *>> tables_;
  llvm::Constant *nilLit_ = nullptr;
  llvm::Constant *trueLit_ = nullptr, *falseLit_ = nullptr;

  // the function being generated
  llvm::Function *fn_ = nullptr;
  llvm::Value *fnCtx_ = nullptr, *fnRet_ = nullptr, *fnBase_ = nullptr, *fnSelf_ = nullptr, *fnFrame_ = nullptr;
  // Inlined bodies (inline.enter, inline.leave): the inline.enter of each body open where each block starts, innermost
  // last; those open where the code being lowered is. A body that reads its arguments as received (PCount()), or an
  // ASYNC function's entry, links a frame of its own (by depth: bodies open at once are at different depths); another
  // links none, and where it runs the frame below it holds a position of its proc's table (xb_inline_pos in xbrt.h,
  // lineValue) as its line. The frame each call (or the line store of a link) stores its line in, when not the
  // function's own (placeLines).
  const xir::Function *fnShown_ = nullptr; // the function being lowered
  std::vector<llvm::Value *> inlineFrames_;
  std::unordered_map<const xir::BasicBlock *, std::vector<const xir::Instruction *>> inlineAt_;
  std::vector<const xir::Instruction *> inlineOpen_;
  std::unordered_map<const xir::Instruction *, llvm::Value *> inlineFrame_; // the frame of a body that links one
  std::unordered_map<const xir::Instruction *, uint32_t> inlineCaller_;    // the line of the code a body is in
  // The positions of the bodies inlined into each frame of the function (the function's own, or a linked body's: its
  // inline.enter's in inlineTableOf_), the proc that holds them, and each one's index by its body and line.
  struct InlineTable {
    llvm::GlobalVariable *proc = nullptr;
    std::vector<llvm::Constant *> entries;
    std::map<std::pair<const xir::Instruction *, uint32_t>, uint32_t> index;
  };
  std::vector<InlineTable> inlineTables_; // the function's own first
  std::unordered_map<const xir::Instruction *, size_t> inlineTableOf_;
  bool inlinesBodies_ = false; // the function has inlined bodies: every call stores what its level shows
  llvm::Constant *withInlines(llvm::Constant *proc, llvm::Constant *inlines);
  std::unordered_map<llvm::Instruction *, llvm::Value *> callFrame_;
  std::unordered_map<const xir::Function *, llvm::Constant *> procs_; // procOf's, made once each
  llvm::Value *fnMark_ = nullptr; // the PRIVATE mark of an activation that may create PRIVATEs (xb_mv_mark), or null
  // The mark a PRIVATE statement checks against: fnMark_, or 0 for a function whose environment's PRIVATEs are its own
  // (xir::Function::ownsPrivates).
  llvm::Value *privateMark() { return fnMark_ ? fnMark_ : llvm::ConstantInt::get(i32_, 0); }
  uint32_t fnParams_ = 0; // the function's parameters: the arguments past them are what `...` passes on
  const xir::Instruction *emitting_ = nullptr; // the instruction being lowered (checkPending)
  uint32_t fnSkip_ = 0;   // 1 in a method: its first argument (Self) is not one PCount() and PValue() count
  // `...` passes its arguments on in place (no copy): the function's one args.rest, outside loops, in a call that
  // takes references, in a function that reads its arguments nowhere else (PCount(), PValue()).
  bool forwardInPlace_ = false;
  bool fnDirect_ = false; // the function being generated is a direct body: no argc and argv
  bool fnWords_ = false;  // a direct body that returns its result's words (returnsWords): fnRet_ is its own item
  // A direct body's caller's frame (its argument): linking the frame reads no memory, which would make every call wait
  // for the store of the call before (the chain of the context's frames); once frames are set up where they are needed
  // (FrameSetup.h), the unlink reads it back from the frame. Null otherwise.
  llvm::Value *fnPrev_ = nullptr;
  bool runtimeLibrary_ = false;
  llvm::BasicBlock *fnExit_ = nullptr;
  llvm::BasicBlock *unwind_ = nullptr; // where an operation of the current block that fails goes (xir unwind)
  uint32_t line_ = 0;                  // the source line of the xIR instruction being lowered (0: none)
  std::unordered_set<const llvm::Value *> quietCalls_; // runtime functions that never show the call stack
  const FramePlan *plan_ = nullptr;
  std::unordered_map<const xir::BasicBlock *, llvm::BasicBlock *> blocks_;
  std::unordered_map<const xir::BasicBlock *, size_t> blockOrder_; // reverse postorder: a back edge goes no later
  std::unordered_map<const xir::Value *, llvm::Value *> values_; // machine values; addresses of Place homes
  std::unordered_map<const xir::Instruction *, llvm::Value *> fusedTruth_; // truth tests a comparison answered
  std::unordered_map<const xir::Value *, llvm::AllocaInst *> locals_;       // Local homes
  std::unordered_map<const xir::Var *, llvm::AllocaInst *> paramItems_;    // parameters out of the frame
  std::unordered_set<const llvm::Value *> localItems_;                      // their addresses
  std::unordered_set<const llvm::Value *> unrootedItems_; // those of unrooted values (FramePlan::unrooted)
  std::vector<llvm::Value *> rootsHeld_;                  // root slots a call being made uses (callDone clears them)
  std::unordered_set<const llvm::Value *> heapItems_;                       // addresses of items in the heap
  std::vector<llvm::AllocaInst *> scratch_;                                 // runtime call operands
  llvm::AllocaInst *joinPieces_ = nullptr; // the pieces' addresses of an xb_op_join call (emitJoin)
  llvm::AllocaInst *blockTemp_ = nullptr;  // a codeblock while its cells are made (a C root then)
  std::string moduleName_;                                                  // the module's (librarySymbol)
  std::string library_;                                                     // setLibrary's name ("": none)
  uint64_t libraryStamp_ = 0;
  uint32_t libraryLevel_ = 0;
  std::vector<std::pair<std::string, uint64_t>> libraryStamps_;            // requireLibraries
  std::set<std::string> requiredStamps_; // stamps the object references (stampSources), in a stable order
  std::unordered_map<const xir::Module *, llvm::Constant *> carriedFiles_; // an xbase library module's file name
  std::unordered_set<const xir::Instruction *> sharingLoads_;              // loads that end an `append`'s growth
  std::map<std::pair<const xir::BasicBlock *, const xir::BasicBlock *>, std::vector<const xir::Var *>>
      shareOnEdge_; // and the edges (from, to) that do it instead of the loads after them
  std::unordered_set<const xir::Instruction *> fusedSends_;               // sends an AWAIT fused (await.fuse before)
  // Asc() calls lowered with their SubStr(), Int() calls with their division (findFusedCalls)
  std::unordered_set<const xir::Instruction *> fusedCalls_;
  std::unordered_set<const xir::Instruction *> fusedComparisons_;          // in the block being lowered
  // The words of the values held in frame slots, read once right after their definition (cacheWords): a slot holds
  // its value unchanged while the value lives, so its header (which the collector never changes) and its integer
  // payload are served from these instead of the frame, which LLVM must reload after every call (the frame is
  // linked into the context). Pointers are still read from the slot. `wordsAt_` maps the addresses addr() returned
  // for them: slot() makes a new address at every call, so an address stands for one read of one value.
  std::unordered_map<const xir::Value *, Words> words_;
  std::unordered_map<const llvm::Value *, Words> wordsAt_;
  // An array's storage pointer read before its element's bounds test (inlineIndex), for the element's access.
  std::unordered_map<const llvm::Value *, llvm::Value *> arrayData_;
};

} // namespace xb
