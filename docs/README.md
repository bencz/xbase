# xbase documentation

Find the task, read the doc it points to, then the code.

| Task | Read |
|---|---|
| Overall design, decisions, portability, the design of the larger parts (runtime declarations, where C functions come from, libraries written in xBase, classes, async/await) | [architecture.md](architecture.md) |
| What is missing compared with Clipper, planned extensions (classes, exceptions, enumerators, generators, async, sockets), order of the work | [roadmap.md](roadmap.md) |
| The mid-level IR (xIR): form, GC, exceptions, coroutines, classes, passes, and their phases | [xir.md](xir.md) |
| Tasks, async/await, threads, the scheduler, asynchronous I/O and database operations (planned) | [concurrency.md](concurrency.md) |
| Directives, `#command`/`#translate` rules, `std.ch`, tokenization, comments, string literals | [preprocessor.md](preprocessor.md) |
| Grammar, keywords, name resolution, calls and declarations, AST passes, code generation, object emission, cross-compilation, driver options | [compiler.md](compiler.md) |
| Values (`xb_item`), frames, calling convention, error propagation, operators, classes and reflection (attributes), the ABI shared with the compiler | [runtime.md](runtime.md) |
| JSON: `JsonEncode()` and `JsonDecode()`, values and objects of classes, numbers, strings and codepages, errors; the `JsonSerializer` (options, attributes, converters) | [json.md](json.md) |
| C functions called from xBase (`EXTERN C FUNCTION`): C types, conversions, libraries loaded at run time, pointers, structures and unions, callbacks | [ffi.md](ffi.md) |
| The screen, keyboard and mouse: screen model, the keyboard's queue and wait states, terminal drivers, the native GUI (later) | [terminal.md](terminal.md) |
| Work areas, field references, database drivers: DBF, DBT and FPT memos, NTX, NDX and CDX indexes, relations, sharing and locks | [rdd.md](rdd.md) |
| Data access: expression trees, queries (LINQ), the common layer over every engine with `DBF`'s; planned: `USE QUERY`, SQL engines | [data.md](data.md) |
| Project files (`.xbprj`), libraries and their module files (`.xbm`), the link step, `libs/` and `samples/` | [projects.md](projects.md) |
| The libraries xbase provides (`libs/`: `cli`, `gt`, the terminal's drivers every program links, `sqlite`, `tls`, `xbws`, the web server and HTTP client) | [libraries.md](libraries.md) |
| Adding or running tests | [testing.md](testing.md) |
| Which commands and functions exist, and what to implement next | [coverage.md](coverage.md) |

Setup, build and run commands are in the top-level [README.md](../README.md); agent rules are in
[AGENTS.md](../AGENTS.md).

## Source map

| Path | Contents |
|---|---|
| `compiler/src/common/` | diagnostics, tokens, text helpers, the FFI's C types |
| `compiler/src/preprocessor/` | tokenizer (one logical line at a time), directives, defines, rules |
| `compiler/src/parser/` | syntax tree and recursive descent parser |
| `compiler/src/sema/` | scopes, slots, captures, structural checks |
| `compiler/src/opt/` | the AST passes: constant folding, constant tables, value captures, facts about variables |
| `compiler/src/xir/` | xIR: data structures, operation catalog, builder, verifier, printer, control flow analyses; syntax tree to xIR; pass manager and passes (`passes/`) |
| `compiler/src/codegen/` | xIR to in-memory LLVM module (frame plan, instructions, fast paths); loop splitting; the FFI's calls, layouts and callbacks; object emission |
| `compiler/src/driver/` | `xbc` command line; project and module files, archives and the link step ([projects.md](projects.md)) |
| `include/` | `std.ch`, `set.ch` and the other standard headers |
| `runtime/include/xbrt.h` | runtime ABI shared with the compiler (`xbclass.h`: the rules of compiled classes, `xbmath.h`: exponentials and logarithms, both compiled into the compiler and the runtime) |
| `runtime/src/core/` | contexts and frames, operators, number formatting, `Set()`, memory variables, program startup, codepages and languages, the registry of drivers, the scheduler (`sched.c`), synchronization (`sync.c`), shared objects and files |
| `runtime/src/gc/` | garbage collector |
| `runtime/src/types/` | representation and base operations of strings, arrays, hashes, codeblocks, references, objects |
| `runtime/src/rtl/` | functions of the language, by area, in C and in xBase (`collections.c`: what the array and hash functions share) |
| `runtime/src/rdd/` | work areas, the DBF, SDF and DELIM drivers, memos, NTX, NDX and CDX orders, the database commands, drivers written in xBase, SIx's functions of tables ([rdd.md](rdd.md)) |
| `runtime/src/term/` | the terminal layer: the screen model, the keyboard's queue, the registry, the Stream driver ([terminal.md](terminal.md); the VT and Dump drivers are `libs/gt`'s) |
| `runtime/src/macro/` | the macro operator: expression compiler, stack machine, text substitution, `Type()` ([runtime.md](runtime.md#macro-operator)) |
| `runtime/src/io/` | the I/O reactor: the poller's waits and the socket operations waiting on it ([concurrency.md](concurrency.md#io-reactor)) |
| `runtime/src/platform/` | operating-system interface (`platform.h`; sockets and the poller: `net.c`, `netaddr.c`, `poller.c`) and one directory per platform |
| `tests/run`, `tests/pp`, `tests/fail`, `tests/warn`, `tests/ast`, `tests/xir`, `tests/codegen`, `tests/platform`, `tests/ffi`, `tests/pty`, `tests/package` | execution, preprocessor, compile-failure, warning, AST, xIR, code generation, platform, FFI, terminal and package tests ([testing.md](testing.md)) |
| `bench/` | benchmark programs and the `bench` target ([testing.md](testing.md#benchmarks)) |
| `libs/` | the libraries xbase provides ([libraries.md](libraries.md)) |
| `samples/` | sample programs, each a project ([projects.md](projects.md)) |
| `tests/projects`, `tests/samples` | project files that build or fail, the samples' runs ([testing.md](testing.md)) |
