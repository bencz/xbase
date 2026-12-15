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
Harbour's, 0.64 times JavaScript's, 1.01 times C#'s and Java's, 1.68 times Rust's and 1.92 times C's.

| benchmark | xbase | Harbour | C | Rust | C# | Java | JavaScript |
|---|---:|---:|---:|---:|---:|---:|---:|
| ackermann | 163 | 1183 | 18 | 74 | 126 | 67 | 164 |
| aeval_heval | 92 | 1224 | 30 | 22 | 84 | 64 | 247 |
| array_append | 56 | 601 | 14 | 19 | 50 | 232 | 142 |
| array_growth | 59 | 613 | 18 | 30 | 83 | 143 | 310 |
| array_nested | 65 | 1365 | 24 | 38 | 41 | 47 | 68 |
| array_of_hashes | 108 | 267 | 44 | 139 | 191 | 165 | 79 |
| array_preallocate | 153 | 3335 | 34 | 60 | 82 | 140 | 95 |
| asort_codeblock | 62 | 334 | 15 | 10 | 45 | 59 | 43 |
| asort | 130 | 620 | 154 | 39 | 221 | 264 | 520 |
| async_generator | 242 | - | - | - | 139 | - | 244 |
| async_pi | 185 | 11446 | 173 | 182 | 180 | 240 | 192 |
| async | 99 | - | - | - | 148 | - | 113 |
| at_rat_strtran | 104 | 513 | 65 | 185 | 70 | 194 | 149 |
| base64 | 38 | 936 | 5 | 10 | 23 | 76 | 108 |
| bfs_dfs | 39 | 512 | 23 | 25 | 29 | 47 | 45 |
| binary_search | 160 | 1926 | 107 | 115 | 115 | 116 | 223 |
| binary_trees | 41 | 362 | 46 | 61 | 33 | 25 | 35 |
| bitlookup | 39 | 3639 | 44 | 35 | 191 | 30 | 42 |
| black_scholes | 57 | 642 | 24 | 20 | 23 | 33 | 39 |
| chameneos_redux | 194 | 308 | 152 | 146 | 89 | 201 | 407 |
| channels | 464 | - | 367 | 534 | 405 | 224 | 204 |
| closure_capture | 56 | 389 | 14 | 16 | 60 | 45 | 73 |
| codeblock_callback | 86 | 2044 | 24 | 24 | 33 | 39 | 111 |
| codeblock_eval | 11 | 1364 | 24 | 29 | 29 | 25 | 20 |
| counting_sort | 82 | 1993 | 55 | 53 | 53 | 80 | 124 |
| crc32 | 10 | 429 | 5 | 4 | 12 | 24 | 21 |
| crc_adler_fnv | 106 | 11732 | 84 | 78 | 104 | 150 | 307 |
| csv_parse | 142 | 1377 | 91 | 74 | 214 | 121 | 168 |
| date_time_ops | 94 | 221 | 122 | 100 | 153 | 479 | 492 |
| dgemm | 59 | 2958 | 10 | 9 | 30 | 38 | 41 |
| dhrystone | 54 | 1701 | 16 | 16 | 62 | 25 | 38 |
| dijkstra | 59 | 988 | 33 | 32 | 43 | 66 | 59 |
| fannkuch_redux | 108 | 2820 | 45 | 56 | 55 | 67 | 69 |
| fasta | 215 | 2798 | 125 | 146 | 171 | 212 | 923 |
| fft | 76 | 4320 | 32 | 32 | 36 | 73 | 44 |
| fib | 86 | 1982 | 23 | 43 | 93 | 74 | 172 |
| float | 29 | 1093 | 29 | 28 | 30 | 30 | 30 |
| gaussian_elimination | 75 | 3087 | 20 | 36 | 29 | 59 | 300 |
| gc | 305 | 1208 | 320 | 421 | 2960 | 490 | 596 |
| generator | 1 | - | 5 | 6 | 9 | 17 | 60 |
| geracao_html | 83 | 111 | 63 | 46 | 112 | 140 | 128 |
| hash_chaves_longas | 61 | 2963 | 118 | 105 | 82 | 83 | 324 |
| hash_massivo | 139 | 14684 | 96 | 67 | 166 | 179 | 158 |
| hash_resize | 138 | 134352 | 177 | 126 | 122 | 101 | 142 |
| heap_sort | 106 | 2091 | 69 | 68 | 82 | 79 | 106 |
| higher_order_chain | 54 | - | 25 | 25 | 138 | 61 | 138 |
| indexacao_simulada | 159 | 628 | 79 | 135 | 124 | 157 | 159 |
| index | 142 | 507 | - | 218 | 1124 | 306 | 3320 |
| inheritance_depth | 9 | 3433 | 25 | 32 | 6 | 11 | 19 |
| ini_parse | 122 | 513 | 98 | 106 | 247 | 211 | 161 |
| jaro_winkler | 135 | 2168 | 52 | 47 | 143 | 85 | 145 |
| join_arrays | 75 | 436 | 56 | 28 | 93 | 82 | 239 |
| json_roundtrip | 120 | 462 | 79 | 102 | 190 | 133 | 168 |
| julia_set | 189 | 6411 | 180 | 192 | 186 | 186 | 190 |
| knapsack | 31 | 1135 | 9 | 18 | 17 | 20 | 21 |
| k_nucleotide | 146 | 2055 | 26 | 64 | 148 | 164 | 250 |
| levenshtein | 106 | 3112 | 20 | 23 | 84 | 47 | 164 |
| linked_list | 154 | fail | 67 | 86 | 173 | 93 | 135 |
| linpack | 80 | 2819 | 17 | 15 | 55 | 31 | 55 |
| log_processing | 105 | 338 | 55 | 64 | 158 | 83 | 186 |
| longest_common_subsequence | 143 | 3059 | 22 | 21 | 73 | 41 | 77 |
| long_short_mix | 252 | 557 | 53 | 88 | 350 | 158 | 205 |
| loops | 209 | 11030 | 161 | 68 | 162 | 195 | 8532 |
| lru_cache | 172 | 5491 | 78 | 67 | 96 | 96 | 250 |
| mandelbrot | 150 | 6028 | 150 | 150 | 149 | 151 | 151 |
| map_filter_reduce | 55 | 1185 | 22 | 13 | 48 | 64 | 103 |
| matmul | 34 | 1360 | 8 | 16 | 13 | 17 | 31 |
| md5_sha1 | 101 | 12048 | 53 | 39 | 62 | 124 | 185 |
| memory_footprint | 135 | - | - | 91 | 247 | 320 | 161 |
| merge_sort | 145 | 2307 | 59 | 61 | 170 | 105 | 134 |
| meteor_contest | 203 | 2569 | 59 | 74 | 221 | 105 | 176 |
| method_call_overhead | 6 | 2449 | 11 | 28 | 6 | 18 | 19 |
| mixed | 51 | 1713 | 37 | 51 | 49 | 54 | 66 |
| monte_carlo_pi | 167 | 7533 | 110 | 83 | 197 | 115 | 198 |
| n_body | 72 | 2517 | 23 | 21 | 26 | 37 | 38 |
| n_queens | 176 | 1821 | 95 | 109 | 223 | 113 | 152 |
| numerical_integration | 53 | 1325 | 29 | 37 | 40 | 46 | 95 |
| numeric_formatting | 69 | 138 | 110 | 82 | 401 | 482 | 307 |
| object_churn | 100 | 523 | 35 | 50 | 153 | 118 | 71 |
| object_creation | 26 | 230 | 24 | 24 | 26 | 124 | 22 |
| oop | 3 | 677 | 5 | 7 | 4 | 8 | 6 |
| parallel_map | 86 | 697 | 17 | 13 | 39 | 55 | 157 |
| pidigits | 96 | 5030 | 28 | 30 | 303 | 59 | 173 |
| pipeline_tasks | 65 | - | 93 | 53 | 97 | - | 144 |
| pi | 25 | 702 | 5 | 7 | 23 | 32 | 88 |
| pivot_crosstab | 83 | 442 | 46 | 43 | 39 | 58 | 213 |
| prime_sieve_atkin | 69 | 4676 | 35 | 49 | 70 | 85 | 159 |
| producer_consumer | 138 | 755 | 61 | 93 | 57 | 73 | 251 |
| property_access | 18 | 1470 | 19 | 28 | 6 | 12 | 13 |
| qsort | 89 | 1268 | 54 | 56 | 108 | 75 | 101 |
| radix_sort | 38 | 3006 | 23 | 23 | 28 | 52 | 60 |
| random_massivo | 150 | 26725 | 85 | 80 | 99 | 135 | 2595 |
| ray_tracer | 81 | 1304 | 10 | 10 | 51 | 34 | 43 |
| relatorio_agregacao | 73 | 432 | 20 | 25 | 44 | 51 | 133 |
| reverse_complement | 167 | 4523 | 36 | 72 | 128 | 183 | 2188 |
| sequential_scan | 213 | 1202 | 58 | 28 | 121 | 79 | 201 |
| set_operations | 142 | 11784 | 89 | 92 | 101 | 188 | 150 |
| shared_counter | 144 | - | 63 | 60 | 59 | 68 | 164 |
| short_lived_objects | 3 | 2025 | 30 | 40 | 25 | 20 | 23 |
| sieve | 50 | 2781 | 27 | 42 | 49 | 51 | 65 |
| spectral_norm | 137 | 6334 | 53 | 291 | 158 | 62 | 79 |
| string_builder | 68 | 222 | 58 | 95 | 111 | 64 | 310 |
| string_concatenation | 76 | 810 | 97 | 148 | 132 | 80 | 234 |
| strings | 278 | 2386 | 175 | 249 | 363 | 351 | 581 |
| substr_massivo | 71 | 884 | 20 | 50 | 49 | 80 | 93 |
| sudoku_solver | 114 | 1882 | 31 | 35 | 133 | 40 | 64 |
| tak | 53 | 843 | 25 | 26 | 38 | 23 | 53 |
| tasks | 294 | - | 432 | - | 130 | 141 | 168 |
| tokenize_split | 76 | 420 | 76 | 46 | 148 | 104 | 98 |
| towers_of_hanoi | 67 | 1320 | 9 | 13 | 37 | 19 | 40 |
| trie | 85 | 270 | 20 | 32 | 99 | 45 | 79 |
| upper_lower_alltrim | 84 | 461 | 69 | 51 | 134 | 225 | 156 |
| url_encode | 100 | 1191 | 51 | 96 | 125 | 98 | 175 |
| validacao_dados | 104 | 1050 | 45 | 65 | 122 | 138 | 252 |
| virtual_dispatch | 17 | 346 | 10 | 10 | 11 | 17 | 41 |
| whetstone | 113 | 1189 | 34 | 27 | 64 | 55 | 49 |
| word_count | 146 | 512 | 49 | 44 | 103 | 122 | 174 |
| work_stealing | 48 | - | 26 | - | 102 | 42 | 161 |
| xml_simples | 109 | 182 | 52 | 86 | 85 | 182 | 90 |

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
