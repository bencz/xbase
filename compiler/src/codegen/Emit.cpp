#include "codegen/Emit.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>

#include "codegen/FrameSetup.h"
#include "codegen/LoopGuards.h"
#include "codegen/LoopPolls.h"
#include "codegen/LoopSplit.h"
#include "codegen/MemoryTags.h"
#include "codegen/SpeculatedDoubles.h"

#include <llvm/IR/LegacyPassManager.h>
#include <llvm/IR/Verifier.h>
#include <llvm/MC/TargetRegistry.h>
#include <llvm/Passes/PassBuilder.h>
#include <llvm/Passes/StandardInstrumentations.h>
#include <llvm/Support/FileSystem.h>
#include <llvm/Support/TargetSelect.h>
#include <llvm/Support/raw_ostream.h>
#include <llvm/Target/TargetOptions.h>
#include <llvm/TargetParser/Host.h>
#include <llvm/TargetParser/Triple.h>
#include <llvm/Transforms/IPO/AlwaysInliner.h>
#include <llvm/Transforms/InstCombine/InstCombine.h>
#include <llvm/Transforms/Scalar/EarlyCSE.h>
#include <llvm/Transforms/Scalar/SROA.h>
#include <llvm/Transforms/Scalar/SimplifyCFG.h>
#include <llvm/Transforms/Utils/LCSSA.h>
#include <llvm/Transforms/Utils/LoopSimplify.h>
#include <llvm/Transforms/Vectorize/LoopVectorize.h>

using namespace llvm;

namespace xb {

void initializeTargets() {
  InitializeAllTargetInfos();
  InitializeAllTargets();
  InitializeAllTargetMCs();
  InitializeAllAsmPrinters();
  InitializeAllAsmParsers();
}

void printTargets() { TargetRegistry::printRegisteredTargetsForVersion(outs()); }

// -O0 allocates registers too (after cleanUpFunctions): the fast allocator gives every value a stack slot of its own,
// and a function of inline fast paths then takes kilobytes of stack per call (a deep recursion would need several
// times the stack -O2 code does), while xbc emits no debugging information that such code would serve.
static CodeGenOptLevel cgLevel(unsigned l) {
  switch (l) {
  case 0:
  case 1: return CodeGenOptLevel::Less;
  case 3: return CodeGenOptLevel::Aggressive;
  default: return CodeGenOptLevel::Default;
  }
}

// The CPU and features: as given, or with `native` the machine xbc runs on
// (its CPU and every feature it has, then the explicit features). `native`
// only makes sense for the host target: code built for it may not run
// elsewhere, which is why the default is `generic`.
static bool resolveCpu(const TargetConfig &cfg, const Triple &triple, std::string &cpu, std::string &features,
                       std::string &err) {
  cpu = cfg.cpu;
  features = cfg.features;
  if (cfg.cpu != "native") return true;
  if (triple != Triple(sys::getDefaultTargetTriple())) {
    err = "--cpu=native needs the host target (" + sys::getDefaultTargetTriple() + ")";
    return false;
  }
  cpu = sys::getHostCPUName().str();
  std::string host;
  for (const auto &f : sys::getHostCPUFeatures()) {
    if (!host.empty()) host += ",";
    host += (f.second ? "+" : "-") + f.first().str();
  }
  features = cfg.features.empty() ? host : host + "," + cfg.features;
  return true;
}

Triple targetTriple(const TargetConfig &cfg) {
  return Triple(cfg.triple.empty() ? sys::getDefaultTargetTriple() : Triple::normalize(cfg.triple));
}

std::unique_ptr<TargetMachine> createTargetMachine(const TargetConfig &cfg, std::string &err) {
  Triple triple = targetTriple(cfg);
  const Target *target = TargetRegistry::lookupTarget(triple, err);
  if (!target) return nullptr;
  std::string cpu, features;
  if (!resolveCpu(cfg, triple, cpu, features, err)) return nullptr;
  // xBase doubles are IEEE doubles, rounded after each operation: 32-bit x86 code computes them with SSE2 (every x86
  // since the Pentium 4), not the x87 unit, whose registers keep more precision between operations. Features given
  // explicitly come after, so they may still say otherwise.
  if (triple.getArch() == Triple::x86) features = features.empty() ? "+sse2" : "+sse2," + features;
  TargetOptions opts;
  std::optional<Reloc::Model> rm;
  if (cfg.pic) rm = Reloc::PIC_;
  else rm = Reloc::Static;
  std::unique_ptr<TargetMachine> tm(
      target->createTargetMachine(triple, cpu, features, opts, rm, std::nullopt, cgLevel(cfg.optLevel)));
  if (!tm) err = "cannot create target machine for '" + triple.str() + "'";
  return tm;
}

// Rounds of moving loops' invariant tests out (LoopGuards.h): an array of arrays indexed by invariant positions takes
// one per level. A function of more instructions than kOneRound (as the default pipeline left it) takes one: each round
// simplifies it whole again, which grows faster than its size (pi's PiDigits, 24000: 7.9 s to compile, 6.9 s with one
// round, and 3.5% faster).
constexpr unsigned kGuardRounds = 3;
constexpr unsigned kOneRound = 20000;

// A function of more instructions than this (as code generation makes it, before any optimization) makes the
// compilation slow: the default pipeline and code generation take time growing faster than a function's size. It is
// optimized as any other (speed first), and xbc says which it is, so that its author may split it.
constexpr unsigned kLargeFunction = 60000;

// At -O0, passes whose time follows a function's size (its locals become registers, common subexpressions and
// constants fold, its control flow simplifies), whose code generation then keeps few values in memory; a function of
// more than kLargeFunction instructions is then marked optnone, which code generation selects fastest (the
// large_function test: 4 s instead of 21).
static void cleanUpFunctions(Module &m, FunctionAnalysisManager &fam) {
  FunctionPassManager fpm;
  fpm.addPass(SROAPass(SROAOptions::ModifyCFG));
  fpm.addPass(EarlyCSEPass());
  fpm.addPass(InstCombinePass());
  fpm.addPass(SimplifyCFGPass());
  for (Function &f : m) {
    if (f.isDeclaration()) continue;
    bool large = f.getInstructionCount() > kLargeFunction;
    fpm.run(f, fam);
    if (!large) continue;
    f.addFnAttr(Attribute::NoInline);
    f.addFnAttr(Attribute::OptimizeNone);
  }
}

std::vector<std::pair<const Function *, unsigned>> optimizeModule(Module &m, TargetMachine &tm, unsigned optLevel) {
  LoopAnalysisManager lam;
  FunctionAnalysisManager fam;
  CGSCCAnalysisManager cgam;
  ModuleAnalysisManager mam;
  // The pipeline skips the functions marked optnone (cleanUpFunctions, at -O0).
  PassInstrumentationCallbacks pic;
  OptNoneInstrumentation optNone(/*DebugLogging=*/false);
  optNone.registerCallbacks(pic);
  PassBuilder pb(&tm, PipelineTuningOptions(), std::nullopt, &pic);
  // After the passes that make memsets (MemCpyOpt, InstCombine): the next loop passes see their alias class.
  pb.registerPeepholeEPCallback([](FunctionPassManager &f, OptimizationLevel) {
    f.addPass(TagItemMemsets());
    f.addPass(FoldDoubleMarks());
  });
  pb.registerScalarOptimizerLateEPCallback([](FunctionPassManager &f, OptimizationLevel) {
    f.addPass(TagItemMemsets());
  });
  pb.registerModuleAnalyses(mam);
  pb.registerCGSCCAnalyses(cgam);
  pb.registerFunctionAnalyses(fam);
  pb.registerLoopAnalyses(lam);
  pb.crossRegisterProxies(lam, fam, cgam, mam);

  OptimizationLevel lvl = optLevel == 0 ? OptimizationLevel::O0
                        : optLevel == 1 ? OptimizationLevel::O1
                        : optLevel == 3 ? OptimizationLevel::O3
                                        : OptimizationLevel::O2;
  std::vector<std::pair<const Function *, unsigned>> large;
  for (Function &f : m)
    if (!f.isDeclaration() && f.getInstructionCount() > kLargeFunction) large.push_back({&f, f.getInstructionCount()});
  if (optLevel == 0) cleanUpFunctions(m, fam);
  ModulePassManager mpm = optLevel == 0 ? pb.buildO0DefaultPipeline(lvl) : pb.buildPerModuleDefaultPipeline(lvl);
  mpm.run(m, mam);
  if (optLevel == 0) {
    lowerDoubleMarks(m);
    return {};
  }
  std::unordered_map<const Function *, unsigned> size; // as the default pipeline left them
  for (Function &f : m) size[&f] = f.getInstructionCount();
  // Loops whose slow paths leave for a generic copy (LoopSplit.h), then fewer polls on the back edges of the fast
  // loops that leaves (LoopPolls.h); after each, the function simplification pipeline again on the functions it
  // changed.
  FunctionPassManager fpm = pb.buildFunctionSimplificationPipeline(lvl, ThinOrFullLTOPhase::None);
  unsigned round = 0;
  auto again = [&](bool (*change)(Function &, FunctionAnalysisManager &), const char *what) {
    std::vector<Function *> changed;
    for (Function &f : m) {
      bool big = size.count(&f) && size.at(&f) > kOneRound;
      if (!f.isDeclaration() && !(round > 0 && big) && change(f, fam)) {
        changed.push_back(&f);
        fam.invalidate(f, PreservedAnalyses::none());
      }
    }
    if (changed.empty()) return;
    std::string err;
    raw_string_ostream os(err);
    if (verifyModule(m, &os)) report_fatal_error(Twine("xbc: internal error: ") + what + " broke the module:\n" + err);
    for (Function *f : changed) fpm.run(*f, fam);
  };
  again([](Function &f, FunctionAnalysisManager &) { return splitColdLoopPaths(f); }, "loop splitting");
  again(placeLoopPolls, "loop polls");
  // On the loops the simplification has rotated: a guard out of a loop makes what it guarded invariant, whose own test
  // may then go out too.
  for (; round < kGuardRounds; ++round) {
    again(hoistLoopGuards, "loop guards");
    again(unswitchFormTests, "form tests");
  }
  round = 0;
  // Then the tests a fast loop makes on what it does not change that are not its header's: tested once, before it. The
  // form test of an array that only then reads what the loop does not change (an invariant row of an array of
  // arrays), and the guards after it, go out last.
  again(versionInvariantColdExits, "loop versioning");
  again(unswitchFormTests, "form tests");
  again(hoistLoopGuards, "loop guards");
  // Last, the frames: set up where a path first needs one, which the loops' changes above may have moved. The copies
  // of whole functions that small entries call are simplified too, and the small entries go into their callers.
  std::unordered_set<const Function *> before;
  for (Function &f : m) before.insert(&f);
  again(sinkFrameSetup, "frame setup");
  std::vector<Function *> callers;
  for (Function &f : m)
    if (!f.isDeclaration() && !before.count(&f)) callers.push_back(&f);
  for (Function &f : m)
    if (f.hasFnAttribute(Attribute::AlwaysInline))
      for (User *u : f.users())
        if (auto *call = dyn_cast<CallBase>(u)) callers.push_back(call->getFunction());
  if (!callers.empty()) {
    ModulePassManager inliner;
    inliner.addPass(AlwaysInlinerPass());
    inliner.run(m, mam);
  }
  // Then the tests of pending requests that the inlined small entries made repeat what was tested before them.
  bool skipped = false;
  for (Function &f : m)
    if (!f.isDeclaration() && skipRepeatedTests(f)) {
      callers.push_back(&f);
      skipped = true;
    }
  std::string err;
  raw_string_ostream os(err);
  if (skipped && verifyModule(m, &os))
    report_fatal_error(Twine("xbc: internal error: skipping repeated tests broke the module:\n") + err);
  std::sort(callers.begin(), callers.end());
  callers.erase(std::unique(callers.begin(), callers.end()), callers.end());
  for (Function *f : callers) {
    fam.invalidate(*f, PreservedAnalyses::none());
    fpm.run(*f, fam);
  }
  lowerDoubleMarks(m); // no pass may move an operation on a double above its type test any more
  // The vectorizer again, on the loops as xbc's loop passes left them: the default pipeline ran it before, when every
  // back edge still polled and the slow paths' calls were still in the loops.
  FunctionPassManager vectorize;
  vectorize.addPass(LoopSimplifyPass());
  vectorize.addPass(LCSSAPass());
  vectorize.addPass(LoopVectorizePass());
  // SimplifyCFG first: the exit blocks LoopSimplify gave a loop hold PHIs of a flag the exits know (true on each
  // edge but the header's), which it folds; InstCombine would replace them with the header's flag, live to every exit
  // (gaussian_elimination's loop then spills one: 9% of its cycles).
  vectorize.addPass(SimplifyCFGPass());
  vectorize.addPass(InstCombinePass());
  vectorize.addPass(SimplifyCFGPass());
  for (Function &f : m) {
    if (f.isDeclaration() || f.hasOptNone() || (size.count(&f) && size.at(&f) > kOneRound)) continue;
    fam.invalidate(f, PreservedAnalyses::none());
    vectorize.run(f, fam);
  }
  return large;
}

// Code generation runs on the legacy pass manager: in LLVM 22 it is the one
// every target implements (TargetMachine::buildCodeGenPipeline, the new pass
// manager's code generation, is only provided by a few targets, experimentally).
// The optimization pipeline above uses the new pass manager.
bool emitObject(Module &m, TargetMachine &tm, const std::string &path, std::string &err) {
  std::error_code ec;
  raw_fd_ostream out(path, ec, sys::fs::OF_None);
  if (ec) {
    err = "cannot open '" + path + "': " + ec.message();
    return false;
  }
  legacy::PassManager pm;
  if (tm.addPassesToEmitFile(pm, out, nullptr, CodeGenFileType::ObjectFile)) {
    err = "target '" + tm.getTargetTriple().str() + "' cannot emit object files";
    return false;
  }
  pm.run(m);
  out.flush();
  return true;
}

std::string llvmStatistics(const Module &m) {
  std::string out;
  size_t insts = 0, blocks = 0;
  for (const Function &f : m) {
    if (f.isDeclaration()) continue;
    size_t n = f.getInstructionCount();
    insts += n;
    blocks += f.size();
    out += "llvm " + f.getName().str() + ": insts " + std::to_string(n) + " blocks " + std::to_string(f.size()) + "\n";
  }
  return out + "llvm total: insts " + std::to_string(insts) + " blocks " + std::to_string(blocks) + "\n";
}

bool dumpIR(Module &m, const std::string &path, std::string &err) {
  std::error_code ec;
  raw_fd_ostream out(path, ec, sys::fs::OF_Text);
  if (ec) {
    err = "cannot open '" + path + "': " + ec.message();
    return false;
  }
  m.print(out, nullptr);
  return true;
}

} // namespace xb
