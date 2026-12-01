# Compiles SOURCE for TRIPLE and checks that the emitted LLVM IR matches REGEX (or, with ABSENT, that it does not);
# without the build's default libraries, which are its own target's (--no-default-libs).
set(ir ${WORKDIR}/codegen_${NAME}.ll)
execute_process(
  COMMAND ${XBC} -c --target=${TRIPLE} --no-default-libs ${SOURCE} -o ${WORKDIR}/codegen_${NAME}.o --dump-ir=${ir}
  ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "xbc failed for ${TRIPLE}:\n${err}")
endif()
file(READ ${ir} text)
if(ABSENT AND text MATCHES "${REGEX}")
  message(FATAL_ERROR "IR for ${TRIPLE} has: ${CMAKE_MATCH_0}")
elseif(NOT ABSENT AND NOT text MATCHES "${REGEX}")
  message(FATAL_ERROR "IR for ${TRIPLE} does not match: ${REGEX}")
endif()
