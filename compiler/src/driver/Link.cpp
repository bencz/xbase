#include "driver/Link.h"

#include "codegen/Emit.h"
#include "driver/DepFile.h"
#include "common/Text.h"
#include "xbrt.h"

#include <llvm/ADT/SmallString.h>
#include <llvm/Object/Archive.h>
#include <llvm/Object/ArchiveWriter.h>
#include <llvm/Support/FileSystem.h>
#include <llvm/Support/MemoryBuffer.h>
#include <llvm/Support/Path.h>
#include <llvm/Support/Program.h>


namespace xb {

std::string archiveName(const std::string &name, const llvm::Triple &t) {
  return t.isWindowsMSVCEnvironment() ? name + ".lib" : "lib" + name + ".a";
}

std::string executableName(const std::string &path, const llvm::Triple &t) {
  if (!t.isOSWindows() || llvm::sys::path::extension(path) == ".exe") return path;
  return path + ".exe";
}

bool writeArchive(const std::string &archive, const std::vector<std::string> &objects,
                  const std::vector<std::string> &names, const llvm::Triple &t, std::string &error) {
  std::vector<llvm::NewArchiveMember> members(objects.size());
  std::vector<std::string> memberNames(objects.size()); // the members' names refer to these
  for (size_t k = 0; k < objects.size(); ++k) {
    auto buf = llvm::MemoryBuffer::getFile(objects[k], /*IsText=*/false, /*RequiresNullTerminator=*/false);
    if (!buf) {
      error = "cannot read '" + objects[k] + "'";
      return false;
    }
    members[k].Buf = std::move(*buf);
    memberNames[k] = names[k] + (t.isWindowsMSVCEnvironment() ? ".obj" : ".o");
    members[k].MemberName = memberNames[k];
  }
  llvm::Error e = llvm::writeArchive(archive, members, llvm::SymtabWritingMode::NormalSymtab,
                                     llvm::object::Archive::getDefaultKindForTriple(t), /*Deterministic=*/true,
                                     /*Thin=*/false);
  if (e) {
    error = "cannot write '" + archive + "': " + llvm::toString(std::move(e));
    return false;
  }
  return true;
}

std::optional<ModuleFile> findModuleFile(const std::string &name, const std::vector<std::string> &dirs,
                                         const llvm::Triple &t, std::string &error) {
  std::string file = lowerCase(name);
  for (const std::string &dir : dirs)
    for (bool own : {false, true}) {
      llvm::SmallString<256> p(dir);
      if (own) llvm::sys::path::append(p, file);
      llvm::sys::path::append(p, file + ".xbm");
      if (!llvm::sys::fs::exists(p)) continue;
      std::optional<ModuleFile> m = readModuleFile(std::string(p), error);
      if (!m) return std::nullopt;
      if (m->library != upperCase(name)) {
        error = std::string(p) + ": the module file of the library " + m->library + ", not " + upperCase(name);
        return std::nullopt;
      }
      // No target: the runtime of a build for xbc's own default target.
      llvm::Triple mt(m->target.empty() ? targetTriple(TargetConfig{}) : llvm::Triple(m->target));
      if (mt.getArch() != t.getArch() || mt.getOS() != t.getOS() ||
          mt.isWindowsMSVCEnvironment() != t.isWindowsMSVCEnvironment()) {
        error = std::string(p) + ": the library " + m->library + " is compiled for " + mt.str() + ", not " + t.str();
        return std::nullopt;
      }
      if (m->abi != XB_ABI_VERSION) {
        error = std::string(p) + ": compiled for the runtime ABI " + std::to_string(m->abi) + ", this xbc's is " +
                std::to_string(XB_ABI_VERSION) + ": rebuild the library " + m->library;
        return std::nullopt;
      }
      return m;
    }
  error = "cannot find the library " + name + " (" + file + ".xbm; add its folder with -L<dir> or libdirs)";
  return std::nullopt;
}

namespace {

// A relative path a module file gives is from the module file's folder.
std::string fromModuleFile(const ModuleFile &m, const std::string &path) {
  if (llvm::sys::path::is_absolute(path)) return path;
  llvm::SmallString<256> p(llvm::sys::path::parent_path(m.path));
  llvm::sys::path::append(p, path);
  return std::string(p);
}

} // namespace

std::string archivePath(const ModuleFile &m) { return fromModuleFile(m, m.archive); }

std::vector<std::string> runtimeIncludes(const ModuleFile &runtime) {
  std::vector<std::string> dirs;
  for (const std::string &d : runtime.includes) dirs.push_back(fromModuleFile(runtime, d));
  return dirs;
}

namespace {

// The program the runtime's module file names to link with (and to compile C with, the GNU kind): a name looked up in
// the system's program path, a relative path from the module file's folder (a toolchain installed with the runtime).
std::optional<std::string> toolOf(const ModuleFile &runtime, std::string &error) {
  if (runtime.linker.empty()) {
    error = runtime.path + ": names no linker";
    return std::nullopt;
  }
  if (llvm::sys::path::has_parent_path(runtime.linker)) return fromModuleFile(runtime, runtime.linker);
  auto found = llvm::sys::findProgramByName(runtime.linker);
  if (!found) {
    error = "cannot find the linker '" + runtime.linker + "' (" + runtime.path + ")";
    return std::nullopt;
  }
  return *found;
}

} // namespace

bool compileC(const std::string &source, const std::string &object, const std::string &depfile,
              const ModuleFile &runtime, const std::vector<std::string> &includes,
              const std::vector<std::string> &defines, const std::vector<std::string> &cflags, unsigned optLevel,
              std::vector<std::string> &headers, std::string &error) {
  if (runtime.msvc) {
    error = "'" + source + "': C sources are compiled with a C compiler of the GNU kind, and the runtime's (" +
            runtime.path + ") is the MSVC tools'";
    return false;
  }
  std::optional<std::string> cc = toolOf(runtime, error);
  if (!cc) return false;
  std::vector<std::string> args{*cc};
  args.insert(args.end(), runtime.flags.begin(), runtime.flags.end());
  args.push_back("-O" + std::to_string(optLevel));
  for (const std::string &d : includes) args.push_back("-I" + d);
  for (const std::string &d : runtimeIncludes(runtime)) args.push_back("-I" + d);
  for (const std::string &d : defines) args.push_back("-D" + d);
  args.insert(args.end(), cflags.begin(), cflags.end());
  for (const char *a : {"-MMD", "-MF"}) args.push_back(a);
  args.push_back(depfile);
  for (const char *a : {"-c", "-x", "c"}) args.push_back(a); // a C source whatever its name's case (.C is C++)
  args.push_back(source);
  args.push_back("-o");
  args.push_back(object);
  std::vector<llvm::StringRef> refs(args.begin(), args.end());
  std::string message;
  int rc = llvm::sys::ExecuteAndWait(*cc, refs, std::nullopt, {}, 0, 0, &message);
  if (rc != 0) {
    error = "compiling '" + source + "' failed" + (message.empty() ? "" : ": " + message);
    return false;
  }
  auto deps = llvm::MemoryBuffer::getFile(depfile, /*IsText=*/true);
  if (deps)
    for (const std::string &f : readDependencies((*deps)->getBuffer())) headers.push_back(f);
  return true;
}

bool linkProgram(const std::string &output, const std::vector<std::string> &objects,
                 const std::vector<ModuleFile> &libraries,
                 const ModuleFile &runtime, const std::vector<std::string> &system, std::string &error) {
  std::optional<std::string> tool = toolOf(runtime, error);
  if (!tool) return false;
  std::string linker = *tool;
  std::vector<std::string> args{linker};
  if (runtime.msvc) {
    args.push_back("/nologo");
    args.push_back("/OUT:" + output);
  } else {
    args.insert(args.end(), runtime.flags.begin(), runtime.flags.end());
    args.insert(args.end(), runtime.linkFlags.begin(), runtime.linkFlags.end());
    args.push_back("-o");
    args.push_back(output);
  }
  args.insert(args.end(), objects.begin(), objects.end());
  for (const ModuleFile &m : libraries) args.push_back(archivePath(m));
  args.push_back(archivePath(runtime));
  for (const std::string &s : system) {
    if (s[0] == '-' || (runtime.msvc && s[0] == '/')) args.push_back(s);
    else args.push_back(runtime.msvc ? s + ".lib" : "-l" + s);
  }
  if (runtime.msvc) {
    args.insert(args.end(), runtime.flags.begin(), runtime.flags.end());
    args.insert(args.end(), runtime.linkFlags.begin(), runtime.linkFlags.end());
  }
  std::vector<llvm::StringRef> refs(args.begin(), args.end());
  std::string message;
  int rc = llvm::sys::ExecuteAndWait(linker, refs, std::nullopt, {}, 0, 0, &message);
  if (rc != 0) {
    error = "linking '" + output + "' failed" + (message.empty() ? "" : ": " + message);
    return false;
  }
  return true;
}

} // namespace xb
