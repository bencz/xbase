#pragma once

#include "xir/Analysis.h"
#include "xir/IR.h"
#include "xir/Types.h"

#include <map>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace xb {

// Whether the direct entry of `f` (xir::hasDirectEntry) returns its result's two words in registers: the values it
// returns never refer to a heap object (Function::returnTypes), so on its way back the result needs no item the
// collector sees, and are not all NIL (a procedure's NIL, which its callers seldom read, gains nothing so; it changes
// how a large body's registers are allocated). Any other direct entry writes its result into the caller's item, which
// it receives (`ret`), a codeblock's always (its callers reach it through the block, xb_block.direct).
bool returnsWords(const xir::Function &f);

// Where an item value of an xIR function lives (docs/xir.md, phase 1).
struct Home {
  enum class Kind : uint8_t {
    None,     // not an item, or never materialized
    Constant, // a static literal
    Slot,     // a frame slot (a GC root)
    Place,    // the item of a variable: an elided load, or a value computed into the variable of the store using it
    Ret,      // the caller's result slot: the value returned by the `ret` using it
    Local,    // an item of its own outside the frame: a value that never refers to a heap object, or one nothing
              // can collect while it lives (unrooted), which the collector need not see (LLVM keeps it in registers)
  };
  Kind kind = Kind::None;
  uint32_t slot = 0;                       // Slot
  const xir::Instruction *place = nullptr; // Place: the load or the store whose variable holds the value
};

// The frame of a function: the parameters in slots 0 .. numParams-1 (the
// prologue copies them there; in a typed copy with a direct entry and no loop,
// a parameter of types without heap references that nothing writes stays out
// of the frame, in an item of its own: `inRegisters`; a value moved out of a parameter is served by its slot, a unit
// pinned there: pinMovedParams), then the other frame variables still
// in memory (those mem2reg did not make values), then temporaries. Every live
// item value that needs storage gets a slot; slots are assigned by linear scan
// over live intervals and reused once free.
// Operands of a call or array literal (and the arguments an inline.enter passes,
// kept while its body runs) take consecutive slots (a group), and a
// value used only there is computed straight into its slot of the group; a
// branch argument used only there shares the slot of the block parameter; a
// load whose single use follows with nothing in between that can write the
// variable uses the variable's own item (or, through a cell or a reference,
// what is in place: a local cell's value, a loop variable's element of a
// local collection or its reference's own item; else a shadow slot the
// runtime copies the value into); a value used only by the store that
// follows it, if it writes the variable's own item, or by `ret`, is computed
// in place. A Place home's address in a cell or a collection stays valid only
// because nothing between its computation and its use runs code, writes the
// heap or grows an array; the object does not move meanwhile, since the
// collector pins what the machine stack and registers point into. A value
// that never refers to a heap object (xir::TypeInfo) and is not computed in
// place is Local: it takes no slot; so is an element read used by the operator
// right after it (unrooted: nothing collects in between).
class FramePlan {
public:
  explicit FramePlan(const xir::Function &f);

  const xir::CFG &cfg() const { return cfg_; }
  const xir::TypeInfo &types() const { return types_; }
  uint32_t frameSize() const { return frameSize_; }
  uint32_t savedSize() const { return savedSize_; } // the slots a resumable function's step keeps (allocate)
  uint32_t slotOf(const xir::Var &v) const { return varSlot_.at(&v); } // a frame variable
  // A parameter kept out of the frame: its item is the function's own, which the collector need not see.
  bool inRegisters(const xir::Var &v) const { return registerParams_.count(&v) != 0; }
  const xir::Var *param(uint32_t k) const { return params_.at(k); } // the variable of parameter k
  uint32_t paramSlots() const { return paramSlots_; } // the parameters in the frame: its first slots
  // A Local value that may refer to a heap object (nothing collects while it lives): a runtime call takes it through
  // root slot k, a slot of the frame the collector sees (k: 0 the result, then the operands).
  bool unrooted(const xir::Value *v) const { return unrooted_.count(v) != 0; }
  static constexpr uint32_t kRootSlots = 3;
  uint32_t rootSlot(unsigned k) const;
  const Home &home(const xir::Value *v) const;
  uint32_t groupBase(const xir::Instruction *user) const { return groupBase_.at(user); }
  bool inGroup(const xir::Instruction *user, size_t operand) const; // computed straight into its group slot
  bool forwarded(const xir::Instruction *store) const { return forwardedStores_.count(store) != 0; }
  // The slot an elided load through a cell or a reference reads into when its value is not in place (a shared cell,
  // an element: the runtime copies it).
  uint32_t shadowSlot(const xir::Instruction *load) const { return shadowSlot_.at(load); }
  // The slots an inline.leave sets to NIL: those of the values of its inlined body that are dead there, as the
  // callee's frame would be gone after its return (no other value holds them then); those a frame.release sets to
  // NIL: those of every value dead there (defined before it, not live after) that no live value holds.
  const std::vector<uint32_t> &clearsAt(const xir::Instruction *at) const;
  // The slots set to NIL where a block starts: those of the values of a loop it leaves that are dead there. A dead
  // value's slot otherwise keeps what it held until another value takes the slot, and what only it holds would not be
  // collected (nor its destructor run).
  // A loop exit that other blocks reach too (the header of the loop after it, say) clears them on the loop's edges to
  // it instead, which run once per exit: clearsOnEdge, which also holds the clears where a loop that makes calls is
  // entered (placeEntryClears).
  const std::vector<uint32_t> &clearsAtStart(const xir::BasicBlock *b) const;
  // The slot of `v` when `user` is its last use and the slot is its own (no later position uses its unit, and no loop
  // carries it): a direct call clears the slot once it read the value, which the callee then holds alone, and a group
  // (a call's arguments, an array's elements) once it copied the value.
  std::optional<uint32_t> lastUse(const xir::Value *v, const xir::Instruction *user) const;
  const std::vector<uint32_t> &clearsOnEdge(const xir::BasicBlock *from, const xir::BasicBlock *to) const;
  // The each.move whose element a load of a FOR EACH variable may read from the loop's source in place (findEachLoads),
  // or null; whether every load of the variable through its reference is such.
  const xir::Instruction *eachMoveOf(const xir::Instruction *load) const;
  bool readsInPlace(const xir::Var *v) const { return directEachVars_.count(v) != 0; }
  // A load, a store or a barrier of a shared LOCAL reached only after a codeblock captured the variable or a reference
  // to it was made (findCellAccesses): its item holds its cell there, for sure.
  bool inCell(const xir::Instruction *access) const { return cellAccesses_.count(access) != 0; }

private:
  struct Unit {                  // what one allocation serves
    uint32_t start = UINT32_MAX, end = 0;
    uint32_t size = 1;           // slots (a group has one per operand)
    uint32_t slot = 0;
    bool pinned = false;         // a parameter's slot, where a value moved out of it is read (pinMovedParams)
    uint32_t param = 0;          // pinned: the parameter
  };

  void findRegisterParams();
  // Loads that move a value out of a parameter (Instruction::moves) that may hold a heap reference, in a slot. Nothing
  // writes the parameter, so the slot serves the value: the value's unit is that slot (pinned). The parameter keeps
  // it while the function runs, as its caller's argument did (an object is not destroyed while its method or a
  // function it was passed to still runs): only a frame.release of the LOCAL standing for it clears it, where dead.
  void pinMovedParams();
  bool movesOut(const xir::Instruction &load) const;
  bool mayHoldHeap(const xir::Var &param) const;
  void placeVariables();
  void number();
  void chooseHomes();
  void elideLoads(const xir::BasicBlock &b);
  bool canForward(const xir::Instruction &value, const xir::Instruction &store) const;
  void findUnwritten();
  void findEachLoads();
  void findCellAccesses();
  bool runsBefore(const xir::Instruction *a, const xir::Instruction *b) const;
  void computeLiveness();
  void placeEntryClears(const xir::Loop &loop, const std::unordered_set<const xir::Instruction *> &open);
  void allocate();
  uint32_t scan(std::vector<uint32_t> order, uint32_t base);
  void extendArgumentGroups();
  void findBodyUnits();
  void placeClears();
  void placeLoopClears();
  bool liveInto(const xir::Value *v, const xir::BasicBlock *b) const;
  void holdSlots(std::unordered_set<uint32_t> &held, uint32_t u) const; // the slots of unit u, into `held`
  void addClears(std::vector<uint32_t> &slots, const std::unordered_set<uint32_t> &units, uint32_t at) const;
  uint32_t unitOf(const xir::Value *v);

  const xir::Function &f_;
  xir::CFG cfg_;
  xir::TypeInfo types_;
  uint32_t frameSize_ = 0, savedSize_ = 0;
  uint32_t numVarSlots_ = 0, paramSlots_ = 0;
  std::unordered_map<const xir::Var *, uint32_t> varSlot_;
  std::vector<const xir::Var *> params_;                // by parameter number
  std::unordered_set<const xir::Var *> registerParams_; // parameters out of the frame
  std::unordered_set<const xir::Var *> unwritten_; // frame variables nothing writes: a load of one is its item
  std::unordered_map<const xir::Instruction *, const xir::Instruction *> eachLoads_; // load -> its each.move
  std::unordered_set<const xir::Var *> directEachVars_; // FOR EACH variables all of whose loads are eachLoads_
  std::unordered_set<const xir::Instruction *> cellAccesses_; // loads, stores and barriers of a variable in its cell
  // a loop's source -> the instructions that read it in place besides its own uses (the loads, their uses there)
  std::unordered_map<const xir::Value *, std::vector<const xir::Instruction *>> sourceReaders_;
  std::unordered_map<const xir::Value *, uint32_t> pos_;          // definition position
  std::unordered_map<const xir::BasicBlock *, uint32_t> start_, end_, blockIndex_;
  std::unordered_map<const xir::Value *, Home> homes_;
  std::unordered_map<const xir::Value *, uint32_t> unit_;          // values in slots -> their unit
  std::unordered_map<const xir::Value *, uint32_t> groupMember_;   // value -> operand index in its group
  std::unordered_map<const xir::Instruction *, uint32_t> groupUnit_, groupBase_;
  // inline.enter -> the units of the arguments it holds in place (operand index, unit)
  std::unordered_map<const xir::Instruction *, std::vector<std::pair<uint32_t, uint32_t>>> heldArgs_;
  // instruction in inlined bodies -> the units of the arguments their open enters hold there
  std::unordered_map<const xir::Instruction *, std::unordered_set<uint32_t>> heldIn_;
  std::unordered_set<const xir::Var *> loadedParams_; // parameters a load still reads (pinned or not)
  std::unordered_set<const xir::Instruction *> forwardedStores_;
  std::unordered_set<const xir::Value *> unrooted_; // Local values that may refer to a heap object
  uint32_t rootBase_ = 0;
  std::unordered_set<const xir::Instruction *> shadowed_;               // elided loads that need a shadow slot
  std::unordered_map<const xir::Instruction *, uint32_t> shadowSlot_;
  std::vector<Unit> units_;
  std::unordered_map<const xir::Instruction *, std::unordered_set<uint32_t>> bodyUnits_; // inline.leave -> units
  // frame.release -> the units of the values live there (a use after it, in its block or past it, on some path)
  std::unordered_map<const xir::Instruction *, std::unordered_set<uint32_t>> liveAtRelease_;
  // loop header -> the units of the values live into it (computeLiveness), for the clears where a loop is entered
  std::unordered_map<const xir::BasicBlock *, std::unordered_set<uint32_t>> liveIntoHeader_;
  std::unordered_map<const xir::Instruction *, std::vector<uint32_t>> clears_; // inline.leave, frame.release -> slots
  std::unordered_map<const xir::BasicBlock *, std::vector<uint32_t>> blockClears_;       // loop exit -> slots
  std::map<std::pair<const xir::BasicBlock *, const xir::BasicBlock *>, std::vector<uint32_t>> edgeClears_;
};

} // namespace xb
