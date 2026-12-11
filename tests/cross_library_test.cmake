# Optimizing across libraries (docs/projects.md#bodies): the library report, which uses shapes, runs shapes' Area() in
# place; the program uses_two_libraries, with both, runs their functions in place at -O2: none is called, Total()'s loop
# and the Area() in it stay as bodies, so does the ASYNC function Later()'s entry (its task made in the program with the
# library's resume function), the generator Evens()'s steps are fused into the FOR EACH over it, the others fold to
# constants (Label()'s, "<x>", from the library's own Bracket(), not the program's; Bump()'s too, its body for
# references run on the LOCAL passed by reference itself), shapes' class Rect is made in place and its messages resolved
# (where the object's class is known; versioned on it where it is not), also in report's Framed(), and Measure() calls
# the C function strlen() with the library's declaration beside the program's own of another type; at -O0 it calls them.
# Both programs print EXPECTED. Then module files whose bodies another xbc wrote, or damaged, are errors; a library
# whose bodies call one without bodies has none to run.
# XBC, TARGET (xbc's target or empty), PROJECTS (the test projects' sources), LIBDIR (where the build put the test
# libraries), EXPECTED, WORKDIR.
set(dir ${WORKDIR}/cross_library)
file(REMOVE_RECURSE ${dir})
file(MAKE_DIRECTORY ${dir})
set(target "")
if(TARGET)
  set(target --target=${TARGET})
endif()
function(run)
  execute_process(COMMAND ${ARGN} RESULT_VARIABLE rc OUTPUT_VARIABLE out ERROR_VARIABLE err)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "failed: ${ARGN}\n${out}${err}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()
function(expect file what pattern)
  file(READ ${file} text)
  if(what STREQUAL "has" AND NOT text MATCHES "${pattern}")
    message(FATAL_ERROR "${file} lacks '${pattern}'")
  elseif(what STREQUAL "lacks" AND text MATCHES "${pattern}")
    message(FATAL_ERROR "${file} has '${pattern}'")
  endif()
endfunction()
file(READ ${EXPECTED} expected)

run(${XBC} ${PROJECTS}/report/report.xbprj --out-dir=${dir}/lib -L${LIBDIR} --dump-xir=${dir}/report.xir ${target})
expect(${dir}/report.xir has "inline.enter AREA")
expect(${dir}/report.xir lacks "call AREA ")

foreach(level 2 0)
  run(${XBC} ${PROJECTS}/uses_two_libraries.xbprj -O${level} -o ${dir}/program${level} -L${LIBDIR}
      --dump-xir=${dir}/program${level}.xir ${target})
  run(${dir}/program${level})
  if(NOT out STREQUAL expected)
    message(FATAL_ERROR "-O${level}: the program printed\n${out}\nnot\n${expected}")
  endif()
endforeach()
foreach(name AREA SQUARES LABEL TOTAL TITLE LATER EVENS BUMP WHERE HOOKED VIASHAPES RECT FRAMED MEASURE)
  expect(${dir}/program2.xir lacks "call ${name} library")
  expect(${dir}/program0.xir has "call ${name} library")
endforeach()
foreach(name TOTAL AREA LATER WHERE HOOKED VIASHAPES)
  expect(${dir}/program2.xir has "inline.enter ${name}")
endforeach()
expect(${dir}/program2.xir has "async.new LATER.resume")
expect(${dir}/program2.xir has "inline.enter EVENS.resume")
# Rect's objects: made in place, Init, Area() and Grow() run in place; where the class is not known, versioned on it.
# The objects Grow() and Framed() make are replaced by their variables (scalar-replace-objects): their bodies, folded,
# leave no inline.enter (nothing in them can see the call stack), and no call nor send of them is left.
expect(${dir}/program2.xir has "inline.enter RECT:AREA")
expect(${dir}/program2.xir lacks "call RECT:GROW")
expect(${dir}/program2.xir has "class.new ")
expect(${dir}/program2.xir has "object.set ")
expect(${dir}/program2.xir has "object.is ")
expect(${dir}/program2.xir lacks "send (NEW|INIT|GROW|NWIDTH)")
expect(${dir}/program0.xir has "send AREA")
expect(${dir}/report.xir has "inline.enter RECT:AREA")
expect(${dir}/program2.xir has "\"<x>\"")
# Measure()'s call of strlen(), in place, beside the program's own strlen() (two thunks, each of its declaration's).
expect(${dir}/program2.xir has "inline.enter MEASURE")
expect(${dir}/program2.xir has "call STRLEN c")

# shapes' module file with other bodies, beside its archive.
file(GLOB built ${LIBDIR}/shapes/*)
file(READ ${LIBDIR}/shapes/shapes.xbm module)
string(REGEX MATCHALL "xir = [^\n]*\n" lines "${module}")
string(REGEX REPLACE "xir = [^\n]*\n" "" plain "${module}")
list(POP_BACK lines)
string(REPLACE ";" "" truncated "${lines}")
file(WRITE ${dir}/main.prg "PROCEDURE Main()\n   ? Area( 2, 3 )\nRETURN\n")
foreach(case "other|xir = WEJJUgE=\n|were written by another xbc" "damaged|${truncated}|are damaged")
  string(REPLACE "|" ";" case "${case}")
  list(GET case 0 name)
  list(GET case 1 xir)
  list(GET case 2 message)
  file(MAKE_DIRECTORY ${dir}/${name}/shapes)
  file(COPY ${built} DESTINATION ${dir}/${name}/shapes)
  file(WRITE ${dir}/${name}/shapes/shapes.xbm "${plain}${xir}")
  execute_process(COMMAND ${XBC} -c ${dir}/main.prg -o ${dir}/main.o --lib=shapes -L${dir}/${name} ${target}
                  RESULT_VARIABLE rc OUTPUT_VARIABLE out ERROR_VARIABLE err)
  if(rc EQUAL 0 OR NOT err MATCHES "its bodies ${message}: rebuild the library SHAPES")
    message(FATAL_ERROR "bodies ${name}: not the error expected\n${out}${err}")
  endif()
endforeach()
# report's bodies call shapes', and shapes built at -O0 has none: report's are not run, the program compiles.
run(${XBC} ${PROJECTS}/shapes/shapes.xbprj -O0 --out-dir=${dir}/plain ${target})
run(${XBC} -c ${PROJECTS}/uses_two_libraries.prg -o ${dir}/plain.o --lib=report -L${dir}/plain -L${LIBDIR}
    --dump-xir=${dir}/plain.xir ${target})
expect(${dir}/plain.xir has "call TOTAL library REPORT")
file(REMOVE_RECURSE ${dir})
