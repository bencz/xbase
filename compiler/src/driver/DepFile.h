// Make-style dependency files: the one xbc writes (--depfile) and the ones a C compiler writes (-MMD), both escaped as
// Make reads them.
#pragma once

#include <llvm/ADT/StringRef.h>

#include <string>
#include <vector>

namespace xb {

// "target: inputs..." so build systems rebuild when one of the inputs changes.
bool writeDepFile(const std::string &path, const std::string &target, const std::vector<std::string> &inputs);
// The files the first rule of a dependency file names after its target's ": ".
std::vector<std::string> readDependencies(llvm::StringRef text);

} // namespace xb
