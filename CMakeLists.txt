cmake_minimum_required(VERSION 3.20)
# The version is xbrt.h's (XB_VERSION_MAJOR, _MINOR, _PATCH), shared by the compiler and the runtime.
file(STRINGS ${CMAKE_CURRENT_SOURCE_DIR}/runtime/include/xbrt.h XB_VERSION_LINES REGEX "^#define XB_VERSION_")
foreach(part MAJOR MINOR PATCH)
  string(REGEX MATCH "XB_VERSION_${part} ([0-9]+)" _ "${XB_VERSION_LINES}")
  set(XB_VERSION_${part} ${CMAKE_MATCH_1})
endforeach()
project(xbase VERSION ${XB_VERSION_MAJOR}.${XB_VERSION_MINOR}.${XB_VERSION_PATCH} LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
# Standard C, not the GNU dialect: floating point follows the standard
# (values with extra precision are rounded at assignments and casts).
set(CMAKE_C_EXTENSIONS OFF)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Debug CACHE STRING "Build type" FORCE)
endif()

option(XB_WARNINGS_AS_ERRORS "Treat compiler warnings as errors" ON)

# Warning policy for every xbase target (compiler, runtime, tools).
# Each double operation rounded once, as xbc's code computes them (xbmath.h's double-double arithmetic depends on
# it): no contraction of a * b + c into a fused multiply-add, which GCC and Clang (clang-cl too) make by default on
# targets that have it (MSVC does not), and on 32-bit x86 (`x86_32`) SSE2, not the x87 unit, whose registers keep more
# bits between operations (MSVC uses SSE2 there by default).
function(xb_exact_doubles target x86_32)
  if(MSVC AND (CMAKE_C_COMPILER_ID STREQUAL "Clang" OR CMAKE_CXX_COMPILER_ID STREQUAL "Clang"))
    target_compile_options(${target} PRIVATE /clang:-ffp-contract=off)
  elseif(NOT MSVC)
    target_compile_options(${target} PRIVATE -ffp-contract=off)
    if(x86_32)
      target_compile_options(${target} PRIVATE -msse2 -mfpmath=sse)
    endif()
  endif()
endfunction()

function(xb_target_warnings target)
  if(MSVC)
    target_compile_options(${target} PRIVATE /W4 $<$<BOOL:${XB_WARNINGS_AS_ERRORS}>:/WX>)
  else()
    target_compile_options(${target} PRIVATE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
                           $<$<BOOL:${XB_WARNINGS_AS_ERRORS}>:-Werror>)
  endif()
endfunction()

# The target of the xBase code the build compiles (the runtime's, the tests', the benchmarks'): the C compiler's
# target when it names one, else the host. A build whose C compiler targets something else through flags gives them
# as XB_TARGET_C_FLAGS, which the runtime and the programs linked with it get, and names the target (gcc -m32:
# -DXB_TARGET_C_FLAGS=-m32 -DXB_TARGET=i686-pc-linux-gnu); xbc, which compiles a C file of the runtime too, keeps the
# compilers' own flags, so C and C++ must build for one machine. A 32-bit C build on a 64-bit host names its target.
set(XB_TARGET "${CMAKE_C_COMPILER_TARGET}" CACHE STRING "target triple of the xBase code the build compiles")
set(XB_TARGET_C_FLAGS "" CACHE STRING "C compiler flags (a list) of the runtime's target, when not the host")
if(NOT CMAKE_C_SIZEOF_DATA_PTR EQUAL CMAKE_CXX_SIZEOF_DATA_PTR)
  message(FATAL_ERROR "the C and C++ compilers build for different machines (xbc compiles C too): give the runtime's "
                      "target flags as -DXB_TARGET_C_FLAGS=<flags> -DXB_TARGET=<triple> instead")
endif()
if(NOT XB_TARGET AND CMAKE_C_SIZEOF_DATA_PTR EQUAL 4 AND CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "64")
  message(FATAL_ERROR "the C compiler builds 32-bit code on a 64-bit host: name the target with -DXB_TARGET=<triple>")
endif()
if(XB_TARGET_C_FLAGS AND NOT XB_TARGET)
  message(FATAL_ERROR "XB_TARGET_C_FLAGS needs the target named with -DXB_TARGET=<triple>")
endif()
# The runtime's target is 32-bit x86: named, or the host's when none is (xb_exact_doubles: the runtime and the tests
# that include its inline arithmetic).
set(XB_TARGET_X86_32 OFF)
if(XB_TARGET MATCHES "^i[3-6]86" OR
   (NOT XB_TARGET AND CMAKE_C_SIZEOF_DATA_PTR EQUAL 4 AND CMAKE_SYSTEM_PROCESSOR MATCHES "^(i[3-6]86|x86)$"))
  set(XB_TARGET_X86_32 ON)
endif()

# Compiles an xBase source with xbc into an object file for XB_TARGET (extra
# xbc options in ARGN); used by the runtime, the tests and the benchmarks. The standard headers are named (-I): the
# build's xbc may hold no path to them (XB_SOURCE_INCLUDE off, a package's build).
function(xb_compile_prg src obj)
  get_filename_component(file ${src} NAME)
  set(uses "") # a program's modules use the default libraries (not the runtime's)
  if(NOT "--runtime" IN_LIST ARGN AND NOT "--no-default-libs" IN_LIST ARGN)
    list(TRANSFORM XB_DEFAULT_LIBRARIES PREPEND xblib_ OUTPUT_VARIABLE uses)
  endif()
  add_custom_command(
    OUTPUT ${obj}
    COMMAND xbc -c ${src} -o ${obj} --depfile=${obj}.d -I${PROJECT_SOURCE_DIR}/include
            $<$<BOOL:${XB_TARGET}>:--target=${XB_TARGET}> ${ARGN}
    DEPENDS xbc ${src} ${uses}
    DEPFILE ${obj}.d
    COMMENT "xbc ${file}")
  set_source_files_properties(${obj} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
endfunction()

# Links a program target whose objects xb_compile_prg made: the default libraries' archives, then the runtime.
function(xb_link_program target)
  foreach(library ${XB_DEFAULT_LIBRARIES})
    set(dir ${PROJECT_BINARY_DIR}/libs/${library})
    target_link_libraries(${target} PRIVATE
                          ${dir}/${CMAKE_STATIC_LIBRARY_PREFIX}${library}${CMAKE_STATIC_LIBRARY_SUFFIX})
    add_dependencies(${target} xblib_${library})
  endforeach()
  target_link_libraries(${target} PRIVATE xbrt)
endfunction()

# Builds with the build's xbc, for XB_TARGET, a project file or sources (docs/projects.md): OUTPUTS, the files it
# makes (a program, or with LIBRARY a library's archive first and its module file); DEPENDS, what else it needs
# (libraries of this build, which xbc finds in <build>/libs; a program the default ones too); ARGS, xbc's arguments
# (the project file or the sources, options).
function(xb_build_project)
  cmake_parse_arguments(P "LIBRARY" "COMMENT" "OUTPUTS;DEPENDS;ARGS" ${ARGN})
  if(NOT P_LIBRARY)
    foreach(library ${XB_DEFAULT_LIBRARIES})
      list(APPEND P_DEPENDS xblib_${library})
    endforeach()
  endif()
  list(GET P_OUTPUTS 0 first)
  add_custom_command(
    OUTPUT ${P_OUTPUTS}
    COMMAND xbc ${P_ARGS} --depfile=${first}.d -I${PROJECT_SOURCE_DIR}/include -L${PROJECT_BINARY_DIR}/libs
            $<$<BOOL:${XB_TARGET}>:--target=${XB_TARGET}>
    DEPENDS xbc xbrt ${P_DEPENDS}
    DEPFILE ${first}.d
    COMMENT "${P_COMMENT}")
endfunction()

# Where cmake --install puts things. On Windows a package's own folders (the release's zip: bin/, include/, libs/,
# docs/, README.md and LICENSE at the top); elsewhere the system's places (GNUInstallDirs: bin/, include/xbase/, lib/
# or lib64/, share/doc/xbase/ with README.md, LICENSE and docs/). README.md's links into docs/ hold in both. xbc finds
# the standard headers by the path from its folder to XB_INSTALL_INCLUDE (XB_INCLUDE_FROM_BIN: ../include in a package,
# ../include/xbase in a system's install, absolute install folders taken into account), and the module files of the
# runtime and of the installed libraries likewise (XB_INSTALL_MODULES, XB_MODULES_FROM_BIN: ../libs in a package,
# ../lib/xbase or ../lib64/xbase in a system's install).
if(WIN32)
  set(XB_INSTALL_BIN bin)
  set(XB_INSTALL_INCLUDE include)
  set(XB_INSTALL_DOC docs)
  set(XB_INSTALL_TOP .)
  set(XB_INSTALL_MODULES libs)
  file(RELATIVE_PATH XB_INCLUDE_FROM_BIN /prefix/${XB_INSTALL_BIN} /prefix/${XB_INSTALL_INCLUDE})
  file(RELATIVE_PATH XB_MODULES_FROM_BIN /prefix/${XB_INSTALL_BIN} /prefix/${XB_INSTALL_MODULES})
else()
  include(GNUInstallDirs)
  set(XB_INSTALL_BIN ${CMAKE_INSTALL_BINDIR})
  set(XB_INSTALL_INCLUDE ${CMAKE_INSTALL_INCLUDEDIR}/xbase)
  set(XB_INSTALL_DOC ${CMAKE_INSTALL_DOCDIR}/docs)
  set(XB_INSTALL_TOP ${CMAKE_INSTALL_DOCDIR})
  set(XB_INSTALL_MODULES ${CMAKE_INSTALL_LIBDIR}/xbase)
  file(RELATIVE_PATH XB_INCLUDE_FROM_BIN ${CMAKE_INSTALL_FULL_BINDIR} ${CMAKE_INSTALL_FULL_INCLUDEDIR}/xbase)
  file(RELATIVE_PATH XB_MODULES_FROM_BIN ${CMAKE_INSTALL_FULL_BINDIR} ${CMAKE_INSTALL_FULL_LIBDIR}/xbase)
endif()

# A toolchain installed with the runtime, so that the install links programs with nothing else installed (the Windows
# package's llvm-mingw): XB_BUNDLE_TOOLCHAIN, the folder of the toolchain whose C compiler builds the runtime, goes into
# XB_INSTALL_TOOLCHAIN, and the installed runtime's module file names that compiler by its path from the module files'
# folder (runtime/CMakeLists.txt).
set(XB_BUNDLE_TOOLCHAIN "" CACHE PATH "the C compiler's toolchain folder, installed with the runtime to link programs")
if(WIN32)
  set(XB_INSTALL_TOOLCHAIN toolchain)
else()
  set(XB_INSTALL_TOOLCHAIN ${CMAKE_INSTALL_LIBDIR}/xbase/toolchain)
endif()

# The runtime's name: its archive's (the xbrt target), its module file's (<name>.xbm), which xbc's link step looks for.
set(XB_RUNTIME_MODULE xbrt)

# Installs files (generator expressions allowed) into the folder of the build's target in the modules' folder,
# XB_INSTALL_MODULES/<target folder> (docs/projects.md), which the build's xbc names (--print-target-folder), so that
# installs for several targets stand side by side: the runtime's and the libraries' archives and module files.
function(xb_install_for_target)
  set(files "")
  foreach(file ${ARGN})
    string(APPEND files " \"${file}\"")
  endforeach()
  set(modules ${XB_INSTALL_MODULES})
  if(NOT IS_ABSOLUTE ${modules})
    set(modules "\${CMAKE_INSTALL_PREFIX}/${modules}")
  endif()
  install(CODE "
execute_process(COMMAND \"$<TARGET_FILE:xbc>\" --print-target-folder $<$<BOOL:${XB_TARGET}>:--target=${XB_TARGET}>
                OUTPUT_VARIABLE folder OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
file(INSTALL DESTINATION \"${modules}/\${folder}\" TYPE FILE FILES${files})")
endfunction()
# The xbase libraries every program links (libs/<name>, which the runtime's module file names: `defaults`): gt, the
# terminal's drivers.
set(XB_DEFAULT_LIBRARIES gt)
add_subdirectory(runtime)
add_subdirectory(compiler)
add_subdirectory(libs)
add_subdirectory(bench)

# The standard headers (xbc finds them there by itself) beside the runtime's C headers, and the documentation.
install(DIRECTORY include/ DESTINATION ${XB_INSTALL_INCLUDE} FILES_MATCHING PATTERN "*.ch")
install(DIRECTORY docs/ DESTINATION ${XB_INSTALL_DOC})
install(FILES README.md LICENSE DESTINATION ${XB_INSTALL_TOP})

include(CTest)
if(BUILD_TESTING AND NOT XB_SOURCE_INCLUDE)
  message(FATAL_ERROR "the tests run the build's xbc, which finds the standard headers only with XB_SOURCE_INCLUDE: "
                      "turn it on, or BUILD_TESTING off")
endif()
if(BUILD_TESTING)
  add_subdirectory(tests)
endif()
