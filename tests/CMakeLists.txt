# Run tests: tests/run/<name>.prg is compiled with xbc, linked against xbrt,
# executed, and its stdout compared with <name>.out. An optional <name>.rc
# holds the expected exit code (default 0), an optional <name>.args the
# command-line arguments, one per line, an optional <name>.in its standard
# input; with an optional (empty) <name>.open its standard input is a pipe
# that stays open, with nothing in it, for 3 seconds. The modules in an optional
# directory <name>.with/ are compiled in the same xbc run (one object); those
# in an optional directory <name>.d/ are compiled on their own with --no-entry
# and linked into the program, and those in <name>.rt/ likewise as modules of
# the runtime (--runtime). An optional <name>.c is compiled with the program's warnings and linked into it (C written
# against xbrt.h, as a driver).
# Every program is built twice, run.<name> as xbc builds by default (-O2) and run0.<name> with -O0 (no xIR passes):
# both must give the same output, so that no optimization changes what a program does. Each test runs in a directory
# of its own, work/<test>.<name> (programs write and list files: tests running at once never see each other's).
function(xb_add_run_test_variant name suffix test workdir)
  set(obj ${CMAKE_CURRENT_BINARY_DIR}/${name}${suffix}.o)
  file(GLOB with ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.with/*.prg)
  xb_compile_prg(${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.prg ${obj} ${with} ${ARGN})
  set(objs ${obj})
  file(GLOB modules ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.d/*.prg)
  foreach(module ${modules})
    get_filename_component(stem ${module} NAME_WE)
    set(mobj ${CMAKE_CURRENT_BINARY_DIR}/${name}${suffix}.d.${stem}.o)
    xb_compile_prg(${module} ${mobj} --no-entry ${ARGN})
    list(APPEND objs ${mobj})
  endforeach()
  file(GLOB modules ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.rt/*.prg)
  foreach(module ${modules})
    get_filename_component(stem ${module} NAME_WE)
    set(mobj ${CMAKE_CURRENT_BINARY_DIR}/${name}${suffix}.rt.${stem}.o)
    xb_compile_prg(${module} ${mobj} --runtime ${ARGN})
    list(APPEND objs ${mobj})
  endforeach()
  set(csource "")
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.c) # C the program links (a driver written in C)
    set(csource run/${name}.c)
  endif()
  add_executable(t${suffix}_${name} ${objs} ${csource})
  if(csource)
    xb_target_warnings(t${suffix}_${name})
  endif()
  set_target_properties(t${suffix}_${name} PROPERTIES LINKER_LANGUAGE C)
  xb_link_program(t${suffix}_${name})
  set(rc 0)
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.rc)
    file(READ ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.rc rc)
    string(STRIP "${rc}" rc)
  endif()
  set(args "")
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.args)
    file(STRINGS ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.args args)
  endif()
  file(MAKE_DIRECTORY ${workdir})
  add_test(NAME ${test}.${name}
    COMMAND ${CMAKE_COMMAND}
      "-DEXE=$<TARGET_FILE:t${suffix}_${name}>;${args}"
      -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.out
      -DEXPECTED_RC=${rc}
      -DEXPECTED_ERR=${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.err
      -DINPUT=${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.in
      -DOPEN_INPUT=${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.open
      -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
    WORKING_DIRECTORY ${workdir})
  # A test that commits much memory (a recursion to the end of the stack) runs alone, never beside another.
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/run/${name}.serial)
    set_tests_properties(${test}.${name} PROPERTIES RUN_SERIAL TRUE)
  endif()
endfunction()

function(xb_add_run_test name)
  xb_add_run_test_variant(${name} "" run ${CMAKE_CURRENT_BINARY_DIR}/work/run.${name})
  xb_add_run_test_variant(${name} _O0 run0 ${CMAKE_CURRENT_BINARY_DIR}/work/run0.${name} -O0)
endfunction()

file(GLOB XB_RUN_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/run ${CMAKE_CURRENT_SOURCE_DIR}/run/*.prg)
foreach(t ${XB_RUN_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  xb_add_run_test(${t})
endforeach()

# FFI tests (docs/ffi.md): each tests/ffi/<name>.prg calls the C functions of a test library (ffi/ffitest.c, built
# here), which it loads at run time (LIBRARY: the generated ffitest.ch makes FT_FROM the library's LIBRARY clause,
# FT_FILE its file) and links (FT_FROM nothing); each variant built as xbc builds by default and with -O0, all four
# giving <name>.out. ffitest.ch also names a second library (ffi/ffiother.c, FT_OTHER) and the files and names whose
# slots a name joined without lengths would mix up (FT_PIPED; FT_STEM and FT_TAIL, the library's file cut at its
# extension's dot).
add_library(xbffitest SHARED ffi/ffitest.c)
add_library(xbffiother SHARED ffi/ffiother.c)
foreach(library xbffitest xbffiother)
  xb_target_warnings(${library})
  target_compile_options(${library} PRIVATE ${XB_TARGET_C_FLAGS}) # the programs' target, as the runtime's
  target_link_options(${library} PRIVATE ${XB_TARGET_C_FLAGS})
  set_target_properties(${library} PROPERTIES C_VISIBILITY_PRESET hidden)
endforeach()
string(SUBSTRING "${CMAKE_SHARED_LIBRARY_SUFFIX}" 1 -1 ffi_extension)
find_package(Threads REQUIRED)
target_link_libraries(xbffitest PRIVATE Threads::Threads) # ft_fire_thread: a thread C starts
foreach(variant loaded linked)
  set(dir ${CMAKE_CURRENT_BINARY_DIR}/ffi/${variant})
  set(from "")
  if(variant STREQUAL "loaded")
    set(from FT_LIBRARY)
  endif()
  string(CONCAT header "#define FT_FILE \"$<TARGET_FILE:xbffitest>\"\n#define FT_LIBRARY LIBRARY FT_FILE\n"
             "#define FT_OTHER \"$<TARGET_FILE:xbffiother>\"\n"
             "#define FT_PIPED \"xb-no-such-library-anywhere|$<TARGET_FILE:xbffitest>\"\n"
             "#define FT_STEM \"$<TARGET_FILE_DIR:xbffitest>/$<TARGET_FILE_PREFIX:xbffitest>"
             "$<TARGET_FILE_BASE_NAME:xbffitest>\"\n#define FT_TAIL \"${ffi_extension}.ft_widen8\"\n")
  file(GENERATE OUTPUT ${dir}/ffitest.ch CONTENT "${header}#define FT_FROM ${from}\n")
  foreach(program calls structs byvalue callbacks)
    foreach(level "" O0)
      set(name ffi.${program}.${variant})
      set(options "")
      if(level)
        set(name ffi0.${program}.${variant})
        set(options -O0)
      endif()
      set(obj ${dir}/${program}${level}.o)
      xb_compile_prg(${CMAKE_CURRENT_SOURCE_DIR}/ffi/${program}.prg ${obj} -I${dir} ${options})
      file(GLOB modules ${CMAKE_CURRENT_SOURCE_DIR}/ffi/${program}.d/*.prg) # modules of its own, as for run tests
      foreach(module ${modules})
        get_filename_component(stem ${module} NAME_WE)
        xb_compile_prg(${module} ${dir}/${program}${level}.d.${stem}.o -I${dir} --no-entry ${options})
        list(APPEND obj ${dir}/${program}${level}.d.${stem}.o)
      endforeach()
      set(target t_${variant}${level}_ffi_${program})
      add_executable(${target} ${obj})
      set_target_properties(${target} PROPERTIES LINKER_LANGUAGE C)
      xb_link_program(${target})
      add_dependencies(${target} xbffitest xbffiother)
      if(variant STREQUAL "linked")
        target_link_libraries(${target} PRIVATE xbffitest)
      endif()
      file(MAKE_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/work/${name})
      add_test(NAME ${name}
        COMMAND ${CMAKE_COMMAND} -DEXE=$<TARGET_FILE:${target}>
                -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/ffi/${program}.out -DEXPECTED_RC=0
                -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
        WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/work/${name})
    endforeach()
  endforeach()
endforeach()

# The tests of the compiler alone (preprocessor, errors, warnings, xIR, AST) compile for xbc's default target without
# the build's default libraries, which are its own target's (another in a cross build): --no-default-libs.
# Preprocessor tests: `xbc -E tests/pp/<name>.prg` must produce <name>.ppo.
file(GLOB XB_PP_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/pp ${CMAKE_CURRENT_SOURCE_DIR}/pp/*.prg)
foreach(t ${XB_PP_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  add_test(NAME pp.${t}
    COMMAND ${CMAKE_COMMAND}
      "-DEXE=$<TARGET_FILE:xbc>;-E;--no-default-libs;${CMAKE_CURRENT_SOURCE_DIR}/pp/${t}.prg"
      -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/pp/${t}.ppo
      -DEXPECTED_RC=0
      -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake)
endforeach()

# The names the compiler defines from the target (tests/pp/target/defines.prg): expected in target/<triple>.ppo, or
# target/<name>.ppo for a run that also gives -D options.
# The build's default libraries are its own target's: none for another (--no-default-libs).
function(xb_add_target_pp_test name triple)
  set(cmd $<TARGET_FILE:xbc> -E --target=${triple} --no-default-libs ${ARGN}
          ${CMAKE_CURRENT_SOURCE_DIR}/pp/target/defines.prg)
  add_test(NAME pp.target_${name}
    COMMAND ${CMAKE_COMMAND}
      "-DEXE=${cmd}"
      -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/pp/target/${name}.ppo
      -DEXPECTED_RC=0
      -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake)
endfunction()
foreach(triple powerpc-linux-gnu s390x-ibm-linux-gnu x86_64-pc-windows-msvc aarch64-apple-darwin
               armv7-unknown-freebsd riscv64-unknown-linux-gnu)
  xb_add_target_pp_test(${triple} ${triple})
endforeach()
xb_add_target_pp_test(command_line i686-pc-linux-gnu -D__ARCH32BIT__=7 -D__XBASE_CPU__="x86")

# Compile-failure tests: compiling tests/fail/<name>.prg (with the modules of
# an optional directory <name>.with/, and the xbc options of an optional
# <name>.args, one per line) must fail with the message in <name>.err.
file(GLOB XB_FAIL_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/fail ${CMAKE_CURRENT_SOURCE_DIR}/fail/*.prg)
foreach(t ${XB_FAIL_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  file(GLOB with ${CMAKE_CURRENT_SOURCE_DIR}/fail/${t}.with/*.prg)
  set(options "")
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/fail/${t}.args)
    file(STRINGS ${CMAKE_CURRENT_SOURCE_DIR}/fail/${t}.args options)
  endif()
  set(cmd $<TARGET_FILE:xbc> -c --no-default-libs ${options} ${CMAKE_CURRENT_SOURCE_DIR}/fail/${t}.prg ${with}
      -o ${CMAKE_CURRENT_BINARY_DIR}/fail_${t}.o)
  add_test(NAME fail.${t}
    COMMAND ${CMAKE_COMMAND}
      "-DEXE=${cmd}"
      -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/fail/${t}.err
      -P ${CMAKE_CURRENT_SOURCE_DIR}/fail_test.cmake)
endforeach()

# Warning tests: compiling tests/warn/<name>.prg at -O2 must succeed with the warning in <name>.warn (none when it is
# empty).
file(GLOB XB_WARN_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/warn ${CMAKE_CURRENT_SOURCE_DIR}/warn/*.prg)
foreach(t ${XB_WARN_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  set(cmd $<TARGET_FILE:xbc> -c -O2 --no-default-libs ${CMAKE_CURRENT_SOURCE_DIR}/warn/${t}.prg
      -o ${CMAKE_CURRENT_BINARY_DIR}/warn_${t}.o)
  add_test(NAME warn.${t}
    COMMAND ${CMAKE_COMMAND}
      "-DEXE=${cmd}"
      -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/warn/${t}.warn
      -P ${CMAKE_CURRENT_SOURCE_DIR}/warn_test.cmake)
endforeach()

# -u<file> names a file relative to the current directory.
add_test(NAME pp.custom_std
  COMMAND ${CMAKE_COMMAND}
    "-DEXE=$<TARGET_FILE:xbc>;-umystd.ch;-E;--no-default-libs;use_custom_std.prg"
    -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/pp/custom_std/use_custom_std.ppo
    -DEXPECTED_RC=0
    -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/pp/custom_std)

# Several sources and a file pattern xbc expands itself (CTest passes `*` as
# it is): sorted, a file starting with a dot left out, b.prg compiled once.
add_test(NAME pp.sources_pattern
  COMMAND ${CMAKE_COMMAND}
    "-DEXE=$<TARGET_FILE:xbc>;-E;--no-default-libs;glob/b.prg;glob/*.prg"
    -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/pp/glob/expected.ppo
    -DEXPECTED_RC=0
    -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/pp)

# Code generation checks on cross targets: the IR xbc emits for <triple> must match a regular expression
# (xb_add_codegen_test), or must not (xb_add_codegen_absence_test; tests/codegen_test.cmake). The source is
# tests/run/funcs.prg, or the run test named by an optional fourth argument (a path from tests/ when it holds a /,
# without .prg).
function(xb_codegen_test name triple regex absent)
  set(source run/funcs)
  if(ARGC GREATER 4)
    set(source ${ARGV4})
    if(NOT source MATCHES "/")
      set(source run/${source})
    endif()
  endif()
  add_test(NAME codegen.${name}
    COMMAND ${CMAKE_COMMAND}
      -DXBC=$<TARGET_FILE:xbc>
      -DNAME=${name}
      -DSOURCE=${CMAKE_CURRENT_SOURCE_DIR}/${source}.prg
      -DTRIPLE=${triple}
      -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR}
      "-DREGEX=${regex}"
      -DABSENT=${absent}
      -P ${CMAKE_CURRENT_SOURCE_DIR}/codegen_test.cmake)
endfunction()
function(xb_add_codegen_test name triple regex)
  xb_codegen_test(${name} ${triple} "${regex}" OFF ${ARGN})
endfunction()
function(xb_add_codegen_absence_test name triple regex)
  xb_codegen_test(${name} ${triple} "${regex}" ON ${ARGN})
endfunction()

# 32-bit runtime arguments are extended as the target ABI requires.
xb_add_codegen_test(s390x_i32_zeroext s390x-linux-gnu "@xb_abi_check\\(i32 zeroext, i32 zeroext,")
xb_add_codegen_test(riscv64_i32_signext riscv64-linux-gnu "@xb_abi_check\\(i32 signext, i32 signext,")
xb_add_codegen_test(x86_64_i32_plain x86_64-linux-gnu "@xb_abi_check\\(i32, i32,")
# Accesses carry their memory class (TBAA): an element store, and the class's
# type node.
xb_add_codegen_test(tbaa_heap_items x86_64-linux-gnu "store [^\n]*!tbaa .*!\"heap item\"" aliasing)
# String literals carry the hash of their bytes, the same value on every
# target (the runtime computes it alike for other strings), in the header laid
# out for the target.
xb_add_codegen_test(x86_64_string_hash x86_64-linux-gnu "i32 239963683, i64 7, \\[8 x i8\\] c\"cliente" hashes)
# An interface's VAR and METHOD keep their AS types' forms in the class tables (tests/codegen/interface_types.prg).
xb_add_codegen_test(interface_var_type x86_64-linux-gnu "c\"CLASS ShadeDepthMarker\\\\00\"" codegen/interface_types)
xb_add_codegen_test(interface_method_type x86_64-linux-gnu "c\"CLASS ToneDepthMarker\\\\00\"" codegen/interface_types)
# C functions (tests/codegen/ffi_calls.prg): narrow integers extended as each target's convention asks (32-bit ones on
# PowerPC 64, not on x86-64), LONG 32 bits on Windows but Cygwin, STDCALL on 32-bit Windows with the decorated names
# a LIBRARY's function is looked for by.
xb_add_codegen_test(ffi_ppc64_signext powerpc64-unknown-linux-gnu "call i64 @Widen32\\(i32 signext" codegen/ffi_calls)
xb_add_codegen_test(ffi_x86_64_narrow x86_64-linux-gnu "call i32 @Narrow\\(i8 signext [^,]*, i16 zeroext"
                    codegen/ffi_calls)
xb_add_codegen_test(ffi_x86_64_i32 x86_64-linux-gnu "call i64 @Widen32\\(i32 %" codegen/ffi_calls)
xb_add_codegen_test(ffi_long_linux x86_64-linux-gnu "call i64 @Longs\\(i64 " codegen/ffi_calls)
xb_add_codegen_test(ffi_long_windows x86_64-pc-windows-msvc "call i32 @Longs\\(i32 " codegen/ffi_calls)
xb_add_codegen_test(ffi_long_cygwin x86_64-pc-cygwin "call i64 @Longs\\(i64 " codegen/ffi_calls)
xb_add_codegen_test(ffi_stdcall_i686 i686-pc-windows-gnu "call x86_stdcallcc i32 %c.address[.i]*\\(i32 "
                    codegen/ffi_calls)
xb_add_codegen_test(ffi_stdcall_names i686-pc-windows-gnu "c\"Std\\\\00Std@12\\\\00_Std@12\\\\00\\\\00\""
                    codegen/ffi_calls)
xb_add_codegen_test(ffi_stdcall_x86_64 x86_64-pc-windows-gnu "call i32 %c.address[.i]*\\(i32 " codegen/ffi_calls)
# Structures by value (tests/codegen/ffi_byvalue.prg), as clang lowers the same C declarations on each target:
# System V's eightbytes and memory, Windows' integers and copies, i686's stack, sret and x87 (a FLOAT alone, not
# MSVC's), AArch64's homogeneous aggregates (alignstack but on Apple's) and words (big-endian: a 64-bit word), PowerPC
# 64's ELFv1 (sret, integer words, a FLOAT alone in a floating-point register, 72 bytes whole) and ELFv2; the
# declaration of a function the linker resolves carries them (32-bit Windows decorates its STDCALL name from them).
foreach(check
    "x86_64-linux-gnu|call \\{ i64, i32 \\} @i3\\(i64 [^,]*, i32"
    "x86_64-linux-gnu|call void @l3\\(ptr [^,]*sret\\(\\{ i64, i64, i64 \\}\\) align 8[^,]*, ptr [^)]*byval"
    "x86_64-w64-windows-gnu|call i64 @f2\\(i64"
    "x86_64-w64-windows-gnu|call void @i3\\(ptr nonnull sret[^%]*%[^,]*, ptr nonnull %[^ ,)]*\\)"
    "i686-linux-gnu|call void @c4\\(ptr [^,]*sret\\(\\{ i8, i8, i8, i8 \\}\\)[^,]*, ptr [^)]*byval[^)]*\\) align 4"
    "i686-w64-windows-gnu|call i32 @c4\\(ptr [^)]*byval"
    "aarch64-linux-gnu|call \\{ float, float, float, float \\} @f4\\(\\[4 x float\\] alignstack\\(8\\)"
    "aarch64-linux-gnu|call i24 @b3\\(i64"
    "arm64-apple-macos|call \\{ double, double \\} @d2\\(\\[2 x double\\] %"
    "powerpc64-unknown-linux-gnu|call void @l3\\(ptr nonnull sret[^%]*%[^,]*, \\[3 x i64\\]"
    "powerpc64le-unknown-linux-gnu|call \\{ i64, i64 \\} @ld\\(\\[2 x i64\\]"
    "powerpc64le-unknown-linux-gnu|call \\[1 x double\\] @d1\\(double inreg"
    "powerpc64-unknown-linux-gnu|call void @f1\\(ptr nonnull sret[^%]*%[^,]*, float inreg"
    "powerpc64-unknown-linux-gnu|call void @big\\(ptr nonnull sret[^%]*%[^,]*, ptr nonnull byval"
    "i686-w64-windows-gnu|call float @f1\\(ptr [^)]*byval"
    "i686-pc-windows-msvc|call i64 @d1\\(ptr [^)]*byval"
    "i686-unknown-netbsd|call void @c4\\(ptr nonnull sret"
    "aarch64_be-linux-gnu|call i64 @c4\\(i64"
    "i686-w64-windows-gnu|call void @n4\\(ptr nonnull sret"
    "i686-w64-windows-gnu|declare x86_stdcallcc void @std3\\(ptr sret\\([^)]*\\) align 4, ptr byval\\(")
  string(REPLACE "|" ";" parts "${check}")
  list(GET parts 0 triple)
  list(GET parts 1 regex)
  string(MAKE_C_IDENTIFIER "${triple}" id)
  string(MD5 key "${regex}")
  string(SUBSTRING "${key}" 0 6 key)
  xb_add_codegen_test(ffi_byvalue_${id}_${key} ${triple} "${regex}" codegen/ffi_byvalue)
endforeach()
# Callbacks' trampolines (tests/codegen/ffi_callbacks.prg), the callee of the target's C convention as clang defines
# it: 8 and 16-bit arguments relied on as extended by the caller (not on AArch64 but Apple's, nor 64-bit Windows), the
# result extended always, 32-bit ones as the target says (PowerPC 64), STDCALL on 32-bit Windows, a slot each.
foreach(check
    "x86_64-linux-gnu|define internal signext i16 @xb.callback.NARROW[^(]*\\(i8 signext %[^,]*, i16 zeroext"
    "x86_64-linux-gnu|call void @xb_callback_invoke\\(ptr nonnull @xb.ctype[.0-9]*, i32 1,"
    "aarch64-linux-gnu|define internal signext i16 @xb.callback.NARROW[^(]*\\(i8 %"
    "arm64-apple-macos|define internal signext i16 @xb.callback.NARROW[^(]*\\(i8 signext"
    "x86_64-w64-windows-gnu|define internal signext i16 @xb.callback.NARROW[^(]*\\(i8 %"
    "i686-w64-windows-gnu|define internal x86_stdcallcc i32 @xb.callback.STD[^(]*\\(i32 %[^,]*, double"
    "powerpc64-unknown-linux-gnu|define internal signext i32 @xb.callback.STD[^(]*\\(i32 signext")
  string(REPLACE "|" ";" parts "${check}")
  list(GET parts 0 triple)
  list(GET parts 1 regex)
  string(MAKE_C_IDENTIFIER "${triple}" id)
  string(MD5 key "${regex}")
  string(SUBSTRING "${key}" 0 6 key)
  xb_add_codegen_test(ffi_callbacks_${id}_${key} ${triple} "${regex}" codegen/ffi_callbacks)
endforeach()
# Calls, function references and REQUESTs of an xbase library's functions reach its symbols, on a 32-bit and a
# big-endian target.
xb_add_codegen_test(library_call_i686 i686-pc-linux-gnu "call void @\"xbx_GREET\\$TWICE\"" codegen/library_call)
xb_add_codegen_test(library_call_ppc64 powerpc64-unknown-linux-gnu
                    "@xb.module.requests = private constant \\[1 x ptr\\] \\[ptr @\"xbx_GREET\\$DECORATE\"\\]"
                    codegen/library_call)
# A program that runs bodies of the runtime's carried sources requires the stamps of their texts, which only a runtime
# built from the same texts defines (a mismatch fails to link).
set(stamps "@xb.source.stamps = private constant \\[2 x ptr\\] ")
string(APPEND stamps "\\[ptr @\"xbl_ARRAYS\\$source\\$[0-9a-f]+\", ptr @\"xbl_COLLECTIONS\\$source\\$[0-9a-f]+\"\\]")
xb_add_codegen_test(carried_source_stamps powerpc64-unknown-linux-gnu "${stamps}" carried_methods)
xb_add_codegen_test(s390x_string_hash s390x-linux-gnu "i32 239963683, i64 7, \\[8 x i8\\] c\"cliente" hashes)
xb_add_codegen_test(ppc32_string_hash powerpc-linux-gnu "i32 239963683, i32 7, \\[8 x i8\\] c\"cliente" hashes)
# An item copy reads the value word by an unordered atomic load where 64 bits are a native integer (big-endian ppc64
# too) and by a plain one on 32-bit targets, where an atomic one calls the atomics library (on x86, whose items are
# 4-byte aligned, a call that locks a mutex).
xb_add_codegen_test(item_word_x86_64 x86_64-linux-gnu "= load atomic i64, ptr [^\n]* unordered, align 8")
xb_add_codegen_test(item_word_ppc64 powerpc64-unknown-linux-gnu "= load atomic i64, ptr [^\n]* unordered, align 8")
xb_add_codegen_absence_test(item_word_ppc32 powerpc-linux-gnu "load atomic (i64|double)")
xb_add_codegen_absence_test(item_word_i686 i686-pc-linux-gnu "load atomic (i64|double)")

# A loop without calls polls the pending requests on its back edge (an atomic load marked xb.poll; SUM's entry is the
# function of the symbol: its direct one, called by nothing else once MAIN inlines SUM, is inlined into it).
xb_add_codegen_test(loop_back_edge_poll x86_64-linux-gnu
  "@xbp_SUM\\(.*load atomic i32, ptr %[0-9a-z]+ monotonic[^\n]*!xb\\.poll" loop_poll)
# Every function tests its frame against the stack limit before its body.
xb_add_codegen_test(stack_limit_check x86_64-linux-gnu "@xbp_SUM\\(.*call void @xb_stack_overflow" loop_poll)
# Below it, xb_stack_deep first (a deep stack's mark), declared to touch the context alone (the body after it stays
# optimized as without it).
xb_add_codegen_test(stack_deep_mark x86_64-linux-gnu
  "memory\\(argmem: readwrite\\)\ndeclare i32 @xb_stack_deep\\(ptr, i64\\).*@xbp_SUM\\(.*call i32 @xb_stack_deep"
  loop_poll)
# A counted loop polls when it reaches a stop, in its exit test's branch; a loop whose end depends on its data counts
# its passes down between polls (LoopPolls).
xb_add_codegen_test(loop_strip_mined x86_64-linux-gnu "\npoll\\.reached[0-9]*:" loop_stops)
xb_add_codegen_test(loop_count_down x86_64-linux-gnu "%poll\\.left[0-9.a-z]* = phi i32" loop_stops)
# A loop's generic copy goes back on its back edge to a second fast copy of the loop, through a preheader of its own.
xb_add_codegen_test(loop_reenter x86_64-linux-gnu "\n[A-Za-z0-9._]*\\.reenter:" loop_reenter)
# A nest whose fast copy makes no call is split whole: its outer loop is entered again too (docs/compiler.md, object
# emission).
# The generic copy's back edge enters the loop again: through a preheader of its own, or an edge block LLVM made of it.
xb_add_codegen_test(loop_nest_split x86_64-linux-gnu
  "\n(for\\.test(\\.i)?\\.reenter|[A-Za-z0-9._]*\\.generic\\.for\\.test(\\.i)?\\.again[A-Za-z0-9._]*):" loop_nest_split)
# A fill loop with no call is vectorized after xbc's loop passes (the late vectorizer, Emit.cpp): its stores go
# several bytes at a time.
xb_add_codegen_test(array_fill_vectorized x86_64-linux-gnu "store <[0-9]+ x i8>" array_fill_loop)
# Every module's registration checks the runtime's layouts first (xb_abi_check), not only the program's entry.
xb_add_codegen_test(abi_check_module x86_64-linux-gnu
  "define internal void @xb\\.module\\.register\\(\\)[^\n]*\nentry:\n *(tail )?call void @xb_abi_check\\(" static_reads_merge)
# A number whose type is known only at run time is read as a double through a marker that the last step makes a test
# of its type (SpeculatedDoubles.h): no marker is left, and a product LLVM computed before the loop for both types
# takes the double's bits only when the item is a double (an integer's bits would be a subnormal).
xb_add_codegen_absence_test(double_marker_lowered x86_64-linux-gnu "xb\\.double\\.of" numbers_mixed_invariant)
xb_add_codegen_test(double_marker_select x86_64-linux-gnu
  "select i1 %[A-Za-z0-9._]+, double %[A-Za-z0-9._]+, double %[A-Za-z0-9._]+\n *%[A-Za-z0-9._]+ = fmul double"
  numbers_mixed_invariant)
# A loop that makes no call reads on entry the sharing state of a matrix it indexes by its counter.
xb_add_codegen_test(loop_entry_state x86_64-linux-gnu "\n[A-Za-z0-9._]*\\.states[0-9]*:" loop_nests)

# xIR tests: the xIR of tests/xir/<name>.prg (--dump-xir) must equal <name>.xir; types_<name> with the inferred types
# (--dump-xir-types).
file(GLOB XB_XIR_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/xir ${CMAKE_CURRENT_SOURCE_DIR}/xir/*.prg)
foreach(t ${XB_XIR_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  string(REGEX MATCH "^types_" types ${t})
  add_test(NAME xir.${t}
    COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DDUMP=xir -DTYPES=${types}
            -DSRC=${CMAKE_CURRENT_SOURCE_DIR}/xir/${t}.prg -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/xir/${t}.xir
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/xir_${t} -P ${CMAKE_CURRENT_SOURCE_DIR}/dump_test.cmake)
endforeach()

# Statistics tests: what --stats writes for tests/stats/<name>.prg; its xIR lines must equal <name>.stats
# (stats_test.cmake).
file(GLOB XB_STATS_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/stats ${CMAKE_CURRENT_SOURCE_DIR}/stats/*.prg)
foreach(t ${XB_STATS_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  add_test(NAME stats.${t}
    COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DSRC=${CMAKE_CURRENT_SOURCE_DIR}/stats/${t}.prg
            -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/stats/${t}.stats -DOUT=${CMAKE_CURRENT_BINARY_DIR}/stats_${t}
            -P ${CMAKE_CURRENT_SOURCE_DIR}/stats_test.cmake)
endforeach()

# AST tests: the syntax tree of tests/ast/<name>.prg after the AST passes (--dump-ast) must equal <name>.ast.
file(GLOB XB_AST_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/ast ${CMAKE_CURRENT_SOURCE_DIR}/ast/*.prg)
foreach(t ${XB_AST_TESTS})
  string(REGEX REPLACE "\\.prg$" "" t ${t})
  add_test(NAME ast.${t}
    COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DDUMP=ast -DSRC=${CMAKE_CURRENT_SOURCE_DIR}/ast/${t}.prg
            -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/ast/${t}.ast -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ast_${t}
            -P ${CMAKE_CURRENT_SOURCE_DIR}/dump_test.cmake)
endforeach()

# include/rtl.ch declares exactly the functions the runtime defines.
add_test(NAME runtime.declarations
  COMMAND ${CMAKE_COMMAND} -DRTL=${PROJECT_SOURCE_DIR}/include/rtl.ch -DRUNTIME_SRC=${PROJECT_SOURCE_DIR}/runtime/src
          -P ${CMAKE_CURRENT_SOURCE_DIR}/declarations_test.cmake)

# Platform tests: C programs that exercise the runtime's own services (threads, locks, atomics, waiting) directly,
# linked with the runtime (and with platform/<name>.prg, compiled with --no-entry, when the test calls xBase code);
# each one exits with 0 when every check passed, 77 when it has nothing to check on this system (skipped).
file(GLOB XB_PLATFORM_TESTS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/platform ${CMAKE_CURRENT_SOURCE_DIR}/platform/*.c)
foreach(t ${XB_PLATFORM_TESTS})
  get_filename_component(name ${t} NAME_WE)
  set(prg)
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/platform/${name}.prg) # xBase functions the test calls
    set(prg ${CMAKE_CURRENT_BINARY_DIR}/p_${name}.prg.o)
    xb_compile_prg(${CMAKE_CURRENT_SOURCE_DIR}/platform/${name}.prg ${prg} --no-entry)
  endif()
  add_executable(p_${name} platform/${t} ${prg})
  xb_target_warnings(p_${name})
  xb_exact_doubles(p_${name} ${XB_TARGET_X86_32}) # the runtime's inline arithmetic (xbmath.h) as the runtime has it
  if(MSVC)
    target_compile_options(p_${name} PRIVATE /volatile:ms)
  endif()
  target_include_directories(p_${name} PRIVATE ${PROJECT_SOURCE_DIR}/runtime/src ${PROJECT_SOURCE_DIR}/include)
  target_compile_definitions(p_${name} PRIVATE XB_TEST_RTL_CH="${PROJECT_SOURCE_DIR}/include/rtl.ch") # declarations.c
  xb_link_program(p_${name})
  add_test(NAME platform.${name} COMMAND p_${name})
  set_tests_properties(platform.${name} PROPERTIES SKIP_RETURN_CODE 77) # a check with nothing to check here
endforeach()

# The install (cmake --install into a folder of the build) and a program built from it alone (tests/package): the
# layout, and xbc finding the standard headers there by itself. A build for another target (XB_TARGET_C_FLAGS) builds
# the program for it too.
set(XB_PACKAGE ${CMAKE_CURRENT_BINARY_DIR}/package)
list(JOIN XB_TARGET_C_FLAGS " " XB_PACKAGE_C_FLAGS)
# The install and the program's build start from nothing: no file of an earlier layout is found.
add_test(NAME package.clean COMMAND ${CMAKE_COMMAND} -E rm -rf ${XB_PACKAGE}/root ${XB_PACKAGE}/build)
add_test(NAME package.install
  COMMAND ${CMAKE_COMMAND} --install ${PROJECT_BINARY_DIR} --prefix ${XB_PACKAGE}/root --config $<CONFIG>)
add_test(NAME package.program
  COMMAND ${CMAKE_CTEST_COMMAND} --build-and-test ${CMAKE_CURRENT_SOURCE_DIR}/package ${XB_PACKAGE}/build
          --build-generator ${CMAKE_GENERATOR} --build-makeprogram ${CMAKE_MAKE_PROGRAM} --build-config $<CONFIG>
          --build-options -DXBASE_ROOT=${XB_PACKAGE}/root -DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}
                          "-DCMAKE_C_FLAGS=${XB_PACKAGE_C_FLAGS}" -DXBC_TARGET=${XB_TARGET}
          --test-command ${CMAKE_CTEST_COMMAND} -C $<CONFIG> --output-on-failure)
set_tests_properties(package.clean PROPERTIES FIXTURES_SETUP package_clean)
set_tests_properties(package.install PROPERTIES FIXTURES_SETUP package FIXTURES_REQUIRED package_clean)
set_tests_properties(package.program PROPERTIES FIXTURES_REQUIRED package)

# Programs linked by xbc (docs/projects.md): not with the MSVC tools, whose link.exe only a developer prompt finds.
if(NOT MSVC)

# The libraries' own tests (libs/<library>/tests/<name>.prg, expecting <name>.out), as programs xbc compiles and links
# with their library (--lib) and the other libraries an optional <name>.libs names (one a line), at -O0 and -O2, run
# with the tests' folder as their argument (the files they read). Those of the sqlite library need the system's
# SQLite library (libsqlite3): without it they are left out. Those that use the tls library need OpenSSL's libssl as
# the FFI loads it (a find here could see one in a folder the system's loader does not search): a test that cannot
# load it says "TLS tests skipped" (tlstest.ch), and is counted skipped.
find_library(XB_SQLITE3_LIBRARY NAMES sqlite3)
file(GLOB XB_LIBRARY_TESTS ${PROJECT_SOURCE_DIR}/libs/*/tests/*.prg)
foreach(src ${XB_LIBRARY_TESTS})
  get_filename_component(name ${src} NAME_WE)
  get_filename_component(dir ${src} DIRECTORY)
  get_filename_component(library ${dir} DIRECTORY)
  get_filename_component(library ${library} NAME)
  set(uses ${library})
  if(EXISTS ${dir}/${name}.libs)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${dir}/${name}.libs)
    file(STRINGS ${dir}/${name}.libs more)
    list(APPEND uses ${more})
  endif()
  if("sqlite" IN_LIST uses AND NOT XB_SQLITE3_LIBRARY)
    continue()
  endif()
  set(libargs "")
  set(libtargets "")
  foreach(used ${uses})
    list(APPEND libargs --lib=${used})
    list(APPEND libtargets xblib_${used})
  endforeach()
  foreach(level 0 2)
    set(exe ${CMAKE_CURRENT_BINARY_DIR}/libs/${library}/${name}_O${level}${CMAKE_EXECUTABLE_SUFFIX})
    xb_build_project(OUTPUTS ${exe} DEPENDS ${libtargets}
                     ARGS ${src} ${libargs} -O${level} -o ${exe} COMMENT "xbc ${name}.prg")
    add_custom_target(t_lib_${library}_${name}_O${level} ALL DEPENDS ${exe})
    # Each level in a directory of its own: a test's files never meet the other level's.
    set(workdir ${CMAKE_CURRENT_BINARY_DIR}/libs/${library}/work${level}/${name})
    file(MAKE_DIRECTORY ${workdir})
    add_test(NAME lib${level}.${library}.${name}
      COMMAND ${CMAKE_COMMAND} "-DEXE=${exe};${dir}" -DEXPECTED=${dir}/${name}.out -DEXPECTED_RC=0
              -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
      WORKING_DIRECTORY ${workdir})
    if("tls" IN_LIST uses)
      set_tests_properties(lib${level}.${library}.${name} PROPERTIES SKIP_REGULAR_EXPRESSION "TLS tests skipped")
    endif()
  endforeach()
endforeach()

# Projects (tests/projects/<name>.xbprj, with the xbc options of an optional <name>.args, one a line, @TARGET@ standing
# for --target=XB_TARGET when the build names one): one with <name>.out is built and run (its output and exit code 0),
# with the test libraries greet (tests/projects/greet, which uses cli), other (which declares a function greet
# declares too), myvt (which uses gt and replaces its VT driver), shapes and report (which uses shapes) beside it,
# each built after the ones before it; one with <name>.err must fail to build with that message.
set(XB_TEST_PROJECTS ${CMAKE_CURRENT_BINARY_DIR}/projects)
set(XB_TEST_LIBRARIES "")
foreach(library greet other myvt shapes report)
  set(archive ${XB_TEST_PROJECTS}/${library}/${CMAKE_STATIC_LIBRARY_PREFIX}${library}${CMAKE_STATIC_LIBRARY_SUFFIX})
  xb_build_project(LIBRARY OUTPUTS ${archive} ${XB_TEST_PROJECTS}/${library}/${library}.xbm
                   DEPENDS xblib_cli xblib_gt ${XB_TEST_LIBRARIES}
                   ARGS ${CMAKE_CURRENT_SOURCE_DIR}/projects/${library}/${library}.xbprj -o ${archive}
                        -L${XB_TEST_PROJECTS}
                   COMMENT "xbc ${library}.xbprj")
  add_custom_target(t_project_${library} ALL DEPENDS ${archive})
  list(APPEND XB_TEST_LIBRARIES t_project_${library} ${archive})
endforeach()
file(GLOB XB_PROJECT_TESTS ${CMAKE_CURRENT_SOURCE_DIR}/projects/*.xbprj)
foreach(prj ${XB_PROJECT_TESTS})
  get_filename_component(name ${prj} NAME_WE)
  set(base ${CMAKE_CURRENT_SOURCE_DIR}/projects/${name})
  set(options "")
  if(EXISTS ${base}.args)
    file(STRINGS ${base}.args options)
  endif()
  # @TARGET@: the build's target, for a project that uses the libraries the build compiled for it.
  set(target "")
  if(XB_TARGET)
    set(target --target=${XB_TARGET})
  endif()
  list(TRANSFORM options REPLACE "^@TARGET@$" "${target}")
  list(REMOVE_ITEM options "")
  if(EXISTS ${base}.out)
    set(exe ${XB_TEST_PROJECTS}/${name}${CMAKE_EXECUTABLE_SUFFIX})
    xb_build_project(OUTPUTS ${exe} DEPENDS ${XB_TEST_LIBRARIES}
                     ARGS ${prj} --out-dir=${XB_TEST_PROJECTS} -L${XB_TEST_PROJECTS} ${options}
                     COMMENT "xbc ${name}.xbprj")
    add_custom_target(t_project_${name} ALL DEPENDS ${exe})
    add_test(NAME project.${name}
      COMMAND ${CMAKE_COMMAND} -DEXE=${exe} -DEXPECTED=${base}.out -DEXPECTED_RC=0
              -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake)
  else()
    set(cmd $<TARGET_FILE:xbc> ${prj} --out-dir=${XB_TEST_PROJECTS}/fail -L${XB_TEST_PROJECTS}
        -L${PROJECT_BINARY_DIR}/libs ${options})
    add_test(NAME project.${name}
      COMMAND ${CMAKE_COMMAND} "-DEXE=${cmd}"
        -DEXPECTED=${base}.err -P ${CMAKE_CURRENT_SOURCE_DIR}/fail_test.cmake)
  endif()
endforeach()
# The dependency file of a program with libraries names, besides its sources, its project file, the libraries'
# module files and archives and the runtime's, so that a build system rebuilds it when one changes.
set(names uses_greet.prg uses_greet.xbprj greet.xbm ${CMAKE_STATIC_LIBRARY_PREFIX}greet${CMAKE_STATIC_LIBRARY_SUFFIX}
          cli.xbm ${XB_RUNTIME_MODULE}.xbm $<TARGET_FILE_NAME:xbrt>)
add_test(NAME project.depfile
  COMMAND ${CMAKE_COMMAND} -DFILE=${XB_TEST_PROJECTS}/uses_greet${CMAKE_EXECUTABLE_SUFFIX}.d "-DNAMES=${names}"
          -P ${CMAKE_CURRENT_SOURCE_DIR}/depfile_test.cmake)
# A project's settings for another platform's target (--target, preprocessing only; the build's default libraries
# are its own target's: none).
add_test(NAME project.qualified_windows
  COMMAND ${CMAKE_COMMAND}
    "-DEXE=$<TARGET_FILE:xbc>;${CMAKE_CURRENT_SOURCE_DIR}/projects/qualified.xbprj;--target=x86_64-pc-windows-msvc;-E;\
--no-default-libs"
    "-DEXPECTED=QOut( \"windows\" == \"windows\" )" -P ${CMAKE_CURRENT_SOURCE_DIR}/contains_test.cmake)
# A project's settings for architectures, alone and with a platform (tests/projects/arch), for several targets: the
# words of the defines that apply, in the program's order.
foreach(pair "x86_64-pc-linux-gnu|x86_64" "i686-pc-windows-gnu|x86" "aarch64-unknown-linux-gnu|aarch64,linux.aarch64"
             "aarch64-pc-windows-msvc|aarch64,windows.arm64" "powerpc64-unknown-linux-gnu|powerpc64")
  string(REPLACE "|" ";" pair "${pair}")
  list(GET pair 0 target)
  list(GET pair 1 applied)
  string(REPLACE "," ";" applied "${applied}")
  set(line "QOut( \"applied: \"")
  foreach(word x86_64 x86 aarch64 linux.aarch64 windows.arm64 powerpc64)
    if(word IN_LIST applied)
      string(APPEND line " + \"${word} \"")
    else()
      string(APPEND line " + \"\"")
    endif()
  endforeach()
  string(APPEND line " + \".\" )")
  add_test(NAME project.arch.${target}
    COMMAND ${CMAKE_COMMAND}
      "-DEXE=$<TARGET_FILE:xbc>;${CMAKE_CURRENT_SOURCE_DIR}/projects/arch/arch.xbprj;--target=${target};-E;\
--no-default-libs"
      "-DEXPECTED=${line}" -P ${CMAKE_CURRENT_SOURCE_DIR}/contains_test.cmake)
endforeach()
# Optimizing across libraries: bodies of a library run in place in another library and in a program
# (cross_library_test.cmake).
add_test(NAME project.cross_library
  COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DTARGET=${XB_TARGET}
          -DPROJECTS=${CMAKE_CURRENT_SOURCE_DIR}/projects
          -DLIBDIR=${XB_TEST_PROJECTS} -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/projects/uses_two_libraries.out
          -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR} -P ${CMAKE_CURRENT_SOURCE_DIR}/cross_library_test.cmake)
# A library built for two targets into one folder, and the build of the program's target taken
# (library_targets_test.cmake).
add_test(NAME project.library_targets
  COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DTARGET=${XB_TARGET} -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR}
          -P ${CMAKE_CURRENT_SOURCE_DIR}/library_targets_test.cmake)
# The libraries' modules registered before the program's (library_order_test.cmake).
add_test(NAME project.library_order
  COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DAR=${CMAKE_AR}
          "-DLIBDIRS=${XB_TEST_PROJECTS};${PROJECT_BINARY_DIR}/libs"
          -DSOURCE=${CMAKE_CURRENT_SOURCE_DIR}/projects/uses_greet.prg
          -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/projects/uses_greet.out -DTARGET=${XB_TARGET}
          -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR} -P ${CMAKE_CURRENT_SOURCE_DIR}/library_order_test.cmake)
# What xbc writes by default: the program, with -c the object (driver_output_test.cmake).
add_test(NAME project.driver_output
  COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DTARGET=${XB_TARGET} -DSUFFIX=${CMAKE_EXECUTABLE_SUFFIX}
          -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR} -P ${CMAKE_CURRENT_SOURCE_DIR}/driver_output_test.cmake)
# A program's object for another target than the build's: the default library (gt) must be found for that target,
# and is not (the build's is its own target's): an error naming it, not an object without it.
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/default_libs_target.prg "PROCEDURE Main()\nRETURN\n")
set(cmd $<TARGET_FILE:xbc> -c --target=s390x-ibm-linux-gnu ${CMAKE_CURRENT_BINARY_DIR}/default_libs_target.prg
        -o ${CMAKE_CURRENT_BINARY_DIR}/default_libs_target.o)
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/default_libs_target.err "the library GT is compiled for")
add_test(NAME project.default_libs_target
  COMMAND ${CMAKE_COMMAND} "-DEXE=${cmd}" -DEXPECTED=${CMAKE_CURRENT_BINARY_DIR}/default_libs_target.err
          -P ${CMAKE_CURRENT_SOURCE_DIR}/fail_test.cmake)
# A runtime module file naming its linker by a relative path (relative_linker_test.cmake; the linker a shell script).
if(NOT WIN32)
  add_test(NAME project.relative_linker
    COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DRUNTIME=$<TARGET_FILE_DIR:xbrt>/${XB_RUNTIME_MODULE}.xbm
            -DTARGET=${XB_TARGET} -DSUFFIX=${CMAKE_EXECUTABLE_SUFFIX} -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR}
            -P ${CMAKE_CURRENT_SOURCE_DIR}/relative_linker_test.cmake)
endif()
# A library's stamp (library_stamp_test.cmake).
add_test(NAME project.library_stamp
  COMMAND ${CMAKE_COMMAND} -DXBC=$<TARGET_FILE:xbc> -DTARGET=${XB_TARGET} -DWORKDIR=${CMAKE_CURRENT_BINARY_DIR}
          -P ${CMAKE_CURRENT_SOURCE_DIR}/library_stamp_test.cmake)

# The samples (samples/<sample>/<sample>.xbprj), built by xbc from their project files. Each tests/samples/<case>.out
# runs the sample its name starts with (<sample>.out, <sample>.<case>.out) in a folder of its own that holds a copy of
# the sample's sources and texts (made anew for each run: what the sample writes stays there), with the arguments of
# <case>.args (one a line), the standard input of <case>.in, and the exit code of <case>.rc (else 0).
# A sample with an assets/ folder (its pictures and data) is built into a folder of its own, beside a copy of them,
# where it finds them when run from anywhere. A folder without its project file (a sample being written) is skipped.
file(GLOB XB_SAMPLES LIST_DIRECTORIES true ${PROJECT_SOURCE_DIR}/samples/*)
foreach(dir ${XB_SAMPLES})
  get_filename_component(sample ${dir} NAME)
  if(NOT EXISTS ${dir}/${sample}.xbprj)
    continue()
  endif()
  set(outdir ${CMAKE_CURRENT_BINARY_DIR}/samples)
  set(copied "")
  if(IS_DIRECTORY ${dir}/assets)
    set(outdir ${CMAKE_CURRENT_BINARY_DIR}/samples/${sample})
    file(GLOB_RECURSE assets RELATIVE ${dir}/assets ${dir}/assets/*)
    foreach(asset ${assets})
      add_custom_command(OUTPUT ${outdir}/assets/${asset}
                         COMMAND ${CMAKE_COMMAND} -E copy ${dir}/assets/${asset} ${outdir}/assets/${asset}
                         DEPENDS ${dir}/assets/${asset})
      list(APPEND copied ${outdir}/assets/${asset})
    endforeach()
  endif()
  # The libraries of its project file's libs lines (qualified ones too), built first.
  file(STRINGS ${dir}/${sample}.xbprj lines REGEX "^[ \t]*[Ll][Ii][Bb][Ss](\\.[^ \t=]*)?[ \t]*=")
  set(uses "")
  foreach(line ${lines})
    string(REGEX REPLACE "^[ \t]*[Ll][Ii][Bb][Ss](\\.[^ \t=]*)?[ \t]*=[ \t]*" "" line "${line}")
    string(REGEX REPLACE "[ \t]+" ";" line "${line}")
    foreach(library ${line})
      list(APPEND uses xblib_${library})
    endforeach()
  endforeach()
  set(exe ${outdir}/${sample}${CMAKE_EXECUTABLE_SUFFIX})
  xb_build_project(OUTPUTS ${exe} DEPENDS ${uses}
                   ARGS ${dir}/${sample}.xbprj --out-dir=${outdir}
                   COMMENT "xbc ${sample}.xbprj")
  add_custom_target(t_sample_${sample} ALL DEPENDS ${exe} ${copied})
endforeach()
file(GLOB XB_SAMPLE_CASES ${CMAKE_CURRENT_SOURCE_DIR}/samples/*.out)
foreach(out ${XB_SAMPLE_CASES})
  get_filename_component(sample ${out} NAME_WE)
  get_filename_component(case ${out} NAME)
  string(REGEX REPLACE "\\.out$" "" case ${case})
  set(args "")
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.args)
    file(STRINGS ${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.args args)
  endif()
  set(rc 0)
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.rc)
    file(READ ${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.rc rc)
    string(STRIP "${rc}" rc)
  endif()
  set(workdir ${CMAKE_CURRENT_BINARY_DIR}/work/sample.${case})
  file(MAKE_DIRECTORY ${workdir})
  add_test(NAME sample.${case}
    COMMAND ${CMAKE_COMMAND} "-DEXE=${CMAKE_CURRENT_BINARY_DIR}/samples/${sample}${CMAKE_EXECUTABLE_SUFFIX};${args}"
            -DEXPECTED=${out} -DEXPECTED_RC=${rc} -DEXPECTED_ERR=${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.err
            -DINPUT=${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.in -DCOPY_FROM=${PROJECT_SOURCE_DIR}/samples/${sample}
            -DVARY=${CMAKE_CURRENT_SOURCE_DIR}/samples/${case}.vary -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
    WORKING_DIRECTORY ${workdir})
endforeach()

# Terminal tests (docs/testing.md#terminal-tests), on POSIX systems (the VT driver's): xbpty runs a program in a
# pseudo-terminal, following tests/pty/<name>.script, and its output is compared with <name>.out. The program is
# tests/pty/<name>.prg, or the sample <name> (in a folder of its own that holds a copy of the sample's sources).
if(UNIX)
  add_executable(xbpty pty/harness.c)
  xb_target_warnings(xbpty)
  file(GLOB XB_PTY_TESTS ${CMAKE_CURRENT_SOURCE_DIR}/pty/*.script)
  foreach(script ${XB_PTY_TESTS})
    get_filename_component(name ${script} NAME_WE)
    set(copy "")
    if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/pty/${name}.prg)
      set(obj ${CMAKE_CURRENT_BINARY_DIR}/pty_${name}.o)
      xb_compile_prg(${CMAKE_CURRENT_SOURCE_DIR}/pty/${name}.prg ${obj})
      add_executable(pty_${name} ${obj})
      set_target_properties(pty_${name} PROPERTIES LINKER_LANGUAGE C)
      xb_link_program(pty_${name})
      set(exe $<TARGET_FILE:pty_${name}>)
    else()
      set(exe ${CMAKE_CURRENT_BINARY_DIR}/samples/${name}${CMAKE_EXECUTABLE_SUFFIX})
      set(copy -DCOPY_FROM=${PROJECT_SOURCE_DIR}/samples/${name})
    endif()
    set(workdir ${CMAKE_CURRENT_BINARY_DIR}/work/pty.${name})
    file(MAKE_DIRECTORY ${workdir})
    add_test(NAME pty.${name}
      COMMAND ${CMAKE_COMMAND} "-DEXE=$<TARGET_FILE:xbpty>;${script};${exe}"
              -DEXPECTED=${CMAKE_CURRENT_SOURCE_DIR}/pty/${name}.out -DEXPECTED_RC=0 ${copy}
              -P ${CMAKE_CURRENT_SOURCE_DIR}/run_test.cmake
      WORKING_DIRECTORY ${workdir})
  endforeach()
endif()

endif()

# A test that hangs or loops must fail quickly instead of exhausting the machine.
get_property(XB_ALL_TESTS DIRECTORY PROPERTY TESTS)
set_tests_properties(${XB_ALL_TESTS} PROPERTIES TIMEOUT 30)
set_tests_properties(package.program PROPERTIES TIMEOUT 300)
