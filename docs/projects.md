# Projects and libraries

A project file builds a program or an xbase library in one step: `xbc <name>.xbprj`. A library is distributed
compiled: its archive, and its module file (`.xbm`), which tells `xbc` what the library declares, what it needs and
which build of it a program was compiled with. The runtime is a library like the others: its module file tells `xbc`
how a program links. The code is `compiler/src/driver/` (`Project.*`: the files' syntax, projects and module files;
`Link.*`: archives, module file lookup, the link step; `main.cpp`: the options).

## Project files

```
# A program with every setting
name = report
type = program
sources = report.prg lib/*.prg
includes = include
defines = "GREETING='hi there'" LEVEL=2
defines.windows = SIDE='windows'
sources.linux.aarch64 = neon.prg
libs = cli
libdirs = ../../build/libs
system.windows = ws2_32
options = -O3 -Wno-undeclared
```

One setting a line, `key = value`; a line that starts with `#` is a comment, and a UTF-8 byte order mark before the
first line is skipped. A list setting given again adds to it; `name` and `type` take the last one. A value is words
separated by blanks; double quotes keep blanks inside a word and are removed. Keys and qualifiers take any letter case.

| Setting | Meaning |
|---|---|
| `name` | the program's or the library's name: a file name without folders; default: the project file's name |
| `type` | `program` (default) or `library` |
| `sources` | the sources (a name with `*` or `?` stands for the files it matches, as on the command line) |
| `includes` | include folders (`-I`) |
| `defines` | `#define`s (`-D`): `NAME` or `NAME=value` |
| `libs` | xbase libraries the sources use (`--lib`) |
| `libdirs` | folders to look for their module files in (`-L`) |
| `system` | system libraries to link (`-l`): a name, or a linker argument when it starts with `-` |
| `options` | `xbc` options, before the command line's (which may override them) |

The paths of `sources`, `includes` and `libdirs` are from the project file's folder; those inside `options` are
`xbc`'s own and, as on the command line, from the current folder. A setting may be qualified with words after its key,
separated by dots, and then counts only for a target every word holds for, the target being `--target` or the host
(`qualifierHolds`): a platform family (`defines.windows`, `system.unix`: `windows`, `linux`, `darwin`, `bsd`, `unix`,
the families `__PLATFORM__` names, `platformFamilies`), an architecture as a target triple names it, compared as LLVM
reads it (`sources.x86_64`, `sources.i686`, which `i386` names too, `sources.aarch64` or `.arm64`, `.powerpc64`), or
both (`sources.linux.aarch64`). `options` cannot be qualified, since they may name the target. An unknown key (with any
qualifier), a word of a qualifier that is neither a family nor an architecture, a line that is not a setting, a quote
left open, a project without sources, a `type` other than the two and a `name` that is not one file name are errors
that name the file and the line.

`xbc <project>.xbprj [options]` builds the project in the folder `--out-dir=<dir>` (default: the current one): a program
as `<name>` (`<name>.exe` for Windows), or with `-c` its object `<name>.o` only, a library as its archive and module
file (below) in the target's folder there ([Targets](#targets)). `-o` names the program, the object or the archive
instead; the folder is created when missing. Sources given beside the project file are added to its sources, and
`--library=<name>` names a library project's library. A program's or a library's object goes through a temporary
file, removed afterwards; nothing is built incrementally: a build system does that with `--depfile`, which names,
besides the files the preprocessor read, the project file, the libraries' module files and archives and, for a program
it links, the runtime's.

The same works from the command line, without a project file, where `xbc` links the program its sources make unless `-c`
asks for the object only (`-o`, by default the first source's name with `.o`, beside it); object files given (`.o`,
`.obj`) are linked with the program, and objects alone are only linked:

| Option | Meaning |
|---|---|
| `-c` | write the object only, without linking the program |
| `--library=<name>` | compile a library: `-o` names its archive (default `lib<name>.a`, `<name>.lib` with the MSVC tools), and its module file `<name>.xbm` goes beside it |
| `--lib=<name>` | use the library `<name>` |
| `--no-default-libs` | without the libraries the runtime's module file names for every program (`gt`) |
| `-L<dir>` | add a folder to look for module files in |
| `-l<name>` | link the system library `<name>` too |

## Libraries

A library is compiled in one run of `xbc` (all its modules in one object), with no program entry, into an archive of
that one object, written in the target's archive format by LLVM's archive writer. Its file names are in lower case
(`libcli.a`, `cli.xbm`), and its name is a name (letters, digits and `_`, not a digit first), upper-cased in its
symbols:

- A public function of the library is `xbx_LIBRARY$NAME` (`XB_XBLIB_FUNC_PREFIX` in `xbrt.h`), also where another
  module of the library calls it (`CodeGen::setLibrary`): neither a program's function nor another library's clashes
  with it at link time. A class function is a public function (`Greeter()`), so a library's classes are reached the
  same way; a class of the program inherits from a library's class by its name, as from any other module's. A call of
  the library to a name it neither defines nor declares goes, as in any module, to the program's function of that
  name (`xbp_NAME`).
- A program using the library gets a declaration of each of its public functions, as
  `EXTERN FUNCTION NAME( ... ) LIBRARY LIBRARY` would declare it (the attribute `LIBRARY`,
  [compiler.md](compiler.md#calls); a `NATIVE` function belongs to no library), made directly from the module file,
  before the module's own declarations: its calls, `REQUEST`s and function references go to the library's symbols. A
  function the program's module defines comes first, as for any declaration, so the program's own `Decorate()` is the
  program's while the library's calls to its `Decorate()` stay in the library; a call from another module of the
  program, which sees the declaration and not that definition, reaches the library's, as it would reach a runtime
  function of that name. Two libraries that declare one name are an error in the program, at the second module file's
  line; a library's public function named like a declared function (a runtime function that is not `RESERVED`, which
  a program may redefine) is an error when the library is built (`checkLibraryNames`), since its programs would get
  both declarations. Qualified names (`library::Name()`) are planned.
- The library's modules register as any module does ([runtime.md](runtime.md#program-startup)), with their level:
  1 + the highest level of the libraries the library uses (1 without any), the program's modules being above every
  library (`XB_LEVEL_PROGRAM`). `Do()`, macros and function references find a name's function of the highest level
  (the program's over a library's), and modules initialize from the lowest level up and end from the highest down,
  whatever order the system runs their constructors in (MinGW runs them backwards).
- Its stamp: the FNV-1a 64 of every file its sources read (themselves, `std.ch`, their includes) and of its defines.
  The library defines `xbx_LIBRARY$source$HASH`, and every object compiled with it references that symbol from a table
  the linker must resolve (`CodeGen::stampSources`, `keepReferences`). A program compiled against a library and linked
  with another build of it fails to link, naming the symbol; the reference also brings the library's object in when
  the program only inherits from its classes or calls it by name. The runtime's carried sources are stamped alike
  ([xir.md](xir.md#passes)).

## Targets

A library is compiled for one target, whose builds stand side by side, each in a folder of its own named after the
target (`targetFolder` in `Link.cpp`): LLVM's names of its architecture, its system and its environment, as targets
are told apart (macOS whether a triple names it `darwin` or `macosx`, the system's own environment when the triple
names none: `gnu` on Linux, `msvc` on Windows): `x86_64-linux-gnu`, `i386-linux-gnu`, `x86_64-windows-gnu`,
`x86_64-windows-msvc`, `aarch64-macosx`; `xbc --print-target-folder [--target=<triple>]` prints it. A library
project built with `--out-dir=<dir>` goes into `<dir>/<target folder>/` (`-o` names the archive's path instead), so
that builds for several targets of one library share `<dir>`:

```
out/gt/
  x86_64-linux-gnu/      libgt.a  gt.xbm
  i386-linux-gnu/        libgt.a  gt.xbm
  x86_64-windows-gnu/    libgt.a  gt.xbm
```

`xbc` looks for a library's module file in each folder it searches (`-L`, `libdirs`, then the defaults), in order:
`<dir>/<target folder>/<name>.xbm`, `<dir>/<name>/<target folder>/<name>.xbm`, `<dir>/<name>.xbm`,
`<dir>/<name>/<name>.xbm` (`findModuleFile`). A module file of another target (another architecture, system or
environment) is passed over for the next place; when
none of the target's is found, the error names the first one of another target, or else the places looked in. The
build tree holds one target's builds (`<build>/libs/<name>/`, a build per target), and an install puts the runtime's
and the libraries' archives and module files in the target's folder of the modules' folder (`xb_install_for_target` in
the top-level `CMakeLists.txt`, which asks the build's `xbc` for the folder's name), where an install for another
target into the same place puts its own.

## Module files

```
# The module file of the xbase library CLI, written by xbc (docs/projects.md).
format = 3
library = CLI
abi = 65
level = 1
target = x86_64-redhat-linux-gnu
archive = libcli.a
stamp = 6d0f2c1d5a7e9b13
uses = OTHER
system = m
function = COMMANDLINE
xir = WEJJUqajz6PuycC9PwIABkFSUkFZU8b9/sbhnovR4wEAC0NPTExFQ1RJT05ThJmp65K2stjgAQUCR1QGZ3QucHJnAAEADkdUUkVH
xir = ...
```

The same syntax as project files, without platform qualifiers. `format` (`XB_MODULE_FILE_FORMAT` in `xbrt.h`), `library`
and `archive` (a path from the module file's folder) are required; `abi` is the runtime ABI the library was compiled for
(`XB_ABI_VERSION`), `level` its modules' level, `target` its triple, `stamp` its stamp in hexadecimal, `uses` the
libraries it uses, `system` the system libraries it needs, one `function` line for each public function, and the `xir`
lines: its modules' xIR in base64, 100 characters a line, joined in order ([Bodies](#bodies)). `library`, `uses` and
`function` hold names. The runtime's module file (`xbrt.xbm`, written by the build: `runtime/CMakeLists.txt`)
has `library = XBRT`, the archive, and how programs link: `linker` (the C compiler that built the runtime, a full path
in the build tree and its name in an install, or with `XB_BUNDLE_TOOLCHAIN` its path from the module file's folder in
the toolchain installed with the runtime; `link` for the MSVC tools), `style` (`gnu` or `msvc`), `flags` and `system`
(`m`, the threads library, `atomic` where needed; `shell32` and `synchronization` on Windows), and `defaults`, the
libraries every program links (`XB_DEFAULT_LIBRARIES` in the top-level `CMakeLists.txt`: `gt`, the terminal's drivers,
[libraries.md](libraries.md#gt)): a program's modules use them as if `--lib` named them after the ones asked for (not
a library's, nor the runtime's; `--no-default-libs` leaves them out, and the program then has the runtime's Stream
driver alone). Their names are read from a runtime's module file of any target, and the libraries must then be found
for the program's: compiling for another target than the build's needs that target's `gt` (`-L`), or
`--no-default-libs`; otherwise it is an error naming the library. Its `flags` are the target's C flags
(`XB_TARGET_C_FLAGS`, and `--target` for a toolchain given a target); in the build tree also the toolchain's own
(`CMAKE_C_FLAGS`, `CMAKE_EXE_LINKER_FLAGS`, the sysroot), so that programs link like the build's (a sanitizer's
runtime). Without `target`, it is the runtime of `xbc`'s default target.

`--lib=<name>` looks for the library's module file ([Targets](#targets): in the target's folder, then beside it) in the
`-L` folders and `libdirs` in order, then in the install's modules folder, by the path from `xbc`'s folder
(`XB_MODULES_FROM_BIN`: `../libs` in a Windows package, `../lib/xbase` or `../lib64/xbase` in a system's install),
then, when `xbc` holds the build's paths (`XB_SOURCE_INCLUDE`), the build tree's runtime (`XB_BUILD_MODULE_DIR`) and
libraries (`XB_BUILD_LIBS_DIR`). A module file of another target is passed over; one of another format, of another
library than the one asked for or for another ABI, with an unknown setting or an invalid value is an error naming it.
The libraries a library uses are looked up likewise; each library comes before the ones it uses in the link.

## Bodies

A library's module file carries its modules' xIR (`xir`), so that a program, or another library, compiled with it at
`-O1` or above runs the library's bodies in place as it runs its own: a call of a small function of the library is
inlined (`inline-functions`, [xir.md](xir.md#passes)), folded with the caller's constants, and what a function of the
library returns is known (its declaration's `RESULT`: the types its `RETURN`s give).

- Written: the library's modules are optimized as far as the runtime's carried sources are (the pipeline's rounds,
  `optimize` without `final`: bodies ready to be run in place elsewhere), written (`xir/Serialize.*`), then given the
  final passes for the library's own object (`finishOptimizing`). A library compiled at `-O0` carries none. Its
  stamp covers its bodies too: the same sources compiled by another `xbc` or at another level make another stamp.
- The library's own calls: once its modules' xIR is made, before any body is inlined and at every level, a call of
  the library's public function of another of its modules names the library (`qualifyLibraryCalls` in `main.cpp`),
  as its symbol does (`xbx_LIBRARY$NAME`), so that the body run elsewhere still reaches the library's function, not
  the program's of that name. A call of a name the library neither defines nor declares stays the program's
  (`xbp_NAME`), also in a body another library runs in place, whatever that library defines. Two sources of a library
  that make one module name (`a/util.prg` and `b/util.prg`, both `UTIL`) are an error: a module scopes its symbols.
- The bytes: a fingerprint (the layout's revision, the catalog of operations, the sizes of the other catalogs, the
  runtime's ABI and `xbc`'s version: a reader of other ones reads none of it), the modules compiled elsewhere the bodies
  name, by a function they call or a class (the runtime's carried sources with their stamps, other libraries' by name),
  then each module: its `STATIC`s, its functions, their constants, blocks, instructions and their data, its startup
  procedures, requests and classes. The reader checks every number against its catalog and every reference against what
  it names. A class of another module the code names is set once the module's own classes are read (they come last).
- Read: a library's modules are read once a module of an optimized compilation calls one of its functions (a program
  that calls none, such as one using the `gt` library only through the terminal, reads nothing), after the libraries
  it uses and the runtime's carried sources its bodies call, and given to every module after the runtime's carried
  ones (`Module::library`, their `xblibrary` the library's name, every function `carried`); the calls of its functions
  that declare no `RESULT` get the types the function's `RETURN`s give (`giveResultTypes`; an error in such a function
  is its own, as in a module's function: none substitutes the call). Bodies another `xbc` wrote, bodies that name
  another build of the runtime's carried sources, and damaged ones are an error asking for the library to be rebuilt;
  bodies that call a library without bodies (compiled at `-O0`) are left unread, and so are those that call the
  runtime's carried sources when `std.ch` is not found.
- What runs in place is what the library's own object runs: a body inlined calls the library's functions by their
  symbols, the public ones `xbx_LIBRARY$NAME` and the others (a `STATIC` function, a method, a typed copy)
  `xbx_LIBRARY$MODULE$NAME`, which a library's object exports (`CodeGen::declare`, `xblibInternalSymbol`); its frames
  show the library's source file. A body is inlined only when it needs nothing else of its module (`selfContained`: no
  `STATIC`, no codeblock made, no typed copy called). The program references the library's stamp, so a body run in
  place from one build of the library never meets the object of another: the link fails, naming it.
- The library's classes: the program's code names them after its own ([xir.md](xir.md#classes)), so it makes their
  objects in place (the class function inlined: `class.new`), and resolves sends to them as to its own classes'
  (`resolve-sends`, `speculate-sends`): a method becomes a call of the library's method, inlined when small, an
  instance variable an `object.get` or `object.set` of its slot. A library's object exports each module's table of
  classes (`xbx_LIBRARY$MODULE$classes`), which such code reaches; a library's body that names another library's
  classes is written naming them by that library's module (the header), and read back in its own numbering.

## The link step

Linking a program writes its object to a temporary file, then runs the linker the runtime's module file names (a name
found in the system's program path, a relative path from the module file's folder, `fromModuleFile` in `Link.cpp`): with
the `gnu` style `<linker> <flags> -o <program> <objects...> <archives...> <runtime archive> -l<system>...`, with `msvc`
`link /nologo /OUT:<program> <objects...> <archives...> <runtime archive> <system>.lib... <flags>`. The system libraries
are the libraries', the project's and the runtime's, each once, in the place of its last mention. A failed link reports
the linker's own messages and `xbc` fails. The MSVC tools are found only from a developer prompt, so the build does not
link programs with them (no library, project or sample test there).

## Tests and folders

- `libs/<name>/`: a library xbase provides ([libraries.md](libraries.md)): its project file `<name>.xbprj`, its
  sources and `tests/<test>.prg` with `<test>.out`. The build compiles it into `<build>/libs/<name>/`
  (`libs/CMakeLists.txt`, `xb_add_library`, which names the archive by CMake's convention for the toolchain and gives
  it to `xbc` with `-o`; `xb_build_project` in the top-level `CMakeLists.txt`) and installs it in the target's folder of
  the modules folder ([Targets](#targets)); its tests are programs linked with it at `-O0` and `-O2`.
- `samples/<name>/<name>.xbprj`: sample programs, built by the tests (after the libraries of their `libs` lines) and run
  from `tests/samples/`: `hello`, `wordfreq` (with the `cli` library), `webapi` (a JSON API on the `xbws` web server;
  `--self-test` calls it with `HttpClient` on a port the system picks), `dosui` (a full-screen customer register:
  menus, `GET`/`READ`, a DBF table), `linqbasics` (queries over objects and arrays: the query syntax and methods, rows,
  groups, joins, values, awaited forms),
  `linqstore` (a small store in DBF tables: queries over tables and joins with objects in memory, `Update` and `Delete`,
  a work area's alias as an object beside the classic commands; [data.md](data.md)), `invoices` (four DBF tables with
  the classic commands: `USE ... NEW`, `SELECT`, `INDEX ON`, `SEEK`, `SET RELATION`, `APPEND BLANK`, `REPLACE`, `DELETE
  FOR`, `SUM`, `COUNT`, `LIST`, and a LINQ query over the same work areas), `cliptest` (a CA-Clipper 5.3 test battery
  that runs unchanged, its sources in upper case as DOS names them: DBF and NTX tables, indexes, relations,
  `GET`/`READ`, `TBrowse`, `MemoEdit`, the printer to files; run with `/AUTO`), and `platformer`, built but not run (it
  needs SDL3 3.4 or later): a platform game in three levels on SDL3 through the FFI ([ffi.md](ffi.md#structures)), in
  layers of classes: SDL's wrappers (`src/sdl`: the C declarations in `sdl3.ch`, used there only), an engine
  (`src/engine`: the loop at a fixed step, scenes, input, tile maps and bodies, animations, the camera, a parallax
  background) and the game (`src/game`), its pictures and levels in `assets/` (the levels are text files, a character a
  cell; the build puts the program and a copy of them in `<build>/tests/samples/platformer/`). `--offscreen` runs it
  without a window, `--frames` and `--screenshot` stop it and save the last frame, and `--script` holds actions at given
  frames: a run checked without a keyboard.
- `tests/projects/`: project files that build and run, or must fail with a message, with the test libraries (`greet`,
  which uses `cli`, `other`, `myvt`, `shapes`, and `report`, which uses `shapes`), and the scripts of the stamp, of the
  registration order, of the builds per target and of the bodies run across libraries ([testing.md](testing.md)).

Planned: qualified names and shared libraries ([architecture.md](architecture.md#libraries-written-in-xbase)). `xbc`
never compiles C: a library's native code comes from C libraries it declares through the FFI (`EXTERN C FUNCTION`,
[architecture.md](architecture.md#where-a-c-function-comes-from)).
