# xbase

A compiler for the xBase language (Clipper 5.x dialect plus extensions) that produces native code through LLVM, and
its runtime.

## Requirements

- CMake 3.20 or newer and a build tool (Ninja recommended)
- A C11 and C++20 compiler: GCC or Clang (the runtime uses GCC/Clang overflow builtins)
- LLVM development files (tested with LLVM 23), built with the targets you want to generate code for

## Build

```sh
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

The build is warning-free on GCC and Clang (`-Wall -Wextra -Wpedantic -Wshadow -Wconversion`); warnings are errors by
default (`-DXB_WARNINGS_AS_ERRORS=OFF` exists for local experiments only).

Part of the runtime is written in xBase and compiled by the `xbc` the build makes, as are the tests and benchmarks,
for the C compiler's target. A build whose runtime targets another machine through C compiler flags gives them, for
the runtime and the programs only (`xbc` runs on the host), and names the target, e.g. a 32-bit build with GCC:
`-DXB_TARGET_C_FLAGS=-m32 -DXB_TARGET=i686-pc-linux-gnu`. The `xbc` of the build runs during the build, so a cross
build whose toolchain builds `xbc` for another machine cannot build the runtime yet.

## Packages

`cmake --install build --prefix <dir>` installs `xbc`, the standard headers (`std.ch`, `fileio.ch`, ...) with the
runtime's C headers (`xbrt.h`), the runtime library, the libraries and the documentation. On Windows it makes the
package a GitHub release carries (`.github/workflows/release.yml`); elsewhere it follows the system's places (with the
default prefix, `/usr/local`):

| | Windows package (`--prefix <dir>/xbc`) | Linux, macOS, other systems |
|---|---|---|
| `xbc` | `bin/` | `bin/` |
| headers | `include/` | `include/xbase/` |
| the runtime's and the libraries' archives and module files (`libxbrt.a`, `xbrt.xbm`, `libgt.a`, which every program links, `gt.xbm`, `libcli.a`, `cli.xbm`), in the target's folder (`x86_64-windows-gnu`, `x86_64-linux-gnu`, [docs/projects.md](docs/projects.md#targets)), so that installs for several targets stand side by side | `libs/<target>/` | `lib/xbase/<target>/` or `lib64/xbase/<target>/` |
| the toolchain programs link with (`-DXB_BUNDLE_TOOLCHAIN`) | `toolchain/` | `lib/xbase/toolchain/` or `lib64/xbase/toolchain/` |
| documentation | `docs/`, with `README.md` and `LICENSE` at the top | `share/doc/xbase/` |

`xbc` finds the standard headers and the module files by the path from its own folder to where the install put them: a
program needs no `-I` and no `-L` for them. A package is built with `-DXB_SOURCE_INCLUDE=OFF` (its `xbc` then holds no
path to the source tree it came from) and, where LLVM has a shared library, `-DXB_LLVM_STATIC=ON` (its `xbc` needs no
LLVM DLL). The runtime's module file names the C compiler programs link with: by default the name of the one that built
the runtime, found on the path; `-DXB_BUNDLE_TOOLCHAIN=<folder>` installs the toolchain whose C compiler built the
runtime with it instead, and names that compiler by its path in the install. The Windows package does so with
[llvm-mingw](https://github.com/mstorsjo/llvm-mingw) (clang, lld, MinGW-w64's C runtime for UCRT; `xbc` itself is built
with MSYS2's MinGW-w64 GCC), so that on a machine with nothing else installed:

```bat
xbc\bin\xbc hello.prg
hello.exe
```

`tests/package` builds programs from an install with CMake (`-DXBASE_ROOT=<dir>/xbc`), as the release workflow does on
the package before it attaches it (and the tests do on an install into the build folder), and the workflow also builds
and runs one with no compiler on the path. The package's `xbc` cross-compiles to the targets MSYS2's LLVM was built with
(x86, ARM, AArch64, RISC-V, PowerPC, MIPS, SystemZ, SPARC, LoongArch, ...; `xbc --print-targets` lists them).

## Test

```sh
ctest --test-dir build --output-on-failure
```

## Benchmarks

```sh
cmake --build build --target bench
```

Runs the programs in `bench/` (compiled with `-O2`) and prints the best time of each; measure Release builds only.

### Compared with other languages

`bench/` also holds each benchmark in C, Rust, C#, Java, JavaScript and Python (the same algorithm, sizes and checks;
see [docs/testing.md](docs/testing.md#benchmarks), which lists where a port differs). This builds every one with each
compiler or interpreter found and prints the table below (best of 3 runs; CPython once):

```sh
bench/compare.sh                    # -l xbase,c,... picks languages, -n the runs (bash 4, GNU timeout)
pwsh bench/compare.ps1              # -Langs xbase,c,... and -Runs on any system with PowerShell 7.2
```

Milliseconds, lower is better; `-` where a language has no version of that benchmark (Harbour compiles the `.prg`
themselves, or its own forms in `bench/harbour/` where it has functions or threads for xbase's bit operators and tasks;
it has no `YIELD`, pool of tasks, bounded channel or `ASYNC`), `WRONG` where its check failed, `fail` where it did not
run (Harbour's `linked_list` crashes). Measured on an Intel Core i9-11900K (8 cores, 16 threads), Linux 7.3: xbase 0.1
Release (`xbc -O2`), Harbour 3.2.1dev (`hbmk2 -gc3`, its C output compiled with `gcc -O2`; `-gc2` for the programs whose
generators need integer products past 2^53 exact, which `-gc3` computes in doubles), C (`gcc` 16.2 `-O2`), Rust 1.97
(`-C opt-level=2`), C# (.NET SDK 11.0.100, Release, the default concurrent collector, a 4 GB heap), Java (OpenJDK 27),
JavaScript (Node.js 26; `loops` sums in `BigInt`, since its sum passes a double's exact integers). Python (PyPy,
CPython) was not measured in this run; Go was not installed. xbase is dynamically typed, as Harbour and JavaScript are;
C, Rust, C# and Java are statically typed. Over the benchmarks both ran, xbase's time is, as a geometric mean, 0.06 of
Harbour's, 0.72 times JavaScript's, 1.14 times C#'s, 1.16 times Java's, 1.99 times Rust's and 2.18 times C's.

| benchmark | xbase | Harbour | C | Rust | C# | Java | JavaScript |
|---|---:|---:|---:|---:|---:|---:|---:|
| ackermann | 165 | 1241 | 18 | 77 | 133 | 70 | 170 |
| aeval_heval | 121 | 1282 | 31 | 22 | 89 | 67 | 261 |
| array_append | 71 | 636 | 13 | 18 | 55 | 239 | 158 |
| array_growth | 62 | 644 | 20 | 29 | 87 | 151 | 329 |
| array_nested | 70 | 1431 | 25 | 39 | 43 | 51 | 74 |
| array_of_hashes | 116 | 292 | 48 | 145 | 204 | 171 | 89 |
| array_preallocate | 168 | 3518 | 35 | 63 | 88 | 156 | 111 |
| asort_codeblock | 66 | 361 | 16 | 11 | 51 | 65 | 46 |
| asort | 138 | 657 | 162 | 41 | 229 | 272 | 557 |
| async_generator | 245 | - | - | - | 144 | - | 241 |
| async_pi | 190 | 13142 | 209 | 232 | 248 | 489 | 407 |
| async | 102 | - | - | - | 151 | - | 114 |
| at_rat_strtran | 107 | 544 | 69 | 197 | 74 | 205 | 157 |
| base64 | 41 | 989 | 5 | 6 | 24 | 77 | 115 |
| bfs_dfs | 41 | 578 | 23 | 25 | 30 | 47 | 48 |
| binary_search | 174 | 2059 | 112 | 120 | 120 | 122 | 240 |
| binary_trees | 40 | 381 | 48 | 64 | 34 | 25 | 35 |
| bitlookup | 39 | 3835 | 45 | 36 | 195 | 30 | 43 |
| black_scholes | 64 | 699 | 24 | 16 | 24 | 34 | 41 |
| chameneos_redux | 189 | 309 | 152 | 148 | 87 | 213 | 420 |
| channels | 502 | - | 349 | 515 | 362 | 239 | 203 |
| closure_capture | 59 | 413 | 17 | 18 | 62 | 47 | 79 |
| codeblock_callback | 92 | 2210 | 25 | 25 | 36 | 41 | 119 |
| codeblock_eval | 12 | 1476 | 26 | 28 | 30 | 26 | 21 |
| counting_sort | 87 | 2091 | 61 | 57 | 56 | 86 | 132 |
| crc32 | 10 | 461 | 6 | 4 | 13 | 24 | 21 |
| crc_adler_fnv | 115 | 12404 | 85 | 80 | 107 | 156 | 329 |
| csv_parse | 159 | 1456 | 95 | 77 | 233 | 125 | 177 |
| date_time_ops | 99 | 226 | 128 | 105 | 152 | 519 | 538 |
| dgemm | 109 | 3129 | 11 | 9 | 29 | 40 | 44 |
| dhrystone | 58 | 1858 | 16 | 13 | 65 | 22 | 41 |
| dijkstra | 59 | 1043 | 33 | 34 | 45 | 70 | 68 |
| fannkuch_redux | 113 | 3080 | 47 | 58 | 57 | 76 | 76 |
| fasta | 238 | 3029 | 131 | 155 | 184 | 232 | 1015 |
| fft | 130 | 4538 | 33 | 33 | 37 | 59 | 45 |
| fib | 93 | 2122 | 24 | 43 | 101 | 79 | 190 |
| float | 30 | 1222 | 31 | 30 | 32 | 32 | 33 |
| gaussian_elimination | 163 | 3321 | 20 | 38 | 29 | 61 | 311 |
| gc | 322 | 1272 | 345 | 458 | 3140 | 541 | 612 |
| generator | 1 | - | 12 | 4 | 9 | 17 | 63 |
| geracao_html | 90 | 116 | 65 | 49 | 119 | 143 | 134 |
| hash_chaves_longas | 64 | 3098 | 125 | 110 | 86 | 85 | 357 |
| hash_massivo | 151 | 15370 | 102 | 73 | 191 | 186 | 168 |
| hash_resize | 147 | 142507 | 211 | 138 | 135 | 112 | 160 |
| heap_sort | 111 | 2426 | 73 | 75 | 89 | 83 | 113 |
| higher_order_chain | 135 | - | 25 | 26 | 148 | 64 | 151 |
| indexacao_simulada | 180 | 706 | 87 | 148 | 141 | 174 | 183 |
| index | 162 | 561 | - | 255 | 1294 | 358 | 2897 |
| inheritance_depth | 25 | 3734 | 25 | 33 | 6 | 11 | 19 |
| ini_parse | 141 | 568 | 106 | 114 | 291 | 225 | 175 |
| jaro_winkler | 169 | 2350 | 57 | 51 | 195 | 93 | 154 |
| join_arrays | 86 | 499 | 60 | 32 | 103 | 87 | 271 |
| json_roundtrip | 135 | 506 | 86 | 111 | 213 | 139 | 186 |
| julia_set | 198 | 6890 | 190 | 196 | 195 | 196 | 204 |
| knapsack | 41 | 1235 | 7 | 18 | 16 | 21 | 23 |
| k_nucleotide | 164 | 2324 | 29 | 71 | 165 | 181 | 300 |
| levenshtein | 194 | 3349 | 21 | 24 | 89 | 50 | 176 |
| linked_list | 170 | fail | 72 | 95 | 191 | 97 | 129 |
| linpack | 135 | 3056 | 17 | 11 | 60 | 32 | 58 |
| log_processing | 119 | 368 | 60 | 70 | 182 | 93 | 200 |
| longest_common_subsequence | 248 | 3290 | 24 | 22 | 79 | 42 | 83 |
| long_short_mix | 288 | 630 | 72 | 115 | 402 | 169 | 225 |
| loops | 229 | 11958 | 170 | 71 | 171 | 209 | 9241 |
| lru_cache | 183 | 5708 | 80 | 67 | 100 | 100 | 262 |
| mandelbrot | 152 | 6193 | 153 | 153 | 152 | 154 | 155 |
| map_filter_reduce | 75 | 1236 | 22 | 14 | 52 | 68 | 109 |
| matmul | 39 | 1418 | 9 | 14 | 13 | 18 | 31 |
| md5_sha1 | 108 | 12606 | 55 | 40 | 65 | 123 | 195 |
| memory_footprint | 144 | - | - | 97 | 262 | 320 | 173 |
| merge_sort | 145 | 2403 | 60 | 63 | 178 | 108 | 139 |
| meteor_contest | 216 | 2686 | 61 | 74 | 224 | 109 | 182 |
| method_call_overhead | 26 | 2568 | 9 | 18 | 6 | 18 | 20 |
| mixed | 47 | 1790 | 38 | 51 | 48 | 56 | 72 |
| monte_carlo_pi | 174 | 7868 | 111 | 86 | 204 | 120 | 204 |
| n_body | 131 | 2614 | 24 | 22 | 27 | 40 | 39 |
| n_queens | 180 | 1994 | 128 | 124 | 231 | 119 | 162 |
| numerical_integration | 66 | 1416 | 29 | 39 | 39 | 48 | 99 |
| numeric_formatting | 76 | 146 | 118 | 86 | 415 | 489 | 315 |
| object_churn | 107 | 564 | 36 | 54 | 163 | 121 | 77 |
| object_creation | 27 | 239 | 21 | 24 | 26 | 130 | 22 |
| oop | 7 | 705 | 7 | 6 | 4 | 7 | 6 |
| parallel_map | 89 | 796 | 17 | 13 | 42 | 54 | 160 |
| pidigits | 91 | 5286 | 29 | 30 | 306 | 60 | 175 |
| pipeline_tasks | 69 | - | 95 | 57 | 96 | - | 154 |
| pi | 27 | 734 | 5 | 6 | 24 | 32 | 91 |
| pivot_crosstab | 92 | 465 | 48 | 44 | 41 | 60 | 226 |
| prime_sieve_atkin | 77 | 4896 | 36 | 52 | 73 | 87 | 172 |
| producer_consumer | 171 | 801 | 64 | 101 | 62 | 77 | 256 |
| property_access | 32 | 1530 | 18 | 29 | 6 | 12 | 13 |
| qsort | 102 | 1309 | 55 | 57 | 112 | 76 | 104 |
| radix_sort | 38 | 3149 | 24 | 23 | 29 | 53 | 62 |
| random_massivo | 159 | 27949 | 88 | 84 | 104 | 141 | 2714 |
| ray_tracer | 109 | 1376 | 10 | 9 | 55 | 35 | 43 |
| relatorio_agregacao | 82 | 451 | 20 | 26 | 46 | 51 | 141 |
| reverse_complement | 185 | 4795 | 38 | 78 | 131 | 193 | 2312 |
| sequential_scan | 204 | 1279 | 65 | 32 | 128 | 83 | 208 |
| set_operations | 156 | 12595 | 106 | 99 | 110 | 192 | 164 |
| shared_counter | 233 | - | 67 | 62 | 58 | 71 | 164 |
| short_lived_objects | 44 | 2144 | 31 | 37 | 26 | 20 | 23 |
| sieve | 53 | 2939 | 30 | 43 | 51 | 55 | 67 |
| spectral_norm | 151 | 6668 | 54 | 300 | 166 | 61 | 85 |
| string_builder | 72 | 235 | 61 | 101 | 122 | 66 | 322 |
| string_concatenation | 80 | 848 | 103 | 153 | 138 | 81 | 229 |
| strings | 284 | 2495 | 184 | 258 | 384 | 338 | 603 |
| substr_massivo | 75 | 928 | 21 | 52 | 51 | 85 | 98 |
| sudoku_solver | 123 | 1967 | 30 | 34 | 140 | 40 | 66 |
| tak | 55 | 879 | 26 | 25 | 38 | 24 | 55 |
| tasks | 292 | - | 437 | - | 130 | 167 | 172 |
| tokenize_split | 85 | 444 | 78 | 49 | 178 | 112 | 104 |
| towers_of_hanoi | 69 | 1407 | 12 | 13 | 39 | 20 | 41 |
| trie | 95 | 294 | 22 | 34 | 108 | 46 | 84 |
| upper_lower_alltrim | 99 | 481 | 72 | 53 | 140 | 235 | 161 |
| url_encode | 129 | 1245 | 53 | 97 | 132 | 102 | 184 |
| validacao_dados | 120 | 1109 | 48 | 68 | 134 | 142 | 258 |
| virtual_dispatch | 41 | 359 | 11 | 7 | 11 | 18 | 43 |
| whetstone | 120 | 1257 | 35 | 28 | 65 | 56 | 50 |
| word_count | 162 | 536 | 53 | 46 | 121 | 128 | 180 |
| work_stealing | 43 | - | 29 | - | 98 | 43 | 164 |
| xml_simples | 118 | 193 | 54 | 85 | 91 | 140 | 97 |

## Use

```sh
build/compiler/xbc hello.prg                     # compile and link: ./hello
./hello
build/compiler/xbc -c hello.prg                  # only compile, to a native object: hello.o
cc hello.o build/libs/gt/libgt.a build/runtime/libxbrt.a -lm -o hello  # link yourself: gt, then the runtime
```

`xbc` compiles a program's sources and links it with the runtime and the libraries it uses, through the system's C
compiler (`link.exe` from an MSVC developer prompt); `-c` writes the object only. A program of several sources compiles
in one run into one object (`xbc *.prg -o app`); calls between its modules need no declaration, and it starts at
`Main()`.

A project file builds a program, or a library, in one step, from the sources, options and libraries it names:

```sh
build/compiler/xbc samples/hello/hello.xbprj --out-dir=out     # out/hello
build/compiler/xbc libs/cli/cli.xbprj --out-dir=out/cli          # out/cli/<target>/libcli.a and cli.xbm
build/compiler/xbc samples/wordfreq/wordfreq.xbprj --out-dir=out -Lout
out/wordfreq -n 5 samples/wordfreq/sample.txt
build/compiler/xbc samples/dosui/dosui.xbprj --out-dir=out     # a full-screen register: GET, READ, DBF, resizing
```

The build compiles the libraries of `libs/` into `build/libs/` (`-Lbuild/libs`), and an install puts them where its
`xbc` finds them by itself. [docs/projects.md](docs/projects.md) describes the project files, and the options
that do the same from the command line: `--library=<name>`, `--lib=<name>`, `-L<dir>` and `-l<name>`.

Useful options (`xbc --help` lists all of them):

| Option | Meaning |
|---|---|
| `-o <file>` | the program (default: the first source's name), or with `-c` the object |
| `-c` | write the object only, without linking the program |
| `-E` | print the preprocessed source and stop |
| `-p` | also write each preprocessed source to `<file>.ppo` |
| `-I<dir>`, `-D<name>[=<value>]` | include directory, `#define` (the target defines a few names itself: [preprocessor.md](docs/preprocessor.md#predefined-names)) |
| `-u`, `-u<file>` | compile without `std.ch`, or with another standard header |
| `--target=<triple>` | cross-compile, e.g. `--target=s390x-linux-gnu` |
| `--print-targets` | list the targets this build of `xbc` supports |
| `--depfile=<file>` | write a Make-style dependency file (sources and includes read) |
| `-O0` .. `-O3` | optimization level (default `-O2`) |
| `--cpu=<name>` | target CPU; default `generic` (runs on any CPU of the target), `native` for this machine only |
| `--dump-xir=<file>`, `--dump-ir=<file>` | debugging: write the module's xIR or LLVM IR as text |
| `--dump-xir-types` | with `--dump-xir`: each item value and block parameter followed by its inferred types |

Documentation for contributors starts at [docs/README.md](docs/README.md).
