add_library(xbrt STATIC
  src/core/codepage.c
  src/core/codepage_data.c
  src/core/width_data.c
  src/core/control.c
  src/core/ctx.c
  src/core/display.c
  src/core/error.c
  src/core/file.c
  src/core/language.c
  src/core/firstthread.c
  src/core/main.c
  src/core/memvar.c
  src/core/shared.c
  src/core/module.c
  src/core/names.c
  src/core/symbols.c
  src/core/numfmt.c
  src/core/trig.c
  src/core/ops.c
  src/core/set.c
  src/core/sched.c
  src/core/shared_file.c
  src/core/registry.c
  src/core/sync.c
  src/core/text.c
  src/platform/blocking.c
  src/platform/netaddr.c
  src/platform/random.c
  src/gc/gc.c
  src/io/io.c
  src/types/array.c
  src/types/block.c
  src/types/class.c
  src/types/members.c
  src/types/generator.c
  src/types/date.c
  src/types/hash.c
  src/types/object.c
  src/types/ref.c
  src/types/string.c
  src/rdd/area.c
  src/rdd/dbcmd.c
  src/rdd/dbf.c
  src/rdd/cdx.c
  src/rdd/dbt.c
  src/rdd/dbt4.c
  src/rdd/fpt.c
  src/rdd/smt.c
  src/rdd/ifile.c
  src/rdd/locks.c
  src/rdd/index.c
  src/rdd/mdx.c
  src/rdd/flex.c
  src/rdd/hsx.c
  src/rdd/blob.c
  src/rdd/info.c
  src/rdd/ndx.c
  src/rdd/ntx.c
  src/rdd/nsx.c
  src/rdd/objdriver.c
  src/rdd/objindex.c
  src/rdd/ordcmd.c
  src/rdd/relation.c
  src/rdd/sixcodec.c
  src/rdd/sixorders.c
  src/rdd/sixtables.c
  src/rdd/tablefiles.c
  src/rdd/text.c
  src/rdd/transfer.c
  src/rdd/order.c
  src/rdd/pages.c
  src/rdd/query.c
  src/rdd/field.c
  src/term/color.c
  src/term/console.c
  src/term/decode.c
  src/term/drivers.c
  src/term/keys.c
  src/term/lines.c
  src/term/mouse.c
  src/term/objdriver.c
  src/term/screen.c
  src/rtl/agen.c
  src/rtl/arrays.c
  src/rtl/blocktree.c
  src/rtl/channels.c
  src/rtl/sockets.c
  src/rtl/callback.c
  src/rtl/cstruct.c
  src/rtl/ffi.c
  src/rtl/waiters.c
  src/rtl/collections.c
  src/rtl/console.c
  src/rtl/dates.c
  src/rtl/files.c
  src/rtl/hashes.c
  src/rtl/json.c
  src/rtl/keyboard.c
  src/rtl/mouse.c
  src/rtl/lang.c
  src/rtl/memfile.c
  src/rtl/memoline.c
  src/rtl/numbers.c
  src/rtl/objects.c
  src/rtl/rows.c
  src/rtl/strings.c
  src/rtl/tasks.c
  src/rtl/threads.c
  src/rtl/screen.c
  src/rtl/terminal.c
  src/rtl/transform.c
  src/rtl/values.c
  src/macro/compile.c
  src/macro/lex.c
  src/macro/run.c
)

include(CheckCSourceCompiles)
include(CMakePushCheckState)

# The system libraries the runtime needs, and so every program: names, or the linker's arguments (the runtime's module
# file, below, gives them to xbc's link step).
if(WIN32)
  target_sources(xbrt PRIVATE src/platform/win32/platform.c src/platform/win32/net.c
                              src/platform/win32/poller.c)
  set(XB_RUNTIME_SYSTEM_LIBS shell32 synchronization ws2_32) # CommandLineToArgvW; WaitOnAddress; Winsock
else()
  target_sources(xbrt PRIVATE src/platform/posix/platform.c src/platform/posix/net.c
                              src/platform/posix/poller.c)
  find_package(Threads REQUIRED)
  set(XB_RUNTIME_SYSTEM_LIBS m ${CMAKE_THREAD_LIBS_INIT} ${CMAKE_DL_LIBS}) # libm; threads; dlopen (the FFI)
  # Atomic operations of every size the runtime uses (platform/atomic.h); a target without native ones for some size
  # (older ARM, some 32-bit systems) gets them from libatomic.
  cmake_push_check_state()
  list(JOIN XB_TARGET_C_FLAGS " " CMAKE_REQUIRED_FLAGS) # a command line: the flags apart
  check_c_source_compiles("
    #include <stddef.h>
    #include <stdint.h>
    uint8_t b; uint32_t w; size_t s; void *p; _Alignas(8) uint64_t d;
    int main(void) {
      void *e = 0;
      return (int)(__atomic_fetch_or(&b, 1, __ATOMIC_ACQ_REL) + __atomic_fetch_add(&w, 1, __ATOMIC_ACQ_REL) +
                   __atomic_fetch_add(&s, 1, __ATOMIC_ACQ_REL) + (int)__atomic_fetch_add(&d, 1, __ATOMIC_ACQ_REL) +
                   __atomic_compare_exchange_n(&p, &e, &p, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE));
    }" XB_ATOMICS_NATIVE)
  cmake_pop_check_state()
  if(NOT XB_ATOMICS_NATIVE)
    list(APPEND XB_RUNTIME_SYSTEM_LIBS atomic)
  endif()
endif()
target_link_libraries(xbrt PUBLIC ${XB_RUNTIME_SYSTEM_LIBS})

# The runtime's functions written in xBase, compiled by the xbc of this build as modules of the runtime
# (xbc --runtime) for XB_TARGET (top-level CMakeLists.txt).
set(XB_RUNTIME_PRG src/rtl/achoice.prg src/rtl/alert.prg src/rtl/arrays.prg src/rtl/browse.prg src/rtl/collections.prg
    src/rtl/console.prg src/rtl/controls.prg src/rtl/database.prg src/rtl/dates.prg src/rtl/errorsys.prg
    src/rtl/expressions.prg src/rtl/files.prg src/rtl/get.prg src/rtl/getsys.prg src/rtl/internals.prg
    src/rtl/jsonserializer.prg src/rtl/keyboard.prg src/rtl/languages.prg src/rtl/memoedit.prg src/rtl/menu.prg
    src/rtl/menubar.prg src/rtl/queries.prg src/rtl/screen.prg src/rtl/socket.prg src/rtl/tbrowse.prg
    src/rtl/terminal.prg src/rtl/time.prg
    src/rdd/drivers.prg src/rdd/forms.prg src/rdd/list.prg src/rdd/queryarea.prg src/rdd/six.prg
    src/rdd/sixorders.prg src/rdd/tables.prg src/rdd/transfer.prg)
foreach(prg ${XB_RUNTIME_PRG})
  get_filename_component(stem ${prg} NAME_WE)
  set(obj ${CMAKE_CURRENT_BINARY_DIR}/${stem}_prg.o)
  xb_compile_prg(${CMAKE_CURRENT_SOURCE_DIR}/${prg} ${obj} --runtime)
  target_sources(xbrt PRIVATE ${obj})
endforeach()

# The runtime's functions by name (runtime/symbols.cmake), from include/rtl.ch.
set(XB_RUNTIME_SYMBOLS ${CMAKE_CURRENT_BINARY_DIR}/rtl_symbols.c)
add_custom_command(OUTPUT ${XB_RUNTIME_SYMBOLS}
  COMMAND ${CMAKE_COMMAND} -DRTL=${PROJECT_SOURCE_DIR}/include/rtl.ch -DOUT=${XB_RUNTIME_SYMBOLS}
          -P ${CMAKE_CURRENT_SOURCE_DIR}/symbols.cmake
  DEPENDS ${PROJECT_SOURCE_DIR}/include/rtl.ch ${CMAKE_CURRENT_SOURCE_DIR}/symbols.cmake
          ${CMAKE_CURRENT_SOURCE_DIR}/rtl_declarations.cmake
  COMMENT "runtime symbol table")
target_sources(xbrt PRIVATE ${XB_RUNTIME_SYMBOLS})

target_include_directories(xbrt PUBLIC include PRIVATE src)
# The target's flags (top-level CMakeLists.txt), for the runtime and every program linked with it.
target_compile_options(xbrt PUBLIC ${XB_TARGET_C_FLAGS})
target_link_options(xbrt PUBLIC ${XB_TARGET_C_FLAGS})
# set.ch is shared with xBase code, so setting numbers are defined once.
target_include_directories(xbrt PRIVATE ${PROJECT_SOURCE_DIR}/include)
xb_target_warnings(xbrt)
xb_exact_doubles(xbrt ${XB_TARGET_X86_32})

# The math entries in two forms (core/numeric.h) where the target is x86 and the C compiler makes code for the fused
# multiply-add (-mfma) and can ask the processor for it at run time (__builtin_cpu_supports): core/trig.c again, with
# -mfma, as name_fma beside the runtime's name_plain; the processor chooses when a program runs. Elsewhere (MSVC, other
# processors, which either have it in their baseline or not) there is one form.
cmake_push_check_state()
list(JOIN XB_TARGET_C_FLAGS " " CMAKE_REQUIRED_FLAGS)
string(APPEND CMAKE_REQUIRED_FLAGS " -mfma")
check_c_source_compiles("
  #if !defined(__x86_64__) && !defined(__i386__)
  #error not x86
  #endif
  int main(void) { return __builtin_cpu_supports(\"avx\") && __builtin_cpu_supports(\"fma\"); }" XB_MATH_DISPATCH)
cmake_pop_check_state()
if(XB_MATH_DISPATCH)
  add_library(xbrt_math_fma OBJECT src/core/trig.c)
  target_compile_definitions(xbrt_math_fma PRIVATE XB_MATH_DISPATCH=1 XB_MATH_FMA_FORM)
  target_compile_options(xbrt_math_fma PRIVATE ${XB_TARGET_C_FLAGS} -mfma)
  target_include_directories(xbrt_math_fma PRIVATE include src ${PROJECT_SOURCE_DIR}/include)
  xb_target_warnings(xbrt_math_fma)
  xb_exact_doubles(xbrt_math_fma ${XB_TARGET_X86_32})
  target_compile_definitions(xbrt PUBLIC XB_MATH_DISPATCH=1)
  target_sources(xbrt PRIVATE $<TARGET_OBJECTS:xbrt_math_fma>)
endif()
# Volatile loads acquire and volatile stores release on every architecture (platform/atomic.h).
if(MSVC)
  target_compile_options(xbrt PRIVATE /volatile:ms)
endif()

# The runtime's module file (docs/projects.md), which xbc's link step reads: the archive, the system libraries, the
# linker and its flags. The build tree's beside the archive, with the C compiler that built the runtime and the flags
# it links programs with (the target's, the toolchain's own: a sanitizer, a sysroot); the installed one in the modules'
# folder, with the compiler's name (found where the program is built), or its path in the toolchain installed with the
# runtime (XB_BUNDLE_TOOLCHAIN), and the target's flags only.
foreach(define XB_ABI_VERSION XB_MODULE_FILE_FORMAT)
  file(STRINGS include/xbrt.h line REGEX "^#define ${define} [0-9]+u?$")
  string(REGEX MATCH "[0-9]+" ${define} "${line}")
endforeach()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS include/xbrt.h)
string(TOUPPER ${XB_RUNTIME_MODULE} XB_RUNTIME_LIBRARY)
set(XB_INSTALLED_FLAGS ${XB_TARGET_C_FLAGS})
if(MSVC)
  if(XB_BUNDLE_TOOLCHAIN)
    message(FATAL_ERROR "XB_BUNDLE_TOOLCHAIN installs a GNU-style toolchain (a C compiler driver), not the MSVC tools")
  endif()
  set(XB_LINK_STYLE msvc)
  set(XB_LINKER link)
  set(XB_INSTALLED_LINKER link)
  set(XB_BUILD_FLAGS)
else()
  set(XB_LINK_STYLE gnu)
  set(XB_LINKER ${CMAKE_C_COMPILER})
  get_filename_component(XB_INSTALLED_LINKER ${CMAKE_C_COMPILER} NAME)
  if(XB_BUNDLE_TOOLCHAIN)
    cmake_path(IS_PREFIX XB_BUNDLE_TOOLCHAIN "${CMAKE_C_COMPILER}" NORMALIZE holds)
    if(NOT holds)
      message(FATAL_ERROR "XB_BUNDLE_TOOLCHAIN (${XB_BUNDLE_TOOLCHAIN}) does not hold the C compiler "
                          "(${CMAKE_C_COMPILER}), which programs link with")
    endif()
    set(XB_INSTALLED_LINKER ${CMAKE_C_COMPILER})
    cmake_path(RELATIVE_PATH XB_INSTALLED_LINKER BASE_DIRECTORY ${XB_BUNDLE_TOOLCHAIN})
    file(RELATIVE_PATH XB_INSTALLED_LINKER /prefix/${XB_INSTALL_MODULES}/target # the target's folder there
         /prefix/${XB_INSTALL_TOOLCHAIN}/${XB_INSTALLED_LINKER})
    install(DIRECTORY ${XB_BUNDLE_TOOLCHAIN}/ DESTINATION ${XB_INSTALL_TOOLCHAIN} USE_SOURCE_PERMISSIONS)
  endif()
  if(CMAKE_C_COMPILER_TARGET)
    list(APPEND XB_INSTALLED_FLAGS --target=${CMAKE_C_COMPILER_TARGET})
  endif()
  separate_arguments(XB_BUILD_FLAGS UNIX_COMMAND "${CMAKE_C_FLAGS}")
  if(CMAKE_SYSROOT)
    list(APPEND XB_BUILD_FLAGS --sysroot=${CMAKE_SYSROOT})
  endif()
endif()
separate_arguments(XB_LINKER_FLAGS NATIVE_COMMAND "${CMAKE_EXE_LINKER_FLAGS}")
set(XB_BUILD_FLAGS ${XB_INSTALLED_FLAGS} ${XB_BUILD_FLAGS} ${XB_LINKER_FLAGS})
# A list as the module file's words: each quoted, so that one may hold blanks.
function(xb_module_words out)
  set(words "")
  foreach(word ${ARGN})
    string(APPEND words " \"${word}\"")
  endforeach()
  set(${out} "${words}" PARENT_SCOPE)
endfunction()
xb_module_words(XB_SYSTEM_WORDS ${XB_RUNTIME_SYSTEM_LIBS})
xb_module_words(XB_DEFAULT_WORDS ${XB_DEFAULT_LIBRARIES})
function(xb_runtime_module_file out archive linker)
  xb_module_words(flags ${ARGN})
  file(GENERATE OUTPUT ${out} CONTENT
"# The module file of the xbase runtime, written by its build (docs/projects.md): how programs link with it.
format = ${XB_MODULE_FILE_FORMAT}
library = ${XB_RUNTIME_LIBRARY}
abi = ${XB_ABI_VERSION}
target = ${XB_TARGET}
archive = ${archive}
linker = ${linker}
style = ${XB_LINK_STYLE}
flags =${flags}
system =${XB_SYSTEM_WORDS}
defaults =${XB_DEFAULT_WORDS}
")
endfunction()
xb_runtime_module_file($<TARGET_FILE_DIR:xbrt>/${XB_RUNTIME_MODULE}.xbm $<TARGET_FILE_NAME:xbrt> ${XB_LINKER}
                       ${XB_BUILD_FLAGS})
xb_runtime_module_file(${CMAKE_CURRENT_BINARY_DIR}/install/${XB_RUNTIME_MODULE}.xbm $<TARGET_FILE_NAME:xbrt>
                       ${XB_INSTALLED_LINKER} ${XB_INSTALLED_FLAGS})
# The runtime's archive and module file, in the target's folder of the modules' folder; the C headers of its ABI.
xb_install_for_target(${CMAKE_CURRENT_BINARY_DIR}/install/${XB_RUNTIME_MODULE}.xbm $<TARGET_FILE:xbrt>)
install(FILES include/xbrt.h include/xbmath.h include/xbclass.h DESTINATION ${XB_INSTALL_INCLUDE})
