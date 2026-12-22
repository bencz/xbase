/* File helpers over the platform layer (platform/platform.h) that the runtime's file users share. */
#ifndef XB_FILE_H
#define XB_FILE_H

#include "platform/platform.h"
#include "xbrt.h"

#include <stddef.h>
#include <stdint.h>

/* The end mark of a text file (DOS's Ctrl-Z): written when one is closed, and where reading one stops. */
#define XB_TEXT_EOF 0x1A

/* Reads up to `n` bytes into `buf`, unless the file ends first: the count read, -1 after an error (in `*err`). */
int64_t xb_file_read_up_to(xb_file f, void *buf, size_t n, int32_t *err);

/* Reads `n` bytes at `pos`: whether all of them were there (a file that ends early is XB_FERR_FAILURE). */
int xb_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err);

/* Reads up to `n` bytes at `pos`, fewer only where the file ends: how many, or -1 on an error. */
int64_t xb_file_read_up_to_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err);

/* Copies `len` bytes at `from` to `to` in the same file, front first: right when `to` is not after `from` or the two
 * ranges do not overlap. */
int xb_file_copy_within(xb_file f, int64_t from, int64_t to, int64_t len, int32_t *err);

/* PACK's move of a memo file's copies (rdd/memo.h pack_move): the bytes from block `from` (of `size` bytes) to the
 * end of the file go down to block `first` when they fit before themselves; `*shift` the blocks they moved (0: they
 * stay). */
int xb_file_move_tail(xb_file f, uint32_t size, uint32_t first, uint32_t from, uint32_t *shift, int32_t *err);

/* `*text` (`*len` bytes) without the blanks around it. */
void xb_file_unblank(const char **text, size_t *len);

/* Where the last component of `len` bytes of `name` starts (`*start`) and where its extension, the part from its last
 * '.', starts (`*ext`; `len` when it has none). */
void xb_file_name_parts(const char *name, size_t len, size_t *start, size_t *ext);

/* `len` bytes of `name` with `ext` (".dbf") added when its last component has no extension: malloc'ed, NUL ended.
 * The extension takes the name's case, as DOS programs name files: upper case when the name's letters all are
 * (CLIENTS gives CLIENTS.DBF), else as given (clients.dbf, Clients.dbf). */
/* The last component of `path` without its extension, its first `max` bytes, into `out` (max + 1 bytes), NUL ended:
 * the table's name a memo or index file keeps. */
void xb_file_stem(const char *path, char *out, size_t max);

char *xb_file_path_with_ext(const char *name, size_t len, const char *ext);

/* `path` with its last component's extension (if any) replaced by `ext` (".dbt"): malloc'ed, NUL ended. The extension
 * takes the case of the name, or of the extension replaced when the name has no letters (123.DBF gives 123.DBT). */
char *xb_file_path_replace_ext(const char *path, const char *ext);

/* `len` bytes of a file's name as SET DIRSEPARATOR, SET FILECASE and SET DIRCASE take it (docs/runtime.md#files): the
 * separator set changed into the system's, the ASCII letters of its last part in FILECASE's case and of its directories
 * in DIRCASE's. Malloc'ed, NUL ended. */
char *xb_file_name(xb_ctx *ctx, const char *name, size_t len);

/* SET DEFAULT and SET PATH (docs/runtime.md#files). A name with a directory of its own (a separator in it) is the
 * path itself. Another one is made in SET DEFAULT's directory, and an existing one is looked for there first, then in
 * each directory of SET PATH's list (apart by ',' or ';'); blanks around a directory are not part of it. */

/* The `i`th place (from 0) `len` bytes of `name` with `ext` (xb_file_path_with_ext; NULL: none) are looked for in, as
 * xb_file_name takes it: malloc'ed, NULL past the last. The first is where such a file is made. */
char *xb_file_place(xb_ctx *ctx, const char *name, size_t len, const char *ext, uint32_t i);
/* The path of a file to make (the first place), and of an existing one: the first place where it is, else where it
 * would be made. Malloc'ed. */
char *xb_file_new_path(xb_ctx *ctx, const char *name, size_t len, const char *ext);
char *xb_file_found_path(xb_ctx *ctx, const char *name, size_t len, const char *ext);

/* Whether a file (not a directory) is at `path`, spelled so or otherwise. */
int xb_file_exists(const char *path);
/* Whether `path` names the file open as `f` (the same identity). */
int xb_file_is(xb_file f, const char *path);

#endif
