/* A table's files as files: dbExists(), dbDrop() and dbRename() (docs/rdd.md#a-tables-files). A table goes with its
 * memo file and its production order file, all found as USE finds the table (SET DEFAULT, SET PATH: core/file.h), and
 * the set is erased or renamed under the registry's lock, never while an area of the program has one of them open
 * (core/shared_file.h). */
#include "rdd/rdd.h"

#include "core/file.h"
#include "core/shared_file.h"
#include "rdd/index.h"
#include "rdd/memo.h"

#include <stdlib.h>
#include <string.h>

/* The files of one table or order bag: the first is the table (or the bag), the others its memo file and production
 * order file, those the driver has. */
enum { FILES_MOST = 3 };
typedef struct table_files {
  char *path[FILES_MOST];
  uint32_t n;
} table_files;

static void files_free(table_files *t) {
  for (uint32_t i = 0; i < t->n; ++i) free(t->path[i]);
  t->n = 0;
}

/* The files of the table at `table` (its path, malloc'ed: taken) for driver `rdd`, or of the order bag at `table`
 * (`bag`). A driver whose table is its memo file (DBFBLOB's .dbv) has no other. */
static void files_of(xb_ctx *ctx, const xb_rdd *rdd, char *table, int bag, table_files *t) {
  t->n = 0;
  t->path[t->n++] = table;
  if (bag) return;
  if (rdd->memo && strcmp(rdd->ext, rdd->memo->ext) != 0) t->path[t->n++] = xb_dbf_memo_path(ctx, table, rdd->memo);
  if (rdd->index && rdd->index->tagged) t->path[t->n++] = xb_file_path_replace_ext(table, rdd->index->ext);
}

/* The argument error of the three functions (DBCMD/2019, as the reference raises it). */
static void bad_argument(xb_ctx *ctx, const char *fn, uint32_t argc, xb_item *argv) {
  if (!xb_pending(ctx)) xb_error_of(ctx, XB_DBCMD, EG_ARG, 2019, fn, NULL, 0, 0, argc, argv, 0, NULL);
}

/* What the operation is about: the order bag `index` when it is given, else the table (argument 0), placed as SET
 * DATABASE says (xb_db_place_name; `write`: to change it), with the driver argument `driverK` (the default one without
 * it) as the tables it opens get it (DBFMEMO's over the super driver MemoSetSuper() named) in `*rdd`. Its path, found
 * with the extension of a bag or of the driver's tables added when it has none, in `*path` (malloc'ed); whether it is
 * a bag. 0 with nothing to do (the result .F., FError() as it was): an empty name, a driver whose tables are no files
 * (one written in xBase), a bag of a driver without orders; or a table that is no name, or no driver (an argument
 * error, raised), or one the database gives no place (its error raised). */
static int named(xb_ctx *ctx, const char *fn, uint32_t driverK, const xb_str *index, int write, uint32_t argc,
                 xb_item *argv, const xb_rdd **rdd, char **path, int *bag) {
  xb_db_place table, file;
  xb_set_nil(&table.held);
  xb_set_nil(&file.held);
  xb_gc_root_push(ctx, &table.held);
  xb_gc_root_push(ctx, &file.held);
  *bag = index && index->len;
  const xb_str *driver = xb_db_str_arg(argc, argv, driverK);
  int ok = xb_db_place_name(ctx, xb_db_str_arg(argc, argv, 0), driver, 1, write, &table) &&
           (!*bag || xb_db_place_name(ctx, index, driver, 0, write, &file));
  *rdd = ok && table.rdd ? xb_rdd_dbfmemo_now(table.rdd) : NULL;
  const xb_str *name = *bag ? file.name : table.name;
  if (ok && (!*rdd || !table.name)) bad_argument(ctx, fn, argc, argv);
  ok = ok && *rdd && table.name && name->len && (*rdd)->ext && (*rdd)->ext[0] && (!*bag || (*rdd)->index);
  if (ok) *path = xb_file_found_path(ctx, xb_str_data(name), name->len, *bag ? (*rdd)->index->ext : (*rdd)->ext);
  xb_gc_root_pop(ctx, 2);
  return ok;
}

/* dbExists( cTable, [cIndex], [cDriver] ): whether the table (with cIndex: the order bag) is there as a file, found as
 * USE (SET INDEX) finds it, with the extension of the driver's tables (bags) added to a name without one. */
void xbf_DBEXISTS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  const xb_rdd *rdd;
  char *path;
  int bag;
  if (!named(ctx, "DBEXISTS", 2, xb_db_str_arg(argc, argv, 1), 0, argc, argv, &rdd, &path, &bag)) return;
  xb_set_logical(ret, xb_file_exists(path));
  free(path);
}

/* dbDrop( cTable, [cIndex], [cDriver] ): erases the table with its memo file and production order file (with cIndex:
 * the order bag alone); .T. when the table (bag) was there and nothing of it is left, which sets FError() to 0, else
 * FError() tells why (32: a file an area has open; nothing is erased then). */
void xbf_DBDROP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  const xb_rdd *rdd;
  char *path;
  int bag;
  if (!named(ctx, "DBDROP", 2, xb_db_str_arg(argc, argv, 1), 1, argc, argv, &rdd, &path, &bag)) return;
  table_files t;
  files_of(ctx, rdd, path, bag, &t);
  int32_t err = 2;
  int ok = xb_file_exists(t.path[0]) && xb_shared_erase_all((const char *const *)t.path, t.n, &err);
  files_free(&t);
  ctx->env->file_error = ok ? 0 : err;
  xb_set_logical(ret, ok);
}

/* The path `name` (`len` bytes) gives a file that replaces the one at `old`: in `old`'s directory when it has none of
 * its own, with `ext` added when it has no extension (malloc'ed). */
static char *renamed(const char *old, const char *name, size_t len, const char *ext) {
  char *file = xb_file_path_with_ext(name, len, ext);
  size_t start, stem;
  xb_file_name_parts(file, strlen(file), &start, &stem);
  if (start) return file;
  size_t oldStart, oldStem, n = strlen(file);
  xb_file_name_parts(old, strlen(old), &oldStart, &oldStem);
  char *path = malloc(oldStart + n + 1);
  if (!path) xb_gc_fatal("out of memory");
  memcpy(path, old, oldStart);
  memcpy(path + oldStart, file, n + 1);
  free(file);
  return path;
}

/* dbRename( cTable, [cIndex], cNewName, [cDriver] ) (without cNewName, the second argument is the new name and the
 * table is renamed): renames the table with its memo file and production order file (with cIndex: the order bag alone)
 * to cNewName, in the table's directory when cNewName has none, with the extension added when it has none. .T. when
 * all of them were renamed, which sets FError() to 0; else FError() tells why, and nothing is renamed (32: a file an
 * area has open; 5: a file of a new name is there, which is not replaced). */
void xbf_DBRENAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  const xb_rdd *rdd;
  const xb_str *index = xb_db_str_arg(argc, argv, 1), *newName = xb_db_str_arg(argc, argv, 2);
  if (!newName) { /* dbRename( cTable, cNewName, , [cDriver] ) */
    newName = index;
    index = NULL;
  }
  char *path;
  int bag;
  if (!named(ctx, "DBRENAME", 3, index, 1, argc, argv, &rdd, &path, &bag)) return;
  if (!newName || !newName->len) {
    free(path);
    if (!newName) bad_argument(ctx, "DBRENAME", argc, argv);
    return;
  }
  table_files from, to;
  files_of(ctx, rdd, path, bag, &from);
  files_of(ctx, rdd, renamed(path, xb_str_data(newName), newName->len, bag ? rdd->index->ext : rdd->ext), bag, &to);
  int32_t err = 2;
  int ok = xb_file_exists(from.path[0]) &&
           xb_shared_rename_all((const char *const *)from.path, (const char *const *)to.path, from.n, &err);
  files_free(&from);
  files_free(&to);
  ctx->env->file_error = ok ? 0 : err;
  xb_set_logical(ret, ok);
}
