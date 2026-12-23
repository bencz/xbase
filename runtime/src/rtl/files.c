/* The file functions of the language over the platform layer (platform/platform.h): a file is the system's handle as
 * a number. Each function stores the outcome's code for FError() (0 when it succeeded); one given an argument of the
 * wrong type returns its failure value and leaves FError() alone. MemoRead(), MemoWrit(), FReadStr(), File(), ADir()
 * and Directory() are written in xBase over these (rtl/files.prg). */
#include "xbrt_int.h"

#include "core/file.h"
#include "core/shared_file.h"
#include "term/console.h"
#include "term/screen.h"

#include <stdlib.h>
#include <string.h>

/* A string argument as a path (NUL-terminated, xb_item_cstr), or NULL: not a string, or one holding a NUL (no file has
 * that name). */
static const char *path_arg(uint32_t argc, xb_item *argv, uint32_t k) {
  if (argc <= k || argv[k].type != XB_T_STRING) return NULL;
  const xb_str *s = argv[k].v.s;
  return memchr(xb_str_data(s), '\0', s->len) ? NULL : xb_item_cstr(&argv[k]);
}

/* A string argument as a file's name as the file name SETs take it (xb_file_name; malloc'ed), or NULL as path_arg(). */
static char *file_arg(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k) {
  const char *path = path_arg(argc, argv, k);
  return path ? xb_file_name(ctx, path, strlen(path)) : NULL;
}

/* A handle argument: one closed and kept by the registry of shared files is not open for the program. */
static int handle_arg(uint32_t argc, const xb_item *argv, uint32_t k, xb_file *f) {
  if (argc <= k || !xb_is_number(&argv[k])) return 0;
  *f = xb_shared_plain_live((xb_file)xb_num_to_i64(&argv[k]));
  return 1;
}

static int64_t num_or(uint32_t argc, const xb_item *argv, uint32_t k, int64_t dflt) {
  return argc > k && xb_is_number(&argv[k]) ? xb_num_to_i64(&argv[k]) : dflt;
}

/* The outcome of a file function: 0 after a success. */
static void set_error(xb_ctx *ctx, int ok, int32_t err) { ctx->env->file_error = ok ? 0 : err; }

/* FError(): the code of the last file function's outcome (platform.h lists them), 0 after a success. */
void xbf_FERROR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, ctx->env->file_error);
}

/* FOpen( cFile, [nMode] ): the handle of an existing file opened with nMode (FO_READ by default, fileio.ch), -1 when
 * it cannot be (an access of 3: 5). A name that is not a string is BASE/2021. */
void xbf_FOPEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_STRING) {
    xb_fn_arg_error(ctx, ret, 2021, "FOPEN", argc, argv);
    return;
  }
  char *path = file_arg(ctx, argc, argv, 0);
  int32_t mode = (int32_t)num_or(argc, argv, 1, FO_READ);
  xb_file f = 0;
  int32_t err = (mode & 3) == 3 ? 5 : 2; /* access 3 is none of FO_READ, FO_WRITE and FO_READWRITE */
  int ok = path && (mode & 3) != 3 && xb_shared_plain_open(path, mode, &f, &err);
  free(path);
  set_error(ctx, ok, err);
  xb_set_int(ret, ok ? (int64_t)f : -1);
}

/* FOpenRegular( cFile, [cRoot], [lLinked] ): the handle of a regular file opened for reading, shared (FO_READ +
 * FO_SHARED), -1 when it cannot be: anything else (a directory, a pipe, a device) is 5 without waiting on it. With
 * cRoot (a name as FOpen() takes it), cFile is a path beneath that folder, as spelled ("/" between its names, none
 * empty, "." or ".."), reached without a symbolic link, and a file of one name unless lLinked is .T.
 * (xb_platform_file_open_regular): a server's file named by a request stays under its folder. A name that is not a
 * string, a root neither NIL nor a string, lLinked neither NIL nor logical are BASE/2021. */
void xbf_FOPENREGULAR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int rooted = argc > 1 && argv[1].type != XB_T_NIL;
  int linked = argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l;
  if (argc < 1 || argv[0].type != XB_T_STRING || (rooted && argv[1].type != XB_T_STRING) ||
      (argc > 2 && argv[2].type != XB_T_NIL && argv[2].type != XB_T_LOGICAL)) {
    xb_fn_arg_error(ctx, ret, 2021, "FOPENREGULAR", argc, argv);
    return;
  }
  char *root = rooted ? file_arg(ctx, argc, argv, 1) : NULL;
  char *path = rooted ? NULL : file_arg(ctx, argc, argv, 0);
  const char *rel = rooted ? path_arg(argc, argv, 0) : path;
  xb_file f = 0;
  int32_t err = 2;
  int ok = rel && (!rooted || root) && xb_shared_plain_open_regular(root, rel, linked, &f, &err);
  free(root);
  free(path);
  set_error(ctx, ok, err);
  xb_set_int(ret, ok ? (int64_t)f : -1);
}

/* FCreate( cFile, [nAttribute] ): the handle of a new (or emptied) file, open for reading and writing, with the
 * attribute (FC_NORMAL by default); -1 when it cannot be made. */
void xbf_FCREATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, -1);
  if (argc < 1 || argv[0].type != XB_T_STRING) return;
  char *path = file_arg(ctx, argc, argv, 0);
  xb_file f = 0;
  int32_t err = 2;
  int ok = path && xb_shared_plain_create(path, (int32_t)num_or(argc, argv, 1, FC_NORMAL), &f, &err);
  free(path);
  set_error(ctx, ok, err);
  if (ok) xb_set_int(ret, (int64_t)f);
}

/* FClose( nHandle ): whether the file closed without an error. */
void xbf_FCLOSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_file f;
  xb_set_logical(ret, 0);
  if (!handle_arg(argc, argv, 0, &f)) return;
  int32_t err = 0;
  int ok = xb_shared_plain_close(f, &err);
  set_error(ctx, ok, err);
  xb_set_logical(ret, ok);
}

/* FRead( nHandle, @cBuffer, nBytes ): reads nBytes into the first bytes of the buffer, which keeps its length: the
 * count read. Nothing is read without a buffer passed by reference, or for nBytes below 1 or past the buffer's
 * length. */
void xbf_FREAD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_file f;
  xb_set_int(ret, 0);
  if (!handle_arg(argc, argv, 0, &f) || argc < 3 || (argv[1].type != XB_T_CELL && argv[1].type != XB_T_REF) ||
      !xb_is_number(&argv[2]))
    return;
  xb_item buffer[2]; /* the variable's value, then the copy read into: rooted through the allocation and the read */
  xb_set_nil(&buffer[0]);
  xb_set_nil(&buffer[1]);
  xb_gc_root_push(ctx, &buffer[0]);
  xb_gc_root_push(ctx, &buffer[1]);
  xb_ref_get(ctx, &argv[1], &buffer[0]);
  int64_t n = xb_num_to_i64(&argv[2]), got = 0;
  if (!(xb_pending_get(ctx) && xb_pending(ctx)) && buffer[0].type == XB_T_STRING) {
    size_t len = buffer[0].v.s->len;
    int32_t err = 0;
    if (n < 1 || (uint64_t)n > len) { /* nothing is read, but the handle is still checked: FError() 6 for a bad one */
      char none;
      int ok = xb_platform_file_read(f, &none, 0, &err) >= 0; /* before `err` is read: argument order is unspecified */
      set_error(ctx, ok, err);
    } else {
      xb_set_str(&buffer[1], xb_str_alloc(len));
      char *into = xb_str_buffer(buffer[1].v.s);
      memcpy(into, xb_str_data(buffer[0].v.s), len);
      got = xb_file_read_up_to(f, into, (size_t)n, &err); /* another thread may collect meanwhile */
      set_error(ctx, got >= 0, err);
      if (got > 0) xb_ref_set(ctx, &argv[1], &buffer[1]);
      if (xb_pending_get(ctx) & XB_PENDING_UNWIND) got = 0; /* the variable was not written */
    }
  }
  xb_gc_root_pop(ctx, 2);
  if (got > 0) xb_set_int(ret, got);
}

/* FWrite( nHandle, cBuffer, [nBytes] ): writes the first nBytes of the buffer (all of it without nBytes, or with one
 * below 0 or past its length): the count written, 0 after an error. */
void xbf_FWRITE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_file f;
  xb_set_int(ret, 0);
  if (!handle_arg(argc, argv, 0, &f) || argc < 2 || argv[1].type != XB_T_STRING) return;
  const xb_str *s = argv[1].v.s;
  int64_t n = num_or(argc, argv, 2, (int64_t)s->len);
  if (n < 0 || (uint64_t)n > s->len) n = (int64_t)s->len;
  int32_t err = 0;
  int ok = n == 0 || xb_platform_file_write(f, xb_str_data(s), (size_t)n, &err);
  set_error(ctx, ok, err);
  if (ok) xb_set_int(ret, n);
}

/* FSeek( nHandle, nOffset, [nOrigin] ): moves to nOffset from the start (FS_SET, the default), the current position
 * (FS_RELATIVE) or the end (FS_END; any other origin is FS_SET): the new position. A move that fails (before the
 * start: 25, from any origin) leaves the position as it was and returns it. */
void xbf_FSEEK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_file f;
  xb_set_int(ret, 0);
  if (!handle_arg(argc, argv, 0, &f) || argc < 2 || !xb_is_number(&argv[1])) return;
  int32_t err = 0, ignored = 0;
  int64_t origin = num_or(argc, argv, 2, FS_SET);
  if (origin != FS_RELATIVE && origin != FS_END) origin = FS_SET;
  int64_t pos = xb_platform_file_seek(f, xb_num_to_i64(&argv[1]), (int)origin, &err);
  set_error(ctx, pos >= 0, err);
  if (pos < 0) pos = xb_platform_file_seek(f, 0, FS_RELATIVE, &ignored);
  xb_set_int(ret, pos < 0 ? 0 : pos);
}

/* FErase( cFile ): 0 when the file was deleted, else -1 (a file an area has open: 32, core/shared_file.h). */
void xbf_FERASE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, -1);
  if (argc < 1 || argv[0].type != XB_T_STRING) return;
  char *path = file_arg(ctx, argc, argv, 0);
  int32_t err = 2;
  int ok = path && xb_shared_plain_erase(path, &err);
  free(path);
  set_error(ctx, ok, err);
  if (ok) xb_set_int(ret, 0);
}

/* FRename( cOld, cNew ): 0 when the file was renamed, else -1; nothing is replaced, and neither file may be one an area
 * has open (32, core/shared_file.h). */
void xbf_FRENAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, -1);
  if (argc < 2 || argv[0].type != XB_T_STRING || argv[1].type != XB_T_STRING) return;
  char *from = file_arg(ctx, argc, argv, 0), *to = file_arg(ctx, argc, argv, 1);
  int32_t err = 2;
  int ok = from && to && xb_shared_plain_rename(from, to, &err);
  free(from);
  free(to);
  set_error(ctx, ok, err);
  if (ok) xb_set_int(ret, 0);
}

/* CurDir(): the current directory without its drive and the separators before its first name ("" for the root), as
 * DOS gives it. */
void xbf_CURDIR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  int32_t err = 0;
  char *cwd = xb_platform_cwd(&err);
  const char *p = cwd ? cwd : "";
  if (p[0] && p[1] == ':') p += 2; /* a drive */
  while (*p && xb_platform_path_separator(*p)) ++p;
  xb_set_str(ret, xb_str_new(p, strlen(p)));
  free(cwd);
}

/* DirChange( cDirectory ): 0 when it became the current directory, else the error's code (-1 for a name that is not a
 * string). */
void xbf_DIRCHANGE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, -1);
  if (argc < 1 || argv[0].type != XB_T_STRING) return;
  char *path = file_arg(ctx, argc, argv, 0);
  int32_t err = 2;
  xb_set_int(ret, path && xb_platform_chdir(path, &err) ? 0 : err);
  free(path);
}

/* DiskSpace( [nDrive] ): the bytes free on the drive (0 or none: the current one), 0 when it cannot be told. */
void xbf_DISKSPACE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t drive = num_or(argc, argv, 0, 0), bytes = 0;
  int32_t err = 0;
  int ok = xb_platform_disk_free(drive < INT32_MIN || drive > INT32_MAX ? -1 : (int)drive, &bytes, &err);
  set_error(ctx, ok, err);
  xb_set_int(ret, ok ? bytes : 0);
}

/* GetEnv( cName ): the value of the environment variable, "" when it is not set. */
void xbf_GETENV(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  const char *name = path_arg(argc, argv, 0);
  char *value = name && name[0] ? xb_platform_getenv(name) : NULL;
  xb_set_str(ret, value ? xb_str_new(value, strlen(value)) : xb_str_empty());
  free(value);
}

/* GetE( [cName] ): GetEnv()'s older name, as Clipper keeps it. */
void xbf_GETE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_GETENV(ctx, ret, argc, argv); }

/* __Run( cCommand ): RUN, the command line through the system's shell, its output on the program's; nothing back. A
 * missing or non-character argument runs nothing. */
void xbf___RUN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_nil(ret);
  const char *command = path_arg(argc, argv, 0);
  if (!command || !command[0]) return;
  xb_term_suspend(ctx, 1); /* the terminal the system's, as it was found, while the command runs */
  xb_platform_run(command);
  xb_term_suspend(ctx, 0);
}

/* Whether `name` matches the DOS mask `mask`: a mask ending in ".*" also takes names without a dot, so "*.*" takes
 * every name. */
static int mask_matches(const char *name, const char *mask, size_t maskLen) {
  size_t len = strlen(name);
  if (xb_wild_match(name, len, mask, maskLen, XB_WILD_NOCASE)) return 1;
  return maskLen >= 2 && mask[maskLen - 2] == '.' && mask[maskLen - 1] == '*' && !strchr(name, '.') &&
         xb_wild_match(name, len, mask, maskLen - 2, XB_WILD_NOCASE);
}

/* Appends { cName, nSize, dDate, cTime, cAttributes } for `e` to the array in `out` (a root): the attributes as
 * letters in the order RHSDA (read-only, hidden, system, directory, archive). */
static void add_entry(xb_item *out, const xb_dir_entry *e) {
  xb_array *list = out->v.p;
  size_t at = list->len;
  xb_array_resize(list, (uint64_t)at + 1);
  xb_array *entry = xb_array_alloc(5);
  xb_set_array(&xb_array_items(list)[at], entry);
  xb_gc_write_item(list, at);
  xb_set_str(&xb_array_items(entry)[0], xb_str_new(e->name, strlen(e->name)));
  xb_gc_write_item(entry, 0);
  xb_set_int(&xb_array_items(entry)[1], e->size);
  xb_set_date(&xb_array_items(entry)[2], xb_date_encode(e->year, e->month, e->day));
  char time[9] = {(char)('0' + e->hour / 10),   (char)('0' + e->hour % 10),   ':',
                  (char)('0' + e->minute / 10), (char)('0' + e->minute % 10), ':',
                  (char)('0' + e->second / 10), (char)('0' + e->second % 10), '\0'};
  xb_set_str(&xb_array_items(entry)[3], xb_str_new(time, 8));
  xb_gc_write_item(entry, 3);
  static const struct {
    uint32_t bit;
    char letter;
  } letters[] = {{XB_FA_READONLY, 'R'}, {XB_FA_HIDDEN, 'H'}, {XB_FA_SYSTEM, 'S'}, {XB_FA_DIRECTORY, 'D'},
                 {XB_FA_ARCHIVE, 'A'}};
  char attrs[sizeof letters / sizeof letters[0]];
  size_t n = 0;
  for (size_t k = 0; k < sizeof letters / sizeof letters[0]; ++k)
    if (e->attrs & letters[k].bit) attrs[n++] = letters[k].letter;
  xb_set_str(&xb_array_items(entry)[4], xb_str_new(attrs, n));
  xb_gc_write_item(entry, 4);
}

/* __DirScan()'s entries of `spec` into the array in `ret`. */
static void scan(xb_item *ret, const char *spec) {
  size_t len = strlen(spec), maskAt = 0;
  for (size_t i = 0; i < len; ++i)
    if (xb_platform_path_separator(spec[i])) maskAt = i + 1;
  const char *mask = maskAt < len ? spec + maskAt : "*"; /* none, or a directory's name with its separator: all */
  size_t maskLen = maskAt < len ? len - maskAt : 1;
  int32_t err = 0;
  xb_dir_entry e;
  if (!strpbrk(mask, "*?")) {
    char *name = malloc(maskLen + 1); /* the spelling found takes its place */
    if (!name) xb_gc_fatal("out of memory");
    memcpy(name, mask, maskLen + 1);
    if (xb_platform_file_info(spec, name, &e, &err)) add_entry(ret, &e);
    free(name);
    return;
  }
  char *dir = malloc(maskAt + 1);
  if (!dir) xb_gc_fatal("out of memory");
  memcpy(dir, spec, maskAt);
  dir[maskAt] = '\0';
  xb_dir d;
  int opened = xb_platform_dir_open(dir, &d, &err);
  free(dir);
  if (!opened) return;
  while (xb_platform_dir_next(d, &e))
    if (mask_matches(e.name, mask, maskLen)) add_entry(ret, &e);
  xb_platform_dir_close(d);
}

/* __DirScan( [cSpec] ): { cName, nSize, dDate, cTime, cAttributes } for each entry, of any attributes, whose name
 * matches the mask of cSpec (its last part; none, as for "" or "dir/": every entry) in its directory; a mask without
 * wildcards names one entry. For Directory() (rtl/files.prg). */
void xbf___DIRSCAN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_array(ret, xb_array_alloc(0));
  char *spec = argc > 0 && argv[0].type == XB_T_STRING ? file_arg(ctx, argc, argv, 0) : xb_file_name(ctx, "", 0);
  if (!spec) return;
  scan(ret, spec);
  free(spec);
}

/* DosError( [nNewOsCode] ): the osCode of the last error raised (0 for one without; 16 bits, as Clipper keeps it),
 * set to nNewOsCode when it is a number. FError() is the low-level file functions' own. */
void xbf_DOSERROR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, ctx->env->dos_error);
  if (argc > 0 && xb_is_number(&argv[0])) ctx->env->dos_error = (uint16_t)xb_num_to_i64(&argv[0]);
}

/* MakeDir( cDirectory ), DirRemove( cDirectory ): 0 when the directory was made (removed), else the error's code (-1
 * for a name that is not a string); FError() is left alone. */
void xbf_MAKEDIR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, -1);
  if (argc < 1 || argv[0].type != XB_T_STRING) return;
  char *path = file_arg(ctx, argc, argv, 0);
  int32_t err = XB_FERR_PATH;
  xb_set_int(ret, path && xb_platform_dir_make(path, &err) ? 0 : err);
  free(path);
}

void xbf_DIRREMOVE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, -1);
  if (argc < 1 || argv[0].type != XB_T_STRING) return;
  char *path = file_arg(ctx, argc, argv, 0);
  int32_t err = XB_FERR_PATH;
  xb_set_int(ret, path && xb_platform_dir_remove(path, &err) ? 0 : err);
  free(path);
}

/* The drive letter a string argument starts with (upper case), 0 for none. */
static int drive_arg(uint32_t argc, const xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_STRING || argv[0].v.s->len == 0) return 0;
  int letter = (unsigned char)xb_ascii_upper(xb_str_data(argv[0].v.s)[0]);
  return letter >= 'A' && letter <= 'Z' ? letter : 0;
}

/* IsDisk( cDrive ): whether the drive cDrive starts with is there (platform.h: none but on Windows). */
void xbf_ISDISK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int letter = drive_arg(argc, argv);
  xb_set_logical(ret, letter && xb_platform_drive_exists(letter));
}

/* DiskChange( cDrive ): whether the drive cDrive starts with became the current one (its own current directory). */
void xbf_DISKCHANGE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int letter = drive_arg(argc, argv);
  char drive[3] = {(char)letter, ':', '\0'};
  int32_t err = 0;
  xb_set_logical(ret, letter && xb_platform_drive_exists(letter) && xb_platform_chdir(drive, &err));
}

/* DiskName(): the current drive's letter, "" without one (platform.h). */
void xbf_DISKNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  char letter = (char)xb_platform_drive();
  xb_set_str(ret, xb_str_new(&letter, letter ? 1 : 0));
}

/* FSetDevMod( nHandle, nMode ): the handle's mode before, FD_RAW (fileio.ch): the runtime reads and writes the bytes
 * of every handle as they are, on every system, so no handle is ever FD_COOKED and nothing changes. */
void xbf_FSETDEVMOD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, FD_RAW);
}

/* NetName(): the computer's name on the network, "" without one. */
void xbf_NETNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  char *name = xb_platform_host_name();
  xb_set_str(ret, name ? xb_str_new(name, strlen(name)) : xb_str_empty());
  free(name);
}

/* DefPath(): SET DEFAULT's directory with a separator after it, "" when none is set (core/file.h). */
void xbf_DEFPATH(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  char *dir = xb_file_new_path(ctx, "", 0, NULL);
  xb_set_str(ret, xb_str_new(dir, strlen(dir)));
  free(dir);
}

/* __FilePlaces( cName, [cExt] ): the paths where a file of the name (with cExt added when it has no extension, in the
 * name's case) is looked for, in order (core/file.h): the first is where one is made. For File(), __Dir()
 * (rtl/files.prg) and the form files of REPORT FORM and LABEL FORM (rdd/forms.prg). */
void xbf___FILEPLACES(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_array(ret, xb_array_alloc(0));
  const char *name = path_arg(argc, argv, 0), *ext = path_arg(argc, argv, 1);
  if (!name) return;
  char *path;
  for (uint32_t i = 0; (path = xb_file_place(ctx, name, strlen(name), ext, i)) != NULL; ++i) {
    xb_array *list = ret->v.p;
    xb_array_resize(list, (uint64_t)i + 1);
    xb_set_str(&xb_array_items(list)[i], xb_str_new(path, strlen(path)));
    xb_gc_write_item(list, i);
    free(path);
  }
}

/* The source of __CopyFile() opened (found through SET DEFAULT and SET PATH) in `*f`: 0 after its error, EG_OPEN 2012,
 * was defaulted. */
static int copy_source(xb_ctx *ctx, const char *name, xb_file *f) {
  char *path = xb_file_found_path(ctx, name, strlen(name), NULL);
  int opened = 0;
  for (uint16_t tries = 1; !opened; ++tries) {
    int32_t err = 0;
    opened = xb_shared_plain_open(path, FO_READ | FO_SHARED, f, &err);
    if (!opened && xb_error_file(ctx, "__COPYFILE", EG_OPEN, 2012, path, err, tries) != 2) break;
  }
  free(path);
  return opened;
}

/* The target of __CopyFile() made anew (where SET DEFAULT says) in `*f`, unless making it would empty a file in use:
 * the source's file (5, as DOS refuses it), or one the console writes to, the alternate, printer or a TO FILE file (the
 * sharing violation 32, where Clipper writes over it under the console). 0 after its error, EG_CREATE 2012, was
 * defaulted. */
static int copy_target(xb_ctx *ctx, const char *name, xb_file from, xb_file *f) {
  char *path = xb_file_new_path(ctx, name, strlen(name), NULL);
  int made = 0;
  for (uint16_t tries = 1; !made; ++tries) {
    int32_t err = XB_FERR_ACCESS;
    int source = xb_file_is(from, path), console = !source && xb_console_writes_to(path);
    if (console) err = XB_FERR_SHARING;
    made = !source && !console && xb_shared_plain_create(path, FC_NORMAL, f, &err);
    if (!made && xb_error_file(ctx, "__COPYFILE", EG_CREATE, 2012, path, err, tries) != 2) break;
  }
  free(path);
  return made;
}

/* __CopyFile( cSource, cTarget ) (COPY FILE): copies the file's bytes to a new file (one there replaced); NIL, .F.
 * after an error that was defaulted or a read or write that failed. Names that are not strings are BASE/2010.
 * FError() is left alone. */
void xbf___COPYFILE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 2 || argv[0].type != XB_T_STRING || argv[1].type != XB_T_STRING) {
    xb_error_in(ctx, "__COPYFILE", NULL, EG_ARG, 2010, "__COPYFILE", 0, argc, argv);
    return;
  }
  xb_set_logical(ret, 0);
  const char *source = xb_item_cstr(&argv[0]), *target = xb_item_cstr(&argv[1]); /* a NUL ends a name */
  xb_file from, to;
  if (!copy_source(ctx, source, &from)) return;
  int copied = copy_target(ctx, target, from, &to);
  int32_t err = 0;
  if (copied) {
    enum { CHUNK = 65536 };
    char *chunk = malloc(CHUNK);
    if (!chunk) xb_gc_fatal("out of memory");
    int64_t got;
    while ((got = xb_platform_file_read(from, chunk, CHUNK, &err)) > 0 &&
           xb_platform_file_write(to, chunk, (size_t)got, &err)) {
    }
    free(chunk);
    copied = xb_shared_plain_close(to, &err) && got == 0;
  }
  xb_shared_plain_close(from, &err);
  if (copied) xb_set_nil(ret);
}
