/* Runtime errors: Error objects, the error block and BEGIN SEQUENCE. */
#ifndef XB_ERROR_H
#define XB_ERROR_H

#include "core/context.h"

#include "error.ch"

/* The error block may raise errors itself, nested this deep at most (an
 * unrecoverable error past it). */
#define XB_ERROR_MAX_DEPTH 8

/* What the error block may do with an error (the Error object's can*
 * variables). */
#define XB_ERR_SUBSTITUTE 0x1u /* canSubstitute: its return value becomes the failed operation's result */
#define XB_ERR_RETRY      0x2u /* canRetry: when it returns .T., the operation is tried again */
#define XB_ERR_DEFAULT    0x4u /* canDefault: when it returns anything else, the operation does its default */

/* Raises an error: makes an Error object of the BASE subsystem (severity
 * ES_ERROR, `args` the `argc` items of `args`) and evaluates the error block
 * with it. Returns 1 when the operation goes on with the block's return value
 * in `result` (XB_ERR_SUBSTITUTE); returns 0 when it must fail, with a request
 * to unwind pending: a BREAK or QUIT from the block, or an unrecoverable
 * error when the block returned for an error that allows nothing. `result`
 * (NULL without XB_ERR_SUBSTITUTE) may be one of `args`. */
int xb_error(xb_ctx *ctx, xb_item *result, int32_t gencode, int32_t subcode, const char *operation, uint32_t flags,
             uint32_t argc, const xb_item *args);
/* The same, raised inside the runtime function (or method, "CLASS:NAME")
 * `frame` names, which the call stack shows while the error block runs. */
int xb_error_in(xb_ctx *ctx, const char *frame, xb_item *result, int32_t gencode, int32_t subcode,
                const char *operation, uint32_t flags, uint32_t argc, const xb_item *args);

/* Alt+C (SetCancel()): the line "Cancelled at: NAME (line)" on the standard error, after a blank one, and the
 * program ends with exit code 1. */
void xb_error_cancel(xb_ctx *ctx);

/* BASE/9032 Memory low (XB_CODE_MEMORY) raised inside `function` for a size the program chose that no memory holds; the
 * error block's value, if it returns, is the function's result. */
void xb_error_memory(xb_ctx *ctx, xb_item *ret, const char *function, uint32_t argc, const xb_item *argv);
/* BASE/1234 String overflow (XB_CODE_STROVERFLOW) raised inside `function` for a string the program asked longer than
 * any it can make (past XB_STR_MAX_LEN, or a field past the widest one); the error block's value is the result. */
void xb_error_overflow(xb_ctx *ctx, xb_item *ret, const char *function, uint32_t argc, const xb_item *argv);

/* Raises an Error object again (a task's failure, for the code that waits for it): the error block evaluated with it,
 * whose result `result` takes (1); 0 with a request to unwind pending. */
int xb_error_raise(xb_ctx *ctx, xb_item *result, const xb_item *error);

/* A new Error object in `*r` (rooted), not raised: a failure's value (a task timed out). */
void xb_error_object(xb_ctx *ctx, xb_item *r, int32_t gencode, int32_t subcode, const char *description,
                     const char *operation);

/* Whether the item is an Error object. */
int xb_error_is(const xb_item *it);

/* Appends `calls` (a string: the default handler's lines of the calls) to where the tasks an Error object failed
 * raised it, which __ErrorCalls() gives; anything else is left alone. */
void xb_error_add_calls(xb_ctx *ctx, const xb_item *error, const xb_item *calls);

/* The lines of the call stack where an error is being handled, as the default handler reports them, into `*out`
 * (rooted): for the levels ProcName() gives from 0, the innermost XB_CALLS_SHOWN, each "\n" + "Called from " (for the
 * first, "Waited for in " when `error` is an Error object that carries the lines of a task it failed) + NAME(line) +
 * two blanks, then XB_CALLS_NOT_SHOWN on a line of its own when more were left. One walk of the frames. */
void xb_error_call_lines(xb_ctx *ctx, const xb_item *error, xb_item *out);

/* In a task, fails it with `value` (an Error object keeps `calls`, a string of xb_error_call_lines, when not NULL): a
 * request that unwinds to the task's end, which no sequence takes: 1; elsewhere nothing, 0. */
int xb_error_fail_task(xb_ctx *ctx, const xb_item *value, const xb_item *calls);

/* xb_error with a description of its own instead of the generic code's; xb_error_in_described also with the frame
 * xb_error_in shows and a file name (NULL: none). */
int xb_error_described(xb_ctx *ctx, xb_item *result, int32_t gencode, int32_t subcode, const char *description,
                       const char *operation, uint32_t flags, uint32_t argc, const xb_item *args);
int xb_error_in_described(xb_ctx *ctx, const char *frame, xb_item *result, int32_t gencode, int32_t subcode,
                          const char *description, const char *operation, const char *filename, uint32_t flags,
                          uint32_t argc, const xb_item *args);

/* An error the operation may retry (canRetry, `tries` the attempt, from 1;
 * no arguments): 1 when the error block returned .T. and the operation is to
 * be tried again; else 0, with a request to unwind pending (the block
 * returning anything else is an unrecoverable error). */
int xb_error_retry(xb_ctx *ctx, int32_t gencode, int32_t subcode, const char *operation, uint16_t tries);

/* The error of a file operation in the runtime function `frame` (canRetry
 * and canDefault, no operation or arguments): `filename` and `oscode` (the
 * FError() code, see platform.h) are the Error object's, `tries` the attempt,
 * from 1. Returns 2 when the error block returned .T. (try again), 1 when it
 * returned anything else (the operation's default: it gives up quietly), 0
 * with a request to unwind pending. */
int xb_error_file(xb_ctx *ctx, const char *frame, int32_t gencode, int32_t subcode, const char *filename,
                  int32_t oscode, uint16_t tries);

/* An error of the subsystem `subsystem` (a database driver's, "DBFNTX", or "DBCMD"; NULL: BASE), with what the error
 * block may do (`flags`), a file name and its FError() code when it concerns a file (else NULL and 0), the arguments,
 * and the attempt `tries` (from 1) of an error that may be retried. Returns as xb_error_file does: 2 retry, 1 the
 * default (or the substituted result in `result`), 0 with a request to unwind pending. */
int xb_error_of(xb_ctx *ctx, const char *subsystem, int32_t gencode, int32_t subcode, const char *operation,
                const char *filename, int32_t oscode, uint32_t flags, uint32_t argc, const xb_item *args,
                uint16_t tries, xb_item *result);

/* The argument error of an operator (EG_ARG, may be substituted), with its
 * operands. */
static inline int xb_arg_error(xb_ctx *ctx, xb_item *result, int32_t subcode, const char *operation, uint32_t argc,
                               const xb_item *args) {
  return xb_error(ctx, result, EG_ARG, subcode, operation, XB_ERR_SUBSTITUTE, argc, args);
}

/* The argument error of the runtime function `fn` (EG_ARG, may be
 * substituted), with its arguments; `fn` is the operation and shows on the
 * call stack. */
static inline int xb_fn_arg_error(xb_ctx *ctx, xb_item *result, int32_t subcode, const char *fn, uint32_t argc,
                                  const xb_item *args) {
  return xb_error_in(ctx, fn, result, EG_ARG, subcode, fn, XB_ERR_SUBSTITUTE, argc, args);
}

#endif
