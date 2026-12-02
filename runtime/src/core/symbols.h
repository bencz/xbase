/* Functions by name at run time: the program's public functions, then the
 * runtime's (a program function hides a runtime one of its name). */
#ifndef XB_SYMBOLS_H
#define XB_SYMBOLS_H

#include "xbrt.h"

#include <stddef.h>

/* A runtime function (generated from include/rtl.ch): `byref` has bit k set
 * when parameter k receives references; bit 31 stands for every parameter
 * from 31 on. */
typedef struct xb_runtime_symbol {
  const char *name;
  xb_func fn;
  uint32_t byref;
  int reserved;             /* RESERVED in rtl.ch: one of Clipper's predefined functions */
  int activation;           /* ARGS, PARAMS or PRIVATES in rtl.ch: reads or changes its caller's activation */
} xb_runtime_symbol;
extern const xb_runtime_symbol xb_runtime_symbols[];
extern const uint32_t xb_runtime_symbol_count;

/* What a name designates. A compiled function receives references as they
 * are; a runtime function only where `byref` says so. */
typedef struct xb_symbol_entry {
  xb_funcref ref;           /* the name's function, as a function reference designates it (@Name() in a macro) */
  size_t len;
  int reserved;             /* a runtime function declared RESERVED (Type() calls the others "UI") */
  int activation;           /* a runtime function that reads or changes its caller's activation (xb_runtime_symbol) */
  uint32_t level;           /* of the module that registered it (XB_LEVEL_PROGRAM in xbrt.h) */
} xb_symbol_entry;

/* Adds a module's symbols (names upper-cased), the module's level `level`: a name already there takes the function of
 * a higher level, else keeps its first. Called while modules register, before the program runs. */
void xb_symbols_add(const xb_symbol *symbols, uint32_t n, uint32_t level);

/* Adds the runtime's functions: the table is complete. xb_program_run calls
 * it before anything runs, on the program's one thread. */
void xb_symbols_seal(void);

/* The entry of `name` (`len` bytes, in any letter case), or NULL. */
const xb_symbol_entry *xb_symbol_find(const char *name, size_t len);

/* `argc` items of `argv` followed by the items of the array `list` (NULL: none), in a malloc'ed buffer whose items
 * are each pushed as a root (rtl/lang.c): the caller pops `*count` roots and frees it. Do() and ObjSend() with an
 * array of arguments (__CallWith(), __SendWith()). */
xb_item *xb_args_with(xb_ctx *ctx, const xb_item *argv, uint32_t argc, const xb_array *list, uint32_t *count);

/* The positions that receive references as passed (xb_refs_take). */
static inline uint32_t xb_symbol_refs(const xb_symbol_entry *e) { return xb_funcref_refs(&e->ref); }

#endif
