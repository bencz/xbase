#pragma once

#include <llvm/IR/Module.h>
#include <llvm/Target/TargetMachine.h>
#include <llvm/TargetParser/Triple.h>

#include <memory>
#include <string>

namespace xb {

struct TargetConfig {
  std::string triple;     // empty = host
  std::string cpu = "generic";
  std::string features;
  unsigned optLevel = 2;  // 0..3
  bool pic = true;
};

void initializeTargets();
// The normalized target triple of `cfg` (the host when none is given).
llvm::Triple targetTriple(const TargetConfig &cfg);
void printTargets();
std::unique_ptr<llvm::TargetMachine> createTargetMachine(const TargetConfig &cfg, std::string &err);
// Returns the functions whose size makes the compilation slow (kLargeFunction), with their instructions as code
// generation made them, from -O1 on (all optimized as any other).
std::vector<std::pair<const llvm::Function *, unsigned>> optimizeModule(llvm::Module &m, llvm::TargetMachine &tm,
                                                                        unsigned optLevel);
// Writes a native object file straight from the in-memory module.
bool emitObject(llvm::Module &m, llvm::TargetMachine &tm, const std::string &path, std::string &err);
// Debug aid only: textual dump of the module. Not part of the pipeline.
bool dumpIR(llvm::Module &m, const std::string &path, std::string &err);
// The optimized module's functions (--stats): each one's instructions and blocks, then the totals.
std::string llvmStatistics(const llvm::Module &m);

} // namespace xb
