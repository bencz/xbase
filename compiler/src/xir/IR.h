#pragma once

#include "parser/AST.h"
#include "xir/Ops.h"

#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

// xIR: the mid-level IR between the syntax tree and LLVM (docs/xir.md).
// Functions are basic blocks in SSA form; blocks take parameters, branches
// pass arguments to them. Values are typed: `Item` is an xBase value, the other
// types are machine values (conditions, counters).
namespace xb::xir {

// Args: a list of items of a length known at run time (args.rest), only an operand of a call, a send or an array
// literal.
enum class Type : uint8_t { Void, Bool, I64, Item, Args };

const char *typeName(Type t);

class Instruction;
class BasicBlock;
class Function;
class Module;

// Something an instruction can use: a constant, a block parameter or an
// instruction's result. Every value records its users (an instruction appears
// once per operand that uses the value).
class Value {
public:
  enum class Kind : uint8_t { Constant, Param, Instruction };

  Value(Kind k, Type t) : kind_(k), type_(t) {}
  virtual ~Value() = default;
  Value(const Value &) = delete;
  Value &operator=(const Value &) = delete;

  Kind kind() const { return kind_; }
  Type type() const { return type_; }
  const std::vector<Instruction *> &users() const { return users_; }
  bool hasOneUse() const { return users_.size() == 1; }
  void replaceAllUsesWith(Value *with); // every operand and branch argument using this value now uses `with`

  // Numbering for the printer and for analyses (set by Function::renumber).
  mutable uint32_t id = 0;

private:
  friend class Instruction;
  Kind kind_;
  Type type_;
  std::vector<Instruction *> users_;
};

// Constants: xBase literals (Item) and machine constants (Bool, I64).
class Constant : public Value {
public:
  enum class Lit : uint8_t { Nil, Logical, Integer, Double, String, Bool, I64, UInt }; // UInt: ival's bits, unsigned

  Lit lit;
  bool logical = false;      // Logical, Bool
  int64_t ival = 0;          // Integer, I64
  double dval = 0.0;         // Double
  uint16_t width = 0;        // Integer, Double: display width
  uint16_t dec = 0;          // Double: decimals
  std::string str;           // String

  Constant(Lit l, Type t) : Value(Kind::Constant, t), lit(l) {}
};

class BlockParam : public Value {
public:
  BlockParam(BasicBlock *b, Type t, uint32_t i) : Value(Kind::Param, t), block(b), index(i) {}
  BasicBlock *block;
  uint32_t index;
};

// The value as a constant, a machine boolean constant, or a block parameter;
// null when it is something else.
inline const Constant *asConstant(const Value *v) {
  return v->kind() == Value::Kind::Constant ? static_cast<const Constant *>(v) : nullptr;
}
inline const Constant *asBool(const Value *v) {
  const Constant *c = asConstant(v);
  return c && c->lit == Constant::Lit::Bool ? c : nullptr;
}
inline const BlockParam *asParam(const Value *v) {
  return v->kind() == Value::Kind::Param ? static_cast<const BlockParam *>(v) : nullptr;
}

// The block that defines the value (null for a constant).
const BasicBlock *definingBlock(const Value *v);

// How many instructions the blocks, or the function, hold: the size limits of the passes.
size_t instructionCount(const std::vector<BasicBlock *> &blocks);
size_t instructionCount(const Function &f);

// The first function of the module's source that is not an INIT or EXIT procedure: the program's start when no
// module has a public MAIN (the driver's choice), so a pass never removes it, whatever calls it.
const Function *firstProgramFunction(const Module &m);

// A function or codeblock (with parameters) of the program that reads no arguments as received (readsArgs, `...`) and
// is not the body versioned for references: calls of its module pass the parameters' items in registers to its direct
// entry (codegen; a codeblock's, through the block, xb_block.direct). A codeblock with a body for arguments without
// references (`plainTwin`) has none: that body's entry is the block's.
bool hasDirectEntry(const Function &f);
// A call that goes to a direct entry: to such a function, without `...` (it then needs no argument slots).
bool isDirectCall(const Instruction &i);
// A call of the runtime's Eval() with its operands (no `...`): of a codeblock, it runs the block's function.
bool isEvalCall(const Instruction &i);
// A call of any kind: a function's (call, call.forward), a message's (send, send.macro) or a macro's (macro.call).
bool makesCall(const Instruction &i);

// Whether two values are always the same: the same value, or equal constants
// (each use of a literal may be its own Constant).
bool sameValue(const Value *a, const Value *b);

// A memory place of a function: a frame variable (parameter or LOCAL), a
// variable a codeblock captured (reached through the block's cells), or a
// STATIC of the module. A frame variable or a STATIC moves into a cell when
// it is first shared (captured, passed by reference); its own item then holds
// the cell.
struct Var {
  enum class Kind : uint8_t { Frame, Capture, Static };
  Kind kind;
  uint32_t index;            // frame slot, capture index, or static index
  bool shared = false;       // Frame: captured by a codeblock or passed by reference somewhere; Static: passed by
                             // reference or a FOR EACH variable somewhere in the module (its item may hold a cell)
  bool param = false;        // Frame: a parameter (its caller may have passed a reference)
  std::string name;          // for the printer
  // A table, its elements (`items`) read by table.index as constant data. Static: it holds an array of constants that
  // no code changes (fold-constant-statics). Frame: a LOCAL whose array of constants its function only reads
  // (LocalDecl::table): its slot holds NIL until a read fails, which makes the call's own array of the items there,
  // which the call reads from then on (table.index, table.len).
  bool table = false;
  std::vector<const Constant *> items;
  // Frame or Static: the types its AS declares (a TypeSet; 0: none), a hint the guards choose their masks from: a
  // value of another type takes the generic copy (the language stays untyped).
  uint32_t declared = 0;
  // Static: the types it may hold (a TypeSet; all bits: any), as inferStaticTypes finds them in its module.
  uint32_t types = ~0u;
};

// How a load or store reaches a variable's item.
enum class Access : uint8_t {
  Direct,     // the variable's own item (or its cell's)
  ThroughRef, // a FOR EACH variable of a loop in progress: the element its reference designates
  MaybeRef,   // a captured or shared variable, a parameter, a STATIC passed by reference or a FOR EACH variable:
              // through the cell or element it designates if it holds one (tested at run time; a parameter may have
              // been passed by reference)
};

// A parameter of its function: its caller may have passed it by reference, or a typed copy typed it.
inline bool isParameter(const Var *v) { return v && v->kind == Var::Kind::Frame && v->param; }

// Its own item may hold a cell: a STATIC or a frame variable that is shared,
// or a parameter. Others never hold a reference.
inline bool mayBeInCell(const Var &v) {
  return (v.kind != Var::Kind::Capture && v.shared) || (v.kind == Var::Kind::Frame && v.param);
}

// Reached directly in its frame slot (the access of a frame variable that is
// neither shared nor a parameter): only stores of the variable itself can
// change what a load of it reads, and nothing it holds lives in the heap.
inline bool isPlain(const Var &v, Access a) { return v.kind == Var::Kind::Frame && a == Access::Direct; }

enum class IntPred : uint8_t { Eq, Ne, Lt, Le, Gt, Ge };

// The function a Call goes to: one of the module's (an xIR function) or an
// external one (a symbol of the runtime or of another module).
struct Callee {
  Function *function = nullptr; // the module's own
  std::string name;             // upper-cased xBase name
  bool native = false;          // external: written in C (runtime prefix), else another module's
  std::string library;          // external: a public function of this xbase library (EXTERN FUNCTION ... LIBRARY)
  bool readsCallerArgs = false; // ARGS: it reads the arguments its caller received (PCount(), __ArgError())
  bool fold = false;            // FOLD: a call on constants is evaluated when compiling (opt/Fold's evaluateCall)
  ValueType result;             // RESULT: what a call that raises no error gives (tags: a TypeSet; none: any)
  std::vector<ValueType> paramTypes; // the parameters' AS types (no tags: any)
  bool total = false;           // TOTAL: a call whose arguments are of those types raises no error
  bool chooses = false;         // CHOOSES: a call that raises no error returns one of its arguments as received
  uint32_t minArgs = 0;         // the required parameters (a TOTAL call passes them all)
  // The arguments it takes as references (bit k: argument k, bit 31: argument 31 and after; xb_refs_take, as
  // xb_funcref's): a native function's declared ones, every one for an xBase function. A call with `...` passes the
  // arguments on as they are there, references included; a send or an array literal passes their values.
  uint32_t byref = UINT32_MAX;
  // A C function (EXTERN C FUNCTION, docs/ffi.md): what it takes and gives, where it comes from; null for any other.
  std::shared_ptr<const CSignature> c;
};

// A branch destination with its arguments.
struct Target {
  BasicBlock *block = nullptr;
  std::vector<Value *> args;
};

class Instruction : public Value {
public:
  Instruction(Op o, Type t, BasicBlock *in) : Value(Kind::Instruction, t), op(o), parent(in) {}
  ~Instruction() override;

  const Op op;
  BasicBlock *parent;
  SourceLoc loc;

  // The last operand is an args.rest: a list with `...` (the only place an args value may be).
  bool hasRest() const;
  // The operation's effects (Effect in Ops.h): its op's, and for a list with
  // `...`, those of reading references (an error, the error block's code).
  uint16_t effects() const;
  // The operation can raise an error (the function then returns: the error
  // is pending in the context).
  bool mayFail() const;
  // Copies the operation-specific data below (not operands nor targets).
  void copyData(const Instruction &from);

  const std::vector<Value *> &operands() const { return operands_; }
  Value *operand(size_t i) const { return operands_[i]; }
  void addOperand(Value *v);
  void addTargetArg(size_t target, Value *v); // branch arguments are uses too
  void dropOperands();                         // operands and branch arguments
  void replaceUses(Value *from, Value *to);    // in operands and branch arguments
  void setTarget(size_t target, BasicBlock *to, std::vector<Value *> args);
  void removeTargetArg(size_t target, size_t k);

  // Operation-specific data.
  UnOp unop = UnOp::Neg;
  BinOp binop = BinOp::Add;
  // Binary add or sub of 1 from ++, -- or the step of a FOR without STEP: an error is theirs (xb_op_inc, xb_op_dec).
  bool byOne = false;
  // Binary add whose result goes back where its left operand came from (`x += y`, `x := x + y + ...`): a string result
  // is made to grow (xb_op_add_grow).
  bool grows = false;
  // Load of a parameter into the LOCAL that stands for it (parameter versioning): nothing reads the parameter after,
  // so its slot keeps the value until that LOCAL is set to NIL (FramePlan::pinMovedParams).
  bool moves = false;
  IntPred pred = IntPred::Eq;
  double imm = 0.0;                   // NumDefaultDec; SubstCheck: the types a guard expects (0: none); SubstValue: 1
                                      // in a copy that joins the original again (its types are the operation's)
  Var *var = nullptr;                 // Load, Store, Barrier, Each*, RefVar
  Access access = Access::Direct;     // Load, Store, Barrier
  Callee callee;                      // Call
  std::string message;                // Send: upper-cased, "_NAME" to assign NAME; Mv*: the variable's name;
                                      // Field*: the field's name; HasOperator: the operator's (XB_OPERATOR_*)
  std::string alias;                  // Field* without an area operand: the work area's alias ("" the current one)
  uint32_t index = 0; // MvParam: the argument, from 0; GenYield: the state it resumes in; SendMacro: 1 to assign;
                      // ObjectGet, ObjectSet: the instance variable's slot; FrameRelease: 1 + the parameter of
                      // blockFn whose LOCAL (parameter versioning) was set to NIL, 0 for any other variable;
                      // Truth: 1 for the operand of a .NOT. (Builder::truthOfNot); SubstCheck: 1 for version-each's
                      // choice of a FOR EACH version (no side rare)
  // Send from a method: its class, by the number the module's code names it with (classAt: what the send may reach),
  // -1 elsewhere, and whether it is Super:message; ClassNew, ObjectIs: the class.
  int32_t classIndex = -1;
  bool superSend = false;
  bool dispatched = false; // a send kept for the runtime to dispatch where a version calls the method (ScalarSends)
  // Index, ObjectGet: the one number type the module's code stores where it reads (a TypeSet, passes/Hints.cpp; 0:
  // none), a hint the typed continuations guard it against.
  uint32_t hint = 0;
  // MakeBlock; AsyncNew: the entry it runs in (its own, inlined or not); FrameRelease with a parameter: its function
  Function *blockFn = nullptr;
  std::vector<Var *> captures;        // MakeBlock: the variables whose cells the block receives, in its capture order
  // MakeBlock: per cell of the block, in order, a cell of its own holding the next operand (a variable captured by its
  // value, FuncDecl::capturedByValue) or the cell of the next of `captures`; empty: every cell a variable's.
  std::vector<bool> valueCells;
  std::vector<Target> targets;        // Br: one; CondBr: then, else (operand 0 is the condition)

private:
  static void removeUse(Value *v, Instruction *user); // one occurrence of `user` in v's users
  std::vector<Value *> operands_;
};

// A load, store or barrier of a variable that tests at run time whether it holds a cell or a reference
// (Access::MaybeRef), and reaches its value through it then.
inline bool throughWhatItHolds(const Instruction &i) {
  return (i.op == Op::Load || i.op == Op::Store || i.op == Op::Barrier) && i.access == Access::MaybeRef;
}

// The value as an instruction of operation `op`; null when it is something else.
inline const Instruction *asInstruction(const Value *v, Op op) {
  if (v->kind() != Value::Kind::Instruction) return nullptr;
  const auto *i = static_cast<const Instruction *>(v);
  return i->op == op ? i : nullptr;
}

// A function versioned for references (Gen.cpp) starts with `params.ref` and a branch to the call of its other body
// (`NAME.byref`) or to its own (`body`): that branch, or null; and the other body that branch's call runs.
Instruction *versioning(const Function &f);
Function *referenceBody(const Instruction &versioning);

// A reference to a variable or an element, as an argument passed by reference (@x, @a[i], @name, @&name) is.
inline bool isReference(const Value *v) {
  return asInstruction(v, Op::RefVar) || asInstruction(v, Op::RefIndex) || asInstruction(v, Op::MvRef) ||
         asInstruction(v, Op::MacroRef);
}

class BasicBlock {
public:
  BasicBlock(Function *in, std::string label) : parent(in), name(std::move(label)) {}

  Function *parent;
  std::string name;
  std::vector<std::unique_ptr<BlockParam>> params;
  std::vector<std::unique_ptr<Instruction>> insts;
  // Where an operation of this block that fails or leaves a request to unwind
  // goes, with the request pending: a block without parameters inside the
  // function (a BEGIN SEQUENCE handler, a FOR EACH cleanup); null: the function
  // returns. It is the block's last successor in the control flow graph.
  BasicBlock *unwind = nullptr;
  // A block of a generic copy: typed-continuations' code for values of other types than a region's (kept by every copy
  // of the block, an inlined body's too).
  bool generic = false;

  BlockParam *addParam(Type t);
  // Removes argument k of `branches`, the terminators that branch here (see
  // predecessorTerminators in Analysis.h); then parameter k, once nothing uses
  // it. Parameters that only feed each other (a cycle through a loop) lose
  // all their arguments first, then go.
  void removeArgs(size_t k, const std::vector<Instruction *> &branches);
  void eraseParam(size_t k);
  void removeParam(size_t k, const std::vector<Instruction *> &branches) {
    removeArgs(k, branches);
    eraseParam(k);
  }
  Instruction *terminator() const;
  size_t indexOf(const Instruction *i) const; // the position of `i`, one of the block's instructions
  // The guard (subst.check with a mask) of one of the block's parameters that opens it, or null.
  const Instruction *paramGuard() const;
  std::unique_ptr<Instruction> takeTerminator(); // removed with its uses undone
  size_t numSuccessors() const; // the targets of the terminator, then the unwind block, without allocating
  BasicBlock *successor(size_t k) const;
};

// A function of the module: a FUNCTION/PROCEDURE, a codeblock, or the
// module's initialization of its STATICs.
class Function {
public:
  enum class Kind : uint8_t { Program, Block, ModuleInit };

  Function(Kind k, std::string fnName) : kind(k), name(std::move(fnName)) {}
  ~Function();
  Function(const Function &) = delete;
  Function &operator=(const Function &) = delete;

  Kind kind;
  std::string name;               // Program: upper-cased xBase name; others: a symbol suffix
  std::string stackName;          // what ProcName() and "Called from" show: the xBase name, "(b)NAME" for a
                                  // codeblock of NAME; empty for the module initialization
  bool internal = false;          // STATIC FUNCTION, codeblocks, module initialization, INIT and EXIT procedures
  bool startup = false;           // an INIT or EXIT procedure: the runtime runs it, nothing calls it
  uint32_t numParams = 0;
  bool readsArgs = false;         // its frame keeps the arguments received (PCount(), PValue())
  bool readsParams = false;       // reads its parameters in its frame slots (PValue())
  bool runtime = false;           // of a module of the runtime: its frames show no source file and no lines
  bool callsPrivates = false;     // calls a function that creates PRIVATEs of its caller (PRIVATES in rtl.ch)
  bool hidden = false;            // the call stack does not show it (a STATIC function or codeblock of the runtime)
  bool method = false;            // a method: its first parameter is Self, which PCount() and PValue() skip
  bool byRefBody = false;         // the body versioned for references (NAME.byref), reached by call.forward
  // A codeblock's body for arguments that hold no reference (NAME.plain): its parameters, but those shared, stand as
  // LOCALs moved from them at its start; only its direct entry runs it (xb_block.direct, which no reference reaches),
  // so it has no dynamic entry. The codeblock's own body (`plainTwin` set) reaches them through what it is given.
  bool plainBody = false;
  Function *plainTwin = nullptr;
  // A codeblock's expression tree (XB_TREE_* in xbrt.h: xir/BlockTree.h), the bytes the module registers for its
  // function; empty for a block of more than one expression, an extended block or any other function.
  std::string tree;
  bool usesRest = false;          // has an args.rest (`...`)
  // Of a module compiled elsewhere (Module::library): a carried runtime source's, compiled in the runtime, or an xbase
  // library's, compiled in the library, where a program reaches it by its symbol there (XB_LIBRARY_FUNC_PREFIX,
  // XB_XBLIB_FUNC_PREFIX), through its xBase-callable entry (its direct one is the runtime's or the library's own).
  bool carried = false;
  // An ASYNC function's resume function: the PRIVATEs it creates are its environment's (its own, from its call to its
  // end: concurrency.md), which none of its steps ends.
  bool ownsPrivates = false;
  // The types its result may hold (a TypeSet, Types.h): every type until the pass manager, having optimized it,
  // narrows them to what its RETURNs give (returnTypes).
  uint32_t returnTypes = ~0u;
  // A typed copy (passes/Specialize.cpp): the types each parameter holds (a TypeSet each), which every call of it
  // passes; empty for any function else.
  std::vector<uint32_t> paramTypes;
  // A copy typed for the classes of its parameters: the class (an index in Module::classes) of the object each one
  // holds, which every call of it passes, or -2 (any value); empty for any function else.
  std::vector<int32_t> paramClasses;
  std::vector<std::unique_ptr<Var>> vars;      // frame variables (index = slot), then captures
  std::vector<std::unique_ptr<BasicBlock>> blocks;
  std::vector<std::unique_ptr<Constant>> constants;

  BasicBlock *entry() const { return blocks.front().get(); }
  BasicBlock *addBlock(const std::string &name);
  Var *addVar(Var::Kind k, uint32_t index, std::string name);
  Var *addFrameVar(std::string name); // in the slot after every other frame variable's
  void renumber() const;          // ids for values, in block order

private:
  std::unordered_map<std::string, unsigned> blockNames_; // uses of each block name, for unique names
};

class Module {
public:
  std::string name;
  std::string file;                                 // the source's file name, without directories
  std::vector<std::unique_ptr<Function>> functions; // program functions first, in source order
  std::vector<std::unique_ptr<Var>> statics;        // index = static slot
  Function *init = nullptr;                         // initializes the STATICs (null: none have initializers)
  std::vector<Function *> initProcs, exitProcs;     // INIT and EXIT procedures, in source order
  std::vector<Callee> requests;                     // functions of other modules to link in (EXTERNAL): name, library
  // Modules compiled elsewhere whose functions calls may run in place: the runtime's carried sources
  // (driver/RuntimeLibrary.h), then the xbase libraries' (their module files' xIR, Serialize.h).
  std::vector<const Module *> library;
  // A module of an xbase library read from its module file: the library's name (its functions are reached by the
  // library's symbols, XB_XBLIB_FUNC_PREFIX); empty for any other. Its `library` is then the modules its bytes name
  // (Serialize.cpp), which number the classes its code names (classAt).
  std::string xblibrary;
  // ownerOf's lookup, made on its first use (`library` is given before any pass runs and not changed after).
  mutable std::unordered_map<const Function *, const Module *> owners;
  // FNV-1a 64 of the source's text, of a module of the runtime (xbc --runtime) or a carried one: its stamp, which a
  // program given the carried module requires the runtime to define (XB_LIBRARY_FUNC_PREFIX, CodeGen::sourceStamp).
  uint64_t sourceHash = 0;
  // The module's classes (xb_class_def in xbrt.h): their methods are functions of the module.
  struct Class {
    std::string name;
    bool isStatic = false;                          // STATIC CLASS: not registered by name
    bool scalar = false;                            // SCALAR CLASS: the class of a type's values
    uint32_t kind = 0;                              // XB_CLASS_ABSTRACT, XB_CLASS_FINAL, XB_CLASS_INTERFACE
    struct Parent {
      std::string name;
      int32_t local = -1;                           // the module's class of the name, or -1: found by name
    };
    std::vector<Parent> parents, interfaces;        // INHERIT, IMPLEMENTS
    // What reflection reads of a member (xb_class_var_def, xb_class_method_def): its name as declared, its AS type's
    // form (empty: none), its attributes (1 + the position of their list in what `attributes` returns, 0: none) and
    // the module's classes the form names (CLASS name), each once.
    struct Reflected {
      std::string spelled;
      std::string type;
      uint32_t attributes = 0;
      std::vector<int32_t> classes;
    };
    struct Variable {
      std::string name;
      uint32_t flags;
      Reflected reflected;
    };
    std::vector<Variable> vars, classVars;
    std::vector<std::string> friendClasses, friendFunctions;
    struct Param {
      std::string spelled;
      std::string type;
    };
    struct Method {
      std::string message;
      Function *fn;                                 // null: a message an interface requires
      uint32_t flags;
      Reflected reflected;
      std::vector<Param> params;                    // as declared
    };
    std::vector<Method> methods;
    Function *init = nullptr;                       // returns the INIT values (vars, then classVars), or null
    Function *destructor = nullptr;                 // DESTRUCTOR, or null
    Function *attributes = nullptr;                 // returns the lists of the ATTRIBUTE lines, or null
    uint32_t classAttributes = 0;                   // the class's own list, as Reflected::attributes
  };
  std::vector<Class> classes;
};

// The classes a module's code names by number (Instruction::classIndex, Function::paramClasses): its own, then those
// of the modules of xbase libraries it was given (Module::library), each module's in order. A library's bodies run in
// place elsewhere have theirs named in the caller's numbering (remapClasses).
struct ClassRef {
  const Module *module = nullptr; // null: no class of that number
  int32_t index = -1;             // in that module's `classes`
};
ClassRef classAt(const Module &m, int32_t k);
// The number class `index` of `owner` has in `m`'s code, or -1 when `m` was not given that module.
int32_t classIndexIn(const Module &m, const Module *owner, int32_t index);
// How many classes `m`'s code may name.
size_t classCount(const Module &m);

// The module compiled elsewhere (Module::library) that function `f` belongs to, or null.
const Module *ownerOf(const Module &m, const Function *f);

} // namespace xb::xir
