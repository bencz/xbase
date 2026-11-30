# The runtime module file's `linkflags` reach the C compiler when it links, not when it compiles C sources: the build's
# module file (RUNTIME, its archive given by its full path) in WORKDIR, given a linker option that writes a map file,
# links the program PROGRAM with its C source C, built by XBC (for TARGET when set) with -Werror for the C source (a
# compiler that warns of a linker option unused while compiling fails); the map file is there.
if(NOT WORKDIR MATCHES "/work/linkflags$")
  message(FATAL_ERROR "the test works in its own folder under work/, not in ${WORKDIR}")
endif()
file(REMOVE_RECURSE ${WORKDIR})
get_filename_component(runtime_dir ${RUNTIME} DIRECTORY)
get_filename_component(module_name ${RUNTIME} NAME)
file(READ ${RUNTIME} module)
string(REGEX MATCH "\narchive = ([^\n]*)" found "${module}")
string(REGEX REPLACE "\narchive = [^\n]*" "\narchive = ${runtime_dir}/${CMAKE_MATCH_1}" module "${module}")
file(WRITE ${WORKDIR}/rt/${module_name} "${module}linkflags = \"-Wl,-Map=${WORKDIR}/program.map\"\n")
set(target "")
if(TARGET)
  set(target --target=${TARGET})
endif()
execute_process(COMMAND ${XBC} ${PROGRAM} ${C} -L${WORKDIR}/rt ${target} --cflag=-Werror -o ${WORKDIR}/program
                RESULT_VARIABLE rc ERROR_VARIABLE err)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "building the program failed: ${err}")
endif()
if(NOT EXISTS ${WORKDIR}/program.map)
  message(FATAL_ERROR "the linker did not get the module file's linkflags")
endif()
file(REMOVE_RECURSE ${WORKDIR})
