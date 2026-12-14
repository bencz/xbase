# Architecture

xbase is a new compiler for the xBase language: the Clipper 5.x dialect plus extensions. It compiles straight to native
code through LLVM. There is no p-code and no virtual machine.

```
            xbc (C++)                                              xbrt (C + xBase)
  .prg -> preprocessor -> parser -> sema -> codegen -> object ---+
              ^                                 |                 +--> linker --> executable
           std.ch                in-memory LLVM module  libxbrt --+
```

| Component | Language | Path | Doc |
|---|---|---|---|
| Compiler `xbc` | C++20 + LLVM | `compiler/` | [compiler.md](compiler.md), [preprocessor.md](preprocessor.md) |
| Runtime `xbrt` | C11 and xBase | `runtime/` | [runtime.md](runtime.md) |
| Standard header | xBase preprocessor rules | `include/std.ch` | [preprocessor.md](preprocessor.md) |

`xbc` lowers the syntax tree to xIR, its own intermediate representation ([xir.md](xir.md)), then builds an
`llvm::Module` in memory, runs LLVM's optimization pipeline, and emits the object file through a `TargetMachine`. No
textual IR is written (except with the debugging options `--dump-xir` and `--dump-ir`) and no external `llc` or
`clang` runs.

## Decisions

| Topic | Decision |
|---|---|
| Parser | Hand-written recursive descent. |
| Commands | Preprocessor rules in `std.ch`; the compiler knows the grammar only. |
| Typing | The language is untyped: any variable holds any value. Types exist only for FFI declarations and structures. |
| Strings | Immutable byte strings; `Len()` counts bytes. SET CODEPAGE (UTF-8 by default) says how the functions that read characters take them. |
| Names | Compiler `xbc`, runtime `xbrt`, C symbols `xb_*`, xBase functions `xbf_<NAME>` (runtime) and `xbp_<NAME>` (program). |
| Errors | Propagated through the thread context's pending flag; no `setjmp`/`longjmp`, no unwinder. |
| Memory | Tracing GC: precise mark-region with an Immix heap (blocks of lines, bump allocation per thread into free lines; size-class blocks for medium objects); full collections move objects out of fragmented blocks, pinning what the machine stack points to; no reference counting; two generations (sticky marks, aging, remembered set, write barrier). |
| Macros `&` | Compiled by the runtime's own expression compiler into code for a small stack machine, cached per text; no JIT. |
| Classes | Native in the compiler, Clipper-style syntax (`CLASS`/`ENDCLASS`, `METHOD ... CLASS`). |
| async/await | .NET task model on stackless resumable functions and an M:N work-stealing pool; races never corrupt memory. Asynchronous I/O is planned ([concurrency.md](concurrency.md#phases)). |

## Portability

- The compiler never hard-codes sizes or offsets. Runtime structures are described as LLVM types and laid out by the
  target `DataLayout`, which gives the same layout the C compiler gives the runtime for that target.
- Every module checks the ABI as it registers, before the program runs (`xb_abi_check`): ABI version, item size, string
  header size, and the offsets of a codeblock's parameter count and cells, a frame's slots, a context's frame chain, SET
  DECIMALS, stack limit, lent arguments and allocation hole, an array's items and the items in its own allocation, a
  reference's value, a hash's entries, an object's variables, a string buffer's bytes and a method descriptor's direct
  entry.
- On-disk formats (DBF and NTX are little-endian; CDX keys are big-endian) are read and written only through explicit
  byte-order helpers (`core/bytes.h`), never by copying structures.
- Objects have been produced and their layout inspected for x86-64, i686, AArch64, ARMv7, RISC-V 64, LoongArch64,
  s390x, PowerPC 64 and 32, MIPS, SPARC v9, wasm32, Windows COFF and Mach-O. Execution has been verified on x86-64 Linux
  only; the build has been verified with GCC and Clang on Linux (Windows/MSVC and macOS are not verified yet).

## Design of the larger parts

Each part says what is done and what is planned.

### Runtime declarations

The runtime is described to the compiler by a declaration file written in xBase, `include/rtl.ch`, which `std.ch`
includes, instead of hand-written C wrappers: one `EXTERN FUNCTION` per xBase-callable runtime function, with
attributes that say how to call it (`NATIVE`: C to the xBase calling convention, `xbf_NAME`), what a program may not
redefine (`RESERVED`), what the compiler checks (`CHECKED`), evaluates when compiling (`FOLD`) and knows of its
result (`RESULT`, `TOTAL`, `CHOOSES`) ([compiler.md](compiler.md#calls)); the `runtime.declarations` test keeps it equal
to the runtime ([testing.md](testing.md)). C functions of other libraries are declared with `EXTERN C FUNCTION` and
`STRUCTURE` ([ffi.md](ffi.md)): a thunk per C function converts the items through the runtime's helpers.

```xbase
EXTERN FUNCTION SubStr( cString AS STRING, nStart AS NUMERIC, [nCount] AS NUMERIC ) NATIVE RESERVED CHECKED ;
   ABBREV 4 FOLD RESULT STRING TOTAL
EXTERN C FUNCTION send( fd AS INT, buf AS POINTER, len AS SIZE_T, flags AS INT ) AS SSIZE_T
```

Planned:

- The runtime's own C entry points declared as other C functions are, the conversions generated at the call site
  where the arguments' types are known.
- For dynamic calls (`&cFunc`, `Do()`), each module emits a name-to-thunk table, with the thunks of its C functions;
  today a macro or `Do()` does not find a C function ([ffi.md](ffi.md)).

#### Where a C function comes from

`EXTERN C FUNCTION` with `LIBRARY`, `NAME`, `CDECL`/`STDCALL`, `BLOCKING` and `OWNED BY` is done
([ffi.md](ffi.md)): the linker resolves a function without `LIBRARY`, and one with it is found at its first call, a
missing library or symbol an error the program handles. Planned:

- the block form `LIBRARY "file" ... ENDLIBRARY`, which gives the library to every declaration inside it;
- a link dependency of a module (`#pragma link "ws2_32"`), which goes into the object where the format has a directive
  for it (COFF), and otherwise to the linker through the driver;
- variadic C functions (`printf`); structures, unions, opaque structures, pointers to a type and callbacks are done
  ([ffi.md](ffi.md#structures), [ffi.md](ffi.md#callbacks)).

### Libraries written in xBase

A library is written in xBase and distributed compiled: its archive and its module file (`.xbm`), which a program's
compilation reads ([projects.md](projects.md), done):

- A project file (`<name>.xbprj`: sources, include folders, defines, libraries, system libraries, options, settings
  per platform) builds a program or a library in one step (`xbc <name>.xbprj`); `--library=<name>`, `--lib=<name>`,
  `-L` and `-l` do the same from the command line, where `xbc` links a program unless `-c` asks for its object.
- The module file gives the library's public functions (which a program gets declared, `EXTERN FUNCTION ... LIBRARY`),
  the runtime ABI and the target it was compiled for, the libraries and system libraries it needs, and the stamp of
  its sources, which every program compiled with it references, so that another build of the library fails to link.
  The runtime's module file tells `xbc` how to link (the C compiler driver or `link`, the target's flags, the system
  libraries).
- Symbols: a library's public function is `xbx_<LIBRARY>$<NAME>` (`XB_XBLIB_FUNC_PREFIX`), so it clashes neither with
  the program's functions nor with another library's.
- Linking: `xbc` runs the system's linker driver (`cc`/`clang`/`gcc`, or `link.exe`) with the object, the libraries'
  archives, the runtime's and the system libraries.
- The libraries xbase itself provides live in `libs/<name>/`, one directory each (its sources, its project file, its
  tests), built by the same mechanism and installed beside the runtime's module file, where `--lib=<name>` finds them
  ([libraries.md](libraries.md)). They hold what a program uses only by choice, above all what needs the system's
  libraries (planned: the Window terminal driver, the native GUI backends (Win32, Cocoa, GTK 4) with their xBase
  classes, [terminal.md](terminal.md), and later sockets, regular expressions, compression). What every program may
  use without asking and that needs nothing outside the C library stays in the runtime (the screen model, the events
  and the Stream driver, JSON: [json.md](json.md)), or is a library every program links unless told not to (`gt`: the
  VT, Dump and Console terminal drivers, [libraries.md](libraries.md#gt)). A library adds what it brings when its
  module registers (a terminal driver registers itself with the terminal layer, so linking a library's driver makes
  `//TERM:<name>` available).
- Optimizing across a library's boundary (done, [projects.md](projects.md#bodies)): a library's module file carries its
  modules' xIR, which programs and other libraries compiled with it run in place, as they run the runtime's carried
  sources, and from which they know what its functions return; each body run in place is covered by the library's stamp,
  so a mismatch is a link error, never a silent difference; the library's classes are known to the program, which makes
  their objects and resolves sends to them as to its own classes'.
- Replaceable drivers (terminal drivers, database drivers): a program never assumes which one is active. Compiled code
  may call a driver directly only behind a guard on the active driver's identity, as it calls the runtime's classes of
  built-in types behind `xb_scalar_replaced` ([xir.md](xir.md#passes)). Linking a library is all it takes to change
  drivers: its module registers its drivers when it initializes, before the program's code runs; a driver registered
  under the name of one the runtime has replaces it, and one registered as the default becomes the one in use (the
  terminal driver chosen at the start, unless `//TERM:` names another; the database driver that `USE` takes without
  `VIA`). Drivers are found by name in the registry (`//TERM:`, `RddSetDefault()`, `USE ... VIA`). A driver is written
  in C, against an interface in `xbrt.h` (a structure of entry points, versioned with the ABI), or in xBase, as a class
  that inherits the driver's base class and that the runtime calls through an adapter. The terminal's registry and its
  interface in `xbrt.h` and its xBase base class are done ([terminal.md](terminal.md#drivers-written-in-c)), and so
  are the database drivers' ([rdd.md](rdd.md#drivers-written-in-xbase)).

Planned:

- The guards on the active driver for compiled code that calls a driver directly.
- An embedded LLD in place of the system's linker driver (self-contained, linking for other targets).
- Qualified names (`<library>::Name()`) for a name two libraries declare; shared libraries (`.so`, `.dll`,
  `.dylib`), which need the runtime as a shared library too (one collector, context and symbol table per process), the
  public functions exported (Windows), and modules that register when a library is loaded after the program started.

### Classes

`CLASS`, `INHERIT`, `DATA`/`VAR`, `METHOD`, `ACCESS`/`ASSIGN`, `Super` and constructors are compiled natively. Since the
language is untyped, `o:Msg()` dispatches by interned selector with an inline cache at the call site, which compiled
code performs in place on a hit; where the compiler knows the object's class (made in the function, or a parameter of
a copy typed for it), it resolves the message by the runtime's own rules (`xbclass.h`): a method call it may inline, a
variable read or written at its slot. Object layouts come from the target `DataLayout`.

### async/await

```xbase
ASYNC FUNCTION FetchOrders( cUrl )
   LOCAL cJson := AWAIT HttpGet( cUrl )
   RETURN ParseOrders( cJson )
```

Done ([concurrency.md](concurrency.md)): .NET's task model on stackless resumable functions (the generators'
machinery, [xir.md](xir.md#resumable-functions)), so that a suspended task costs only its frame; an M:N scheduler with
work stealing over every core, which hands a blocked worker's place to another thread; one heap, where objects
reachable by two flows are shared objects whose accesses the runtime makes safe. Planned
([concurrency.md](concurrency.md#phases)): reactors over io_uring or epoll, kqueue and IOCP; awaitable database
operations for every driver.

## Roadmap

[roadmap.md](roadmap.md) lists what is missing compared with Clipper, the planned extensions, and the order of the
work; [coverage.md](coverage.md) tracks every command and function.
