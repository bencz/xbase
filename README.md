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
Harbour's, 0.70 times JavaScript's, 1.10 times C#'s, 1.12 times Java's, 1.91 times Rust's and 2.14 times C's.

| benchmark | xbase | Harbour | C | Rust | C# | Java | JavaScript |
|---|---:|---:|---:|---:|---:|---:|---:|
| ackermann | 163 | 1227 | 18 | 76 | 134 | 68 | 169 |
| aeval_heval | 98 | 1262 | 31 | 22 | 87 | 65 | 262 |
| array_append | 62 | 644 | 13 | 20 | 56 | 228 | 159 |
| array_growth | 63 | 633 | 19 | 28 | 87 | 149 | 323 |
| array_nested | 69 | 1417 | 25 | 39 | 44 | 50 | 71 |
| array_of_hashes | 114 | 287 | 50 | 149 | 200 | 168 | 89 |
| array_preallocate | 169 | 3484 | 34 | 63 | 92 | 155 | 102 |
| asort_codeblock | 67 | 353 | 16 | 10 | 49 | 67 | 45 |
| asort | 136 | 655 | 158 | 40 | 226 | 267 | 547 |
| async_generator | 245 | - | - | - | 139 | - | 239 |
| async_pi | 192 | 13059 | 178 | 181 | 181 | 239 | 199 |
| async | 102 | - | - | - | 156 | - | 115 |
| at_rat_strtran | 107 | 528 | 68 | 194 | 73 | 211 | 156 |
| base64 | 38 | 973 | 4 | 6 | 24 | 81 | 114 |
| bfs_dfs | 41 | 552 | 24 | 25 | 29 | 48 | 47 |
| binary_search | 171 | 2063 | 111 | 122 | 120 | 121 | 235 |
| binary_trees | 40 | 377 | 47 | 63 | 34 | 24 | 36 |
| bitlookup | 38 | 3784 | 45 | 35 | 195 | 30 | 44 |
| black_scholes | 63 | 672 | 24 | 17 | 24 | 34 | 40 |
| chameneos_redux | 193 | 314 | 153 | 148 | 88 | 206 | 417 |
| channels | 471 | - | 359 | 535 | 373 | 236 | 204 |
| closure_capture | 59 | 413 | 15 | 17 | 62 | 46 | 77 |
| codeblock_callback | 92 | 2146 | 25 | 24 | 34 | 40 | 116 |
| codeblock_eval | 11 | 1418 | 25 | 27 | 29 | 25 | 20 |
| counting_sort | 84 | 2103 | 58 | 55 | 55 | 84 | 130 |
| crc32 | 10 | 458 | 5 | 5 | 12 | 23 | 21 |
| crc_adler_fnv | 113 | 12264 | 85 | 80 | 108 | 158 | 320 |
| csv_parse | 150 | 1440 | 93 | 77 | 234 | 125 | 176 |
| date_time_ops | 99 | 225 | 126 | 104 | 149 | 475 | 515 |
| dgemm | 108 | 3044 | 11 | 9 | 29 | 38 | 48 |
| dhrystone | 53 | 1783 | 16 | 13 | 64 | 25 | 43 |
| dijkstra | 59 | 1035 | 34 | 33 | 44 | 64 | 62 |
| fannkuch_redux | 114 | 2958 | 45 | 57 | 56 | 73 | 70 |
| fasta | 226 | 2933 | 130 | 152 | 182 | 225 | 977 |
| fft | 100 | 4510 | 33 | 32 | 36 | 75 | 45 |
| fib | 91 | 2061 | 25 | 43 | 97 | 77 | 179 |
| float | 29 | 1146 | 29 | 29 | 31 | 31 | 36 |
| gaussian_elimination | 129 | 3236 | 20 | 37 | 29 | 60 | 311 |
| gc | 324 | 1255 | 341 | 458 | 3118 | 546 | 617 |
| generator | 1 | - | 5 | 4 | 9 | 17 | 61 |
| geracao_html | 89 | 115 | 64 | 48 | 118 | 141 | 133 |
| hash_chaves_longas | 66 | 3081 | 125 | 112 | 86 | 87 | 347 |
| hash_massivo | 151 | 15395 | 102 | 70 | 197 | 189 | 169 |
| hash_resize | 146 | 139780 | 193 | 133 | 136 | 109 | 151 |
| heap_sort | 110 | 2217 | 70 | 73 | 85 | 81 | 110 |
| higher_order_chain | 55 | - | 25 | 25 | 144 | 62 | 142 |
| indexacao_simulada | 163 | 665 | 80 | 140 | 132 | 167 | 169 |
| index | 149 | 528 | - | 239 | 1265 | 324 | 2748 |
| inheritance_depth | 25 | 3597 | 24 | 33 | 6 | 10 | 19 |
| ini_parse | 126 | 538 | 102 | 111 | 275 | 220 | 167 |
| jaro_winkler | 141 | 2264 | 55 | 49 | 139 | 91 | 152 |
| join_arrays | 78 | 464 | 57 | 29 | 98 | 83 | 253 |
| json_roundtrip | 126 | 488 | 82 | 107 | 205 | 137 | 174 |
| julia_set | 197 | 6696 | 192 | 194 | 188 | 189 | 195 |
| knapsack | 32 | 1175 | 8 | 18 | 18 | 21 | 22 |
| k_nucleotide | 155 | 2164 | 26 | 67 | 159 | 177 | 268 |
| levenshtein | 109 | 3242 | 20 | 23 | 86 | 48 | 170 |
| linked_list | 161 | fail | 70 | 89 | 186 | 97 | 124 |
| linpack | 129 | 2925 | 17 | 11 | 58 | 31 | 57 |
| log_processing | 113 | 354 | 59 | 67 | 166 | 86 | 193 |
| longest_common_subsequence | 146 | 3162 | 23 | 23 | 76 | 41 | 81 |
| long_short_mix | 269 | 583 | 60 | 98 | 367 | 165 | 217 |
| loops | 217 | 11536 | 165 | 69 | 166 | 203 | 8942 |
| lru_cache | 181 | 5692 | 80 | 70 | 102 | 100 | 263 |
| mandelbrot | 155 | 6240 | 153 | 151 | 151 | 153 | 154 |
| map_filter_reduce | 59 | 1238 | 23 | 14 | 52 | 67 | 109 |
| matmul | 39 | 1410 | 12 | 14 | 13 | 18 | 33 |
| md5_sha1 | 108 | 12604 | 54 | 39 | 65 | 124 | 194 |
| memory_footprint | 144 | - | - | 98 | 262 | 318 | 172 |
| merge_sort | 145 | 2404 | 60 | 64 | 176 | 106 | 137 |
| meteor_contest | 209 | 2685 | 61 | 75 | 222 | 108 | 181 |
| method_call_overhead | 26 | 2576 | 7 | 19 | 6 | 18 | 20 |
| mixed | 47 | 1786 | 39 | 50 | 48 | 56 | 71 |
| monte_carlo_pi | 177 | 7841 | 111 | 86 | 206 | 119 | 208 |
| n_body | 132 | 2610 | 23 | 22 | 27 | 39 | 39 |
| n_queens | 182 | 1883 | 97 | 113 | 225 | 117 | 158 |
| numerical_integration | 61 | 1390 | 29 | 38 | 39 | 47 | 97 |
| numeric_formatting | 73 | 145 | 115 | 85 | 409 | 506 | 315 |
| object_churn | 111 | 563 | 38 | 53 | 160 | 120 | 80 |
| object_creation | 27 | 239 | 22 | 23 | 27 | 128 | 22 |
| oop | 7 | 701 | 5 | 6 | 4 | 7 | 6 |
| parallel_map | 87 | 801 | 18 | 12 | 44 | 52 | 158 |
| pidigits | 92 | 5261 | 29 | 29 | 303 | 60 | 173 |
| pipeline_tasks | 61 | - | 92 | 54 | 107 | - | 151 |
| pi | 27 | 732 | 5 | 7 | 24 | 32 | 92 |
| pivot_crosstab | 86 | 458 | 48 | 44 | 41 | 60 | 226 |
| prime_sieve_atkin | 72 | 4898 | 35 | 50 | 72 | 88 | 173 |
| producer_consumer | 169 | 770 | 61 | 96 | 62 | 77 | 244 |
| property_access | 32 | 1516 | 18 | 28 | 6 | 13 | 13 |
| qsort | 104 | 1320 | 55 | 57 | 111 | 76 | 105 |
| radix_sort | 38 | 3156 | 24 | 22 | 29 | 57 | 62 |
| random_massivo | 156 | 27704 | 87 | 84 | 102 | 141 | 2697 |
| ray_tracer | 94 | 1354 | 10 | 9 | 53 | 34 | 43 |
| relatorio_agregacao | 77 | 449 | 20 | 26 | 46 | 52 | 139 |
| reverse_complement | 183 | 4763 | 39 | 74 | 130 | 193 | 2315 |
| sequential_scan | 204 | 1278 | 64 | 31 | 126 | 81 | 211 |
| set_operations | 158 | 12483 | 95 | 96 | 107 | 195 | 165 |
| shared_counter | 206 | - | 67 | 63 | 50 | 68 | 169 |
| short_lived_objects | 45 | 2124 | 31 | 36 | 26 | 20 | 23 |
| sieve | 52 | 2899 | 27 | 43 | 51 | 53 | 67 |
| spectral_norm | 149 | 6619 | 55 | 297 | 167 | 61 | 84 |
| string_builder | 74 | 234 | 61 | 99 | 119 | 67 | 324 |
| string_concatenation | 77 | 846 | 102 | 153 | 141 | 82 | 230 |
| strings | 289 | 2478 | 180 | 261 | 384 | 334 | 606 |
| substr_massivo | 74 | 924 | 21 | 51 | 52 | 83 | 97 |
| sudoku_solver | 123 | 1958 | 34 | 35 | 139 | 39 | 66 |
| tak | 55 | 877 | 25 | 25 | 38 | 24 | 54 |
| tasks | 286 | - | 435 | - | 136 | 150 | 182 |
| tokenize_split | 82 | 441 | 78 | 47 | 173 | 111 | 102 |
| towers_of_hanoi | 69 | 1392 | 9 | 13 | 37 | 20 | 41 |
| trie | 91 | 289 | 22 | 35 | 103 | 46 | 81 |
| upper_lower_alltrim | 85 | 481 | 72 | 53 | 140 | 235 | 162 |
| url_encode | 104 | 1238 | 52 | 98 | 129 | 99 | 181 |
| validacao_dados | 109 | 1099 | 47 | 67 | 129 | 141 | 256 |
| virtual_dispatch | 39 | 363 | 9 | 7 | 11 | 18 | 42 |
| whetstone | 118 | 1238 | 34 | 29 | 64 | 57 | 50 |
| word_count | 159 | 529 | 52 | 45 | 113 | 127 | 184 |
| work_stealing | 47 | - | 26 | - | 96 | 43 | 165 |
| xml_simples | 116 | 192 | 54 | 84 | 89 | 182 | 95 |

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
