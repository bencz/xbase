// The xIR of a library's modules in its module file (docs/projects.md#bodies): written when the library is compiled,
// read back by the programs compiled with it, which may run its bodies in place.
#pragma once

#include "xir/IR.h"

#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace xb::xir {

// The bytes of a library's modules, optimized as a carried source is (ready to be inlined elsewhere: optimize without
// `final`). A body may call functions of the modules compiled elsewhere the library's were given (Module::library: the
// runtime's carried sources, named with their stamps, and the bodies of the libraries it uses, named by their library).
// Empty, with `error`, for what cannot be written (a compiler bug).
std::string writeModules(const std::vector<const Module *> &modules, std::string &error);

// The modules back, each function marked `carried` and its module `xblibrary`: the library's name. A function a body
// calls of a module compiled elsewhere is found in `available` (the runtime's carried modules, the bodies of the
// libraries it uses, read before). Nothing, with `error`, for bytes of another xbc's xIR or of another build of the
// runtime's carried sources, or damaged (the library is to be rebuilt); nothing with `unavailable` when they name a
// module of another library whose bodies were not read (that library carries none: bodies are only an optimization).
std::vector<std::unique_ptr<Module>> readModules(std::string_view bytes, const std::string &library,
                                                 const std::vector<const Module *> &available, std::string &error,
                                                 bool &unavailable);

// Whether the bytes name functions of the runtime's carried sources (which must then be loaded to read them).
bool needsRuntimeLibrary(std::string_view bytes);

} // namespace xb::xir
