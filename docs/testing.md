# Testing

Tests run through CTest (`ctest --test-dir build --output-on-failure`); `tests/CMakeLists.txt` discovers them.

| Kind | Files | Check |
|---|---|---|
| Execution | `tests/run/<name>.prg`, `<name>.out`, optional `<name>.rc`, `<name>.err`, `<name>.args`, `<name>.in`, `<name>.open`, `<name>.serial`, `<name>.with/*.prg`, `<name>.d/*.prg`, `<name>.rt/*.prg`, `<name>.c` | The program is compiled with `xbc` (together with the modules in `<name>.with/`, in the same run), linked with `xbrt` and the libraries every program links (`gt`: `xb_link_program`) (and with the modules in `<name>.d/`, each compiled on its own with `--no-entry`, and in `<name>.rt/`, compiled as modules of the runtime with `--runtime`, and `<name>.c`, C written against `xbrt.h`, as a driver) and run, with the command-line arguments in `<name>.args` (one per line; CTest cannot pass an empty one) and `<name>.in` as standard input (with `<name>.open`, empty, a pipe that stays open with nothing in it for 3 seconds: input that has not ended); standard output must equal `<name>.out`, the exit code must equal `<name>.rc` (default 0), and standard error must contain `<name>.err`. A test with `<name>.serial` (empty) runs alone: it commits much memory (a recursion to the end of the stack, about 1 GB on 64-bit targets). |
| Preprocessor | `tests/pp/<name>.prg`, `<name>.ppo` | `xbc -E` output must equal `<name>.ppo`. More, in `tests/CMakeLists.txt`: `pp.custom_std` (`-u<file>`), `pp.sources_pattern` (several sources and a file pattern, `tests/pp/glob`), and `pp.target_*` (the names predefined for each `--target`, `tests/pp/target`). |
| Compile failure | `tests/fail/<name>.prg`, `<name>.err`, optional `<name>.with/*.prg`, `<name>.args` | Compiling (with the modules in `<name>.with/`, and the `xbc` options in `<name>.args`, one per line) must fail, report the text in `<name>.err`, and report exactly one error. |
| Warning | `tests/warn/<name>.prg`, `<name>.warn` | Compiling at `-O2` must succeed and report the text in `<name>.warn` (no warning at all when it is empty). |
| AST | `tests/ast/<name>.prg`, `<name>.ast` | The syntax tree `xbc --dump-ast` writes (after the AST passes, at the default `-O2`) must equal `<name>.ast` (`dump_test.cmake`). |
| xIR | `tests/xir/<name>.prg`, `<name>.xir` | The xIR `xbc --dump-xir` writes (after the xIR passes, at the default `-O2`; a `types_<name>` test with `--dump-xir-types`) must equal `<name>.xir`. |
| Code generation | `xb_add_codegen_test` (or `xb_add_codegen_absence_test`) in `tests/CMakeLists.txt`, its source a run test or `tests/codegen/<name>.prg` | The IR `xbc --dump-ir` emits for a cross target must match a regular expression (or must not). |
| Declarations | `runtime.declarations` (`tests/declarations_test.cmake`) | `include/rtl.ch` declares exactly the runtime's xBase-callable functions: the `xbf_` functions defined in `runtime/src`, and the public functions and classes of its xBase modules (`runtime/src/**/*.prg`). |
| Package | `package.clean`, `package.install`, `package.program` (`tests/package/`, a CMake project of its own: `-DXBASE_ROOT=<install>`, optional `-DXBC_TARGET=<triple>` and `CMAKE_CROSSCOMPILING_EMULATOR` for a host `xbc` with a runtime built for another target) | The build is installed into an emptied folder of the build (`cmake --install`; the runtime and the libraries in the target's folder there, which the test asks `xbc --print-target-folder` for); a program of two modules built from that install alone (`README.md`, Packages) prints `expected.txt` (line ends as the system writes them), and `xbc`'s dependency file shows it read `std.ch` from the install's include folder without `-I`. Except with the MSVC tools, the same program with a third module that uses the installed `cli` library is built by the installed `xbc` from `project.xbprj`, linked by it with the installed runtime, and prints `project_expected.txt` (`package.project`). The release workflow runs the same on the Windows package, with the C compiler of the toolchain it carries. |
| Project | `tests/projects/<name>.xbprj` with `<name>.out` or `<name>.err`, optional `<name>.args` | `xbc <name>.xbprj` (with the `xbc` options of `<name>.args`, one a line, `@TARGET@` standing for `--target=` the build's target when it names one, and `-L` to the test libraries `tests/projects/greet`, of two modules, which uses `cli`, `tests/projects/other`, which declares a function `greet` declares too, `tests/projects/myvt`, which replaces the `gt` library's VT driver, `tests/projects/shapes`, of two modules, and `tests/projects/report`, which uses `shapes`, each library built after the ones before it) builds a program whose output must equal `<name>.out` (`project.<name>`), or must fail and report the text in `<name>.err`. More: `project.depfile` (`depfile_test.cmake`: the dependency file of `uses_greet` names its project file, the libraries' module files and archives, the runtime's), `project.qualified_windows` (`contains_test.cmake`: a project's settings for another target's platform, `-E`), `project.arch.<target>` (`contains_test.cmake`: `tests/projects/arch`, settings qualified with architectures, alone and with a platform, preprocessed for five targets), `project.library_targets` (`library_targets_test.cmake`: a library built for the build's target and another into one folder, each in its target's folder, a program for the build's target linked and run, an object for the other compiled, a module file of another target in an earlier folder passed over, a target without a build reported), `project.cross_library` (`cross_library_test.cmake`: `report` runs `shapes`' `Area()` in place; `uses_two_libraries`, with both, runs their functions in place at `-O2`, none called: `Total()`'s loop and `Area()` kept as bodies, an `ASYNC` function's entry, a generator's steps fused into a `FOR EACH`, a function given a reference (its body for references), `ProcName()`, `ProcFile()` and `ProcLine()` showing the library's function, file and line, `Label()`'s call of the library's own `Bracket()` reaching the library's where the program defines its own, and a call `shapes` leaves to the program reaching the program's `Hook()` also in the body `report`, which defines a `Hook()`, runs in place; at `-O0` it calls them; both print the same; then module files of `shapes` whose bodies another `xbc` wrote, or whose bodies are cut short, are errors, and `report`'s bodies are left unread beside a `shapes` built at `-O0`; `Measure()` of `shapes` calls the C function `strlen()` in place with the library's declaration, beside the program's own declaration of it with another result type), `project.library_order` (`library_order_test.cmake`: `uses_greet` linked with its libraries' objects first prints the same: the modules' levels, not the order of the constructors), `project.driver_output` (`driver_output_test.cmake`: what `xbc` writes by default, the program or with `-c` the object, and the errors of `-c` with objects or `--library`), `project.default_libs_target` (`fail_test.cmake`: a program compiled for another target than the build's, whose `gt` the build does not have, is an error naming the library), `project.relative_linker` (`relative_linker_test.cmake`: a runtime module file whose linker is a path from its folder, run from another folder; not on Windows, the linker being a shell script), `project.library_stamp` (`library_stamp_test.cmake`: a program's object compiled with a library links with it, `xbc` given the object, and fails to link, naming the library's stamp, once the library is rebuilt from other sources). |
| Library | `libs/<library>/tests/<name>.prg`, `<name>.out`, optional `<name>.libs` | Compiled and linked by `xbc` with its library (`--lib`) and the other libraries `<name>.libs` names, one a line (`libs/xbws/tests/xbws_https.libs`: `tls`), each built first, at `-O0` and `-O2` (`lib0.<library>.<name>`, `lib2.<library>.<name>`) and run with the library's tests folder as its argument (the files a test reads there: `libs/tls/tests/certs/`); the output must equal `<name>.out`. One that uses `sqlite` is left out without the system's SQLite; one that uses `tls` and says `TLS tests skipped` (OpenSSL not loaded) counts as skipped. |
| Sample | `samples/<sample>/<sample>.xbprj`; `tests/samples/<case>.out`, optional `<case>.args`, `<case>.in`, `<case>.rc`, `<case>.err`, `<case>.vary` | Every sample is built from its project file (a folder without one, a sample being written, is skipped), after the libraries its `libs` lines name; each `<case>.out` runs the sample its name starts with (`wordfreq.help.out` runs `wordfreq`) in a folder of its own under the build's `tests/work/`, made anew with a copy of the sample's sources and texts (`.prg`, `.ch`, `.xbprj`, `.txt`, in any letter case; what the sample writes stays there), with the arguments, standard input, exit code and standard error as for execution tests (`sample.<case>`). The lines of `<case>.vary` are regular expressions of what changes from run to run (a date, a time, the system's name): in the output and in `<case>.out`, the text from where one matches to the end of its line counts for nothing (`cliptest`'s header and timing lines); a pattern has no `;` (CMake's list separator) and matches at least one character. An interactive sample runs with the Dump driver and its keys in `<case>.in`, a form feed there writing the screen when the program comes to it ([terminal.md](terminal.md#drivers)): `dosui`. `cliptest`, a CA-Clipper 5.3 battery that runs unchanged, runs with `/AUTO` and `//EOL:CRLF` (Clipper's line end in the text files it compares). |
| Terminal | `tests/pty/<name>.script`, `<name>.out`, `<name>.prg` (else the sample `<name>`) | On POSIX systems: `xbpty` (`tests/pty/harness.c`) runs the program (or the sample, in a folder of its own as for sample tests) in a pseudo-terminal, following the script ([Terminal tests](#terminal-tests)); its output must equal `<name>.out` (`pty.<name>`). |
| FFI | `tests/ffi/<name>.prg`, `<name>.out` (`calls`, `structs`, `byvalue`, `callbacks`), the modules of an optional `<name>.d/` (as for run tests), `ffitest.c`, `ffiother.c` | `ffitest.c` is built as a shared library (`xbffitest`), `ffiother.c` as a second one (`xbffiother`, `FT_OTHER`: a `LIBRARY` list's first file without the function); each program calls its functions ([ffi.md](ffi.md)) loaded at run time (`ffi.<name>.loaded`: the generated `ffitest.ch` makes `FT_FROM` the library's `LIBRARY` clause) and linked (`ffi.<name>.linked`: `FT_FROM` is empty, the program links the library), each at `-O2` and `-O0` (`ffi0.*`); all four must give `<name>.out`. `structs` compares a STRUCTURE's layout with C's `sizeof` and `offsetof`; `byvalue` passes and returns structures by value; `callbacks` has C call xBase code back (during a call, later, from a thread C starts). The codegen tests `codegen.ffi_byvalue_*` and `codegen.ffi_callbacks_*` check the same lowering and the trampolines for the targets the suite does not run (`tests/codegen/ffi_byvalue.prg`, `ffi_callbacks.prg`, as clang lowers and defines them). |
| Platform | `tests/platform/<name>.c`, optional `<name>.prg` | A C program linked with `xbrt` (and with `<name>.prg`, compiled with `--no-entry`, whose functions it calls as `xbp_NAME`) exercises the runtime's own services (threads, locks, atomics, waiting on an address, collections while compiled loops run) under contention, or checks its arithmetic against its full forms (`math_near_one`), its two forms against each other (`math_forms`, [runtime.md](runtime.md#values)) or the correctly rounded values (`atan2_ratios`) or `include/rtl.ch`'s declarations against the runtime (`declarations`, which reads it at `XB_TEST_RTL_CH`; the tests are compiled with the runtime's floating-point flags, `xb_exact_doubles`), and exits with 0 when every check passed (`check.h`), 77 when it has nothing to check on that system (a skip). |

The project, library and sample tests are programs `xbc` links ([projects.md](projects.md)): not with the MSVC tools.

Every test has a 30-second timeout (`package.program`, which builds a project of its own, 300 seconds), so a hang or a
loop fails instead of stalling the run. Every execution test is built twice: `run.<name>` as `xbc` builds by default
(`-O2`) and `run0.<name>` with `-O0` (no xIR passes); both must give `<name>.out`, so that no optimization changes what
a program does. Each runs in a directory of its own in the build (`tests/work/run.<name>`, `tests/work/run0.<name>`), so
tests running at once never see each other's files, even those that list a directory; a test that writes files still
names them after itself (`memvars_save_*.mem`) and deletes them at the end.

Include files used by a test sit next to it (for example `tests/run/commands.ch`). Execution tests are rebuilt when
`std.ch` or an included file changes (`xbc --depfile`).

A table
written by the reference that a test needs is kept inside the test (its bytes in hexadecimal, as in
`tests/run/rdd_format.prg`), written out when the test runs.

## Terminal tests

The VT driver ([terminal.md](terminal.md#the-vt-driver), `gt`'s) is tested as a terminal uses it. `xbpty SCRIPT PROGRAM
[ARGUMENTS...]` runs the program in a pseudo-terminal of its own session (the pty its controlling terminal, its
standard input, output and error) and follows the script, one command a line (`#` starts a comment):

| Command | What it does |
|---|---|
| `size ROWS COLS` | The terminal's size before the program starts (24 x 80 when not given). The program starts at the first line that is not `size`, `erase` or `background`. |
| `erase HEX` | Before the program starts: the byte the terminal's modes say its Backspace sends (`VERASE`). |
| `background` | Before the program starts: it starts outside the terminal's foreground. |
| `keys TEXT` | Types the bytes at once, as a terminal sends them: `\e` Escape, `\r`, `\n`, `\t`, `\\`, `\xHH`. Bytes typed at once arrive together, which a program reads at once (Escape and a key so are Alt with it). |
| `expect TEXT` | Waits, 10 seconds at most, until a row of the screen holds the text; prints `timeout waiting for` it when none does. |
| `settle` | Waits until the program writes something (2 seconds at most: a slow machine's answer), then until it writes nothing for 200 ms (10 seconds at most). |
| `resize ROWS COLS` | Gives the terminal a new size; the program gets SIGWINCH. What a terminal shows after a resize is its own (it reflows its lines), so the emulator's screen is filled with `~`, which the program is to draw over. |
| `signal NAME` | Sends `TSTP`, `CONT` or `TERM` to the terminal's foreground process group, the program's. The program runs in a process group of its own, in a session whose leader (a process of the harness's) waits for it and ends as it ends, so SIGTSTP stops it as it stops a shell's job. |
| `screen` | Waits until the program writes nothing for 200 ms, then prints the screen as the emulator shows it: `screen R x C, cursor r, c` (`hidden` when the cursor is), `shape` (DECSCUSR's, 0 the terminal's default); each row's text after its number (as the Dump driver's); after `colors`, the rows whose cells are not all `W/N`, as runs of Clipper's attribute and count (the ANSI colors as Clipper's, the terminal's default as `W` on `N`, a bright background 0x80, a blinking one 0x80 and `b` after the attribute); `modes:` the wrap at the right edge, the mouse's reports (1000, 1002, 1003, 1006), bracketed paste, the title (with xterm's title stack); and, after `unknown:`, any sequence the emulator does not know. |
| `modes` | Prints the terminal's input modes: raw, the keys as typed with the signals' keys on, or as a shell has them. The program changes them when it reads its first key, which comes after the prompt it shows: a script looks at them once a key the program read has shown on the screen, never right after a prompt. |
| `echo TEXT` | Prints the text. |
| `end` | Waits, 10 seconds at most, for the program to end, and prints `exit N` (`signal N`, or `killed` when it had to be). |

The emulator knows what the VT driver may send and every terminal it serves has (cursor addressing and moves, erasing,
lines deleted and inserted, `CSI G`, `SGR`, the private modes it sets, DECSCUSR, xterm's title and title stack; not
`CSI S` and `CSI T`, which the Linux console lacks), a line feed's scroll at the bottom and the wrap at the right edge
(for line mode), and the width of characters as the C library's `wcwidth()` gives it in a UTF-8 locale; it also keeps a
scrolling region (DECSTBM, `CSI <top>;<bottom> r`: a line feed on its last row, and lines deleted and inserted, move
only its rows), which other full-screen programs send. The tests:
`vt_keys` (colors, characters, the cursor, the title, every kind of key), `vt_lines` (line mode), `vt_early` (keys typed
before the program reads one), `vt_erase` (Backspace as BS), `vt_resize`, `vt_scroll` (whole-screen scrolls, held
updates), `vt_mouse` (also drags with the typeahead full or 0), `vt_streams` (`OutStd()`, `OutErr()` and an error's
report on the screen), `vt_held` (the standard error's text while updates are held), `vt_error` and `vt_error_answers`
(the default error handler's question with `Alert()`, its answers, in the language's words), `vt_signals`, `vt_run`,
`vt_run_threads` (another thread's key read and title while `RUN`'s command has the terminal), `vt_background` (a
program started outside the foreground), `browse` (`Browse()` with keys typed one at a time), `browse_adding`
(`Browse()` leaving the adding of a record), `browse_hidden` (`Browse()` with every record hidden), `forms_screen`
(`REPORT FORM` and `LABEL FORM ... SAMPLE` on the screen), `read_controls`, `read_dropdown` and `read_browse` (`READ`
of the GETs of controls and browses, a menu, messages, the mouse), and `dosui` (the sample, used with the arrows, F2,
resizes).
Job control in a shell (Ctrl+Z, then `kill %1`, which continues a stopped job in the background) is checked by hand
under `bash` in a pseudo-terminal.

## Expected outputs

Expected outputs follow Clipper behavior; `?` starts with a newline, so `.out` files usually begin with an empty line
and end without one. When Harbour is installed, an execution test's expected output is checked against it:

```sh
(ulimit -v 4000000; timeout 120 hbmk2 -static -gtcgi -q test.prg)
(ulimit -v 2000000; timeout 10 ./test | head -c 100000) > harbour.out
```

`-gtcgi` gives plain console output. A screen test runs with the Dump driver (`//TERM:DUMP` in its `.args`), which
writes the screen as text when the program ends ([terminal.md](terminal.md#drivers)); under Harbour the same program is
built with `-gtnul`, which keeps a screen and shows nothing, and functions appended to the copy write that screen in the
Dump driver's format from `SaveScreen()` (character and attribute bytes), with `SetMode( 25, 80 )` and `CLS` first.
Harbour's own mode has compiler extensions that change results (its optimizer
turns `x := x op v` into `x op= v` and reads `x` last); language rules such as evaluation order are checked in its
Clipper mode, adding `-prgflag=-kc` to `hbmk2`. A difference is either fixed or documented as a deliberate one in the
matching doc (for example the last digits of large doubles in [runtime.md](runtime.md#display), or each operand of
`a[i] op= v` evaluated once in [compiler.md](compiler.md#syntax-tree-to-xir)). Preprocessor output can be
compared with `harbour -p -s -q test.prg`, whose `.ppo` keeps a line's statements joined by `;` and differs in
spacing. Expressions on literals are folded at compile time, with results that can differ from the run-time operators
(`10 / 5` is `2`, `n / 5` is `2.00`): tests of run-time operators use variables.

A rule is tested across its inputs, not on one example: every pair of a list of values with every operator
(`number_matrix`: integers and doubles, signs, fractions, the display widths' limits, products past 64 bits;
`string_matrix`: empty, blank and one-byte strings, case, trailing spaces, NUL and bytes above 127, with every
comparison under both SET EXACT settings), and each pair as a program meets it: literals (folded when compiled), values
computed at run time (elements of an array made then), values the compiler knows once calls are inlined (folded in xIR),
macros compiled from text, and input (`Val()` of the command line, or its text with `<n>` for `Chr( n )`). Code shapes
get theirs too: a function far past the optimizer's size limit (`large_function`), what each kind of function returns as
its callers see it (`return_types`), `TRY` nested at N levels (`try_nested`: every choice of the levels that have a
`CATCH`, the request raised at each level by `Throw()`, by an error, again in each `CATCH` or in a `FINALLY`, nesting
through recursion 60 levels deep, and `EXIT`, `LOOP` and `RETURN` through every level).
Code that takes text at run time is tested with text read as input (`eval_input`: codeblocks compiled from the
command line, run with every kind of argument, and the errors bad text and bad arguments give). The reference shows
what a rule gives; where it is wrong, xbase does better, and the difference is documented.

Every behavior change adds or extends a test. Changes to code generation or to the runtime ABI are also cross-compiled
for a 32-bit and a big-endian target, for example:

```sh
build/compiler/xbc -c --target=powerpc-linux-gnu tests/run/funcs.prg -o /tmp/claude/funcs-ppc.o
build/compiler/xbc -c --target=s390x-linux-gnu tests/run/funcs.prg -o /tmp/claude/funcs-s390x.o
```

A 32-bit build runs the whole suite on a 64-bit host: `-DXB_TARGET_C_FLAGS=-m32 -DXB_TARGET=i686-pc-linux-gnu`
([README.md](../README.md#build)); the tests of the address space (`platform.address_space`, `platform.workers_most`)
measure the process's `RLIMIT_AS`, so the suite runs without a `ulimit -v` of its own (a cgroup's memory limit bounds
it instead). Running big-endian programs needs a target sysroot and an emulator (for example `qemu-s390x`); this is not
automated.

## Sanitizers

A build of its own, configured with the sanitizer in `CMAKE_C_FLAGS`, `CMAKE_CXX_FLAGS` and `CMAKE_EXE_LINKER_FLAGS`,
runs the whole suite (AddressSanitizer with UndefinedBehaviorSanitizer) or the platform tests (ThreadSanitizer, built
with Clang: GCC refuses the fences of `platform/atomic.h` under it; its runs need the address space the sanitizer
reserves, so no `ulimit -v`). The
AddressSanitizer build adds `-fsanitize-address-use-after-return=never`: the collector scans the threads' stacks for the
addresses they hold ([runtime.md](runtime.md#garbage-collector)), and the "fake stack" frames that option would
otherwise use keep local variables off the stack, where no scan finds them. `run.space_too_large`, which asks for more
memory than there is, expects the allocation to fail instead of the sanitizer to stop the program
(`ASAN_OPTIONS=allocator_may_return_null=1` for that run).

## Benchmarks

`bench/primitives/<name>.prg` time the primitives of the language one by one (`strings`: every string function and
operator, appends, iteration over a string's bytes; `iteration`: `FOR EACH` over each kind of collection, nested, by
index, and `Enumerable`'s chains next to the loops that do their work; `reads`: an object's variable and an array's
element read three times in an expression, next to the same work read once), each inline in a loop on data the pass
chooses, in nanoseconds per operation; `<name>.c` does the same work in C as a C program would write it. `cmake --build
build-release --target primitives` builds both and prints them side by side: where a primitive stands against C.

`bench/<name>.prg` are benchmark programs: recursive calls (`fib`), an integer loop (`loops`), arrays (`sieve`,
`matmul`), sorting in xBase (`qsort`) and with `ASort` (`asort`), strings (`strings`), the bit operators and string
building (`crc32`), array cells read and changed in place in deeply nested loops (`pi`, digits of pi from a tape-machine
program; `bench_pi <n>` prints n digits), double arithmetic (`float`, the Mandelbrot set) and integers mixed with
doubles (`mixed`: `i + 3.14`, `i / 4`, `Int()`, comparisons across both), and messages to objects of compiled classes
(`oop`: method calls, one through `Super`, variable reads and assignments), generators (`generator`: one feeding
another), the collector (`gc`: strings and small arrays of many sizes replaced at random among others that stay, the
heap's fragmentation; its memory is read with `/usr/bin/time`), and an order over a table (`index`: built, searched with
SEEK, walked, kept up to date as records are appended; its files are deleted at the end), tasks (`tasks`: 200,000 short
tasks joined, a 50,000-link continuation chain, tasks waiting for tasks they start) and channels (`channels`: producer
and consumer tasks over a bounded channel, then `TrySend`/`TryReceive` pairs), asynchronous functions (`async`: a
million calls awaited that complete at once, round trips between two of them over channels, ten thousand suspended at
once; `async_pi`: the Basel sum over 32 of them awaiting CPU-bound tasks, every processor busy), asynchronous generators
(`async_generator`: a pipeline of three, a source of a million numbers that yields the thread every thousand, a filter
and a map, through `AWAIT FOR EACH`; in C#, JavaScript and Python with their asynchronous iterators), and calls of a
function with a short loop (`bitlookup`: the bitwise AND from a table of nibbles). Beside these, programs after the
classic benchmark suites and everyday xBase work, each named for what it measures: numeric kernels (`n_body`,
`spectral_norm`, `fft`, `linpack`, `dgemm`, `whetstone`, `dhrystone`, `ray_tracer`, ...), recursion and search (`tak`,
`ackermann`, `n_queens`, `sudoku_solver`, `knapsack`, `dijkstra`, ...), sorting (`merge_sort`, `heap_sort`,
`radix_sort`, ...), checksums and hashes (`crc_adler_fnv`, `md5_sha1`), text (`fasta`, `k_nucleotide`,
`reverse_complement`, `levenshtein`, `base64`, `csv_parse`, ...), hashes and arrays (`hash_massivo`, `lru_cache`,
`trie`, `array_growth`, ...), codeblocks (`codeblock_eval`, `map_filter_reduce`, `closure_capture`, ...), objects
(`method_call_overhead`, `virtual_dispatch`, `object_churn`, ...), business data (`relatorio_agregacao`,
`pivot_crosstab`, `sequential_scan` over a DBF, `json_roundtrip`, `log_processing`, ...), threads and tasks
(`producer_consumer`, `work_stealing`, `parallel_map`, `shared_counter`, `pipeline_tasks`, `chameneos_redux`) and the
memory objects take (`memory_footprint`, checked against `__GcMemory()`). Each one times its own work with
`ElapsedMs()`, checks its result against a value computed independently, and prints one line: `<name> <milliseconds>
ok|WRONG`. The `bench` target (not part of the default build or of `ctest`) compiles them with `-O2`
(`bench/CMakeLists.txt`, through the same `xb_compile_prg` as the tests) and runs `bench/run_bench.cmake`: every program
`XB_BENCH_REPEAT` times (a cache variable, default 3), the best time of each in a table, and a failure when one does not
run or reports `WRONG`. It warns when the build is not Release. Performance changes are measured with it, before and
after.

The same programs in other languages, for a comparative base (the same algorithm, sizes and checks, the same output
line), are in `bench/c/` (one file each, `bench.h` shared; 64-bit integers as `int64_t`), `bench/rust/` (standard
library only), `bench/csharp/` (one project, `Bench <name>`; `Xbase.cs` holds the number formatting several programs
need), `bench/java/` (one class each), `bench/js/` (Node.js), `bench/python/` (CPython and PyPy; `base64` is
`base64_bench.py`, since a file named for a standard module would hide that module from the ports that import it) and
`bench/harbour/` (Harbour, for the programs whose `.prg` it cannot compile as they are: its bit functions for xbase's
bit operators, its hash functions and token splitter for xbase's, position loops for `FOR EACH` over a hash's pairs, its
threads for tasks; it compiles the others themselves). Each uses its language's own tools where xBase uses the runtime's
(its sort, strings, hash tables, threads, tasks, channels and `async`); where its library has none, the port writes one
(C's hash tables, queues and pool of tasks, JSON in C and Java). `bench/c/pi.c` and the other `pi` ports are translated
statement by statement from `bench/pi.prg`. Where a compiler would remove the work the benchmark measures, the port
keeps it as xbase does it: `bitlookup` makes its 7 calls of `AND()` a pair (IOR and XOR written out as the `.prg`'s
macros expand them; C `noinline, noipa`, Rust `inline(never)` with `black_box` arguments, C# `NoInlining`; the Java and
JavaScript JITs may still inline them), C's `generator` steps through function pointers it cannot follow, and the calls,
dispatch and objects the object benchmarks measure go through the same barriers. The ports follow two xBase rules that
matter for them: a `FOR` loop's limit is evaluated at every test (`TO 3 + Rand( 6 )` draws again), and `%` of two
integers gives an integer, which `Str()` shows without decimals (`Str( Rand( 1000 ) )` is 10 columns wide; Clipper and
Harbour give a double, 13 wide, so a program whose result depends on that width, as `object_churn`'s, gives `Str()` the
width itself).

The differences that remain:

- Text built by appending is a growing buffer in C (`strings`, `crc32` and the text benchmarks), a `StringBuilder` in
  C# and Java, and a list joined at the end in Python (PyPy copies a string at every `+=`).
- No DBF or NTX outside xbase and Harbour: `sequential_scan` writes its records, fixed-width text as a DBF keeps them
  but without a header, to `bench_seqscan.dat` and scans that; `index` keeps its records in `bench_index.dat` (Java's
  in memory) and its order in memory (a sorted set, or a sorted array in JavaScript and Python).
- `memory_footprint` checks heap bytes only, where the language can measure them (Rust through a counting allocator, C#,
  Java, JavaScript), without the counts of live objects.
- Threads and tasks: Rust's channel has one receiver, which `channels`' two consumers share under a mutex, and its
  `parallel_map` runs 64 threads; JavaScript's `tasks`, `channels`, `async` and `pipeline_tasks` take turns of the event
  loop, while its threaded programs use `worker_threads` with shared memory (its `AtomicInt` 32-bit); Python's
  `parallel_map` runs on a pool of processes (the interpreter lock) and its `work_stealing` on a pool of threads, with
  no parallel speed-up; C's and JavaScript's `work_stealing` share one queue among the workers (none steals).
- JavaScript computes in `BigInt` where integers pass 2^53 (`loops`, `random_massivo`, `radix_sort`'s total,
  `meteor_contest`'s masks).
- Harbour multiplies integers exactly (in 64 bits) only when both factors are below 2^31 and neither is an integer
  constant of its `-gc3` output; other products are computed in doubles, rounded past 2^53. The programs that draw
  numbers with `seed * 1103515245` (`black_scholes`, `crc_adler_fnv`, `dgemm`, `fft`, `md5_sha1`, `monte_carlo_pi`,
  `radix_sort`, `random_massivo`) are therefore built with `-gc2` (`HARBOUR_GC2` in `compare.sh`), and
  `crc_adler_fnv`'s form computes FNV's 56-bit product (a factor past 2^31) in two exact parts; `linked_list` crashes
  it (it frees nested arrays recursively, and the 1,000,000-deep chain overflows its stack), and
  `hash_resize` takes minutes (a hash's key deletion).

A language without a counterpart of a program has no version of it: C none of `async`, `async_generator`, `index`
(an index on disk would be a table engine) and `memory_footprint` (no collector); Rust none of `async` and
`async_generator` (no executor in its standard library), `tasks` and `work_stealing` (no pool of tasks); Java none of
`async`, `async_generator` and `pipeline_tasks`; Python none of `memory_footprint`; Harbour none of `generator`,
`tasks`, `channels`, `async`, `async_generator`, `higher_order_chain` (lazy enumerables), `pipeline_tasks`,
`work_stealing`, `shared_counter` (atomics) and `memory_footprint`. Go versions are not written yet.

`bench/compare.sh` (bash 4 and GNU `timeout`) and `bench/compare.ps1` (PowerShell 7.2) build each with every compiler or
interpreter found and print a Markdown table of the best time of each (`-n`/`-Runs` runs, CPython once; `-l`/`-Langs`
picks languages by key: `xbase`, `harbour`, `c`, `rust`, `csharp`, `java`, `go`, `node`, `pypy`, `python`): xbase from a
Release build (`build-release`, configured when missing; another build is refused), each benchmark target built again
and a failed build shown as `fail`; Harbour from the `.prg` themselves, or their forms in `bench/harbour/`, when it is
installed (`hbmk2 -gc3` or `-gc2`, above; its C output compiled with `-O2` as `xbc -O2`, its class syntax header given
on the command line, its CA-Tools library linked for the math functions, its threaded runtime for the programs that run
threads; `bench/compat.ch` gives `ElapsedMs()` from `Date()` and `Seconds()` for it), C with `gcc -O2`, Rust with `rustc
-C opt-level=2`, C# in Release, Python with `-B` (no compiled files beside the sources). The programs run in
`<build>/compare/run`, under a memory limit (`compare.sh`: 16 GB of address space; C# with a 4 GB heap, whose collector
would otherwise reserve 8 GB of addresses, as its build does under the limit `compare.sh` may itself run under) and the
time limit (`-t`/`-Limit`); on Linux with address randomization off (`setarch -R`), since where a program's code and
data land otherwise moves some times by up to 12% from one run to the next. The README shows its table.
