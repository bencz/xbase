// A library's archive and module file, and the link step of a program: docs/projects.md.
#pragma once

#include "driver/Project.h"

#include <llvm/TargetParser/Triple.h>

#include <optional>
#include <string>
#include <vector>

namespace xb {

// The file names of the target's conventions: lib<name>.a (<name>.lib with the MSVC tools), <name>.exe on Windows.
std::string archiveName(const std::string &name, const llvm::Triple &t);
std::string executableName(const std::string &path, const llvm::Triple &t);

// Writes `archive`, whose one member is the object file `object`, in the target's archive format.
bool writeArchive(const std::string &archive, const std::string &object, const llvm::Triple &t, std::string &error);

// The folder of a target's builds of a library (docs/projects.md): LLVM's names of its architecture, its system and
// its environment (x86_64-linux-gnu, i386-windows-msvc, aarch64-macosx), as findModuleFile tells targets apart: macOS
// whether named darwin or macosx, the system's own environment when the triple names none.
std::string targetFolder(const llvm::Triple &t);

// The module file of library `name` (any letter case) in `dirs`, in order, in each: <dir>/<target>/<name>.xbm,
// <dir>/<name>/<target>/<name>.xbm, <dir>/<name>.xbm, <dir>/<name>/<name>.xbm (<target> its targetFolder); its ABI
// checked against this compiler's and its target against `t` (the same architecture, system and environment), a
// module file of another target passed over (with `anyTarget`, the ABI alone: for what does not depend on the
// target).
std::optional<ModuleFile> findModuleFile(const std::string &name, const std::vector<std::string> &dirs,
                                         const llvm::Triple &t, std::string &error, bool anyTarget = false);

// The archive a module file names (a path from the module file's folder).
std::string archivePath(const ModuleFile &m);

// The program `output`: the objects, the libraries' archives (each before those it uses), the runtime's, then the
// system libraries they all name, through the linker the runtime's module file names.
bool linkProgram(const std::string &output, const std::vector<std::string> &objects,
                 const std::vector<ModuleFile> &libraries, const ModuleFile &runtime,
                 const std::vector<std::string> &system, std::string &error);

} // namespace xb
