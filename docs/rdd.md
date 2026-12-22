# Databases

The work areas and the database drivers (RDDs, Clipper's replaceable database drivers): tables, memos, indexes, locking,
and the commands and functions over them. Done: work areas, the driver interface and the drivers' registry (drivers
written in C or in xBase), `DBF` tables with `DBT` (dBASE III and IV), `FPT`, `DBV` and `SMT` memos (values of every
type in FlexFile and SIx memo files, values by pointer and the root), Clipper 5.3's `DBFMEMO` and `DBFBLOB`, the
reference's `DBFFPT`, `DBFDBT` and `DBFSMT`, SIx's `DBFNSX` and `SIXCDX`, `NTX`, `NDX`, `CDX` (and SIx's form of it),
`MDX` and `NSX` orders (indexes), relations, HiPer-SEEK full-text indexes, copies to and from tables and text files,
`LIST` and `DISPLAY`, sharing and locks, the information functions and the database settings, the compiler's field
references and the commands over them. The rest of this document marked *(planned)* is the plan the work follows.

Goals: Clipper's behavior, and files that Clipper programs and the reference read and write at the same time as xbase
programs (the same bytes on disk, the same locks), on every platform and byte order; drivers that can be added without
touching the rest (SQL engines later), each as a library when it needs one.

## Work areas

`runtime/src/rdd/` (portable C; `rdd.h` declares what the files share):

- `area.c`: each environment's table of work areas (`xb_env.areas`, by number from 1, growing as needed;
  `xb_env.areaCurrent` starts at 1), aliases (upper case; any letter case finds them), and the navigation the language
  sees on top of a driver's raw records: records that are deleted (under `SET DELETED`, `Set( _SET_DELETED )`) or that
  the filter rejects are skipped; `BOF` and `EOF`; going to a record that is not there (0, past the last) leaves the
  blank record after the last current with both `Bof()` and `Eof()` true; a record that cannot be read leaves it there
  too. A backward `SKIP` with no record before that shows ends on the first record that shows, with `Bof()` true; with
  none at all (an empty table, or every record hidden) it ends on that blank record with `Bof()` true and `Eof()` false,
  which `SKIP 0` keeps and any other move ends (a scope walk visits that record). The order of
  navigation is the controlling order's when there is one ([Orders](#orders)), the record order otherwise. Any move, and
  `dbAppend`, makes `Found()` false. The filter, its text and the last `LOCATE`'s condition are roots of the collector
  (`xb_areas_mark`). Every table is written and closed when the program ends (`xb_program_run`), whatever ended it,
  and when a flow ends, also the tables code the closes run opens meanwhile (a trigger's events: [SIx
  tables](#six-tables)), pass after pass; past eight passes an opening is refused (the driver's `Open error`), so the
  end comes with every table written. An area is free before the error of a close that failed is raised.
- Code that runs blocks over an area (navigation through a filter, the scope walk, `LOCATE`, `CONTINUE`, `dbEval`)
  pins it (`xb_area_pin`): a block that closes the area, or closes it and opens another table there, ends the command
  where it is, and the area's memory lives until the command lets go of it.
- `dbcmd.c`: the database functions ([coverage.md](coverage.md) lists them), and `__dbPack`, `__dbZap`, `__dbLocate`,
  `__dbContinue`, which the commands use, and `__dbShown()` (whether the current record is one the navigation stops on:
  not the blank one after the last, and let show by `SET DELETED` and the filter; the browses use it). On an area with
  no table, the functions that only tell something give a neutral value (`RecNo()` 0, `Eof()` and `Bof()` `.T.`,
  `FieldGet()` NIL, `Alias()` `""`, `FieldPut()` nothing); those that move or change are `DBCMD/2001` `Workarea not in
  use` (generic code `EG_NOTABLE`). `FieldLen()`, `FieldDec()` and `FieldType()` take the field's number or name and
  give 0, 0 and `""` for none. The functions that only act give `NIL`, as Clipper's (`dbUseArea()`, `dbSetOrder()`,
  `ordCondSet()`, ...: `tests/run/rdd_returns.prg`); where Clipper's leave a value behind (`ordCreate()`,
  `ordListAdd()`, `dbCloseArea()`, `dbClearRelation()`) xbase gives `NIL`, as its documentation says, and `ordKeyGoto()`
  whether it moved (Clipper's gives 1). `dbEval( bBlock, [bFor], [bWhile], [nNext], [nRecord], [lRest] )` and the
  commands with a scope (`DELETE`, `RECALL`, `REPLACE`, `LOCATE`, `COUNT`, `SUM`, `AVERAGE`) share one scope walk: from
  the top, unless `WHILE`, `NEXT n` or `REST` start it at the current record or `RECORD n` names the one record; `WHILE`
  stops at the first record that fails it, `NEXT n` on the last record it took (none for `n` below 1); a walk that
  starts at the end a backward skip left with `Eof()` false visits that blank record, as Clipper's does, except that
  `COPY TO`, `SORT` and `TOTAL` copy nothing from it (Clipper's copies it, with values assigned there: a blank record
  never reaches a file in xbase). `AVERAGE` counts the records in the memory variable `__Avg`, as Clipper's does (no
  record: the averages are 0, the zero divisor's default).
- A table opened `READONLY` takes no write: `FieldPut`, assignments to fields, `dbDelete`, `dbRecall`, `dbAppend`,
  `__dbPack` and `__dbZap` are `DBFNTX/1025` `Write not allowed` (generic code `EG_READONLY`), and nothing changes.
- `field.c`: the field references of compiled code (below) and `__AreaEval( xArea, bBlock )`, which evaluates
  `alias->( expr )`.
- `dbf.c`: the `DBF` driver, with its memos in `dbt.c`, `dbt4.c`, `fpt.c` and `smt.c` behind `memo.h`
  ([Files](#files)), and the values of FlexFile memos in `flex.c`; `blob.c`: Clipper 5.3's FlexFile drivers, `DBFBLOB`
  and `DBFMEMO` ([Drivers](#drivers)).
- `order.c`, `index.h`, `index.c`, `ntx.c`, `ndx.c`, `cdx.c`, `mdx.c`, `nsx.c`, `ifile.c`, `pages.c`, `ordcmd.c`:
  orders, the interface of their files' formats and the keys NDX, CDX and NSX share (numbers and dates as doubles), NTX,
  NDX, CDX (SIx's form too), MDX and NSX files, what the formats share of an index file (its pages kept in memory and
  the lock held across an operation of a shared file), the pages of files kept in memory (index pages, and `dbf.c`'s
  records: [Performance](#performance)) and the functions ([Orders](#orders)).
- `relation.c`: relations between areas and their functions ([Relations](#relations)).
- `hsx.c`: HiPer-SEEK full-text indexes, their files and functions; `hs_Filter()` fills an area's record map, which
  `area.c` keeps and reads ([HiPer-SEEK indexes](#hiper-seek-indexes)).
- `transfer.c`, `transfer.prg`, `text.c`: the copies between files and the text file drivers ([Copies between
  files](#copies-between-files)); `list.prg`: `LIST` and `DISPLAY` ([LIST and DISPLAY](#list-and-display));
  `forms.prg`: `REPORT FORM` and `LABEL FORM` ([REPORT FORM and LABEL FORM](#report-form-and-label-form)).
- `drivers.prg`, `objdriver.c`, `objindex.c`: drivers written in xBase and their orders ([Drivers written in
  xBase](#drivers-written-in-xbase)).
- `tables.prg`, `query.c`: the `DBF` engine of the common data layer and an alias as an object ([data.md](data.md)).
- `tablefiles.c`: a table's files as files, `dbExists`, `dbDrop`, `dbRename` ([A table's files](#a-tables-files)).
- `sixtables.c`, `six.prg`, `sixcodec.c` (`six.h`): SIx's functions of tables, memos, locks, encryption, compression
  and triggers ([SIx tables](#six-tables)).

Names: `dbUseArea` and `dbCreate` take the table's name with `.dbf` added when it has no extension (`.DBF` to a name in
upper case, and found in any letter case: [runtime.md](runtime.md#files)), and its alias is the file name without
directories and extension unless one is given. An alias another area has, trailing blanks dropped, is `DBCMD/1011`
`Alias already in use` (`EG_DUPALIAS`) before the file is opened. Once the table is open (an `Open error` comes first),
the alias must be a name (a letter or `_`, then letters, digits and `_`), else `DBCMD/1010` `Illegal characters in
alias` (`EG_BADALIAS`); a letter that names an area (`A` to `K`, and `M`, the memory variables) is `DBCMD/1011`; either
closes the table again. `USE ... NEW` and `dbUseArea( .T., ... )` select the lowest free area, which stays current even
when the table cannot be opened; `dbCreate( ..., lNewArea )` leaves the area current before current then. `SELECT`,
`dbSelectArea`, `Select( cName )` and `alias->` take a number (`SELECT 0`: the lowest free area) or a string read as
`xb_area_named` reads it: digits after blanks are a number (what follows them is ignored), else, trailing blanks aside,
one of the letters `A` to `K` is area 1 to 11, else an alias; any other name is `BASE/1002` `Alias does not exist`,
which may be retried (`Select()` gives 0).

Errors carry the subsystem of what raised them (`xb_error_of` in [runtime.md](runtime.md#errors-and-pending-requests)):
`DBCMD` for the functions, the driver's name (`DBFNTX`) for the table. A table that cannot be opened is `DBFNTX/1001`
`Open error` with the file's path (in `SET DEFAULT`'s directory when the name has none and `SET PATH`'s do not have it
either: [runtime.md](runtime.md#files)) and its `FError()` code (its memo file, `DBFNTX/1002` with the memo file's
name), which may be retried (the default leaves the area free); writing a value of the wrong type to a field is
`DBFNTX/1020` `Data type error`, a number too wide for it `DBFNTX/1021` `Data width error` (the field gets stars, as
the reference writes), both with the value in `args` and a default that leaves the field as it is; an assignment of
NIL is a wrong type, while `FieldPut( n, NIL )` writes nothing. `dbCreate` with a structure that is not one (field
names missing or repeated), or one the driver cannot make, is `DBCMD/1014`.

Where xbase does not follow the reference (each checked by `tests/run/rdd_checks.prg`, `rdd_select.prg`, `rdd_memo.prg`,
`rdd_macro.prg` and `rdd_lifetime.prg`):

- `dbCreate` takes a field's name in upper case, the blanks around it left out (as Clipper's: `CREATE ... FROM`'s names
  come padded), only the types the driver writes (`C`, `N`, `F` (a number, read and written as `N`), `D`, `L`, `M`) and
  at least one field (`DBFBLOB`, which keeps no table, takes any structure, none too, as Clipper's); the reference
  creates a table from an empty structure or one with a type it cannot use. A memo field of a `DBT` table is always 10
  bytes, the block number as text (the reference also makes one of 4 bytes, a binary number, when asked; an `FPT`
  table's is 4 bytes when asked for exactly 4: [Files](#files)); a date field is 8 bytes and a logical 1, whatever the
  width asked (the reference writes the width asked, which cannot hold the value). A character field takes 1 to 65535
  bytes and a number's decimals leave room for a digit and the point (`N(4,2)`, not `N(4,3)`, as dBase); the reference
  creates fields of no width and numbers with no room for the point.
- A memo's value stays `M` for `ValType()` in every copy ([runtime.md](runtime.md#values)); the reference makes it `C`
  when it is stored in a variable, an element or a hash, returned, or taken by `FOR EACH`, and keeps it elsewhere.
- A value of the wrong type for a memo field names the field, as for the other types (the reference names the
  `.dbt`).
- A `.dbt` shorter than its header's 4 bytes is an `Open error` (the reference opens it).
- `__dbLocate` on an area with no table is `2001`, as every other function; the reference's subcode is `35`.
- The same table opened twice under its alias is `Alias already in use`, the alias checked before the file is
  opened, whether the table is open exclusively or shared (the reference gives the `Open error` of a table open
  exclusively).
- `dbSelectArea( "M" )` is `Alias does not exist`; the reference selects an area past the last.
- A table with a field of no bytes is an `Open error` (general failure, 31), as one with a date that is not 8 bytes
  is in both.
- `alias->( expr )` brings the work area current before back also when the expression fails; an alias that names no
  area is `BASE/1002` also when it is an expression's value (the reference evaluates `( expr )->( ... )` in the current
  area then); an alias expression is evaluated once in `+=` and `++` (the reference evaluates it twice in a macro).

## Field references

The compiler resolves names; the runtime finds fields by name when the code runs.

- `alias->name` is a field of the work area the alias names; `FIELD->name` (and `_FIELD->name`) one of the current area;
  `FIELD->alias->name` one of the alias's. After `FIELD->` or `_FIELD->` an inner alias decides, as in Clipper:
  `FIELD->FIELD->name` is the current area's field and `_FIELD->M->name` a memory variable, so `REPLACE FIELD->name WITH
  x` and `REPLACE M->name WITH x` work (REPLACE puts `_FIELD->` before its target). `( expr )->name` takes the area from
  the expression's value (an alias, or a number from 1), and so does a macro before `->` (`&cAlias->name`,
  `&cAlias.->name`, `&( expr )->name`: the text is the alias, not compiled). `M->name` and `MEMVAR->name` are memory
  variables. A macro after the arrow names the field (or variable) when the code runs (`FIELD->&cName`, `alias->&cName`,
  `&cAlias->&cName`, `FIELD->alias->&( expr )`, `M->&cName`; `REPLACE &cName WITH x` makes `_FIELD->&cName := x`): it is
  the macro of the text the alias and the name make (`"alias->" + cName`), read and assigned as any macro; `( expr
  )->&name` is not supported (the area there is a value, not text).
- `alias->( expr, ... )` (also `( expr )->( ... )` and `&cAlias->( ... )`) evaluates the expressions with that area
  current and gives the last one's value: the compiler makes it `__AreaEval( alias, {|| expr, ... } )`.
- `FieldBlock( cName )` (`field.c`) gives a block that reads field `cName` (any letter case) of the area current when
  it runs and, called with a value that is not NIL, assigns it and gives it: `xb_field_get`/`xb_field_set` with the
  block's own cache, so a field the area does not have is `BASE/1003`, and one written at the end is kept as above.
  `FieldWBlock( cName, nArea )` does the same in area `nArea`, whatever area is current. Neither looks at the field
  when it makes the block (Clipper's rule: any name gives one); a name that is not a string, or an area that is not a
  number, gives NIL.
- `FIELD name, ... [IN alias]` declares fields as `MEMVAR` declares memory variables: before the first function for
  the whole file, or in a function; the names are then fields of the alias's area (the current one without `IN`).
- An undeclared name (no `LOCAL`, `STATIC`, parameter, `MEMVAR` or `FIELD`) is read as a field of the current work
  area when it has one, else as a memory variable (Clipper's rule); assigning it assigns the memory variable.
- A reference that finds no field is `BASE/1003` `Variable does not exist` (the field's name), one whose alias names no
  area `BASE/1002` (the alias); both may be retried. A field written while the area is at its end (the blank record
  after the last) is kept in the area (`xb_area.endValues`, as the field stores it: a FlexFile memo any value it holds;
  its errors and a shared table's lock as for a record: `RLock()` there or `FLock()`) and read back until the area
  moves, as Clipper keeps it in its record buffer; it never reaches the file (Clipper's writes it under a lock in a
  shared table). `DELETE` there marks nothing and asks for no lock. Compiled code calls `xb_field_get`, `xb_field_set`
  and `xb_mv_field` ([runtime.md](runtime.md#work-areas)), each reference with a cache of its own (`xb_field_cache`, one
  64-bit word): the work area it found the field in, by number, and the field's position, which a table opened later
  (each one has a different `generation`) makes it look up again. So `alias->name` finds its area without searching the
  aliases while that opening lasts (an alias in a variable, `( cAlias )->name`, is looked up each time). The macro
  compiler reads the same forms ([runtime.md](runtime.md#macro-operator)).

## Orders

An order (an index) keeps the records in the order of a key: `order.c` makes keys and keeps the entries up to date,
`ordcmd.c` has the functions. An area has a list of orders open and a controlling one (`xb_area.order`, 0 for the
record order).

An order is a tag of an order file, a bag (`xb_order_bag`, shared by the area's orders in it and closed with the last of
them), in its driver's format (`xb_rdd.index`, `index.h`): NTX (`ntx.c`, one order per file, named by the file), NDX
(`ndx.c`, dBASE III's, one order per file) CDX (`cdx.c`, the named tags of one file) or MDX (`mdx.c`, dBASE IV's, the
same); a driver written in xBase that keeps orders has the format of no files `objindex.c`, whose bags and tags are its
table's ([Drivers written in xBase](#drivers-written-in-xbase)). The format has the keys (their length for a value, a
value's key bytes, a key's value again, their comparison in the order's order, and whether its file stores a descending
order the other way round), the files (open with their tags, build a tag from sorted entries, remove a tag, flush,
close, and a hold of the file's lock across several operations) and each tag's cursor (first, last, next, prev, seek,
find, the counts and the n-th entry, the entry's key, an entry
replaced by another); every cursor operation works in the order's own order, whatever the file stores. A record's change
evaluates every order's new key first, then moves the entries that changed bag by bag, each bag's lock held once for all
its orders (an order whose new key could not be had stops the change for it and the orders after it; an error of the
file is raised once the lock is let go, so that its handler may do anything, closing the area included).

- `INDEX ON <key> TO <file> [FOR <cond>] [ALL] [WHILE <cond>] [NEXT <n>] [RECORD <n>] [REST] [EVAL <block>] [EVERY <n>]
  [UNIQUE] [DESCENDING] [ADDITIVE] [USECURRENT] [CUSTOM] [NOOPTIMIZE]` (`ordCondSet()` then `ordCreate()`; `NOOPTIMIZE`
  asks nothing here, `CUSTOM` below; Clipper's `dbCreateIndex()` too) evaluates the key of the records it takes (the
  condition's only), builds the file and opens it as the controlling order; then the first record. The other orders stay
  open while it is built and close after it unless `ADDITIVE`. Which records (`collect` in `order.c`): with no scope
  clause, or `ALL`, every record, deleted and filtered ones included, in record order. `RECORD n` takes that record;
  `NEXT n`, `REST` and `WHILE` start at the current record (`ordCondSet()`'s 7th argument, which the command gives as
  `RecNo()`), `USECURRENT` at the controlling order's first record in its scope; those walk the controlling order (the
  record order without one) raw: deleted and filtered records are taken, and a record the order has no entry for ends
  the walk. `WHILE` ends it at the first record it rejects, `NEXT` after n records. The `EVAL` block runs after the
  first record taken and then after every `EVERY` more (not after `NEXT`'s last one), with the area current; anything
  but `.T.` ends the build, which keeps the records taken so far. Records appended while the build runs are not taken;
  in record order, blocks that move the record do not change which records are taken. A record's key is the one it has
  when taken: a block that changes records the build has taken leaves their entries as they were. The order is not in
  the area's list while it is built (blocks that run meanwhile do not see it). The key's type and length come from the
  value of the record the build starts at (the first, or the scope's; the blank record's when there is none): a string's
  length (cut to 256 bytes for NTX and NDX, 240 for CDX; an empty one is `DBFNTX/1021` `Data width error`), a number's
  `Str()` length and decimals, 8 for a date, 1 for a logical; another type is `DBFNTX/1026` `Data type error`. `UNIQUE`
  (default `SET UNIQUE`) keeps the first record of each key. `ordCondSet( [cFor], [bFor], [lAll], [bWhile], [bEval],
  [nEvery], [nStart], [nNext], [nRecord], [lRest], [lDescend], [lCompound], [lAdditive], [lCurrent], [lCustom],
  [lNoOptimize] )` keeps these settings (`xb_order_conditions`) for the next order made in the area and gives `NIL`, as
  Clipper's (whose documentation says `lSuccess`); `lCompound` is NTX's one order per file. `_dtxCondSet( cFor, bFor )`,
  Clipper's internal function of its first condition settings, is `ordCondSet( cFor, bFor )` giving `NIL` (its other
  arguments are not taken).
- Files of tags (CDX, MDX): `INDEX ON <key> TAG <name> [TO <file>]` (`ordCreate( [cFile], cTag, ... )`) adds tag
  `<name>` to the file, replacing a tag of that name (its order closed, the new one in its place in the list); without
  `TO` the file is the table's production file, its name with the format's extension in its directory. `INDEX ON <key>
  TO <file>` without `TAG` makes the file anew (its orders open in the area closed first) with one tag named as the
  file. A tag left alone in its file by the replacement makes the file anew. A production file made in an area that did
  not have it open sets the flag of byte 28 of the table's header (bit `0x01`); `USE` opens the production file with the
  table when it exists (first in the list, no order controlling), and `ordListClear()`, `CLOSE INDEXES`, `SET INDEX TO`
  and `INDEX ON` without `ADDITIVE` keep its orders open. An order added to a file the area has open comes after that
  file's other orders. `ordDestroy( xOrder, [cFile] )` and `DELETE TAG <name> [IN <file>] [, ...]` take a tag out of its
  file and close its order; a file left without tags (an NTX file always) is erased, and the production file's erasure
  clears the header's flag. `SET AUTOPEN OFF` (`Set( _SET_AUTOPEN )`) keeps `USE` from opening the production file, and
  `SET AUTORDER TO <n>` (`_SET_AUTORDER`, 0 by default) makes its order n controlling when `USE` opens it, then its
  first record (none when the file has no order n). Clipper's DBFMDX takes neither setting: its production file always
  opens, none of its orders controlling (`xb_index_format.alwaysOpens`), and so does xbase's. `ordCount( [cFile] )`
  counts the area's orders (in the file). `REINDEX` makes each CDX file anew with its tags in their order (the first one
  makes the file, the others are added), each as it was described (its conditions, the partial flag cleared); when one
  fails, the orders after it in its file close with it (the file holds them no more; the reference keeps them open on
  tags its file no longer has). A tag is partial when built with `WHILE`, `NEXT`, `RECORD`, `REST` or `USECURRENT`, as
  Clipper 5.3's `DBFCDX` marks it (a `FOR` condition alone does not; `tests/run/rdd_partial_flag.prg`). A tag is added
  to an existing file only when it is a CDX file this reader takes; an empty file is made anew, another one is an error
  (the reference makes any file it cannot read anew, losing what it holds).
- `SET INDEX TO <files>` (`ordListClear()` and `ordListAdd()`), `USE ... INDEX <files>` (`dbSetIndex()`): an order
  opened when none is controlling becomes the controlling one, and the first record current; a file open already is
  not opened again; one that cannot be is `DBFNTX/1003` `Open error`, which may be retried. The key's type is the
  current record's value's; the key and condition are compiled from their text.
- `SET ORDER TO <n>` (`ordSetFocus()`, which gives the name before; `dbSetOrder()`, which gives `NIL` as Clipper's)
  chooses the controlling order and leaves the record where it is (0: the record order); `ordListClear()`, `CLOSE
  INDEXES` close the orders. `REINDEX [EVAL <block>] [EVERY <n>]` (`ordListRebuild()`, `dbReindex()`), `PACK` and `ZAP`
  build every order again from all the records (`REINDEX`'s `EVAL` as `INDEX ON`'s, for each order); then the first
  record. When an order's key or the `EVAL` block fails meanwhile, that order is closed and the ones after it stay as
  they were.
- Scopes: each order has a top and a bottom bound (`xb_order_scope`). `ordScope( nScope, [xValue] )` gives the
  controlling order's bound before (0 top, 1 bottom; `NIL` for none) and sets it to `xValue`, `NIL` clearing it;
  `nScope` 2 sets both (no value: clears both) and gives `NIL`. `SET SCOPETOP TO [x]`, `SET SCOPEBOTTOM TO [x]`,
  `SET SCOPE TO [x [, y]]` (one value: both bounds), `SET SCOPE TO , y` are `std.ch` rules over it. A bound compares
  as a prefix, as `SEEK` does; a value of another type than the key's leaves the bound off; a codeblock is evaluated
  again before each navigation (one that fails leaves the bound as it was). Setting a scope does not move the record.
  `GO TOP`, `GO BOTTOM`, `SKIP` and `SEEK` stay within it: `SKIP` past it, or from a record outside it, is the end
  (back: `Bof()` on its first record); a `SEEK` of a key outside it finds nothing, and with `SOFTSEEK` stops on the
  scope's first record when the key comes before the scope, at the end when after it.
- Positions in the scope, the filter and `SET DELETED` not counted: `ordKeyCount( [xOrder] )` the entries,
  `ordKeyNo( [xOrder] )` the current record's position (0 when it has no entry there), `ordKeyGoto( nKeyNo )` goes to
  the record of entry n of the controlling order (then forward to the first that shows; past the last: the end; below 1:
  `.F.`), `ordKeyVal()` the current record's key as a value (a number with the key's width and decimals; a CDX key's,
  which keeps none, with `SET DECIMALS`; a date, a logical; `NIL` when it has no entry). `ordSkipUnique( [nDirection] )`
  goes to the next key's first record, or back to the previous key's last one (back from the first key: the first record
  with `Bof()`). With no order they are `LastRec()`, `RecNo()`, `GO n`, `NIL` and `SKIP n`.
- The reference's order functions (`ordcmd.c`; every format; `tests/run/rdd_order_extras.prg`, checked against the
  reference on NTX and CDX):
  - `ordKeyRelPos( [nNewPos] )`: the current record's place as a fraction, (`ordKeyNo()` - 0.5) / `ordKeyCount()` (1
    at the end, 0 with no entries; no order: `RecNo()` among `LastRec()`); with nNewPos, first to the entry that
    fraction of them falls on (the first for 0 or less, the last for 1 or more), then forward to the first record that
    shows, else back to the last that does, giving the place after. Better than the reference, whose fraction is an
    estimate from the index's pages: the place is exact, by the same rule in a scope (the reference's maps the scope's
    first and last entries to 0 and 1, and gives 0 after a move).
  - `ordWildSeek( cPattern, [lContinue], [lBackward] )`: to the first record (the last) that shows whose entry's key
    starts with a match of cPattern (`*` any run, `?` one character, letter case kept: `xb_wild_match`'s prefix rule,
    `core/text.c`; so `"ban"` and `"*na"` find `banana`), from the top (bottom), or after the current record with
    lContinue; `.F.` at the end (back: on the first record with `Bof()`) when none does. It walks the order's entries
    (`xb_order_wild`, `rdd/order.c`: a custom order's keys are the program's), from the keys that start as the pattern
    does before its first `*` or `?` and up to past them. No order, or one whose keys are not strings, is `.F.` and no
    move (the reference's skips one record there).
  - `ordFindRec( nRecord, [lContinue] )`: to the record when the order has an entry for it in its scope (with
    lContinue, after the current record's entry, which must have one), else to the end (`.F.`; also without an order).
  - `ordSkipRaw( [nRecords] )` moves as `SKIP` does with the filter and `SET DELETED` aside.
  - `ordBagClear( xBag )` closes the orders of order file xBag (a name, or the file of the order at a position), `.T.`
    when there were some (the reference gives `.T.` and closes nothing when the file is the production one or not
    open).
  - `ordCustom( [xOrder], [cBag], [lNew] )` is `dbOrderInfo( DBOI_CUSTOM )`, an argument of another type taken as not
    given: the flag before the call, turned both ways (the reference's gives it after, and only turns it on).
- `SEEK <value> [SOFTSEEK] [LAST]` (`dbSeek( xKey, [lSoft], [lLast] )`, `FIND`): the first record whose key starts
  with the value's key (a string is compared for its own length: a partial key; `SET EXACT` does not change that), the
  last one with `LAST`, skipping records that do not show (`SET DELETED`, the filter); `Found()` tells whether it is
  there. Not found: the end (`Eof()`), or with `SET SOFTSEEK` the first record after where it would be (with `LAST`,
  the last one before it; none: the end). A value of another type than the key's finds nothing; no value is
  `DBCMD/1001`, no controlling order `DBFNTX/1201` `Workarea not indexed`.
- A changed record's entries move when it is written (`xb_area_hot` takes the keys before the first change of a record,
  `xb_area_cold` compares them with the keys after, before the record is written, before any navigation, on `COMMIT`
  and at closing): a key that did not change costs nothing more than its evaluation; an appended record enters with its
  keys; a record that stops meeting a condition leaves that order. `SKIP` after a change goes on from where the record
  is now. While an order's key, condition, `WHILE`, `EVAL` or scope block, or the area's filter, runs, the area's
  orders may not change: making, opening, closing them or `ordCondSet()` there is `DBCMD/1050` `Operation not
  supported` (closing the area stops what the block was for).
- Names: an order's name (`ordName()`, `ordSetFocus()`) is its tag's name, or its file's without directories and
  extension: upper case, its first 10 characters, without trailing blanks (`XB_INDEX_NAME_MAX`), and so are the names
  functions take; `ordBagName()` is the file's name as given. A file named to a function (`ordCount( cBag )`,
  `ordBagClear()`, the bag of `dbOrderInfo()`, `ordListAdd()` of a file open already) is found as `ordListAdd()` finds
  it and is the area's file of the same path or the same file on the disk (`xb_bag_name`: its identity looked up once a
  call), so another spelling of it (a letter case, another way to its directory) names it on every system. `IndexKey()`,
  `ordKey()`, `ordFor()`, `IndexOrd()`, `ordNumber()`, `ordIsUnique()`, `ordDescend()`, `ordBagExt()` and `IndexExt()`
  (`.ntx`, `.cdx`) tell the rest; an order that is not there gives the empty value. An order named 0 is the controlling
  one for `ordName()`, `ordKey()`, `ordFor()`, `ordBagName()` and `IndexKey()`, none for `ordIsUnique()`, `ordDescend()`
  and `ordSetFocus()`, as in the reference.
- Custom orders: `INDEX ON ... CUSTOM` (`ordCondSet()`'s `lCustom`) makes an empty order whose entries are the
  program's. `ordKeyAdd( [xOrder], [cBag], [xKey] )` adds the current record's entry of key `xKey` (its key by default)
  and `ordKeyDel()` removes it, each when the record meets the order's condition (its scope does not matter):
  `ordKeyAdd()` gives `.T.` also when that changes nothing (the entry is there already, a key of another type than the
  order's), `ordKeyDel()` `.F.` when there is no such entry, as Clipper's; both `.F.` at the end of the table and with
  no such order; an order that is not custom is the driver's `1052` `Argument error`. An entry already there is not
  added twice (Clipper's DBFCDX sometimes adds it again). No change of a record moves its entries; `REINDEX`, `PACK`
  and `ZAP` build it from the records as any other order, and it stays custom: CDX notes it in the tag's options (bit
  `0x04`, as Clipper's DBFCDX), so it is custom when the file opens again; `dbOrderInfo( DBOI_CUSTOM, , xOrder,
  lCustom )` makes an order of a CDX file custom or not, written into the tag's header at once (the record's change
  not yet written moves its entries first). NTX files keep no custom order (`xb_index_format.custom`): `CUSTOM` makes
  an ordinary one there, as Clipper's NTX driver does.
- `SET DESCENDING ON | OFF | (<lDescend>)` (`ordDescend( [xOrder], [cBag], lDescend )`, `dbOrderInfo( DBOI_ISDESC,
  ... )`, the controlling order or the one named) walks the order descending or ascending, whatever its file says,
  until it closes; the file does not change. What walks, seeks, counts and bounds the order sees it turned (`flip` in
  `order.c`: first and last, next and previous swapped, a bound the same key on the other side of its matches), so
  that it behaves as an order built the other way does (`tests/run/rdd_descending.prg` checks both formats against
  orders built `DESCENDING`); `ordDescend()` tells how it walks now. Clipper's NTX driver turns no order; xbase turns
  NTX's as CDX's. A scope of a descending order, built or turned, takes both its bounds, the top one first, as
  Clipper 5.3's DBFCDX does: keys `A` to `J` with `ordScope( 0, "G" )` and `ordScope( 1, "C" )` give `G`, `F`, `E`,
  `D`, `C`, and with `"C"` and `"G"` none. Clipper's DBFNTX keeps no scope (`ordScope()` changes nothing there);
  xbase's NTX orders take scopes as CDX ones do.
- Clipper keeps `INDEX ON ... CUSTOM` and `NOOPTIMIZE`, the `SET SCOPE` commands and `SET DESCENDING` as rules of its
  `ord.ch`. Here they are `std.ch`'s, there for every program, and `ord.ch` holds only its constants, so a program that
  includes it, as Clipper's programs do, gets every rule once (`tests/pp/ord_ch.prg`).
- Keys (`xb_order_value_key`), as Clipper's NTX makes them: a string's bytes (blanks after it, or cut); a number's `Str(
  n, len, dec )` with blanks and the sign as `0` and, when negative, each digit d as `0x5C - d` (negative numbers first,
  larger ones first); a date's `DToS()` (blanks for the empty date); `T` or `F`. Keys compare as bytes, a descending
  order's the other way round, equal keys by record number (a build that walks another order, with `USECURRENT`, `REST`,
  ..., keeps among equal keys the order the walk reaches them in, as the reference does, and `UNIQUE` the first of
  them). CDX keys: a string's bytes as NTX's; a number (and a date's day number) as a big-endian double, its sign bit
  set when not negative and every bit turned when negative (minus zero is zero); `T` or `F`; a descending tag is stored
  ascending and walked from its end; equal keys by record number always. NDX keys: a string's bytes as NTX's; a number,
  and a date's day number (0 for the empty date), as a double, kept in memory in CDX's form and in the file as it is
  (little-endian); no logical; equal keys in the order they were added. MDX keys, as dBASE IV makes them: a string's
  bytes as NTX's; a number in binary-coded decimal (12 bytes: the place of the point, the count of its digits and its
  sign, then the digits from the first that is not 0, two to a byte), the digits Str() writes with the value's decimals
  (at least 10 for a number of no decimals; a number whose text, sign and point included, is longer than 21 characters
  is the key of 0, as in Clipper), compared as numbers, so that `7` and `7.00` are one key in other bytes (keys compare
  through the format, `xb_order_cursor_matches`); a date's day number as a little-endian double, the empty date `1e100`
  (after every date); a descending tag kept in its own order; equal keys in the order they came. A logical key is
  `DBFMDX/1006` `Data type error` (`xb_index_format.types` and `typeError`), as in Clipper; a string key takes 248 bytes
  at most.
- NDX orders (`DBFNDX`, Clipper 5.3's dBASE III driver) take what dBASE III's files keep, as Clipper's driver does
  (`tests/run/rdd_ndx.prg`, whose output is Clipper's): a key of type `C`, `N` or `D` (a logical one is `DBFNDX/1026`
  `Data type error`; Clipper's ends the program with an internal error), no `FOR` condition, no `WHILE`, `NEXT`,
  `RECORD` or `REST` and no `DESCENDING` (each the driver's `Operation not supported`, subcode 0, generic code
  `EG_UNSUPPORTED`; `EVAL`, `EVERY`, `USECURRENT`, `ADDITIVE` and `UNIQUE` are taken), no custom order (`CUSTOM`
  makes an ordinary one); a `SEEK` of a value of another type than the key's is the driver's `1020` `Data type error`
  (`xb_index_format.dbase3`). A build adds the records' entries one by one in the order it takes them, as Clipper's
  does, so that the files are the same bytes. Where xbase does more than Clipper's DBFNDX (`rdd_ndx_info.prg`):
  `ordKeyCount()` (Clipper's never returns), `ordKeyNo()`, `ordKeyGoto()`, `ordKeyVal()` (a number with `SET
  DECIMALS`, as CDX's), `ordIsUnique()` (Clipper's give `NIL`), scopes, `ordSkipUnique()`, `SET DESCENDING` and the
  `dbOrderInfo()` codes work as for the other formats; `IndexExt()` and `ordBagExt()` give `.ndx` (Clipper's
  `.NDX`).

Where xbase does not follow the reference (checked by `tests/run/rdd_index_stress.prg` and the cross runs of
[Tests](#tests)): equal keys stay in record order through every change; the reference puts a key it adds after the
keys equal to it (its order of equal keys then depends on the history of changes). Both read the other's files: an
entry looked for by key and record that is not where record order puts it is looked for among its key's entries
(`tests/run/rdd_index_seek.prg` keeps such a file). A key, condition, `EVAL` or scope block that closes the area, or
would change its orders, is handled as above (`rdd_index_blocks.prg`, `rdd_index_eval.prg`); the reference fails or
reads freed memory then. `ordKeyCount()` with a codeblock bound counts for the block's value now; the reference may
give a count it made for an earlier value (`rdd_index_scope.prg`). `REINDEX EVAL` takes the pending `ordCondSet()`
`EVAL` and `EVERY` and clears the pending settings; the reference keeps them for the next order made. The order
rules above are the same for every format: the reference's CDX driver differs from its own NTX one in some of them
(it counts `EVAL` calls and walks `REST` otherwise, its `ordKeyCount()` and `ordKeyNo()` leave out filtered and
deleted records, its `ordKeyGoto( 0 )` gives `.T.`), and xbase keeps NTX's rules there.

Where xbase's DBFMDX does not follow Clipper's (Clipper 5.3, `tests/run/rdd_mdx.prg`): `ordKeyNo()`, `ordKeyCount()`,
`ordKeyVal()`, `ordDescend()` and `ordIsUnique()` answer as for the other formats (Clipper's DBFMDX gives `NIL`), and
`dbSeek( x, , .T. )` finds the last record of the key (Clipper's DBFMDX the first). A number's key keeps the decimals
`Val()` gives it (Clipper's DBFMDX counts a `Val()` result's decimals as none, in its sums and products too: `Val(
"1.25" )` is the key 1, `Val( c ) * 1.0` has 1 decimal, `Round( Val( c ), 2 )` 2), so a tag of such a key that Clipper
made gets new entries of other keys than its own from xbase; xbase keeps the value's decimals by choice (the owner's
decision). A key that fails as a logical one does makes no tag (Clipper's leaves a tag of no key in the file); an empty
key is `DBFMDX/1021` (Clipper makes a tag of keys of no bytes); a key longer than 248 bytes is cut there (Clipper's item
length wraps in a byte past 251). `INDEX ON ... TO <file>` without `ADDITIVE` keeps the production file's orders open,
as for CDX (Clipper's DBFMDX closes them). A tag made or removed in a table open shared is a `Create error` (Clipper's
`DBFMDX/1006` `Exclusive required`). Two areas of one program lock each other out as two programs do ([Inside the
process](#inside-the-process)); Clipper's areas of one program do not.

## Relations

`SET RELATION TO <expr> INTO <alias> [SCOPED] [, ...] [ADDITIVE]` (`dbSetRelation( xArea, bExpr, [cExpr], [lScoped] )`,
`ordSetRelation( xArea, bKey, [cKey] )` for a scoped one) makes the area's child follow it; without `ADDITIVE` the
area's relations go first (`dbClearRelation()`, `SET RELATION TO`). An area holds its relations in the order they were
set (`xb_area.relations`, `xb_relation`: the child's number, the block and its text, roots of the collector);
`dbRelation( [n] )` gives relation n's text and `dbRSelect( [n] )` its child's number (0 or no `n`: the first; `""` and
0 for none).

- Where the child goes: at the parent's end (`Eof()`; not the end a backward skip left with `Eof()` false, from which
  a forward skip then sends the child to its end), to its own end (`Bof()` false for a child without an order, as for
  a record number it has not; with an order both are true, as after a `GO` there); else the expression is evaluated
  with the parent current and its value sought in the child's controlling order, without soft seek (deleted and
  filtered records skipped, `Found()` telling), within a scope of that value (both bounds) for a scoped relation; a
  child without an order goes to the record of that number (`Found()` whether it is there; a value that is not a
  number: the end).
- The child moves lazily, as Clipper's drivers move it: a change of the parent's record (each step of a navigation
  included) only marks the child's move pending (`xb_area.relPending`, `relParent`), and its children's; the child
  makes it (`xb_area_settle`, the parent's own pending move first) before anything reads or changes its record: its
  position (`RecNo()`, `Eof()`, `Bof()`, `Found()`), fields, deleted mark, locks, filter, a `SKIP`, a scope walk, an
  order build, `ordKeyNo()`, `ordKeyVal()`, `ordSkipUnique()` (`xb_area_record`, `xb_db_record`, field references).
  Functions about the area itself (`Used()`, `Alias()`, `SET ORDER`, `IndexOrd()`, ...) do not make it, so a move
  pending when the controlling order changes seeks in the new one. The expression runs once per move, with the
  parent's record as it is then (a key written in the parent before the child is read moves the child there).
  `APPEND` in the parent does not move the children.
- A move of the child that does not start from its record (`GO`, `GO TOP`, `GO BOTTOM`, `SEEK`, `APPEND`) drops the
  pending move. A scoped relation's pending move is made first, there and wherever the child's scope is read or bounds
  a navigation (`ordScope()`, `ordKeyCount()`; `xb_area_settle_scoped`).
- Ending a relation (`dbClearRelation()`, closing the parent) makes the move it left pending and clears a scoped
  child's scope. Closing the child removes the relations into it (`xb_area.parents` counts them); while an area closes
  (`closing`), no relation is set from or into it.
- What an expression does to the relations it stands on is checked, not trusted: a relation is found again by its id
  after each evaluation (one an expression removed moves nothing more), the expression's own moves of its parent make
  no second move of the child (`settling`), and a relation is freed only where the children's pending moves that name
  it are dropped.
- Errors: no table in the current area, `DBCMD/2001`; an alias that names no area, `BASE/1002`, which may be retried;
  no area at the number, one closing, or no block, `DBCMD/1004`; the area itself, or a child whose relations lead back
  to it, `DBCMD/1013` (the reference refuses only the area itself; a longer cycle crashes it once the parent moves).
- The expression is evaluated with the parent current (`xb_area_eval`, as order keys are), and the area current before
  comes back also after an error in it (the reference leaves the parent current then). A relation set without text
  gives `""` to `dbRelation()` (the reference gives NIL).

## HiPer-SEEK indexes

A HiPer-SEEK index (`rdd/hsx.c`) keeps a signature of a text per entry, to find the texts that hold a value: `hs_Set()`
names the value, `hs_Next()` gives the entries whose signatures may hold it, and the program checks those
(`hs_Verify()`). The file (`.hsx`) is a format of its own, apart from the work areas and their drivers, and the same
bytes as the reference's: a file the reference wrote is read and added to, and files of every key size, case and filter
made by xbase are the reference's bytes (`tests/run/rdd_hsx_format.prg`); programs of both also read and added to each
other's files, and added to one shared index at the same time, every entry landing. The CA-Clipper names are the same
functions: `cftsAdd()`, `cftsClose()`, `cftsCrea()`, `cftsDelete()`, `cftsIfDel()`, `cftsNext()`, `cftsOpen()`,
`cftsRecN()` (`hs_KeyCount()`), `cftsReplac()`, `cftsSet()`, `cftsUndel()`, `cftsVeri()`, `cftsVers()`.

- The file: a header of 512 bytes, then an entry per text, entry n at 512 + (n - 1) * size. The header, little-endian:
  the number of entries (4 bytes: written when an exclusive index closes and by each shared write; readers count the
  entries from the file's size), the entry's size (4: 16, 32 or 64 bytes, for the key sizes 1 to 3), its base-2
  logarithm (4), 1 when the index ignores case (2), the filter (2), 1 when pairs of letters take their bits from the
  format's table of letter pairs (4: set when case is ignored, the key size is 2 and the filter is not 3), and from byte
  20 the key expression's text, ended by a NUL (at most 491 bytes; zeros without one). A file shorter than the header,
  or whose entries have another size, is a read error at opening (-5; the reference opens the second).
- An entry is the text's signature: each pair of adjacent characters sets a bit, none when one of the two is a blank or
  a NUL; two capital letters with letter pairs on, the table's bit; any other pair c1, c2 the bit (c1 + c2 * 78) mod
  (bits - 1) + 1, 2 for 1 (bit k is byte k / 8's `0x80 >> k mod 8`). Bit 0 is never a pair's: it is the entry's deleted
  mark. Ignoring case, letters are taken in ASCII's capitals (filter 3: the codepage's, `SET CODEPAGE`); filter 1 also
  keeps each character's low 7 bits and takes control characters and 127 as blanks; filter 2 takes the bytes as they
  are. The whole text counts, a NUL in it too.
- The table of letter pairs (`letter_pair_bits` in `hsx.c`, the bit of each of the 676 pairs of capitals) is what the
  reference's files show: `tests/run/rdd_hsx_pairs.prg` makes an index that takes letter pairs with an entry per pair,
  its text the two letters alone, and prints the one bit each entry holds. Its expected output is the reference's
  output of the same program, made as [testing.md](testing.md#expected-outputs) describes; the table was generated from
  that output, one row per first letter, and the test keeps xbase's table equal to it.
- A search: an entry may hold a value when it has every bit the value's signature has (every entry, for a value of no
  pair: empty or one character). `hs_Next()` gives such entries in order, then 0; under `SET DELETED`, not those marked
  deleted.
- Results: a handle, a count or an entry's number from 0 (1 for done or yes, 0 for no), or HiPer-SEEK's error codes: -1
  the file cannot be created, -3 the header cannot be written, -5 an entry or the header cannot be read, -6 an entry
  cannot be written, -7 no entry of that number, -8 already deleted, -9 not deleted, -10 the file cannot be opened, -13
  `hs_Set()` on an index of no entry, -16 an argument that is not one or an expression that does not compile (or fails:
  its error raised first), -18 no index open under the handle, -20 a write to an index open read-only (or the header's
  lock not had), -22 a lock that cannot be released, -24 no table (after `DBCMD/2001` `Workarea not in use`, raised),
  -25 the table failed, or `hs_Filter()`'s verifying expression did. Functions given what is not theirs answer as the
  reference does (`tests/run/rdd_hsx.prg`: a handle that is no number is -16, one of no index -18).
- Handles: a flow's own (`xb_env.hsx`), the lowest free from 0. A new flow (a thread, a task, an `ASYNC` call) starts
  with none; those it leaves open are written and closed when it ends, as its tables are (and the program's at its end,
  which the reference does not do: what its exclusive buffers hold is lost). `hs_Close()` in code that another
  function of the index runs (a block it evaluates, a relation's move it makes) closes it, and that function ends with
  -18.
- `hs_Create( cFile, [nBufSize], [nKeySize], [lCase], [nFilter], [xExpr] )` makes the file (an existing one emptied; -1
  while any program or area has it open) and opens it exclusive: key size 1 to 3 (else 2), filter 1 to 3 (else 1), case
  ignored unless `lCase` is `.F.`; `xExpr`, the key expression: a text, compiled (else -16) and kept in the header, or a
  block, kept only while the index is open. `hs_Open( cFile, [nBufSize], [nOpenMode] )`: mode 0 shared, 1 exclusive, 2
  shared read-only (the default, and any other number), 3 exclusive read-only; a key expression in the header is
  compiled (else -16). Files are named as `USE` names tables (`.hsx` added in the name's case, `SET DEFAULT`, `SET
  PATH`: [runtime.md](runtime.md#files)). `nBufSize` is the KB of entries read ahead and written behind (16 by default;
  512 bytes to 64,536).
- `hs_Add( nHandle, [xExpr], [lDeleted] )` adds an entry and gives its number; `hs_Replace( nHandle, xExpr, nRecord,
  [lDeleted] )` makes entry `nRecord` anew (1). `xExpr`: a text, or a block whose value is one; without it the key
  expression's value in the current area, with the current record's deleted mark unless `lDeleted` is given (the
  reference takes the record's mark then). Before anything is evaluated: `hs_Add()` with no expression given or kept is
  -16, a read-only index -20, `hs_Replace()` of no entry -7. `hs_Delete()`, `hs_Undelete()` set and clear the mark (-8,
  -9 when it is so already), `hs_IfDel()` gives it (1 or 0), `hs_KeyCount()` the entries.
- `hs_Verify( nHandle, [xSource], [cValue], [nType] )`: 1 when the text (a string, a block's value; without it the key
  expression's value) holds `cValue` (without it `hs_Set()`'s value) as `nType` says: 1 at its start, 2 at its end, 3
  each of its words anywhere, anything else anywhere; compared in the index's case. `hs_Verify( xSource, cValue,
  [lIgnoreCase] )`: `.T.` when the text holds `cValue` anywhere (case ignored by the codepage's). An empty value or text
  holds nothing.
- `hs_Index( cFile, xExpr, [nKeySize], [nOpenMode], [nBufSize], [lCase], [nFilter] )` creates the index of the current
  area's table: an entry per record in record order, the key expression's value with the record's deleted mark (neither
  `SET DELETED` nor the filter hides a record), the area's record kept (unless an error is left pending); then opens it
  as `hs_Open()` does (a key given as a block is not kept there).
- `hs_Filter( cFile | nHandle, [cValue], [xVerify], [nBufSize], [nOpenMode] )` makes the current area show only the
  records whose entries may hold a word of `cValue` and whose verifying expression's value holds that word (any word:
  each adds its records), and gives their number. `xVerify` is a text, compiled (else -16), or a block; without it (NIL)
  the index's key expression; anything else, or no key expression, verifies nothing. A file named is opened for it as
  `hs_Open()` opens it (it must have a value) and closed after; with a handle and no `cValue`, `hs_Set()`'s value,
  whole. The records go into the area's record map (`xb_area.recordMap`, a bit per record, made anew each time), which
  the navigation reads with `SET DELETED` and the filter's condition (`xb_area_visible`): a record shows only when the
  map has it. `SET FILTER` and `dbClearFilter()` drop the map with the condition, and `PACK` and `ZAP`, which renumber
  the records, drop it; `dbFilter()` stays the condition's text. The area's record does not move (unless an error is
  left pending), and a `hs_Filter()` that fails leaves no map; one whose verifying expression (or a relation's move it
  makes) sets or clears the filter, or packs or zaps the table, fails with -25. The reference's drivers have no record
  map: its `hs_Filter()` on a table is -25.
- Sharing: an exclusive index reads ahead and writes behind (the header too, written when it closes and at `hs_Set()`).
  A shared one writes under a write lock on the header's 512 bytes, waiting for other users as the transient locks wait
  ([Inside the process](#inside-the-process): a lock held through an index of the same flow is not waited for, -20);
  under it the entries are counted from the file's size, and the entry and the header are written before it goes. The
  header is read at opening under a read lock on the same bytes. Reads take no lock and read the file again at each
  operation, so a handle sees another's entries and marks at once (`hs_IfDel()`, `hs_Next()` from where it was,
  `hs_Set()` and `hs_KeyCount()` counting the file's entries; `tests/run/rdd_hsx_shared.prg`); the reference answers
  from entries it read before. The reference takes the same locks, so programs of both share an index.
- Where xbase does better than the reference (each in the tests): `hs_Next()` before any `hs_Set()` is 0 (the reference
  crashes); `hs_Verify( cText, cValue )` looks for `cValue` in `cText` (the reference looks for it in itself); `nType` 3
  looks for each word whatever the blanks around them (the reference answers 0 when `cValue` with its blanks is longer
  than the text, or ends with two blanks); `hs_Filter()` skips the empty words of blanks at the end of its value (the
  reference takes such a word for one that every entry may hold).
- `hs_Version()`: `"HiPer-SEEK compatible indexes: "` and `Version()` (xbase's own words).

## Drivers

A driver is a table of operations on the raw table (`xb_rdd`, part of the ABI in `xbrt.h`, each operation given the
context; an open failure names the file that failed, the table or a file of its own): check a structure (the types,
lengths and sizes it can make; `dbCreate` checks the names), create, open, close, the record count, go to a record (the
blank one after the last outside the table; the record's bytes are read when first used: `load`, which `get` and `put`
do themselves), flush (the record, and on `COMMIT` the header), sync (on `COMMIT`, after the flushes: the system writes
to the disk what it holds of the files the area writes, its table, memo and index files, or its text file, as the
reference does: `xb_platform_file_sync`, `fsync` or `FlushFileBuffers`; a table open read-only syncs nothing), append,
read and write a field, a field's bytes, the record's fields' bytes and their replacement at once (`record_bytes`,
`put_record_bytes`: a copy between tables of the same fields), the deletion flag, pack, zap, and the header's sizes and
date, the production-file flag of the header (`set_production`), and reading the current record again in shared mode
before an order is placed from it (`refresh`). Operations that fail give the `FError()` code of the failure; the work
area raises the error, unless the driver raised one of its own, then pending (a driver written in xBase). A field's
value is read from and written into the bytes a table stores by one rule for every driver (`xb_field_decode`,
`xb_field_encode` in `field.c`; memos are the driver's). `RddSetDefault()` and `USE ... VIA` choose the driver:

- `DBFNTX` (the default, as in Clipper; `DBF` names the runtime's `DBFNTX` driver): new tables get `DBT` memos, orders
  are `NTX`, shared tables are locked by Clipper's scheme.
- `DBFNDX` (Clipper 5.3's dBASE III driver; `REQUEST DBFNDX`, linked from its `DBFNDX.LIB` in Clipper): the same
  `DBF` code (`xb_rdd_dbfndx`) and `DBT` memos, Clipper's lock scheme (checked against Clipper's calls traced under
  dosemu: the same bytes as `DBFNTX`'s); its orders are `NDX` files.
- `DBFCDX`: the same `DBF` code (`xb_rdd_dbfcdx`); new tables get `FPT` memos, shared tables are locked by Clipper's
  scheme, as Clipper 5.3's DBFCDX locks them. Its orders are `CDX` files.
- `DBFMDX` (Clipper 5.3's dBASE IV driver; `REQUEST DBFMDX`, linked from its `DBFMDX.LIB` in Clipper): the same `DBF`
  code (`xb_rdd_dbfmdx`); new tables with memo fields get version `0x8B` and dBASE IV's `DBT` memos, shared tables are
  locked by dBASE IV's scheme. Its orders are `MDX` files.
- `_DBFCDX`: Clipper 5.3's `DBFCDX` without its memos (its `DBFCDX` is `DBFMEMO` over it): `CDX` orders, `DBFCDX`'s
  locks, `DBT` memos for the tables it creates (`xb_rdd_dbfcdx_plain`).
- `DBFMEMO` (`blob.c`): Clipper 5.3's driver of tables whose memos are `DBV` files (FPT's format, values of every type:
  [Files](#files)), over the driver `MemoSetSuper()` names, its super driver: a table it opens takes that driver's
  orders and lock scheme (`xb_rdd_dbfmemo_now`, from `area.c`'s opening: `DBFMEMO` over `DBFNTX`, `xb_rdd_dbfmemo`, or a
  copy of the other driver made once with `DBV` memos). Its tables have DBT's version byte (`0x83`, as Clipper writes
  them), and its memo files `SET MBLOCKSIZE`'s blocks and `SET MFILEEXT`'s extension, `.dbv` by default. `MemoSetSuper(
  [cDriver] )` gives the super driver's name before the call (`DBFNTX` until one is set); the first `cDriver` given is
  the super driver of the tables `DBFMEMO` opens from then on, for the run, and a later one changes nothing, as
  Clipper's chain is set once; a name that is no `DBF` driver's, or `DBFMEMO`'s own, is `DBCMD/1015` `Argument error`,
  which sets nothing (Clipper's takes any name, and fails when `DBFMEMO` is used).
- `DBFBLOB` (`blob.c`): Clipper 5.3's driver of a `DBV` file alone, of blocks of one byte, without a table: `dbCreate()`
  makes the `.dbv` file whatever the structure (none too), `USE` opens it, and the program keeps values in it by pointer
  and in its root ([Information functions](#information-functions)). The area has no field and no record (`LastRec()`
  0, at its end); `APPEND BLANK`, `PACK` and `ZAP` are `DBFBLOB/0` `Operation not supported` (Clipper's driver crashes
  on them, and on `RecNo()` or `FLock()`); a file that cannot be opened is `DBFBLOB/0` `Open error`, as Clipper's.
- `DBFFPT`, `DBFDBT` and `DBFSMT`: the reference's drivers of tables with memos and no orders of their own (`INDEX ON`
  and the order functions are the driver's `Operation not supported`), Clipper's lock scheme; new tables get `FPT`,
  `DBT` and `SMT` memos (`xb_rdd_dbffpt`, `xb_rdd_dbfdbt`, `xb_rdd_dbfsmt`). The reference registers `DBFFPT` alone
  (its `DBFDBT()` and `DBFSMT()` are names its programs link, of no driver; xbase registers all three).
- `DBFNSX` (SIx's driver, as the reference's): `NSX` orders, new tables with memo fields get version `0xE5` and `SMT`
  memos, shared tables are locked by Clipper's scheme, an NSX file's operations by the byte 1,000,000,000 of the file
  (the reference's scheme 1; [The file protocol](#the-file-protocol)).
- `SIXCDX` (SIx's CDX driver, as the reference's): the `CDX` code in SIx's form ([Files](#files)), `FPT` memos for the
  tables it creates, FoxPro's lock scheme (the reference's scheme 3: tables as below, a CDX file's operations by the
  byte `0x7FFFFFFE`). As the reference's SIXCDX and unlike `DBFCDX`: a custom tag is marked partial too (bits `0x06`;
  turned off, it stays partial), `REINDEX`, `PACK` and `ZAP` make a custom tag empty, `ordKeyAdd()` and `ordKeyDel()`
  of an order that is not custom do nothing and give `.F.` (`xb_index_format.customQuiet`), and a table named without
  a directory finds its production file in `SET DEFAULT`'s and `SET PATH`'s directories when it is not beside it
  (`productionOnPath`).
- `SDF` and `DELIM` (`text.c`): text files, for the copies between files ([Text files](#text-files)).

A driver tells its tables' extension (`ext`, `dbTableExt( [cDriver] )`'s: the current area's driver, the default one
with no table open, or the named one, xbase's), its memo format (`memo`, rdd/memo.h), its order files' format (`index`,
rdd/index.h, whose `ext` is `ordBagExt()`'s) and its lock scheme (`lockScheme`). A table's memo format comes from its
version byte, whatever driver opens it (`0x83` DBT, `0x8B` dBASE IV's DBT, `0xF5` FPT, `0xE5` SMT; a table of plain
fields, `0x03`, its driver's), so any driver reads and writes the others' tables; a driver whose memo format has the
byte of another (`DBFMEMO`'s `DBV`, whose byte is DBT's) reads its own. `rddInfo()`'s `RDDI_MEMOTYPE` and
`RDDI_MEMOVERSION` are its memo format's (`infoType`, `infoVersion`: DBT 1 and 1, FPT and DBV 2 and 3, SMT 3 and 2; the
reference gives 3 for the version whatever the memo type). `DBFNTX()`, `DBFNDX()`, `DBFCDX()`, `_DBFCDX()`, `DBFMDX()`,
`DBFMEMO()`, `DBFBLOB()`, `DBFFPT()`, `DBFDBT()`, `DBFSMT()`, `DBFNSX()`, `SIXCDX()`, `_DBF()`, `SDF()` and `DELIM()`
are functions only so that `REQUEST DBFCDX` links as in Clipper programs; `RDDSYS()`, Clipper's module that sets the
default driver when a program starts (a program's `ANNOUNCE RDDSYS` replaces it there), does nothing either.

`RddSetDefault( [cDriver] )` and `dbSetDriver( [cDriver] )` give the default driver's name before the call and make the
named one the default; a name of no driver (or `""`) is `DBCMD/1015` `Argument error`, which changes nothing, and a
value that is not a string is not looked at. `rddList( [nType] )` gives the drivers' names in the registry's order
(`rddsys.ch`: `RDT_FULL` those that open tables, `RDT_TRANSFER` the text files' of the copies, `SDF` and `DELIM`; 0 or
none: all; another number: none). Clipper's lists the drivers the program linked, `DBF` among them; here every driver is
always there. `Dbf()` is `Alias()`, Clipper's compatibility function. Clipper's `rddRegister( cDriver, [nType] )` is the
hook its driver libraries call as they start; here every driver registers itself as the program starts
(`xb_rdd_register()`, `DatabaseDriver:Register()`: [Drivers written in xBase](#drivers-written-in-xbase)), so
`rddRegister()` of a name the registry has does nothing and gives NIL, and of another name, or of none, is `DBCMD/1015`
`Argument error` (Clipper ends the program with its internal error 9001 or 9002, and with no argument it crashes).
Clipper 5.3's own drivers are `DBFNTX`, `DBFCDX` (with `_DBFCDX`, its tables without their memos: Clipper's `DBFCDX` is
`DBFMEMO` over it, xbase's `DBFCDX` the same with `FPT` files), `DBFNDX`, `DBFMDX`, `DBFMEMO` and `DBFBLOB`, all here.
Clipper has no `_DBFNTX`. The reference's `DBFFPT`, and SIx's `DBFNSX` and `SIXCDX` (the reference's), are here too.
 The drivers are found by name in the registry the terminal's drivers have too (`core/registry.c`, any letter case,
under a lock): the runtime's (`DBF`, `DBFNTX`, `DBFNDX`, `_DBFCDX`, `DBFCDX`, `DBFMDX`, `DBFMEMO`, `DBFBLOB`, `DBFFPT`,
`DBFDBT`, `DBFSMT`, `DBFNSX`, `SIXCDX`, `SDF`, `DELIM`), then those registered with `xb_rdd_register( rdd, asDefault,
keep )` before the program's code (from a constructor of its object or a library's `INIT` procedure; whether it is its
name's driver). A driver registered under a name the runtime has replaces that driver; with `keep` it gives way to a
driver of that name, not the runtime's, registered before or after it. The one registered as the default, or a
replacement of it under its name, is what `USE` without `VIA` opens in environments that set none (`RddSetDefault()`);
with none registered, the driver named `DBFNTX`. A driver written in C keeps its state of an area with
`xb_area_set_state` (`xb_area_state`) and gives its fields with `xb_area_set_fields`; `xb_area_recno`,
`xb_area_is_shared` and `xb_area_is_readonly` tell the rest; it sets `memo`, `index`, `text` and `open_with` to none (a
table without orders: `INDEX ON` and the order functions are `Operation not
supported`), and `mark` when it keeps items for the area (`tests/run/rdd_c_driver.c`).


### Drivers written in xBase

A library's class inherits `DatabaseDriver` (`rdd/drivers.prg`), gives `Open( cPath, lReadonly, lExclusive )` (and
`Create( cPath, aStruct )` for `dbCreate()`), and registers an object of it by name from an `INIT` procedure
(`oDriver:Register( [lDefault], [lKeep] )`, `__RddRegister()`: whether it was). `Open()` gives an object of a class that
inherits `DriverTable`, or NIL (the work area's open error): `Fields()` (`dbStruct()`'s form, checked as `DBF` checks a
structure), `LastRec()`, `GoTo( nRecord )`, `Get( nField )`, and as the table can: `Put( nField, xValue )`, `Append()`
(the new record's number, current; 0: none, its error raised; `AppendLocked()` when another user's lock keeps it from
being added: the work area's append lock error, as a `DBF` table's in a shared area, `NetErr()` with the default
handler; an exclusive one's write error), `Deleted()`, `SetDeleted( lDeleted )`, `Flush( lHeader )`, `Sync()`, `Lock(
nRecord, lOn )`, `Pack()`, `Zap()`, `LastUpdate()`, `Close()`; what a table does not have is `DATA/1001`. The adapter
(`rdd/objdriver.c`) is a C driver whose operations send those messages, with the context:

- A field holds what a `DBF` field would: `Put()` gets the value as such a field keeps it (`Nam` of `Name3` in a field
  of 3, `1.500` in one of 3 decimals, the stars of a number too wide, read back as 0) after the work area's check of its
  type (`1020` under the driver's name, nothing written) and width (`1021`, after the write, as `DBF`'s); a memo takes
  the string. A field's bytes (orders, copies between tables) are its value encoded as a `DBF` field (a memo's: blanks),
  and a record copied into such a table is written field by field.
- Outside `1` .. `LastRec()`, and after a `GoTo()` that failed, the area is on the blank record, whose values the
  adapter gives (blanks, 0, an empty date, `.F.`, `""`) without `Get()`.
- `LastRec()` is asked again only when a move goes past the count known (and after `Pack()` and `Zap()`), so a move to
  a record known to be there sends `GoTo()` alone.
- A method answers .F. for "not done"; anything else (NIL, a number) is done. A message that raises an error leaves it
  pending: the operation fails, and the work area raises nothing more.
- `Close()` runs whatever is pending (`CLOSE ALL` after an area's error, `QUIT`); an error it raises replaces what was
  pending. A table whose `Fields()` fails is closed.
- A driver whose `Orders()` is `.T.` keeps orders (`INDEX ON`, `SET INDEX`, `SEEK`, scopes, relations, `REINDEX`,
  `ordDestroy()`: all a work area does with a file's): its orders have the format `rdd/objindex.c`, of no files, whose
  operations are messages to the table, documented in `DriverTable` (`drivers.prg`), their arrays and codes in
  `include/dborder.ch` (which the C side includes too). A key travels as its bytes in hexadecimal, whatever its type:
  their order is the key's (the bytes of the `CDX` format, compared as bytes), so the driver needs no rule of the
  key's type. `OrderBag( cBag )` gives a bag's orders (`ORDER_*`: a handle, the tag, the key and `FOR` texts, the
  flags, the key's length and decimals as made) or NIL, as a missing file; the table's own
  bag, named as the table, opens with it as a production file does. `OrderCreate()` gets the order's definition, the
  keys of the records it holds as the work area computed them, with their record numbers, and whether every record was
  offered (no scope, `WHILE`, `NEXT` or `EVAL` stopped the build), and gives the order's handle; the driver keeps
  those keys (`OrderKey()` gives it a record's new one when its entry changes) or computes the same bytes itself. The
  cursor's messages (`OrderMove()`, `OrderSeek()`, `OrderFind()`, `OrderCount()`, `OrderCountBefore()`,
  `OrderSelect()`) work in the order's own order, equal keys by record number; `OrderKey()` gives whether it kept the
  key (`.F.` after an error it raised). An answer that is none of the protocol's is `<driver>/1012` `Corruption
  detected`; an error the driver raised is raised alone (`XB_INDEX_RAISED`, `index.h`). A cursor's or a count's answer
  may say that records of the order are marked (`dborder.ch`'s `ORDER_ENTRY_MARKED`, `ORDER_COUNT_MARKED`: rows another
  program wrote): the work area then asks `OrderMarked()` for them and gives each its key again, as a change of the
  record does (`xb_order_settle_marks()`: the record read with `xb_area_visit()`, which leaves the relations' children
  where they are, and the area put back where it was; a read-only area's order used as it is), batch after batch,
  and sends the message again, at most `XB_MARK_ROUNDS` times before it takes the answer as it stands; a driver that
  keeps no marks never says so. The messages run the driver's code, so an error handler may close the area while one
  runs: the format then fails touching neither the tag nor the bag, and the work area, which keeps the area pinned (as
  for its blocks), touches no order once it is closed. Custom orders are none.

The objects stay for the run (roots of the collector), shared between threads. The `DbfDatabase` engine
([data.md](data.md)) takes `RddSetDefault()` only when it is a driver of `.dbf` tables, `DBFNTX` otherwise.

The runtime's driver `QUERY` is one (`rdd/queryarea.prg`): `USE QUERY` opens a query's elements through it
([data.md](data.md#work-areas-and-queries)), and it opens nothing else. A library's engine has its own: `libs/sqlite`'s
`SQLITE` opens a SQLite table by the path its database's `AreaFile()` gives, its orders indexes of SQLite's
([libraries.md](libraries.md#sqlite), [data.md](data.md#sql-engines)); *(planned)* PostgreSQL's.

## LIST and DISPLAY

`LIST` and `DISPLAY` (`__dbList`, `rdd/list.prg`) write a line for each record of their scope to the console
([terminal.md](terminal.md#the-consoles-destinations): the screen while `SET CONSOLE` is on, the alternate file, and
with `TO FILE <file>` that file too, `.txt` added to a name without an extension), as Clipper's do: the record's number
in seven columns and a blank (`OFF`: none), `*` when the record is deleted (else a blank), then each expression's value
as `?` shows it, each followed by a blank. Without expressions the line holds every field's value (Clipper's holds
none). `LIST`'s scope is all the records; `DISPLAY`'s the current record, even past the last one, unless it is given
`ALL`, a condition (`FOR`, `WHILE`), `NEXT`, `RECORD` or `REST`, as `dbEval` takes them. With no table in use the
command is the error `Workarea not in use` (`DBCMD/2001`), and with a `TO FILE` file that cannot be made it lists
nothing. `TO PRINTER` prints the lines too ([terminal.md](terminal.md#the-printer)).

## REPORT FORM and LABEL FORM

`REPORT FORM <form>` and `LABEL FORM <form>` (`__ReportForm`, `__LabelForm`, `rdd/forms.prg`) lay out the records of
their scope (all of them without one, as `dbEval` takes `FOR`, `WHILE`, `NEXT`, `RECORD`, `REST` and `ALL`) by a
report form (`.frm`) or a label form (`.lbl`), the files dBASE III and Clipper's RL utility write, and write the lines
to the console as Clipper's do, byte for byte (`tests/run/report_form`, `tests/run/label_form`, checked against
CA-Clipper 5.3): the screen unless `NOCONSOLE` (or `SET CONSOLE OFF`), the alternate file, the `TO FILE` file (`.prn`
added to a name without an extension, as Clipper's does, where its guide says `.txt`) and with `TO PRINTER` the
printer ([terminal.md](terminal.md#the-printer)), which alone takes the form feeds of new pages (`EJECT`'s), even
when `SET PRINTER` is on. The form is looked for where files are (`SET DEFAULT`, then `SET PATH`; `.frm` or `.lbl`
added to a name without an extension, in the name's case), read in full through little-endian 16-bit numbers, its
expressions compiled as macros (an invalid one is its compile error). A form that cannot be opened is the error `Open
error` (`EG_OPEN`, subsystem `FRMLBL`, with the file's path and the system's code, neither retried nor defaulted, as
Clipper's); a file shorter than a form, a report form without the mark 2 at its ends, and a form past the limits of
RL, which makes them (a page's width, lines and margins, a label's width, margin, lines and blanks between and labels
across up to 999; up to 24 columns, each up to 99 wide with up to 99 decimals; a label of 1 to 16 lines; the texts a
report uses inside their area), is `Corruption detected` (`EG_CORRUPTION`, `FRMLBL`), where Clipper's prints a report
of nothing or reads past its buffers (`tests/run/forms_xbase`).

A report form holds 55 texts (the title, the columns' expressions and headings, the groups' expressions and headings)
as a table of their lengths, a table of their offsets and an area of 1440 bytes, then up to 24 columns (each its
width, decimals, whether it is totaled, its expression's and heading's text), then the page's width, lines and left
and right margins, double spacing, summary, a new page after each group, and the options (no page eject before the
report, one after it, plain pages). A report:

- starts with a new line, then, with `TO PRINTER` (unless `NOEJECT` or the form's option says none), a page eject;
  the page's heading lines, then the records; after the totals, a page eject when the form's option says so (`NOEJECT`
  aside). `PLAIN` sends no page eject at all, not even those.
- heads each page (the first only when plain: the form's option, whose pages after the first then have 1000 lines, as
  Clipper's; or `PLAIN`, which never starts a page and drops `HEADING`) with `Page No.` (the language's:
  [runtime.md](runtime.md#languages)) and the number in six columns (`HEADING`'s text beside it, none when it is not
  text, where Clipper's fails: each of its parts between `;` without the blanks before it, wrapped as `MemoLine()`
  wraps at the width less the left margin and twice the page number's text and a blank, each line centered there),
  the date (`DToC()`), unless plain; the title, up to four parts (each its text up to a `;` or 254 bytes; empty parts at
  the end dropped), each without the blanks around it wrapped at the width less the right margin (254 at most) and
  centered between the margins; a blank line; the columns' headings (their parts between `;`, a number's on the right,
  each cut to the column's width); two blank lines. Every line but the first new line starts with the left margin.
- writes each record's columns side by side, a blank between them: a text without its trailing blanks, a `;` starting
  a new line, wrapped at the column's width as `MemoLine()` wraps (at least one line); a number through a picture of
  9s of the width with its decimals (`*` past it); a date as `DToC()`, a logical value as `T` or `F`, cut to the width.
  The type is the expression's value's at the current record when the form is read.
- groups the records by the group's and the subgroup's expressions, comparing the keys as Clipper's does: a group
  ends where the new key `!=` the last one (as `SET EXACT` says), and a heading shows where the two are not exactly
  equal (`==`), so with `SET EXACT` off a key that starts with the last one stays in its group but shows a heading.
  Where groups end: their totals (innermost first: `* Subsubtotal *`, `** Subtotal **`, then a line of the totals,
  blanks under columns not totaled), a new page after a group when the form says so; then for each group whose own
  key changed (not a subgroup's whose key stays the same in a new group) a blank line and `**` (the subgroup's `*`),
  its heading and its key (a text as it is, a number as `Str()`, a date as `DToC()`, `T` or `F`); a subgroup without
  a group stays a subgroup (Clipper's fails with a bound error). Groups' totals and the report's (`*** Total ***`) are
  written only when a column is totaled; `SUMMARY` (or the form's) leaves out the records' lines.
- counts the lines of a page: the lines of a group change go on a new page when they do not fit (and are written
  anyway when a new page has no room for them either), and a page they fill exactly ends at once (a new page and its
  heading, even at the report's end, as Clipper's); a record's lines go on a new page when they do not fit; a record
  longer than a page goes on over pages, a new one each time a page becomes full (Clipper's drops its last line: xbase
  keeps it), its first lines on the current page even when that one is already full, as Clipper's. With double
  spacing a blank line follows a record when the page has room. At the end the groups' totals each go on a new page
  when they do not fit but are counted on none, so the report's totals, on a new page only when they do not fit, may
  follow them past a page's end, as Clipper's do.

A label form holds a remark, the label's height (up to 16 lines), width, left margin, the lines between labels, the
blanks between labels side by side, how many go across, then each line's expression. Each label's lines are its
expressions' values (a text as it is, a number without the blanks before it, a date as `DToC()`; another value is
empty, and a list of expressions gives its last value): an empty value is dropped and the lines under it move up,
while a line without an expression stays blank. The labels go across in rows, each line of a row the margin, then
each label's line cut or padded to the width and the blanks between labels; a full row without the blanks at the end
of its lines, followed by the lines between labels; the last row, not full, with them and no lines after it (an empty
row when there was no label at all). The margin is the form's and `SET MARGIN`'s on every output, `SET MARGIN` being 0
while the labels print. `SAMPLE` first writes rows of labels of asterisks, one more after each key until one answers
no (`IsNegative()`), asking `Do you want more samples? (Y/N)` (the language's texts) on the screen alone, at the
start of the cursor's row, with the key typed after it and the next row below (`tests/pty/forms_screen`, checked
against CA-Clipper 5.3's screens, also a report on the screen and one with `NOCONSOLE`, which leaves it as it is).

## Copies between files

`COPY TO`, `APPEND FROM` (`... SDF`, `... DELIMITED [WITH ...]`, `VIA <driver>`), `COPY STRUCTURE [FIELDS ...]`, `COPY
STRUCTURE EXTENDED`, `CREATE <file> [FROM <file>]`, `SORT`, `TOTAL`, `UPDATE` and `JOIN` are `std.ch` rules over
functions written in xBase (`transfer.prg`: `__dbCopy`, `__dbApp`, `__dbSDF`, `__dbDelim`, `__dbCopyStruct`,
`__dbCopyXStruct`, `__dbCreate`, `__dbSort`, `__dbTotal`, `__dbUpdate`, `__dbJoin`). They use the primitives of
`transfer.c`: `__dbSortTo` and `__dbTotalTo` ([Sorts and totals](#sorts-and-totals)), and these three: `__dbUsed(
cOperation )` (`DBCMD/2001` for the command without a table), `__dbTransOpen( cFile, [cDriver], lCreate, [aStruct],
[xDelimiter] )`, which opens the other file in the lowest free area, without an alias (`xb_area_open_with`; the current
area stays current), and `__dbTrans( nTarget, aFields, [bFor], [bWhile], [nNext], [nRecord], [lRest] )`, which copies
the records of the current area's scope.

- `COPY TO` creates the file (the driver's extension added to a name without one; one there is emptied) with the
  current area's fields the `FIELDS` list names, in its order (every field without it; names in any letter case, after
  `alias->`, `FIELD->` or `_FIELD->`; unknown names and names given again left out), copies the records of the scope
  (as `dbEval`'s: `SET DELETED` and the filter apply, the starting record of `NEXT`, `REST`, `WHILE` and `RECORD` taken
  as it is) and closes it; the area stays where the scope left it.
- `APPEND FROM` opens the file (a table shared and read-only; a text file with the current area's fields the list
  names) and appends the records of its scope, whose blocks run with the file's area current (they read its fields),
  to the current area, the fields of the same names; the area stays current, on the last record appended.
- A record is copied whole, its bytes as they are (blanks and stars kept), when both have the same fields in the same
  places and no memo; else field by field (`copy_fields`): a field of the same kind and size whose bytes are a value as
  a table stores it is copied as it is, others are read and written as values (a blank number becomes 0, a blank logical
  `.F.`, as in the reference; a value of another type is `DBFNTX/1020`, which the copy goes on after when defaulted; too
  wide, stars and `1021`). A deleted record's copy is deleted; one whose copy failed (an error not defaulted) stays,
  deleted, and the copy ends with the error, the other file closed first.
- From a text file, a field the line leaves blank stays blank and stars stay stars; others are read as the table stores
  values: a date that is not one is blank, a logical is `T` or `F`, a number is written in the field's form (the
  reference copies the text's bytes into the table as they are, unchecked, when the structures match).
- The source is read in order (`xb_area.snapshot`: a shared table's records read ahead and counted once, as under the
  file lock), and its records past the count it had when the copy started are not copied: `APPEND FROM` the table
  itself copies the records it had (the reference goes on without end).
- `COPY STRUCTURE` creates an empty table of the chosen fields (no table, or no field chosen: `DBCMD/1014`; the
  reference creates a table of no fields); `COPY STRUCTURE EXTENDED` a table of `FIELD_NAME C10`, `FIELD_TYPE C1`,
  `FIELD_LEN N3`, `FIELD_DEC N3` with a record for each field (a character field longer than 255 bytes keeps its
  length's low byte as `FIELD_LEN` and the high byte as `FIELD_DEC`); `CREATE <file>` creates and opens such a table,
  `CREATE <file> FROM <file>` a table of the structure the records of the second describe, in the current area or with
  `NEW` a new one, under `ALIAS`.
- `DELIMITED WITH` takes an expression or a name (`BLANK`, `TAB`, `PIPE`), and clauses may follow it; Clipper's rule,
  tried after it, takes the rest of the command as the delimiter's text. An unknown driver is `DBCMD/1015` (the
  reference's `COPY TO` uses the default driver, its `APPEND FROM` crashes). `CODEPAGE` is accepted and not used.

### Sorts and totals

- `SORT TO <file> ON <field>[/flags], ...`: a new file of the current table's fields with the records of the scope
  ordered by the keys (`__dbSortTo`): the flags after the first `/` make a key descending (a `D` with no `A` before
  it) or the same for upper and lower case letters (`C`, ASCII letters, character fields); keys compare as values
  (numbers as numbers, an empty date first, `.F.` before `.T.`); records of equal keys keep the order of the scope (a
  stable merge sort over keys encoded for `memcmp`, all of them in memory). Memo fields and names of no field are no
  keys; without keys the records keep the order of the scope. No record of it is deleted; the table is left on the
  record copied last (without keys, where the scope ends).
- `TOTAL TO <file> ON <key> FIELDS <fields>`: a new file of the fields but the memos with a record for each run of
  records of the scope whose key (exactly equal, `==`; the controlling order's key without `ON`; one run without
  either) is the same: the copy of its first record the `FOR` block takes (deleted when it is), the `FIELDS` summed
  over the records it takes (a sum too wide: `Data width error`, stars). `NEXT n` and `RECORD n` count the records the
  scope visits (the reference's `NEXT n` loses the record that ends a run, its `NEXT 1` and `RECORD` go on to the end).
  `FIELDS` must name number fields (`FIELD->` allowed): another name is `DBCMD/1015` before the file is made (the
  reference sums dates and fails on other types after writing).
- `UPDATE FROM <alias> ON <key> [RANDOM] REPLACE ...`: for each record of the other table the `REPLACE` runs, with the
  current table current, on its record of the same key: with `RANDOM` the one a `SEEK` finds, else, both tables in the
  key's order, the next one not before it (a key out of order, or of none, updates nothing; equal keys of the other
  table update the same record).
- `JOIN WITH <alias> TO <file> [FIELDS ...] FOR <condition>`: a new file with a record for each pair (the current
  table's record, the other's) the condition takes, evaluated with the current table current, in the order of the
  current table then the other. Fields: the current table's the list names (all without `FIELDS`), in its order, then
  the other's it names as `alias->name`, in its order; a name already there is left out (the reference makes two
  fields of one name), and each field takes the value of the table it was chosen from (the reference takes the current
  table's whenever it has a field of the name).
- A new file that cannot be made: the command gives `.F.` and the tables stay as they were (the reference goes on with
  an input table as the target, appending to it and closing it). `FOR` and `WHILE` given as text to the functions are
  compiled. A table a block puts in the new file's area is not closed with it.

### Text files

`SDF` and `DELIM` keep no structure: the copy gives them the table's fields (`open_with`), checked as a `DBF` table's
(`xb_dbf_check`). Without one a text file cannot be opened: `USE ... VIA "SDF"` is an `Open error` (`FError()` 5), and
`dbCreate( ..., "SDF" )` creates an empty file, which it then cannot open. A record is a line; a text
file is created and written in record order, or read: it is read once to find where its lines start (8 bytes a line
kept), then a line is read, through a window of 64 KB, when its record is used.

- Lines end at `SET EOL`'s line end when written (`Set( _SET_EOL )`, taken when the file is made; by default the
  system's, `xb_platform_eol`: LF, CR LF on Windows, as the reference's; Clipper's is always CR LF: `//EOL:CRLF`),
  and a Ctrl-Z (`0x1A`) ends the file. Read, a line ends at CR or LF, the other one right after it belonging to the
  same end, and at `SET EOL`'s line end when it is another (taken when the file is opened; found byte by byte, a CR or
  LF that continues a line end begun before it not ending a line; the reference reads such a file's CR and LF lines as
  one); a Ctrl-Z is dropped wherever it is; an empty line is a blank record, the end of the file after a line's
  end none.
- `SDF`: the fields' bytes side by side as a table stores them (a memo has none); a line shorter than the record is
  blank to the end, a longer one cut.
- `DELIM`: character fields without trailing blanks between delimiters, numbers without leading blanks (a blank one
  `0` with its decimals), dates' digits (an empty date nothing), logicals `T` or `F`, memos left out with their
  separators; nothing is escaped. The delimiter and separator are `"` and `,`; `WITH BLANK`, `TAB` and `PIPE` give no
  delimiter and a space, tab or bar; another text its first character as the delimiter; an array `{ cDelimiter,
  cSeparator }` each element's first character. Read, blanks before a field are skipped (so runs of blanks separate a
  `BLANK` line's fields); a field that starts with the delimiter ends at the next one, what follows up to the
  separator dropped; a character field takes its text cut to its length, a number its value (stars when it does not
  fit), a date eight digits of a date, a logical `T` when the text starts with `T` or `Y`; the fields a line does not
  reach stay blank. The reference drops the separator after a first field that writes nothing (an empty date first),
  which shifts that line's columns; xbase writes every separator.

## Files

Every binary field of a file is read and written through the byte-order helpers (`core/bytes.h`): DBF, DBT and NTX
are little-endian; FPT headers and CDX keys and some of their fields are big-endian. No structure is ever copied to or
from a file whole, so every host, little- or big-endian, 32- or 64-bit, writes the same bytes.
- **DBF** (`dbf.c`): the header (version `0x03`, date of the last update as the year's last two digits, month and day,
  as Clipper writes it (dBASE writes the years since 1900: 126 for 2026); read, a year below 100 is the latest one
  ending in its digits that is not past next year (a file stamped by a clock a little ahead; Clipper reads 1900 and
  them, its own 26 as 1926), one from 100 on dBASE's, for `LUpdate()` and `DIR` alike (`tests/run/rdd_header_year.prg`);
  the record count, header and record lengths, flags, the codepage byte), field descriptors (name, type, length,
  decimals; a terminator `0x0D` and a `0x00`), records with their deletion flag (`*` deleted, a blank otherwise), the
  end mark `0x1A`. A table whose descriptors cannot be read (an unknown type, a field of no bytes, a date that is not 8
  bytes, fields past the record's length) is an `Open error` with code 31 (general failure). Field types: Clipper's `C`
  (up to 64 KB, a length past 255 with its high byte in the decimals), `N` and `F` (read and written as `Val()` and
  `Str()` do, `xb_num_parse` and `xb_num_to_field_buf`; stars when the number is too wide), `D` (`YYYYMMDD`, blanks for
  the empty date), `L` (`T` or `F`; `T`, `t`, `Y`, `y` read as true) and `M` (10 bytes: the number of the memo's first
  block in the `.dbt`, right-aligned; blanks for none). A table with memo fields has its memo format's version (`0x83`
  and a `.dbt` of the same name; `0xF5` and an `.fpt` under `DBFCDX`; `0x8B` and a dBASE IV `.dbt` under `DBFMDX`;
  `0x83` and a `.dbv` under `DBFMEMO`). The record is written when another becomes current or the table closes, the
  header (record count, date) on `COMMIT` and at closing when the table changed. SIx's encrypted tables: the version
  byte's low half 6 (`0x06`), a record written under a key flagged `E` (`D` when deleted) and its other bytes ciphered
  ([SIx tables](#six-tables)); one with memo fields (`0x86`, `0xF6`) is not opened (`Corruption detected`). *(Planned)*:
  the common extended types (`I`, `B`, `Y`, `T`, `@`, `+`, `V`, `Q`) as the reference reads them.
- **DBT** (`dbt.c`, dBASE III memos): 512-byte blocks; block 0 is the header, in its first 4 bytes the block after the
  last memo written (with room for two end marks), zeros after; each memo starts a block, its text followed by one
  `0x1A` (reading stops at the first `0x1A`, so a memo cannot hold one). The files are Clipper 5.3's (DBFNTX and DBFNDX)
  until a block can be taken again: a new file is the header and an empty block (1,024 bytes); a value whose text and
  two end marks take no more blocks than the old memo's text does is written over it in a file open exclusively, the
  header unchanged; else, and always in a file open shared, it goes in the block after the one the file ends in (a file
  that ends at a block's end leaves that block empty), whatever the header says, and the header names the block after
  its text and two end marks; an empty value is no memo (nothing written); ZAP leaves the header only, naming block 1.
  Where Clipper's files hold what its memory held (the header past its first 4 bytes, a new file's second block, the
  bytes between memos), xbase's hold zeros: `tests/run/rdd_dbt_bytes.prg` checks every memo's block and bytes, the
  files' sizes and headers against Clipper's after the same steps (memos of every length around a block's, appended,
  written over and emptied exclusive, moved shared and written over exclusive again, ZAP).
  - In a file open shared a value never goes over the memo it replaces, even where Clipper writes it there: an area,
    task, thread or program reading the old memo without a lock never sees it half written ([Inside the
    process](#inside-the-process)).
  - Where Clipper never takes a block again, a file open exclusively keeps a list of the runs of blocks its memos left
    while it is open (sorted, neighbors joined: the blocks past a value written over a longer one, the blocks of a memo
    that moved or was emptied); a value that does not fit its old memo goes in the first run that holds it before it
    goes past the file's end, and gives the old memo's blocks back once it is written (a write that fails keeps the
    record's old memo whole; a run given back twice, as two records of a damaged file on one memo would, is ignored).
    So memos changed again and again keep the file near the size of what they hold, as PACK would leave it, instead of
    growing it without end (Clipper's and the reference's do). Every memo still starts a block and ends at its end
    mark: Clipper reads and changes such files (checked with its runs over files xbase changed thousands of times and
    packed). The cost is the crash safety of an append-only file: a value written over its old text, or into blocks
    freed while the table's record pointing at them is not written yet, is lost or crosses with another record's when
    the program dies before the table is written (the reference's FPT files reuse freed blocks the same way). In a file
    open shared no run is kept (another program may be reading a memo the list would hand out).
  - PACK gives the records it keeps their memos at the start, in record order, dropping the others (Clipper's leaves the
    file as it is), in steps that each leave every record on a whole memo, so that a failure (a full disk) loses
    nothing: copies of the memos placed past the file's end as Clipper places a memo, the records moved to the front
    with their copies' blocks, the copies moved to block 1 when they fit before themselves (else they stay), the records
    renumbered, the older memos cut. A PACK that keeps no memo leaves the header alone, naming block 1, as ZAP does
    (Clipper's ZAP; the next memo goes in block 2, as there; `tests/run/rdd_memo_reuse.prg`).
  - A memo is read in chunks that double from 4 KB (one read for a short memo, a few for a long one). The memo file is
    the table's name with `.dbt` in the name's case (`DATA.DBT` beside `DATA.DBF`), found in any letter case as every
    file. A table with memo fields and a version byte of no memo format here is `DBFNTX/1012` `Corruption detected`.
- **dBASE IV DBT** (`dbt4.c`, `xb_memo_dbt4`, as Clipper 5.3's DBFMDX writes it): a new file is a 24-byte header (the
  first block of the chain of free runs, 1; the table's name at 8; 1 and 1 at 18; the block size, 512, at 20); block 1
  starts at the block size, whatever the header's length (a file of another block size is read with its own). A memo
  starts a block: `FF FF 08 00`, its length with these 8 bytes, its text; the file ends after the last memo's text. A
  free run holds the next run's block and its size in bytes; the chain ends at a block past the end of the file, where
  the next memo goes. Clipper never takes a run again, and xbase writes as it does in a file open exclusively: a value
  that fits the blocks of the memo it replaces is written over it; a longer one goes where the chain ends and the old
  memo's run joins the chain's head; an empty value leaves the old memo in the file. Shared, a value always goes where
  the chain ends, the old memo left as it is (Clipper writes over one that fits), under the memo lock (the byte
  `0xEFFFFFFE`), the chain read again. ZAP leaves the 24-byte header; PACK moves the memos kept down as for dBASE III's
  (Clipper's leaves the memo file as it is). A block without a memo's mark, or a length past the file, is a read error,
  and a value written over such a memo goes where the chain ends (the memos after it kept); a chain that does not end (a
  loop, a run that is a memo) ends at the end of the file. Clipper writes leftovers of its memory in the header after
  the name and between memos, where xbase writes zeros; when a memo ends exactly at a block's end, Clipper's next append
  reads a run past the end of the file and goes astray (a file of a megabyte), which xbase does not; a chain that ends
  far past the end of the file ends at its end. Shared, the chain is walked again only when its head or the file's size
  changed since this program last wrote. `tests/run/rdd_mdx_damage` checks broken files of both kinds (a tag count past
  the slots, a tree link past the tags, a key count past a block's room, a branch that is its own child, a looping memo
  chain, a chain head far past the end, a memo length past the file and a value written over it, a block without the
  mark).
- **FPT** (`fpt.c`, FoxPro memos with the free list of Clipper's FlexFile, byte for byte as Clipper 5.3's DBFCDX writes
  them): a 1024-byte header (the first free block and the block size, big-endian; a new file's block size is `SET
  MBLOCKSIZE`'s, 64 by default, and one below 32 stands as FlexFile's, little-endian at `0x21C`, the header's 0, as
  Clipper writes it; the FlexFile mark at `0x200`, then, little-endian, the byte offsets of the free list's two pages
  and the count of the lists written while the file was open shared, one a list written, one a value written by pointer,
  `BLOBDirectPut()`; then the root's block, little-endian, at `0x218`). A memo starts a block: its type (1: text; the
  values of other types below) and length, big-endian, then its bytes, zeros to the end of its last block (the file ends
  where its blocks do). A write as Clipper's: the new memo takes the smallest free area it fits whole or leaving more
  than a free area's header (8 bytes; a rule only blocks below 9 bytes make; equal sizes: the first by offset), or the
  end, and is written (its type, length and bytes in one write when they fit 4096 bytes) with the list; then the old
  memo's blocks are freed (back to the end of the file, or into the list joined with their neighbours) and the list
  written again; then the changed free areas' headers (type 1001) and the header. The list's two pages (1018 bytes each;
  the areas by offset, and by size in the reversed one; at most 126 areas, the smallest dropped past that) are made when
  the list first has an area, their blocks taken before the freed ones join it, and written whole then and when the list
  was empty on the way (an area taken from or joined leaves it before what is left comes back); else their head and
  items alone, the bytes after them left as they were. A list that empties keeps its pages' blocks for the session, the
  header telling of none (a file opened again leaves them unused, as Clipper does). The file is the table's name with
  `.fpt`, or with the extension `SET MFILEEXT` gives ([Settings](#settings)). A memo field is 10 characters (the block
  number in digits) or, when asked for exactly 4, the number in 4 bytes (little-endian; a blank record holds zeros
  there; Clipper's DBFCDX makes 10). PACK leaves the memos where they are, as Clipper's (values by pointer may be
  anywhere: in the root, in a table's numbers, which keep pointing at them), the memos of the records removed going to
  the free list once the records are gone (`tests/run/rdd_flex_pack.prg` checks the bytes against Clipper's); ZAP leaves
  a fresh FlexFile header, also in a file without the mark, as Clipper's does. Bytes 8-15 hold a writer's signature,
  zero here as in Clipper's. A file without the FlexFile mark (FoxPro's, its header 512 bytes) keeps no list: what a
  write frees is lost, but at the file's end; it holds text alone (another value is the driver's `1020` `Data type
  error`, as with DBT memos); PACK copies its memos kept, each at the next block, and gives it a fresh header, in steps
  that each leave every record on a whole memo (copies of the memos kept after every older one, the records moved to the
  front with their copies' blocks, the copies moved down when they fit before themselves, the older memos cut), its
  first free block on disk past every copy at each step, so that a failure (a full disk) loses nothing and leaves the
  copies where no new memo goes. `tests/run/rdd_fpt.prg` and `rdd_fpt_bytes.prg` check the bytes against Clipper's files
  of the same operations (new files of block sizes from 1 to 8192, appends, memos made shorter, longer, emptied, the
  list emptied and filled again, hundreds of random changes, exclusive and shared). Not yet the same bytes,
  deterministic in Clipper but its rule not found: when, in the same session, a write replaces the memo that the write
  before it wrote while making the list (that memo right before the list's pages at the file's end), Clipper writes the
  new memo where the pages were and the pages after it, here the new memo goes where the free areas say and the pages
  stay (with the file opened again, or another write between, Clipper does as xbase); either reads the other's file.
  Where xbase does better than the reference: a memo whose length goes past the file is a Read error (the reference
  raises Corruption detected, or runs out of memory for a large length); a record's memo block that is not a memo of the
  file (in the header, past its end, a free area, a length past the end) is not freed when the field is written again,
  where the reference frees it, so that a damaged record never hands live blocks to a new memo, nor are blocks that hold
  a free area or the list's pages (a pointer kept after its memo was freed, two records on one memo), or a head of zeros
  (inside a memo's bytes); areas of the free list that are not areas of the file are left out of it; a FlexFile file
  does not grow past 4 GB, which its list's 32-bit offsets reach; a value whose bytes are none (an array's item of a
  code of none, bytes cut short, an array's count past what the bytes left after the items the arrays around it still
  owe can hold) is a Read error (Clipper's error has no code then); a memo of FoxPro's picture type (0) is its bytes, as
  one of its object type (2) is in both (Clipper's is `Corruption detected`). The memo interface (`memo.h`: create,
  open, read, write, zap, PACK's steps) is the same for DBT, FPT and SMT; values of other types than text are the
  FlexFile formats' and SMT's alone (`write_value`).
  - Values (`flex.c`, `flex.h`, as Clipper's DBFCDX and DBFMEMO store them, byte for byte): a string is text (`""`: no
    memo); `NIL`, `.T.`, `.F.` a type of their own (1006, 1007, 1008) and no bytes; a date its Julian day (1009); a
    number by its value alone, the smallest of a signed byte, 16 bits, 32 bits (the negative ends left out) or unsigned
    32 bits that holds an integral one (1010, 1012, 1014, 1015), else a double (1016); an array (1002) its item count
    (16 bits) and items: each a code and its bytes, a string at most 65535 bytes, a number with its width and decimals
    (`len`, the whole width with the point, 0 for the default), an integer by its value's size with its width, a double
    of an integral value by that value's size with both, other doubles as such, `NIL` for a value the format has no code
    for (a codeblock, an object, a hash, as Clipper stores a codeblock). Read, a number is an integer of 10 columns or a
    double of `SET DECIMALS` decimals, an item's number of its stored width, an integer read with decimals a double
    (rewritten with its code). The codes Clipper reads and does not write are read too (unsigned bytes and 16 bits, an
    80-bit double, a logical byte, 1004 and 1011, 1013, 1017). A value the format does not hold (a codeblock, an object,
    a hash; an array of more than 65535 items, holding itself, nested 256 deep; a date past 32 bits; bytes past what the
    file's 32-bit offsets still reach, measured before any is made, an array held more than once measured once) is the
    driver's `1020` `Operation not supported` (`EG_UNSUPPORTED`, with the memo file's name, as Clipper's for a
    codeblock), whose default leaves the memo as it was; `FieldPut()` raises it too (Clipper's returns `NIL`). xbase's
    numbers past Clipper's (integers past 32 bits, unsigned ones) go as doubles, exact up to 2^53; a literal's width is
    the compiler's (Clipper keeps 10 columns for some small integer literals, xbase the default), which only an array's
    item shows. `tests/run/rdd_flex_values.prg` checks the bytes of every code against Clipper's. The writer, which
    measures a value before it writes a byte and checks its arrays (`xb_flex_measure`, `xb_flex_write`,
    `xb_flex_put_array`), is SMT's too: a format gives its form (`xb_flex_form`: its root value and its array items).
- **DBV** (`fpt.c`, Clipper 5.3's `DBFMEMO` and `DBFBLOB`): FPT's format under the extension `.dbv`. `DBFMEMO`'s have
  the blocks of `SET MBLOCKSIZE`, `DBFBLOB`'s blocks of one byte (FlexFile's place of the size, `0x21C`). The bytes are
  Clipper's after the same operations (`rdd_dbfblob.prg`, `rdd_dbfmemo.prg`: values put, replaced and freed at random,
  exclusive and shared, against its files' sizes and checksums).
- **SMT** (`smt.c`, `xb_memo_smt`, SIx's memos as the reference's `DBFNSX` and `DBFSMT` write them, byte for byte): a
  512-byte header (little-endian: the block after the last one taken, the block size, `SIxMemo`; at 18 the count of the
  free runs listed, at most 82, from 20 each run's blocks in 16 bits and its first block in 32, smallest first), blocks
  of `SET MBLOCKSIZE`'s bytes (64 by default; a new file is its header, and zeros up to its first block counted from the
  header's end, as the reference makes it). A memo starts a block and is its value's bytes alone, the file ending after
  the last one; the record keeps the reference in its 10 bytes (`xb_memo_format.get_ref`, `put_ref`; `xb_memo_ref`): the
  value's type (16 bits; two blanks: no memo), its bytes (32 bits) and its first block (32 bits). A string is its bytes
  (type 1; `""` is type 1 of no bytes and no block); another value starts with its type: 0 NIL, 2 an integer of 32 bits,
  3 another number (its whole width with the point and decimals, its decimals, its double), 4 a date's Julian day (32
  bits), 5 a logical byte, 6 an array (its count in 16 bits, then its items, a string among them as type 1, its length
  in 16 bits and its bytes). A codeblock, an object or a hash is the driver's `1020` as for a FlexFile memo; in an array
  it is NIL (as the reference stores a codeblock there); an array of more than 65535 items, a string in one past 65535
  bytes, an array holding itself or nested past 256 deep, or bytes past a memo's 32-bit length (measured before any is
  written, an array held more than once measured once: FlexFile's writer) is not held (the reference cuts counts and
  lengths at 65535). A
  write frees the old memo's blocks first (given back to the end when they end the blocks taken, the runs ending there
  with them; else joined to a run that ends where they start or starts where they end, only one listed after it joins it
  then, else a run of their own; past 82 runs a larger one takes the smallest's place), then the new memo takes the
  first run, smallest first, that holds it (what is left stays a run), else the blocks at the end; the header is written
  and the file cut when the blocks taken shrank. Shared, a write holds the write lock of byte 0 of the file and starts
  from the header on the disk. `ZAP` writes a new file's header, `PACK` leaves the memos kept in record order from the
  first block, a fresh header after them (as the reference's `PACK`, through the steps of [DBT](#files)). Better than
  the reference: an integer read back is signed (the reference's 64-bit builds read a negative one as 2^32 more), and a
  record's reference to blocks that are no memo of the file (in the header, past the blocks taken, of no bytes) frees
  nothing when the field is written again; a header of no block size or one past 16 MB, or whose next block is in the
  header, is an Open error, and a run listed that is no blocks of the file (in the header, past the blocks taken, over
  another run) is left out; a free run of more than 65535 blocks is listed in pieces of 65535 blocks and its rest (the
  reference cuts its size to 16 bits, losing the blocks past them), which are runs of their own once the header is read
  again (a memo larger than each goes elsewhere until a freed run joins them). `tests/run/rdd_smt.prg` checks the files
  against the reference's after the same operations (every type, appends, replacements at random, `PACK`, `ZAP`,
  exclusive and shared); `rdd_smt_limits.prg` the values and runs past the format's limits.
- **NTX** (`ntx.c`): 1024-byte pages. Page 0 is the header: a signature (6, 7 with a condition), a counter of
  changes, the root's and the first free page's offsets, an entry's size (the key's and 8), the key's length and
  decimals, the entries a page holds (`floor(1022 / (entry + 2)) - 1`, made even) and half of that, the key's text,
  the `UNIQUE` and `DESCENDING` flags, the condition's text, and at bytes 1016-1023 xbase's own 64-bit counter of
  changes, which goes up with the 2-byte one (other programs leave it, or zero it, which reads as a change). A page:
  its entry count, then an offset per slot (the
  entries in order, then the free slots), the slots (each a page offset, a record number, a key); the entry after the
  last holds only the page of the keys after all others. A B-tree: the entries of a branch page are entries too, the
  pages under it before them. A free page has count 0 and the next free page in its only entry; new pages come from
  that list first.
  - The build (`INDEX ON`, `REINDEX`) sorts the keys (a merge sort by an 8-byte prefix as a number, then the rest of
    the key, then the record) and writes the pages bottom up in one pass, as the reference lays them out (its files and
    xbase's are the same bytes, but bytes of unused slots that the reference leaves from pages it wrote before): full
    pages, the entry after a full page going up a level; at the end, from the bottom, a last page with fewer than half
    the entries shares them with the page before it (the first one more; the second page's arrivals take its free
    slots turned by `F mod k`, as the reference's do).
  - Adding an entry moves 2-byte offsets in its page. A full page gives an entry, through the parent, to a sibling that
    has room; else it splits: in halves, but at the end of the last page of its level (keys coming in order) the left
    page keeps all it can, at the start of the first one the right page does, so pages filled in order stay full.
  - Removing an entry of a branch page puts the entry before it (the last of a leaf) in its place; a page left under
    half takes from a sibling with more than half, or joins it (the page freed); a root left empty gives way to its
    only page.
  - The counter of changes goes up once each time pages are written; the reference counts its changes otherwise
    (shared access reads the counter: [The file protocol](#the-file-protocol)).
- **NDX** (`ndx.c`, dBASE III's index as Clipper 5.3's DBFNDX writes it, byte for byte): a B+ tree of 512-byte pages,
  every pointer a page number. Page 0 is the header: the root's page number, the number the next new page gets, zeros,
  the key's length, the entries a page holds (`(512 - 4) / entry`), the key's type (0 character, 1 a number or a date),
  an entry's size (the key's length and 8, made a multiple of 4), byte 23 1 for `UNIQUE`, the key expression's text from
  byte 24, zeros after. A page: its entry count (4 bytes), then its entries (the child's page number, 0 in a leaf; the
  record number, 0 in a branch; the key). Leaves hold every entry; a branch's entries are its children's greatest keys,
  its entry after the last (at `4 + count * entry size`, within the page even when the branch is full) only the page of
  the keys after all others. Pages are never given back: a page a change leaves keeps its bytes and stays in the file.
  - A build, `REINDEX`, `PACK` and `ZAP` write a new file (header, an empty root leaf) and add the entries one by one
    in the order the records are taken, as Clipper's DBFNDX does.
  - An entry goes after the entries of its key. A leaf that overflows keeps its first half (one more for an odd
    count) and a new page takes the rest; a branch keeps `(keys - 1) / 2` keys and the child after them, the next key
    goes up, a new page takes the rest; the record and key of the first entry past those kept move down over the
    rest (Clipper's steps, whose bytes past a page's entries the files keep). A root that splits gets a new root.
  - An entry that goes from the end of its leaf gives the first branch above that names the leaf its new last key. A
    page left with fewer entries than half a page's joins its right neighbour under the same branch (its left one
    when it is the last) when the two hold fewer than a page does together, a branch's with the key between them, the
    left page keeping them; else the two share them, the page that was short getting the larger half. A root branch
    left without keys gives way to its only child.

  `tests/run/rdd_ndx_bytes.prg` checks the files against Clipper's after the same operations (builds of every key type,
  equal keys, `UNIQUE`, keys of 100 bytes, appends, hundreds of random changes of two orders, exclusive and shared,
  `REINDEX`, `PACK`, `ZAP`, a root that gives way), and `rdd_ndx_format.prg` keeps a file Clipper changed, read and
  changed here. Outside the tests, builds of keys of 1 to 256 bytes and of 2,000 records, and random changes of keys of
  4 to 100 bytes (four entries a page or more) were the same bytes, and each program went on changing the other's files
  with the same results. Where they are not the same bytes: the changes of keys of 117 bytes or more (three entries a
  page or fewer), whose pages Clipper's steps join, share and leave empty otherwise (a leaf left empty there takes its
  place from another branch, a branch is left with one child and no key, and its keys may come from the bytes before a
  page in its memory). Each reads the other's files of such keys, and goes on changing them, with the same order and the
  same records found (checked for keys of 100 to 250 bytes, and by `rdd_ndx_long.prg`, which keeps a file Clipper
  changed): xbase takes a branch with one child and no key as it is, and a leaf a change leaves empty with no page to
  take entries from (one entry a page; the only child of a branch with no key) leaves its branch, and a branch left
  with no child its own (Clipper's DBFNDX reads no empty leaf). Clipper's DBFNDX breaks where xbase does not: its
  `ordKeyCount()` never returns, and it ends the program with an internal error for a logical key. A damaged file is
  an error, never a loop or a read outside the file (`rdd_ndx_damaged.prg`): a header whose sizes do not agree or whose
  root is past the file is `DBFNDX/1003` at opening; a page that says more entries than a page holds, a child of 0 or
  past the header's next page (capped at the file's pages), a path deeper than 40 levels, or a count that would read
  more pages than the file has is `DBFNDX/1010`.
- **CDX** (`cdx.c`, FoxPro's compound index as the reference writes it): 512-byte pages, every pointer a byte offset. A
  tag has a 1024-byte header (its root's offset, the key's length, its options: unique, partial, custom, FOR condition,
  compact and compound always; `DESCENDING`; the key's and the condition's texts); the header at offset 0 is the
  directory's, a tag whose keys are the other tags' names (10 bytes, blanks after) and whose record numbers are their
  headers' offsets; it alone holds the `RCHB` mark, the free list's head (offset 4, little-endian) and a change counter
  (offset 8, big-endian). Tags are numbered in the order of their headers. A page: its kind (root, leaf), entry count
  and left and right neighbours on its level (every level linked). A branch holds whole entries (the key, then the
  record number and the child's offset, big-endian), each the last entry of its child's tree, at most
  `(512 - 12) / (key + 8)`; bytes past its last entry are left as the steps that changed it left them. A leaf holds its
  free bytes, the masks and bit widths of a descriptor's three fields and its byte length (3 to 8), one descriptor per
  entry (the record number, the bytes it repeats of the entry before it, the trailing blanks or zeros it leaves out,
  little-endian) and the rest of each key packed from the page's end down; its record numbers' width is the tag's
  default, widened a byte at a time as they need. Freed pages hold the next free page's offset; pages are taken from
  that list first, else from the end of the file (a tag's header always from the end, zeros written at once).
  - The build sorts the keys (then by record) and fills pages in one pass, every leaf as wide as the table's record
    count needs, a new page taken before the parent entry of the page it ends; the header is written last.
  - Adding and removing an entry recompute its and its neighbour's compression; the levels above keep their entries
    of the child up to date and balance it with its neighbours: a leaf that overflows spills into new pages or in front
    of its right neighbour, leaves with a page's room to spare between them merge (a page left empty unlinked and
    freed), branches share their entries evenly over as many pages as they need, and a full root moves its entries to
    a new page and stays where it is over it (a tag's header never changes). Removing a tag frees its pages, children
    before their branch, then its header's two halves (in a shared file they are left).
  - SIx's form (`SIXCDX`, the bag's `six`): an entry of a leaf repeats no byte of the trailing fill of the entry
    before it (its repeated bytes are at most its length less the longer of the two trails: `dup_room`), and a custom
    tag's options are `0x06` ([Drivers](#drivers)); the rest is CDX's. `tests/run/rdd_sixcdx.prg` checks the files
    against the reference's SIXCDX after the same operations.
  - The free list's head is not read when a file is opened exclusive (pages freed by earlier sessions are not taken
    again), and is written when it changed; shared, it is read with the counter under every lock.

  The files are the reference's bytes after the same operations (`rdd_cdx_format.prg`: random changes of thousands of
  records, exclusive and shared, against its checksums; outside the tests, runs of tens of thousands of changes with
  keys of 1 to 240 bytes compared file by file). The pages kept in memory ([Performance](#performance)) are decoded
  when first read only as far as their header; their entries when a key is needed; a changed leaf's bytes are made
  from its entries once, when they are written. A tag that leaves its file
  (replaced, removed, its file made anew) finds no page any more, even if an order still names it.

- **MDX** (`mdx.c`, dBASE IV's multiple index as Clipper 5.3's DBFMDX writes it, byte for byte): every place is a number
  of 512-byte pages, a block two of them. Pages 0-3: the header (version 2, the table's name, the block's pages and
  bytes, 1 for the table's production file, the tag count, the file's pages, the date of the last change as year % 100,
  month, day) and the tag table at `0x200`: 47 slots of 32 bytes after slot 0, whose byte 17 is the root of a binary
  tree of the tags' names (each slot: its header's page, its name, its format byte, its left, right and parent slots,
  its key type). A tag's header block: the root's page, the pages of its blocks, its format (`0x10`, `0x08` descending,
  `0x40` unique), the key's type, length, the keys a block holds (`(1024 - 12) / item`), an item's length (the key and
  4, made a multiple of 4), the key's text at 24, a FOR flag at 245 and its text at 762, the pages of its first and last
  block. A tree block: its key count, the page of the tag's block made before it (the blocks of a tag are a chain), then
  items of a number and a key: a leaf's entries (record numbers, the number after the last 0); a branch's children
  (pages), each with the greatest key under it, the number after them its last child. The changes are Clipper's, byte
  for byte (the bytes past a block's items included): an entry goes after the entries of its key; a full block takes the
  new item, then gives its first half (with the new item when that goes there) to a new block at the file's end, and the
  greatest key of the new block goes up before it; a full root gets a new root first. A removed entry leaves its block;
  a block left empty leaves its parent and is never used again (nothing is ever freed, as in Clipper), and a branch's
  key follows the greatest key under it. `INDEX ON` adds the records' keys one at a time in record order (unique: the
  first of each key); `REINDEX`, `PACK` and `ZAP` make the file anew, as Clipper does: every tag's header first, then
  their roots, then each tag's keys (order.c's `fresh` build of an open bag starts it; the tags added after it are laid
  out with all of them once, before the file is next used). `DELETE TAG` takes the slot out, the slots after it a place
  down and the names' tree relinked (a slot with two children gives way to the next name); a tag of a name there
  replaces it in its slot. Shared, an operation takes the file's lock (below); the file keeps no counter of changes, so
  the blocks kept are dropped and the tags' headers read again at each operation. `tests/run/rdd_mdx_bytes` and
  `rdd_mdx_cross` check the bytes against Clipper's files (trees filled ascending, descending and at random, keys
  changed one at a time, numbers of every kind of digits, dates, FOR, DESCENDING and UNIQUE tags, REINDEX and ZAP, a
  shared file; files Clipper made, read and changed). Not the same bytes: Clipper leaves a copy of the old tag table in
  the header (bytes 48 to 511) after a REINDEX, leaves a removed tag's last slot as it was, and copies a tag's name
  without clearing the one it replaces (`NEWT` over `LONG1` is `NEWT1` there); xbase writes zeros. Clipper sets byte 246
  of a tag's header after some changes (a REINDEX or PACK after a change, changes in a shared file), whose meaning is
  unknown: xbase keeps the byte as it finds it and writes 0 in a new tag. A file not made with the table's name in its
  header (`INDEX ON ... TO <file>`) keeps its own name there (Clipper writes the table's).
- **NSX** (`nsx.c`, `xb_index_nsx`, SIx's index as the reference's `DBFNSX` writes it, byte for byte): a B-tree of
  1024-byte pages whose branches hold entries too (an entry is in one page), every place a byte offset (in a file whose
  signature is `I`, a page number: read and changed here, made by the reference under its 64-bit lock scheme; xbase
  makes `i` files). Page 0 is the header: its signature, a tag count, a counter of changes, the free list's head, the
  file's length, then 50 slots of a name and a header's page. A tag's header: its flags (`0x01` partial, `0x08` custom,
  ...), its root, the key's type (Clipper's codes), length, unique and descending flags and the key's and the
  condition's texts (256 bytes each). A branch: its count, the page before its first entry, then entries of a page, a
  32-bit record number and a key. A leaf packs its entries from offset 6: a record number of 2 to 4 bytes (as the
  table's record count needs), a byte of the entry's length, then the count of bytes it repeats of the key before it
  (the leaf's first one repeats the entry the branch above that leads there comes after; the tree's first one nothing)
  and the rest, as it is when shorter, else with its trailing blanks (zeros for a key not of characters) left out and
  runs of four bytes or more coded with `0xFF`. Keys are CDX's (strings, doubles, `T`/`F`), stored ascending and walked
  from the end for a descending tag; equal keys by record number. The changes follow the reference's steps (the comment
  at the top of `nsx.c`): an entry packs the entries after it in its leaf again; a leaf that overflows keeps its entries
  before the first that starts at offset 592 or past it, sends that one up and gives the rest to a new page; a full
  branch keeps its first half and sends the last up; a removed branch entry takes the next entry; a leaf left empty goes
  to the free list (only its kind and the next free page written; the bytes after them are left) with the branches above
  it left without an entry, and the entry that led there goes to the leaf beside it; new pages come from the free list,
  a build's from the end of the file, which ends with the last entry of the last branch moved into the last leaf when
  that is left empty. A tag replaced keeps its slot, its header's page and its place among the area's orders
  (`xb_index_format.keepsPlace`), its pages freed; a tag removed frees its pages and its header's. `REINDEX`, `PACK` and
  `ZAP` make the file anew, its tags in their slots' order, as one change of the counter, which counts the reference's
  writes of the header (one at the end of each operation that changed the file; shared, each commit). A custom tag is
  made empty by them, as the reference's. Where xbase is better than the reference: a key a unique tag adds that sorts
  after every key of its leaf and before the branch entry after it goes into that leaf (the reference puts it at the end
  of the last leaf after that entry, out of order); a damaged file (a count past a page's room, an entry past its leaf's
  bytes, a path deeper than 32 pages, a link out of the file, to a free page or to no page's start, a free list through
  a page that is not free, a walk past the entries the pages hold, a header's length that is no whole count of pages)
  is an error, never a loop or a read outside the file; a header's length short of the file's end is the end's, so
  that new pages never go over live ones (the reference appends at the header's length). The header's 50 slots are a
  limit in shared use too, a tag another program added counting (`Create error` past them; [the file
  protocol](#the-file-protocol)). `tests/run/rdd_nsx.prg`, `rdd_nsx_bytes.prg` and `rdd_nsx_cross.prg` check the files
  against the reference's after the same operations (builds of every key type, of thousands of records and of more
  than 65,536 (3-byte record numbers), keys of 1 to 250 bytes with runs and `0xFF` bytes, thousands of random changes
  exclusive and shared, descending, conditional and custom tags, tags replaced and removed, `REINDEX`, `PACK` and
  `ZAP`, files the reference made, read and changed here); `rdd_nsx_shared.prg` tags another area adds, replaces and
  makes again, and damaged headers and links.

Every format is checked against the reference's files: what one writes, the other reads, and after the same operations
the files are the same bytes (but the date of the last update). `tests/run/rdd_format.prg`, `rdd_memo_format.prg`,
`rdd_index_format.prg`, `rdd_cdx_format.prg` and `rdd_ndx_format.prg` keep files the reference wrote and check both
ways (the NDX files against Clipper 5.3's, as above).

## A table's files

`dbExists( cTable, [cIndex], [cDriver] )`, `dbDrop( cTable, [cIndex], [cDriver] )` and `dbRename( cTable, [cIndex],
cNewName, [cDriver] )` (`tablefiles.c`, extensions of Harbour's, its arguments and results) work on a table with its
memo file and production order file, those its driver has (`cDriver`, the default one without it; `DBFMEMO`'s as
`MemoSetSuper()` made it; `DBFBLOB`'s table is its memo file), or with `cIndex` on that order bag alone. Each name is
found as `USE` and `SET INDEX` find it (`SET DEFAULT`, `SET PATH`, the case-blind lookup:
[runtime.md](runtime.md#files)), with the driver's table or bag extension added when it has none; the memo file is the
one the table would open (`SET MFILEEXT` for FlexFile memos), and both companions are beside the table. Without
cNewName, `dbRename`'s second argument is the new name and the table is renamed (cDriver stays the fourth); a new name
without a directory stays in the table's. `.T.` sets `FError()` to 0; after a failure `FError()` tells why. An empty
name, a driver whose tables are no files (one written in xBase) and a bag named for a driver without orders (`SDF`,
`DELIM`, `DBFBLOB`; never its table) give `.F.` and leave `FError()` as it was; a table that is not a name is
`DBCMD/2019`. Safer than the reference:
- The files of a table are erased or renamed under the lock of the program's registry of open files
  (`xb_shared_erase_all`, `xb_shared_rename_all`, `core/shared_file.h`), so no flow opens one meanwhile: when an area
  of the program has one open (in any flow), none is touched, `.F.` with 32 (the reference erases or renames it under
  the area where the system lets it). `FErase` and `FRename` refuse such a file the same way. The table is erased last:
  a companion that cannot be erased leaves it.
- `dbRename` never replaces a file of a new name, the table's or a companion's (one the table does not have included):
  `.F.` with 5, nothing renamed (the reference overwrites it); a rename that fails midway renames back those done, as
  far as the system lets it.
- A directory is no table (`dbExists` `.F.`).
- `tests/run/table_files.prg`.

## SIx tables

The SIx driver's functions of tables, memos, locks, encryption, compression and triggers, which the reference carries:
`rdd/sixtables.c`, `rdd/six.prg` (those built on other functions), `rdd/sixcodec.c` (the compression and the cipher),
`include/six.ch` (the triggers' events and actions, `sx_File2Blob()`'s actions; the C side includes it too). They work
on the current area; with no table they give a neutral value (`.F.`, 0, `""`, `NIL`), no error. The bytes they write are
the reference's (`tests/run/six_tables_codec.prg`, `six_tables_crypt.prg`, `six_tables_triggers.prg`,
`six_tables_locks.prg`, `six_tables_memo.prg`, each checked against it; where xbase does otherwise, below, the tests
say so; `six_tables_rox_threads.prg`, `six_tables_pending.prg` and `six_tables_flow_end.prg` check that two ROX holders
never wait for each other for good, that no record is written without its keys and that no record a trigger writes
as a flow ends is lost).

- Compression (SIx's LZSS: a ring of 2048 bytes starting as blanks, matches of 3 to 18 bytes, a flags byte before
  every eight items; byte for byte the reference's across alphabets and lengths around the ring's and a match's).
  `_sx_StrCompress( cString )` gives the string's length (32 bits, little-endian) and its compressed bytes; when they
  would take more than 253 bytes past the string's own, `FFFFFFFF` and the bytes as they are (the reference's rule).
  `_sx_StrDecompress()` gives the string back; what is no such string (another type, under 4 bytes, bytes that do not
  give exactly the length they start with, a length past what its bytes can give) comes back as it is (the reference
  gives that many bytes, those its bytes do not give from its memory, and runs out of memory for a length past it).
  Another value comes back as it is from both. `sx_Compress( xValue )` and `sx_Decompress()` do the same to a string
  and to an array's elements (a new array), other values as they are. `sx_FCompress( cSource, cTarget )` writes the
  source file's length (its low 32 bits) and its compressed bytes into a new target file, `sx_FDecompress()` the bytes
  after the length expanded, which must give that length, as a string's must (the reference ignores it); the source as
  `SET DEFAULT` and `SET PATH` find it, the target made in `SET DEFAULT`'s directory; `.T.` sets `FError()` to 0, `.F.`
  tells why, and leaves no target: a source and target that are one file (5), a compressed file shorter than its
  length or of bytes that do not give it (31; the reference makes an empty file of the first).
- Cipher: `sx_Encrypt( cString, [cPassword] )` and `sx_Decrypt()`, under an 8-byte key: the password's first 8 bytes
  (NULs after a shorter one), or without one the current area's key; a value that is no string of a byte or more, or
  no key, comes back as it is. A generator seeded from the key's seven 16-bit words gives each byte a 16-bit number:
  the byte is turned right by its low 3 bits and gets its low byte added.
- Encrypted tables (`DBF` drivers' tables of plain fields, their version byte's low half 3 or 6; `dbf.c`): a password's
  key is the password ciphered under itself; a record written while the area has a key is encrypted (its flag `E`, `D`
  deleted), marked table or not, and one read encrypted is deciphered under it (without one its bytes stay as they are,
  and written back it keeps its flag). `sx_SetPass( cPassword )` gives the current area that key (`""`: none), its
  record written and read again: whether it took it (`.F.` for a table of memo fields, which takes none; the reference's
  `.T.`). `sx_SetPass( cPassword, nMode, [cDriver] )` keeps the password for the next table `USE` (`dbUseArea()`) opens
  with that driver (the default one without it; `""` none; a flow's own, taken once): its key; or `dbCreate()` makes:
  marked encrypted, and the area it opens it in (lNewArea) takes the key. `sx_SetPass( 1, "" )` gives the area's key
  (`NIL`: none). `sx_DbfEncrypt( [cPassword] )` writes every record again encrypted (under the password's key, else the
  area's) and marks the table (the version byte's low half 6); `sx_DbfDecrypt( [cPassword] )` writes them plain (under
  the area's key, else the password's) and takes the mark and the key away; each needs the table exclusive and writable
  and gives whether the table is then encrypted (decrypted). `sx_TableType()`: 2 for a marked table, 1 for another `DBF`
  table (0: none, or another driver's); `sx_IDType()` the same of the current record. Safer than the reference: with no
  key at all, encrypting and decrypting are refused (`.F.`; the reference marks plain records encrypted, and writes
  encrypted ones as plain), and so is decrypting a table open shared or `READONLY` (the reference tries). The tables the
  runtime opens for itself (the copies' `APPEND FROM` source, the data layer's areas) take no password: a record of
  theirs read encrypted is a `Read error` (5), never its ciphered bytes copied as values (the reference copies them).
- Triggers: a function an area calls at its events (`six.ch`'s `EVENT_*`) with the event, the area's number, the field
  (1-based; 0) and, for `EVENT_PREUSE` (the name as given), `EVENT_PUT` (the value to write) and `EVENT_GET` (the value
  read), that value by reference, which it may change (the name opened, the value written, the value read). `.T.` lets
  the operation go on; any other value refuses it, with no error: a table not opened (the area free, `NetErr()` `.F.`),
  no record appended, deleted or recalled, no `PACK` or `ZAP`, a field not written, and a table that stays open for
  `CLOSE`, `dbCloseArea()`, `CLOSE ALL` and a `USE` over it (which fails), never for the end of the flow; a read gives
  what the trigger left whatever it returns. `EVENT_UPDATE` comes before a changed record is written (before
  `EVENT_PRECLOSE` when it closes), `EVENT_POSTUSE` once the table is open, `EVENT_POSTCLOSE` once it closed: what they
  return changes nothing. An error the trigger raises goes to the program, the operation not done (`EVENT_POSTUSE`'s:
  the table stays open). `sx_SetTrigger( nAction, [cTrigger], [cDriver] )`: `TRIGGER_INSTALL` makes the function named
  (any letter case; one of none: no trigger) the current area's, `TRIGGER_REMOVE` takes it away, `TRIGGER_DISABLE` and
  `TRIGGER_ENABLE` stop and resume its calls, each giving the name before (`""`: none; while `EVENT_PREUSE` runs, they
  act on the table opening); `TRIGGER_PENDING` keeps it for the next table `USE` opens with the driver (a flow's own,
  taken once; `""` none; a driver of no name `DBCMD/2019`), giving `""`. The tables the runtime opens for itself
  (copies between files) take none. `sx_DefTrigger()` removes itself at `EVENT_PREUSE` and lets every event go on; a
  program may define its own. Not as the reference: a field write or read refused raises no error (the reference's
  assignment and field reference raise `BASE/1003`); a refused opening calls no `EVENT_PRECLOSE` and `EVENT_POSTCLOSE`
  (the reference's, whose refusal of the close then leaves the area half open). No operation gives `EVENT_PREMEMOPACK`
  or `EVENT_POSTMEMOPACK` (nor the reference's).
- Locks: `sx_Rlock( [nRecord | aRecords] )` locks the record (the current one by default; anything but a number is it)
  keeping the others (`dbRLock()`), each of an array (an array of logicals back); `sx_Unlock( [nRecord | aRecords] )`
  lets the record's lock go (anything but a number: every lock of the area); `sx_IsLocked( [nRecord] )` whether
  another user holds it, its lock taken and let go (a lock the area holds, an exclusive table's and the file lock's
  answer `.F.` and stay: the reference lets the area's own go); `sx_GetLocks()` is `dbRLockList()`; `sx_IsFLocked()`,
  `sx_IsShared()`, `sx_IsReadonly()`, `sx_TableName()` (the path as opened). `sx_LockRetry( [nRetries] )`: record and
  file locks answer at once, nothing is tried again, and the number given comes back (the reference's).
- `sx_Rollback( [nArea] )`: the current record's changes not yet written go (the record read again; one appended and
  not written stays, blank), in the current area or area nArea; with 0, also in the areas its relations lead to.
  `.T.` for a `DBF` table.
- Semaphores (`sx_MakeSem( [cName | nOrder] )`, `sx_KillSem()`, `sx_IsSem()`): a file of the name (its ASCII letters in
  lower case, `.sem` added when it has no extension; without a name, the name of the order the argument gives, the
  controlling one for none or 0, with a table open), found as `SET DEFAULT` and `SET PATH` say, whose first 2 bytes
  are the count of its users (signed 16 bits, little-endian). It is opened exclusive as a table is (the registry, the
  system's sharing: `flock` on POSIX, the share mode on Windows, as the reference's), tried again 25 times 10 ms apart
  while another program or flow has it. `sx_MakeSem()` makes it when it is not there (an empty file counts as new) and
  gives the count after it added one; `sx_KillSem()` one less, erasing the file at 0; -1 when the file cannot be had
  or holds a single byte. `sx_IsSem()`: whether the file is there and can be had.
- ROX locks (`sx_ROXLock( [xOrder], [cBag] )`, `sx_ROXUnlock()`, `sx_IsMyROX()`, `sx_IsROXLock()`; the order as
  `ordSetFocus()` names it, 0 none, none the controlling one): the read lock of the order's file ([The file
  protocol](#the-file-protocol), the same bytes as the reference's: programs of both exclude each other's writers)
  held for the program across its operations (`xb_ifile_hold`), until as many `sx_ROXUnlock()` (one more does nothing;
  the reference ends with an internal error) or the file closes. Other users read it; their changes wait (another
  program, another flow) or, in another area of the same flow, which would wait for itself, fail with its write error.
  The holder's own change of a record's keys takes the write lock in its place and the read lock back after (the
  reference's end with an internal error), the file's entries written whole; that write lock is tried for about half a
  second, never waited for (two holders would wait for each other for good): when it cannot be had, the change's write
  error (33). A change whose keys could not be written stays pending, never written without them: the record's next
  writes (a move, `COMMIT`, `UNLOCK`) try again, `sx_Rollback()` drops it, and closing the area drops it (a record
  appended keeps its blank). `sx_IsMyROX()`: whether the area holds it; `sx_IsROXLock()`: or another user holds the
  file's lock now (the reference's `.T.` whenever the order is there).
- Memos and structures: `sx_IsDBT( [cDriver] )` (`rddInfo( RDDI_MEMOTYPE )`), `sx_MemoExt( [cExtension], [cDriver] )`
  (the extension before; a FlexFile driver's files take the new one, `SET MFILEEXT`; a `DBT` file's is always `.dbt`),
  `sx_MemoBlk( [nSize], [cDriver] )` and `sx_SetMemoBlock()` (`rddInfo( RDDI_MEMOBLOCKSIZE )`), `sx_Blob2File( cFile,
  xField )` and `sx_File2Blob( cFile, xField, [nAction] )` (`dbFileGet()`, `dbFilePut()` of the field named or by
  number; `BLOB_FILECOMPRESS` and `BLOB_FILEENCRYPT` store the bytes as they are, as the reference does).
  `sx_MemoPack( [nBlockSize], [bEval], [nEvery] )` writes a `DBT` (dBASE III or IV) or FoxPro `FPT` file again with
  every record's memos, deleted ones' too, from its first block in record order (`PACK`'s steps: [Files](#files)); a
  FlexFile file keeps its memos where they are (values by pointer may be anywhere), its free blocks taken again by its
  list. The table must be exclusive and writable (`Exclusive required`, `Write not allowed`); bEval runs before and
  after (the reference's also every nEvery records), and the file keeps its block size (the reference takes
  nBlockSize for an `FPT` file). `sx_dbCreate( cFile, aStruct, [cDriver] )` is `dbCreate()` of SIx's variable fields
  as `V` fields (a `V` field 6 bytes longer, a `D` field of 3 bytes and an `I` field of 4 a `V` field), which no driver
  here keeps (`DBCMD/1014`), and gives whether the table is there; `sx_VSigLen( xField )` a field's length, a `V`
  field's less 6; `sx_VFGet( cExpression, nLength )` the expression's value padded to nLength.

## Information functions

`rdd/info.c` and `ordcmd.c`, with Clipper's codes in `dbinfo.ch` and `ord.ch` (C reads the same files). Each works on
the current area (an aliased expression for another); with no table open it is `DBCMD/2001` (but `AFields()`: 0), and a
code that is not a number (or `dbFieldInfo()` without a field number, `dbRecordInfo()` with a record that is not one) is
`DBCMD/1034` (`dbInfo`), `1031` (`dbFieldInfo`), `1032` (`dbRecordInfo`) or `1033` (`dbOrderInfo`) `Argument error`. A
code of none gives `NIL`.

- `dbInfo( nInfo, [xNew] )` (`DBI_`): whether the table is a `DBF` file and records can be written (`.T.` for the `DBF`
  driver's tables, `.F.` for another's), `Header()`, `LUpdate()`, `RecSize()`, `dbRLockList()`, the table's extension,
  its path as opened, whether the file lock is held, the relations from the area, the table's file handle, `Bof()`,
  `Eof()`, `dbFilter()`, `Found()`, `FCount()`, the record locks held, whether the current record's bytes are read
  (navigation leaves them unread), `Alias()`, whether the table is shared, its memo file's extension, handle and block
  size (no memo file: `NIL`), the runtime's version (`DBI_DB_VERSION`, `DBI_RDD_VERSION`: `"0.1.0"`, with `xNew` 1
  the driver's name in parentheses after it). What only a `DBF` table has (path, handles, buffer, memo file) is `NIL`
  for a table of another driver. `xNew` changes nothing (none of Clipper's drivers takes it either).
- `dbRecordInfo( nInfo, [nRecord], [xNew] )` (`DBRI_`): of the record (the current one by default) its deleted mark
  (another record's read from the table, the current record's change written first, the area staying where it is;
  none past the last: `.F.`), whether the area may change it (an exclusive table, the file lock or the record's lock),
  the record's length, its number, whether the current record has changes not yet written.
- `dbInfo( DBI_LOCKSCHEME )` (the reference's code): the lock scheme the table follows ([The file
  protocol](#the-file-protocol)), read only.
- `rddInfo( nInfo, [xNew], [cDriver] )` (the reference's, its `RDDI_` codes in `dbinfo.ch`; `cDriver` the default one
  without it, `DBFMEMO` as `MemoSetSuper()` made it; one of no name `DBCMD/2019`): what a driver's tables are, read
  only: whether they are `DBF` files and their records can be written, a text driver's delimiter and separator, the
  table, memo and order files' extensions (`RDDI_MEMOEXT` as `SET MFILEEXT` makes it; the production order file's, `""`
  without one), local files (`.T.`, not remote, not past 4 GiB), the table type (`DB_DBF_STD`), the memo type
  (`DB_MEMO_DBT`, `DB_MEMO_FPT` for FlexFile files, `DB_MEMO_NONE`) and version, the block size of new memo files (512
  for `DBT`), whether freed memo blocks are used again, production and multi-order files, equal keys kept in record
  order, custom orders, BLOB files of its own (`DBFBLOB`), and the lock scheme of its tables (the driver's: the
  reference gives 0 unless a program set one for the driver, which xbase does not keep). The settings among the codes
  (`RDDI_STRICTREAD`, `RDDI_OPTIMIZE`, `RDDI_AUTOOPEN`, `RDDI_AUTOORDER`, `RDDI_AUTOSHARE`, a FlexFile driver's
  `RDDI_MEMOBLOCKSIZE`) are `Set()`'s, one for every driver, and `xNew` sets them as `Set()` does. Where the
  reference answers otherwise, xbase tells its own files: the reference keeps the settings per driver
  (`RDDI_AUTOSHARE` a logical there, Clipper 5.3's number here); its `NTX` orders may be several in a file (Clipper's
  and xbase's one); its `DBT` files report a block of 64 and FlexFile's memo version (xbase's: 512, `DB_MEMOVER_STD`);
  its text drivers report records written, no delimiter and separator, 0 or 64 where they have no table type, lock
  scheme or memo (xbase: `.F.`, `DELIM`'s `"` and `,`, `NIL`); its `DBFBLOB` reports `.dbf` tables (xbase: its `.dbv`
  file, not a `DBF` one, of blocks of 1 byte); its default `DBFCDX` scheme is FoxPro's, 3 (Clipper 5.3's, 2, here). A
  code of none: `NIL`.
- `dbFieldInfo( nInfo, nField, [xNew] )` (`DBS_` of `dbstruct.ch`: the field's name, type, length and decimals; `NIL`
  for a field of none) and, for a memo field of a FlexFile memo file, the `DBS_BLOB_` codes below; another code, and a
  `DBS_BLOB_` code of another field (a `DBT` table's memo too, a field of none), are the driver's `0` `Operation not
  supported` (no operation, nothing to retry or default), as Clipper's.
- `AFields( [aNames], [aTypes], [aLengths], [aDecimals] )` fills the arrays given (others are left out) with the
  fields' attributes, as many as the table has and the shortest array holds, and gives that count (no table: 0).
- `dbOrderInfo( nInfo, [cBag], [xOrder], [xNew] )` (`DBOI_`, the order named, in file `cBag` when given, else the
  controlling one): its condition, key expression, `ordKeyNo()` (also `DBOI_KEYNORAW`), `RecNo()`, its name, position,
  file name without directories and extension, `ordBagExt()`, `ordCount( cBag )`, the file's handle, whether it has a
  condition, is descending (`xNew` turns it: [Orders](#orders)) and unique, the file's path as opened, the key's type,
  length and decimals, `ordKeyCount()` (also `DBOI_KEYCOUNTRAW`), the key's codeblock, `ordKeyVal()`, its scope's top
  and bottom (`xNew` sets them; `DBOI_SCOPETOPCLEAR` and `DBOI_SCOPEBOTTOMCLEAR` clear them and give `.T.`), whether
  it is custom (`xNew` changes it), `ordSkipUnique( xNew )`, `ordKeyAdd()` and `ordKeyDel()` with `xNew` as the key,
  the keys an order being made has taken so far (`DBOI_KEYSINCLUDED`, from its `EVAL` block; 0 otherwise),
  `DBOI_HPLOCKING` `.F.`, `DBOI_OPTLEVEL` 0, and the settings `Set()` keeps for `DBOI_STRICTREAD` to `DBOI_AUTOSHARE`
  (`xNew` sets them). With no order: the empty value of the code's type, but the extension, `ordCount()`, and the
  record order's position and count (`RecNo()`, `LastRec()`).
- `dbFileGet( nField, cFile, nMode )` writes the value of a character or memo field into the file (found, and
  `dbFilePut()`'s too, as `SET DEFAULT` and `SET PATH` say: [runtime.md](runtime.md#files)), made anew
  (`FILEGET_OVERWRITE`) or added at its end (`FILEGET_APPEND`; made when there is none); an empty value writes nothing
  (`.T.`). `dbFilePut( nField, cFile )` makes the file's bytes the field's value as an assignment writes it (a character
  field takes what it holds; the errors of a field's write), `.F.` at the end of the table. A field of none, and for
  `dbFileGet()` one that is no text, is the driver's `1020` `Data type error`; a file that cannot be made or opened is
  the driver's `Create error` or `Open error` (subcode 0, as Clipper's), which may be retried or defaulted (`.F.`); when
  its handler closes the area, what was read from the table is still written out, and a file's bytes read are stored
  nowhere (`.F.`; `NIL` from `BLOBDirectImport()`); `nMode` and `cFile` are required (`DBCMD/1042`, `1041`). `blob.ch`
  makes `BLOBExport()` and `BLOBImport()` of them (`BLOBExport()` without a mode is `DBCMD/1042`, as Clipper's) and
  `BLOBGet()` of `dbFieldInfo()`.
- Values by pointer and the root (`blob.ch`'s `BLOBDirect*()` and `BLOBRoot*()`, `dbInfo()`'s `DBI_BLOB_` codes) in an
  area whose memo file is a FlexFile one (`DBFCDX`, `DBFMEMO`, `DBFBLOB`, an `FPT` table under `DBFNTX`; elsewhere
  `NIL`, as Clipper's DBFNTX gives): a pointer is a memo's block. `BLOBDirectPut( nOld, xValue )` stores the value as a
  memo field would, the memo at `nOld` (0: none) freed, and gives its pointer (0 for `""`, which stores nothing);
  `BLOBDirectGet( nPointer, [nStart], [nCount] )` its value (0: `""`), a string's part from `nStart` (none or 0: the
  first byte; negative: counted from the end, before the first: nothing), `nCount` bytes (none, 0 or negative: to the
  end), as Clipper's, the same part `BLOBGet()` gives; `BLOBDirectExport( nPointer, cFile, [nMode] )` writes the memo's
  bytes (an array's as stored) into the file as `dbFileGet()` does; `BLOBDirectImport( nOld, cFile )` stores the file's
  bytes as text and gives the pointer. `DBI_BLOB_DIRECT_LEN` gives the memo's stored length, and `DBI_BLOB_DIRECT_TYPE`
  its type's letter as Clipper's: `C` text, `A` an array, `U` `NIL`, `E` any other value, `?` for pointer 0.
  `BLOBRootPut( xValue )` makes the value the root (the root before freed; `""`: none), `BLOBRootGet()` gives it (`NIL`
  for none); in a shared file `BLOBRootPut()` needs the root's lock, `BLOBRootLock()` (a write lock on the root's 4
  bytes of the header, `0x218`, not waiting: [The file protocol](#the-file-protocol)), else the driver's `1022` `Lock
  required`; `BLOBRootUnlock()` lets it go. Where locks are mandatory (Windows, as DOS), the root's bytes cannot be read
  through another handle while the lock is held, so `BLOBRootGet()` there is a Read error then; the other bytes of a
  shared file's header are read and written apart from them, so memos are written meanwhile. `DBI_BLOB_INTEGRITY` tells
  whether the free list is sound (its areas within the file and apart), `DBI_BLOB_RECOVER` writes it again with its
  sound areas (`NIL`); `DBI_BLOB_OFFSET` gives `NIL`, as Clipper's. For a memo field (`dbFieldInfo()`),
  `DBS_BLOB_GET` gives its value (`BLOBGet()`: a string's part, as above), `DBS_BLOB_POINTER` its block,
  `DBS_BLOB_LEN` and `DBS_BLOB_TYPE` the stored length and the type's letter (`C` for none); `DBS_BLOB_OFFSET` is
  `Operation not supported`, as Clipper's. A pointer is an integer of 10 columns, as Clipper's.
  Where xbase does better (`tests/run/rdd_flex_more.prg`; `rdd_dbfblob.prg` checks the rest against Clipper's files): a
  codeblock put is `Operation not supported` (Clipper's crashes), `BLOBRootPut( NIL )` makes `NIL` the root (Clipper's
  frees the old root and keeps pointing at it), `BLOBDirectExport()` with `BLOB_EXPORT_APPEND` appends to a file there
  (Clipper's crashes), `BLOBRootPut()` of a shared file works under the root's lock (Clipper's `DBFBLOB` refuses it even
  then), arguments that are none give `NIL` or `""` (Clipper's crashes on some).

Where xbase does not follow the reference (Clipper 5.3, `tests/run/rdd_info.prg`, `rdd_order_info.prg`): the NTX driver
answers every `dbOrderInfo()` code as the CDX one does (Clipper's gives `NIL` past `DBOI_UNIQUE`); codes that Clipper's
DBFCDX answers wrongly (`DBOI_RECNO` `.F.`, `DBOI_KEYTYPE` a number, `DBOI_KEYDEC` `.F.`, `DBOI_SETCODEBLOCK` no block,
the settings `.F.` whatever they are, codes of none `.F.`) give what they name; `DBI_FULLPATH` gives the path (Clipper's
DBFNTX `NIL`); `DBRI_LOCKED` is `.T.` under the file lock, and `DBRI_DELETED` and `DBRI_UPDATED` of the current record
named by its number tell its changes not yet written (Clipper's reads the table for them, and gives the current record's
`DBRI_UPDATED` for any); extensions are in lower case and the versions, handles and paths are the runtime's.
`dbFileGet()`'s `FILEGET_APPEND` appends (Clipper's fails and leaves the file empty), it writes a character field's
value (Clipper's ends the program with an internal error, as with DBFNTX's tables), and `dbFilePut()` keeps a `Chr( 0 )`
in a character field (Clipper's cuts the value there). Clipper 5.3's FlexFile drivers number the fields of the
`DBS_BLOB_` codes from 0 (`BLOBGet( 1 )` is the first field's), give `?` for `DBS_BLOB_TYPE` and a byte offset for
`DBS_BLOB_POINTER`, which its `BLOBDirectGet()` does not take; xbase takes the field's number, as its documentation
says, and the block. Custom orders walk their entries in key order, a record's every entry in its place, and
`ordKeyDel()` removes only the entry of the key it is given (Clipper's DBFCDX walks a record with several entries out of
order and removes another entry of the record when the key is not there).

## SIx functions

SIx 3's functions of orders, keys and drivers, which Clipper 5.3 has not (its DBFCDX is SIx's driver without them) and
the reference has: `rdd/sixorders.prg` over the order functions above, `rdd/sixorders.c` for what needs the runtime's
own state; checked against the reference (`tests/run/six_orders.prg`, `six_modes.prg`, `six_values.prg`).

- Naming an order (`[xTag], [xBag]`), one rule for every function (`SixOrder()`): a name or a position, among the
  orders of the file `xBag` names (`cBag`, a file's name in any spelling; `nBag`, a position among the area's order
  files from 1, in the order of their first orders) or, without `xBag` (`NIL` or `""`), among the area's orders;
  another `xTag`, the controlling order. A bag that is neither (a number below 1, another type) names nothing: the
  function gives what it gives without a table (`NIL`, 0, `.F.` or -1, as below). The reference has two rules: its
  `sx_SetTag()` and `sx_KillTag()` take a name in file `nBag`, its other functions take the name anywhere then (its
  `sx_TagOrder( "NUM", 2 )` finds `NUM` in the first file).
- `sx_TagOrder()` the order's position (0 for none), `sx_TagNo()` its position in its file, `sx_IndexName()` its file's
  path (`DBOI_FULLPATH`'s; `""` for none, `NIL` without a table), `sx_IndexCount()` the files open, `sx_FileOrder()`
  the controlling order's file's position (`DBCMD/2001` without a table), `sx_SetFileOrd( [nBag] )` the first order of
  that file controlling (none for a file of none; without `nBag` nothing changes), giving `ordSetFocus()`'s value,
  `sx_IndexType()` `DBOI_TYPE_COMPOUND` (a file of several orders: CDX, MDX), `DBOI_TYPE_NONCOMPACT` (NTX, NDX) or
  `DBOI_TYPE_UNDEF` (none; `ord.ch`), one string alone naming a file (one not open: none; the reference's gives the
  controlling order's kind for any name).
- Files: `sx_TagCount( [xBag] )`, `sx_Tags( [xBag] )` the count and the names of the orders of file `nBag` or `cBag`,
  else of the controlling order's file; `sx_TagInfo( [cBag] )` `{ cName, cKey, cFor, lUnique, lDescend, lCustom }` of
  each order of the file (another value: of every order; the reference's fails for a file); `sx_SetTag( xTag, [xBag] )`
  makes the order controlling (an empty name or 0: none), `.T.` when it did; `sx_KillTag( xTag, [xBag] )` takes the
  order out of its file (`ordDestroy()`), and with `xTag` `.T.` closes the orders of the file `xBag` names (the
  controlling order's without it) and erases it, the table's header then telling of no production file when it was
  that one, as `ordDestroy()` of its last order does (`xb_area_bag_drop`): whether it did (a file another program has
  open stays: `.F.`; the reference's is `.T.` for an order of none, and its erased production file stays in the header,
  so that the table no longer opens with `sx_StrXCheck()` on). `sx_ClearOrder()` is `ordBagClear()`,
  `sx_FindRec()` `ordFindRec()`.
- Keys: `sx_KeyCount()` and `sx_KeyNo()` are `ordKeyCount()` and `ordKeyNo()` of the order (no order: `LastRec()`,
  `RecNo()`), `sx_KeyData()` its key of the current record (`NIL` for none), `sx_KeyGoto( [xTag], [xBag], nKeyNo )`
  `ordKeyGoto()` in that order, which need not be the controlling one (it stays so; `.F.` for `nKeyNo` 0),
  `sx_KeyAdd()` and `sx_KeyDrop( [xTag], [xBag], [xKey] )` `ordKeyAdd()` and `ordKeyDel()` (`.F.` for no order; the
  reference's `sx_KeyDrop()` may remove another entry than the key's), `sx_KeySkip( [n] )` `ordSkipRaw( n )` and
  whether the area is then on a record (neither past the end nor before the first), `sx_SkipUnique( [n] )`
  `ordSkipUnique()` giving `NIL`, `sx_TagUnique()` `ordIsUnique()`, `sx_Descend()` turns the order the other way
  (`ordDescend()`).
- Seeks: `sx_SeekLast( xKey, [lSoft] )` is `dbSeek( xKey, lSoft, .T. )`, soft only when `lSoft` is `.T.` (not by `SET
  SOFTSEEK`), `.F.` without arguments; `sx_WildSeek( cPattern, [lContinue] )` is `ordWildSeek()` in the controlling
  order, and without one, or with a pattern that is not a string or empty, goes to the end (`.F.`); `sx_WildMatch(
  cPattern, cValue )` matches as `ordWildSeek()` does (`xb_wild_match`'s prefix rule: `"ab"` matches `"abc"`).
- Scopes: `sx_SetScope( nScope, [xValue] )` gives the controlling order's top bound (`nScope` 0, or not a number) or
  bottom one (another number) and sets it to `xValue` when one is given (`NIL` sets nothing); `sx_ClrScope( [nScope]
  )` clears the top one (0), the bottom one (another number) or both (2, the default). The reference's take their
  first argument as the order too, so they set no scope where its controlling order is not that position.
- How changes keep an order (`sx_Thermometer()`): 1 fully; 2 fully, but it lacks records (built from some: `NEXT`,
  `RECORD`, `REST`, `USECURRENT`, which a CDX file notes, or chilled or custom since); 3 `sx_Chill()`'s mode, the
  "changes only" of SIx: a change of a record moves the entry it has (or takes it away) and gives none to a record
  without one, an appended record too (`xb_order.chill`; whether the record has its entry is looked for when it
  starts to change), until `sx_Warm()` or the order is built again (`REINDEX`, `PACK`, `ZAP`); 4 frozen, a custom order
  (`sx_Freeze()`, `ordCustom()`; NTX keeps none, so it does not freeze there); -1 for no order. `sx_Chill()` (not for a
  custom order) and `sx_Freeze()` give whether the order is in that mode then, `sx_Warm()` whether it is not chilled
  (`.T.` for no order, as the reference's); `ordCustom( , , .F. )` thaws a frozen order (the reference's stays
  frozen). The chill is the order's while it is open, not written into its file; the reference's notes the mode and
  keeps every record's entry nevertheless.
- The order being made, for its `EVAL` block: `sx_IsReindex()` whether it is made again (`REINDEX`, `PACK`, `ZAP`),
  `sx_Step()` its `EVERY` (else the pending `ordCondSet()`'s, 0 for none), `sx_KeysIncluded()` the keys taken so far
  (`DBOI_KEYSINCLUDED`), `sx_I_IndexName()` and `sx_I_TagName()` its file's path and its name (`""` when none is
  made). `sx_SortOption()` is `.T.`: `SORT` takes the records of its scope in the controlling order, always.
- Values: `sxChar( [nLength], [@xValue] )` a value as text (a number's `Str()`, a date's `DToS()`, `T` or `F`; another
  value: `""`, 10 blanks without `nLength`), with `nLength` without its leading blanks and padded or cut to it;
  `sxNum()` as a number (a string's `Val()`, a date's day number, 1 or 0; another value 0.00), `sxDate()` as a date (a
  string's `CToD()`, the date of a day number; another value the empty date), `sxLog()` as a logical (the strings `T`,
  `Y`, `.T.`, `.Y.` in either case, a number but 0); each writes it into the variable passed by reference. `sx_SlimFast(
  cExpr )` the expression in upper case with each run of blanks outside quotes as one. `sx_DToP( dDate )` the date
  packed in 3 bytes, big-endian: the year's 15 bits, the month's 4, the day's 5 (the empty date, and what is no date, as
  zeros); `sx_PToD( cPacked )` the date of the first 3 bytes (the empty date for fewer, or for bytes that are no date).
  `sx_FNameParser( cFile, [lPath], [lExt] )` the file's name without blanks around it, as `SET DIRSEPARATOR`, `SET
  FILECASE` and `SET DIRCASE` change it, without blanks around its name and extension, with its directory and extension
  only when asked for (a name starting with a dot is an extension, as everywhere in the runtime). `sx_Version()` the
  runtime's version (3: with xbase's name; 1 and 2, the build's date and time, which xbase does not keep: the empty date
  and `""`), `sx_Error()` 0 (errors go to the error block).
- Drivers: `rdd_Count()`, `rdd_Name( n )` (`rddList()`'s, `""` for none), `rdd_Info( [xDriver] )` `{ cName, .T.,
  cTableExt, cOrderBagExt, cOrderExt, cMemoExt }` of the driver an area (a number) uses (the reference's gives `{}`),
  one named, or the default one (`{}` for none). `sx_AutoOpen( [lOpen], [cDriver] )` is `rddInfo( RDDI_AUTOOPEN )`,
  `sx_AutoShare( [lShare], [cDriver] )` whether `SET AUTOSHARE` is not 0, `lShare` setting it to 1 or 0 (Clipper
  5.3's numbers; the reference's keeps a logical). `sx_StrXCheck( [lStrict], [cDriver] )` (`DBCMD/2019` for a driver
  of no name), for the tables of the DBF drivers whose orders have production files (`DBFCDX`, `DBFMDX`; the other
  drivers, those written in xBase among them, have no such flag in a header, and their production files open as
  without it): with it on, `USE` opens the production order file as the table's header says it has one (byte 28's
  `0x01`), whatever `SET AUTOPEN`; a file the header names that cannot be opened is an `Open error`, and the `USE`
  fails as when the table cannot be opened (no table open in the area, whatever the error block answers); off (the
  default), when `SET AUTOPEN` is on and the file is there. `sx_SetTurbo( [lOn], [cDriver] )` (`BASE/3012` for a
  driver of no name) and `sx_TurboArea( [lOn] )` (the area's own flag; another value given back to `sx_SetTurbo()`'s)
  keep and tell SIx's turbo (dirty) reading of orders without their locks, which xbase never does. `sx_StrXCheck()` and
  `sx_SetTurbo()` are an environment's settings, one setting whatever `cDriver` names, as `rddInfo()`'s.
- INI files: `_sx_IniInit( nArea )` reads the table's `.ini` file (its name with that extension, beside it): sections
  `[NAME]` of lines `KEY=value` (keys in upper case; both without blanks around them; a later line of a key gives its
  value; lines starting with `;` or `#` and those before the first section left out), which `sx_IniHeader( cSection,
  [nArea] )` gives as `{ cKey, cValue }` pairs (a copy; `{}` for none), kept with the table open in the area
  (`xb_area.six`: another table opened there, or another flow's area, has none); the section `SXKEYWORDS`'s `TRIGGER`
  installs that trigger in the area when `sx_SetTrigger()` is there. `.F.`; without the file (or with an empty one) the
  area has no sections (the reference keeps those it read before), a closed area is `DBCMD/2001`. `_sxOpenInit()`, the
  sharing, read-only mode and alias an area being opened takes from the file, does nothing: xbase opens a table in one
  step, so none is being opened at a call (the reference's changes the settings of an area already open, which nothing
  reads again). The reference keeps the sections in a `PUBLIC` variable, by area number; xbase with the table.

## Settings

The database settings (`xb_db_settings`, an environment's as every `SET`; `Set( _SET_MBLOCKSIZE )` to `Set(
_SET_AUTOSHARE )`, [runtime.md](runtime.md#functions)), checked against Clipper 5.3, and two of the reference's:

- `SET MBLOCKSIZE TO <n>`, `SET MEMOBLOCK TO <n>` (64): the block size of the `FPT` and `DBFMEMO`'s `DBV` files
  `dbCreate()` makes (`DBFBLOB`'s have blocks of one byte), 1 to 65535 (Clipper keeps any number's low 16 bits, 0 too,
  which makes a file no program reads); `DBT` files keep their 512 bytes, as Clipper's do. Either program reads the
  other's files of any block size.
- `SET MFILEEXT TO <c>` (`""`: the format's): the extension of the `FPT` and `DBFMEMO`'s `DBV` files `dbCreate()` makes
  and `USE` opens (`".MMO"`), added in the name's letter case; `DBT` files keep `.dbt`, as Clipper's DBFNTX does. A
  table opened without the setting it was made with finds no memo file (`Open error`, 1002).
- `SET AUTOPEN`, `SET AUTORDER` ([Orders](#orders)): whether `USE` opens the production order file, and which of its
  orders it makes controlling.
- `SET STRICTREAD`, `SET OPTIMIZE` (on), `SET AUTOSHARE TO <n>`: kept for `Set()` and `dbOrderInfo()` alone. Orders are
  always built from the records as the driver reads them, there is no optimizer of filters to turn on, and the sharing
  of a table is the program's (`SET EXCLUSIVE`, `USE ... SHARED`) on every system.
- `SET DESCENDING` ([Orders](#orders)) turns the controlling order.
- SIx's `sx_StrXCheck()` (the production file opened as the table's header says) and `sx_SetTurbo()` ([SIx
  functions](#six-functions)).
- The reference's `SET HARDCOMMIT` (`Set( _SET_HARDCOMMIT )`, 106; on): whether `COMMIT` (`dbCommit()`,
  `dbCommitAll()`) has the system write the table, its memo file and its order files to the disk after writing them
  (`fsync`; `FlushFileBuffers` on Windows), or leaves them in the system's cache. The reference also writes them to the
  disk at every close with it on; xbase's close does not, as Clipper's.
- The reference's `SET DBFLOCKSCHEME TO <n>` (`Set( _SET_DBFLOCKSCHEME )`, 108; 0): the lock scheme of the tables
  opened afterwards ([The file protocol](#the-file-protocol)); a negative number is `BASE/2020`.

## Performance

- Navigation reads no record: `GO`, `SKIP` and `SEEK` set the record number, and the driver reads the record when a
  field, its deletion flag or a key is first used (`load`). In order, a `SKIP` moves the order's cursor (the path from
  the root to the entry, kept from one call to the next while the order does not change) to the next entry.
- Each index file keeps pages in memory (`ifile.c` over `pages.c`, for every index format): NTX up to 4096 pages of 1 KB
  when the file is exclusive, 512 when shared (other programs' changes drop them, and every change writes the changed
  ones back); NDX the same counts of its 512-byte pages, MDX of its 1 KB blocks (shared, both dropped at every
  operation); CDX 512 pages, and up to 2048 while their decoded nodes (2.5 KB each with its keys whole, which long keys
  make larger) take less than 8 MB. Slots are made as pages come, found by a hash of the page's offset (the page used
  last checked first), and kept in the order of their last use (a list, updated in constant time), so a page read takes
  a free slot, else a new one, else the one used longest ago (NTX: that no operation holds; CDX: the pages an operation
  works on are its latest); pages changed are written on `COMMIT`, at closing, or when the cache needs their slot.
- The pages every table and index file keep in memory count in one total for the process (a CDX page's key buffer
  too). Past its minimum (an NTX file's first 256 pages, a CDX file's first 512, a table's pages while they take less
  than 64 KB), a cache makes a slot only while the total stays within a budget, 256 MB at start, else it reuses its own
  oldest page; a cache never gives back the slots it made, and a file's pages leave the total when it is closed.
  `__dbPageCache( [nBudget] )` returns `{ the bytes the pages take, the budget before the call }` and sets the budget
  from a number of 0 or more (0: no cache makes a slot past its minimum; the slots made before stay).
- A page is searched by halves over its offsets; a key compares with `memcmp`.
- Counting (`ordKeyCount()`, `ordKeyNo()`) and `ordKeyGoto()` read the pages' entry counts, never one entry at a time:
  the pages where the bounds fall (`ordKeyNo()`: the current entry's path) are searched, the subtrees between them
  counted whole (`count`, `count_before`, `select` of the format). An NTX page does not keep the size of the tree under
  it, so the cost is the pages between the bounds (`ordKeyGoto( n )`: those before entry n), each read once; a count
  that would read more pages than the file has is a broken file (a loop), `DBFNTX/1010`. The count of a whole order (no
  scope) is kept with the index's change count (an NTX tag's, a CDX bag's), which every entry added or removed and every
  change of another program found at the lock moves: `ordKeyCount()` asked again reads nothing.
- Files are read and written at a position in one call (`pread`/`pwrite`, `ReadFile`/`WriteFile` with an offset;
  `xb_platform_file_read_at`), the last record with the end mark after it in one write. Records read in order come
  64 KB at a time (a shared table's under the file lock, or while a copy reads it: `snapshot`).
- An exclusive table keeps records read out of order (an order's navigation, `GO`) in pages of whole records, about
  4 KB each (one record when a record is longer), up to 1024 of them while they take less than 4 MB and the process's
  budget allows (`pages.c`, keyed by the page's number): a record read is taken from its page when the page holds it,
  else its page is read (the record alone when the page cannot be read whole: a file shorter than its header says). A
  page holds the records the file had when it was read (a record appended after reads the page again); a record
  written changes its page's copy too, and `PACK`, `ZAP` and a failed write of the records kept behind drop them. A
  shared table reads each record from the file (other programs change it).
- An exclusive table keeps the records written at its end behind (`behind`, up to 64 KB of them) and writes them in
  one call when the chunk is full, before the file is read where they are or past them, and on `COMMIT`, `PACK`,
  `ZAP` and closing; reading one of them takes it from there. Appending costs a write a chunk instead of one a record;
  an error writing them is raised by the operation that wrote the chunk.
- `PACK` reads the records 64 KB at a time, and writes the ones it keeps moved to the front 64 KB at a time, each no
  later in the file than where it was read (the chunk read whole first, so a move never writes over a record still to
  read); those before the first deleted one stay where they are. Its memo steps read and write the records so too.
- Copies between files copy a record's bytes whole when the fields are the same, else a field's bytes when they are a
  value in the stored form; values are read and written only for the other fields ([Copies between
  files](#copies-between-files)).
- The build: the keys in one array (a key that is a character field alone is copied from the record, no block run),
  one sort, one pass of writes; keys that no memory holds (a table that large) are `BASE/9032 Memory low` with the
  operation `ORDCREATE`, which the program may handle, as `SORT`'s are with `SORT`. Keeping orders up to date costs
  the keys' evaluation before and after a change, and the entries only of keys that changed.
- `bench/index.prg` times a build over 200,000 records, 100,000 SEEKs, a SKIP through and 20,000 appends with the
  order open. Measured against the reference on one machine, the same program (Release build, the best of three):
  220 ms against 380 (NTX; with CDX, 258 ms against 580): the build and SEEK faster, SKIP in order about three times
  as fast, appends with an order open faster. Copies (`COPY TO`, `APPEND FROM` of tables, SDF and DELIMITED
  files, 200,000 records) took a third or less of the reference's time; `SORT` and `TOTAL` of 200,000 records and a
  `JOIN` of 1,000 by 1,000 records less than half (measured once, as above).

## Sharing, locks and concurrency

Tables are shared between programs, and between the areas, tasks and threads of one program, with one set of rules:
two work areas on the same table behave the same whether they are in one task, in two tasks on different threads, or in
two programs. The file protocol is Clipper 5.3's, so xbase programs share tables, memos and indexes with Clipper 5.3
programs (`DBFNTX`, `DBFNDX`, `DBFCDX`) and with programs of any driver that takes the same scheme; programs that lock
a `DBFCDX` table by FoxPro's scheme are not excluded (see the list below the protocol). What happens inside the process
is xbase's own design, made for threads, tasks and `async`/`await` ([architecture.md](architecture.md#asyncawait)).

### The file protocol

Taken from the locks and writes the reference makes (observed with the system's lock table and a trace of its calls),
and checked by programs of both sharing tables, memos and indexes at once (each locking, changing, appending, reading
and keeping an index up to date while the other does); the Windows side by two xbase programs run under Wine.
Offsets are bytes of the file; POSIX takes them with `fcntl` locks, Windows with `LockFileEx` on the same bytes.

- `EXCLUSIVE` and `SHARED` opening (table, memo, index): on POSIX an exclusive or shared `flock`, not waiting; on
  Windows the share mode at opening (none, or read and write). Refused: `NetErr()`.
- Record lock (`RLock()`, `dbRLock( n )`): a write lock on byte 1,000,000,000 + n, not waiting.
- File lock (`FLock()`): a write lock on bytes 1,000,000,001 to 2,000,000,000, not waiting.
- Append (`APPEND BLANK`): a write lock on byte 1,000,000,000 (waiting) while the record count grows and the header
  is written; the new record is locked.
- Memo written (DBT): a write lock on byte 1,000,000,000 of the memo file (waiting) while the old memo's length is
  read and the memo and the header are written. FPT: a write lock on byte 0 around every memo write, the header and
  the free list read again under it; a read lock on it while the header is read at opening (Clipper's DBFCDX takes the
  write lock there). Both as Clipper 5.3's calls traced under dosemu (`strace` of its file locks). The root of a
  FlexFile file (`BLOBRootLock()`): a write lock on bytes `0x218` to `0x21B` of the memo file (its block), not waiting.
- `DBFMDX` locks a table by dBASE IV's scheme, as Clipper's DBFMDX does (its offsets read from its driver's code, its
  order of calls seen in the system calls of its run): record
  r's lock is the byte `0xEFFFFFFE - r`, taken while the header's lock, the byte `0xEFFFFFFE`, is held for a moment
  (tried 22 times at once, as Clipper does, while another program holds it); the file lock holds `0xEFFFFFFE` and
  `0xEFFFFFFF`, taken when the bytes of every record's lock can be taken and let go (no other user holds one); an append
  holds `0xEFFFFFFF`, tried once (another program's file lock holds it: the append fails with `NetErr()` at once, as
  Clipper's does, `tests/run/rdd_mdx_locks.prg`), then the header's lock, while the record is added; the header's flag
  of a production file is written under both. An MDX file's changes hold a write lock on its byte `0xEFFFFFFE`
  (waiting), and xbase reads under a read lock on it (Clipper's reads take none); a dBASE IV memo file's writes hold its
  byte `0xEFFFFFFE`.
- `DBFCDX` locks a table by the same scheme, as Clipper 5.3's DBFCDX does whether its production file is open or not
  (its calls traced under dosemu: records, the file lock and the append lock at the bytes above). FoxPro's scheme
  (record r's lock at byte `0x40000000 + (r-1) * record length + header length`, the file lock on `0x40000001` to
  `0x7FFFFFFD`, the append lock on `0x40000000`; while the table's production order file is open in the area, record r's
  at `0x7FFFFFFE - r`, the file lock on `0x77FFFFFF` to `0x7FFFFFFD`, the append lock on `0x7FFFFFFE`) is there for a
  driver written in C that chooses it (`XB_LOCKS_FOXPRO`, `tests/run/rdd_fox_locks.prg`): a lock is released at both of
  its places, so that one taken before the production file opened or closed goes too. The header's flag of a production
  file is written under the append lock in a shared table, alone; an append there writes the header's date and record
  count alone (bytes 1 to 7), so that the flags and the language byte another program changed meanwhile stay
  (`tests/run/rdd_append_header`).
- Index read and change (CDX), as Clipper 5.3's DBFCDX: each reader locks one byte of the 65,536 from `0xFFFF0000`
  (Clipper's a byte it draws, with a write lock; xbase's the first, with a read lock, which its readers share), a writer
  `0xFFFEFFFF` (its gate among writers) and then all 65,536 bytes (waiting for the readers to go). The traces of
  Clipper's calls under dosemu show the order of its readers' and writers' locks, and its driver's code the offsets; its
  writers' lock of the readers' bytes, which dosemu does not complete (the program waits there), is taken as its scheme
  implies. dosemu moves a lock past the first GiB of a file onto lower bytes (0xFFFEFFFF becomes 0x3FFEFFFF, 0xEFFFFFFE
  and 0x7FFFFFFE both 0x3FFFFFFE, as small DOS programs locking those bytes show), so its traces give only the offsets
  below that. Under the lock (waiting),
  the free list's head and the change counter (8 bytes at offset 4) read: either changed, the pages kept are stale and
  the end of the file is found again. A change is written before the write lock goes, with the head and the counter plus
  one. The tags themselves are read at opening: a tag another program adds, removes or makes anew meanwhile is not seen
  until the file is opened again (as with the reference).
- Index read (NTX): a read lock on byte 1,000,000,000 of the index (waiting); the header page is read (one read), and
  a counter (bytes 2-3, or the 64-bit one at 1016), root or free list other than the last ones seen means pages kept
  from before are stale. The 2-byte counter alone would wrap: after exactly 65,536 changes by others it shows the
  value seen before, and stale pages would be used and written back over the index.
- Index change (NTX): a write lock on the same byte (waiting); the pages are written, then the header with both
  counters plus one. A changed key's old entry goes and the new one comes under one lock.
- Index read and change (NDX): a read lock to read, a write lock to change, on the same byte (Clipper's DBFNDX takes the
  write lock to read too, which keeps xbase's readers out as well); the file keeps no counter of changes, so the pages
  kept are dropped and the header's root and next page read again at each lock.
- Index read and change (NSX), as the reference's DBFNSX: a read lock to read and a write lock to change, on the byte
  of the table's lock scheme (1,000,000,000 by Clipper's, `DBFNSX`'s; `0x7FFFFFFE` by FoxPro's), waiting; the header
  page read under it, its counter, free list's head or length other than the last ones seen means the pages kept are
  stale and the tags are read again from the header's slots: a tag the area has keeps its orders (its root and flags
  read again), a tag another program added is known (a new tag takes a slot only while one of the 50 is left, a tag of
  its name is replaced in its place), and a tag another program removed, or made again with another key, condition or
  kind of key, finds no page (`1010` when its order is used; `ordDestroy()` of it closes the order). A change is written
  before the write lock goes, the header with the counter plus one. SMT memos: a write lock on byte 0 of the memo file
  around every write, the header read again under it. `SIXCDX`'s CDX files: the byte `0x7FFFFFFE` (FoxPro's scheme), as
  NTX's byte is used.
- An order's cursor is placed from the current record's key as it is now (the record read again, unless it has
  changes not yet written), so `SKIP` and `ordKeyNo()` follow a key another program changed.

- Records are read without locks. In shared mode the record count is the file's size (the header's may lag), read again
  when a move goes past the records known (`SKIP` from the last, `GO BOTTOM`, `dbGoto()` beyond, `SKIP -1` from the end,
  which reaches the last record the file has then) and by `LastRec()`; a move among them reads one record and nothing
  else (`lastrec`'s `upTo`). A record is read from the file each time it becomes current, and again when its lock (or
  the file lock) is had: a change is made to the record as it is then, never to what was read before (no update of
  another program is lost). Records read ahead serve only under the file lock, and go when it does.
- The shared append writes the new record with the end mark `0x1A` after it (under the append lock, so it is always
  the file's end); the reference leaves the mark out of shared tables.
- `DBFCDX` takes Clipper 5.3's locks (above), not FoxPro's: it does not exclude the programs that lock a CDX table by
  FoxPro's scheme (FoxPro itself, Harbour's default `DBFCDX`, xbase builds whose `DBFCDX` took that scheme). Records,
  the file and appends are locked at other bytes there (a Clipper file lock alone meets FoxPro's locks: its record and
  append locks while the production file is closed), and FoxPro's index locks are not CDX's above: such a program and an
  xbase one changing one table or index at the same time can lose updates and damage the index. Tables shared with them
  are opened under FoxPro's scheme: `SET DBFLOCKSCHEME TO 3` (below), its table and order locks both, as the reference
  numbers it (whose `DBFCDX` takes it by default; xbase's takes Clipper 5.3's, 2).
- Writing a record in shared mode needs its lock or the file lock: otherwise `DBFNTX/1022` `Lock required`. A changed
  record is written when the record changes, is unlocked, or at `COMMIT`; its index entries then change under the
  index write lock.
- `RLock()` releases the area's other record locks first, `dbRLock( n )` adds one (`dbRLock()` with no record is
  `RLock()`); a shared `READONLY` table's locks are always had (it writes nothing); `dbRUnlock( [n] )`, `dbUnlock()`,
  `UNLOCK [ALL]`, `dbRLockList()` (in the order taken; the area also keeps a hash set of them, so taking, testing and
  giving back one costs the same with thousands held). `APPEND BLANK` in shared mode releases the record locks and locks
  the new record; when the append lock cannot be had it sets `NetErr()`. `USE` that cannot have the sharing it asks for
  sets `NetErr()` (`DBFNTX/1001` `Open error` for `dbUseArea`). `SET EXCLUSIVE` (on by default, as in Clipper) chooses
  when `USE` says neither `SHARED` nor `EXCLUSIVE`.
- In exclusive mode nothing of this costs anything: no locks, the record count kept in memory, pages and records
  read ahead and written lazily.
- Lock schemes (`SET DBFLOCKSCHEME TO <n>`, `rdd/locks.c`, the numbers of `DB_DBFLOCK_*` in `dbinfo.ch`, the
  reference's): a table follows the one set when it opened (`dbInfo( DBI_LOCKSCHEME )`), its order files too; 0 (the
  default) and a number of no scheme are its driver's own (`rddInfo( RDDI_LOCKSCHEME )`): 1 for `DBFNTX` and `DBFNDX`, 2
  for `DBFCDX`, 7 for `DBFMDX`, 3 for a driver written in C that takes FoxPro's (`XB_LOCKS_FOXPRO`, its order files too:
  `tests/run/rdd_fox_locks.prg`). The reference keeps a number of no scheme and then locks nothing. Programs on one
  table must follow one scheme, xbase's areas too: two areas of the program lock each other out only where their
  schemes' bytes meet (`tests/run/rdd_lock_schemes.prg`).

  | n | record n's lock, file lock, append lock | order files |
  |---|---|---|
  | 1 | 1,000,000,000 + n; the 1,000,000,000 bytes after it; 1,000,000,000 | byte 1,000,000,000 |
  | 2 | as 1 | gate `0xFFFEFFFF`, readers' bytes from `0xFFFF0000` (65,536), as `DBFCDX` above |
  | 3 | FoxPro's, above | byte `0x7FFFFFFE` |
  | 4 | 4,000,000,000 + n; the 294,967,295 bytes after it; 4,000,000,000 | as 2 |
  | 5 | `0x7F00000000000000` + n; `0xFFFFFFFE` bytes after it; `0x7F00000000000000` | gate `0x7FFFFFFF00000001`, as 2 |
  | 6 | as 4 | as 1 |
  | 7 | dBASE IV's, above (`DBFMDX`) | byte `0xEFFFFFFE` |

### Inside the process

POSIX record locks belong to the process, not to a file handle: two handles of one process never block each other,
and closing any handle of a file drops every lock the process has on it. Windows locks belong to a handle. Neither is
what a program with several areas, tasks or threads needs, so the runtime arbitrates inside the process itself:

- **Shared files** (`core/shared_file.c`, `xb_shared`): a process-wide registry, keyed by the file's identity (device
  and inode; volume serial and file index on Windows, found from the path before anything is opened), so that two paths
  of one file are one entry. Each user has its own handle. On POSIX systems a handle is never closed while the file has
  users (closing it would drop their locks): one its user gave up is kept for the next user of the same access, and all
  of them close with the last user; on Windows, where locks belong to a handle, a user's handle closes with it. The
  entry knows each user's sharing (exclusive or shared): a second exclusive opening, or an exclusive one while others
  use the file, is refused inside the process, before a handle is opened, exactly as another process would be refused by
  the OS. Its users' locks: the one-byte ones (records, the append lock) in a hash table by position, the others (file
  locks, ranges) in a short list, so a lock of one byte is checked against its position's and the ranges alone.
- **Files opened outside the registry** (`xb_shared_plain_open`, `_create`, `_close`: `FOpen()`, `FCreate()`,
  `FClose()` and what is written over them, such as `MemoRead()`; `SAVE TO`/`RESTORE FROM` files; text files). The
  registry knows each file's users, so, on every system, an opening that would keep them from the file (`FO_EXCLUSIVE`,
  `FO_DENYREAD`, `FO_DENYWRITE` while a user writes) is refused with 32, as another program would be, and so is a
  creation, which would empty a table under its areas (the reference empties it on POSIX systems). On POSIX systems a
  handle closed while its file has users is kept with them and closes with the last one, so `FClose()` of a table's
  file never drops an area's locks; an opening of the file for the same access takes a kept handle again (from the
  start), so a program that opens and closes it again and again holds one. A kept handle is not open for the program:
  closing it again is error 6, and so are reading, writing and seeking it (`xb_shared_plain_live`); closing a number
  that is a user's handle is error 6 too, and the user's handle stays open. On Windows, where locks belong to a
  handle, a handle closes as asked.
- **Lock manager**: each shared file keeps the locks its users hold (range, shared or exclusive, owner: the user,
  that is the area's opening). A request is checked first against the other users in the process, then taken from the
  OS only for bytes the process does not hold yet; a release gives back to the OS only the bytes no other user still
  holds (a write lock still held by another user under a released read lock stays a write lock). So areas, tasks and
  threads lock each other out with the same results as programs do, and closing one area never drops another's locks.
  On Windows each user's locks are its handle's, taken as they are asked. A file's locks are under a mutex of its own
  (the registry's guards only the files, their users and kept handles: opening and closing), so threads that lock
  records of different files never wait for each other (`tests/platform/shared_locks.c`).
- **Waiting**: record and file locks never wait (Clipper's `RLock()` and `FLock()` answer at once). The transient locks
  (append, memo, index) wait for another process and for another flow of this one (an area of another thread or task):
  the lock is tried again after pauses growing to 63 ms, the file's mutex released in between and the thread parked for
  the collector (`xb_sleeping_run`: a collection never waits for it), so a wait never blocks the process's other users
  (`tests/run/rdd_threads_shared.prg`: threads appending to one shared table with an index and a memo). A lock held
  through an area the waiting flow itself uses (or a flow it runs inside: each lock keeps the flow that took it) is not
  waited for, since it would never be released: the operation fails at once (an `APPEND BLANK` sets `NetErr()`, an
  index or memo operation fails with its error). *(Planned)*: an `async` task that waits giving its thread back
  ([Tasks, threads and async/await](#tasks-threads-and-asyncawait)).
- **No xBase code under a transient lock**: keys, conditions, filters and other blocks are evaluated before or after
  an index or memo lock, never while it is held, so a block can never wait for a lock its own thread holds. Record and
  file locks are the program's, held across its code as in Clipper; a task asking for a record another task of the
  same program holds gets `.F.`, as from another program. So is a ROX lock ([SIx tables](#six-tables)), an order
  file's read lock the program holds across its code.
- **Index pages**: in shared mode each index operation takes the index's read (or write) lock, reads the header and
  drops the pages it kept when the change counter moved (NTX, CDX); NDX and MDX have no change counter, so they drop
  their pages at every lock (MDX reads a tag's header again at the tag's first operation under it). The cursor keeps a
  copy of its entry (key and record) and is placed on it again then: NDX first follows the cursor's path from the root
  (`on_path`) and keeps it when the root is the same, each branch on it still names the next page at the cursor's
  position and the leaf still holds the entry there; else the entry is looked for by key and record. Changes are written
  before the write lock is released, the counter one higher; a change that fails half way leaves nothing to write later
  (the pages are read again). *(Planned)*: one page cache per index file in the process, read by many areas at once and
  changed by one at a time (a reader-writer lock), instead of one per open order.
- **Records**: each area keeps its current record's bytes and its own changes until they are written; nothing of a
  record is shared between areas, so no record lock is needed to read.
- **Memos**: a DBT memo (dBASE III's or IV's) written in a shared file always goes past the file's end (the memo file's
  lock held), never over the memo it replaces, even where Clipper writes it there: an area, task, thread or program
  reading the old memo without a lock never sees it half written. A file open exclusively is written over in place as
  Clipper's is ([Files](#files), DBT).
- **Where**: the lock list of an area and the commands in `area.c` and `dbcmd.c` (`xb_area_lock`, `xb_area_unlock`,
  `xb_area_append`, `xb_area_record_writable`, `xb_area_exclusive`); the driver's `lock` operation and its shared reads,
  appends and header in `dbf.c`; the memo lock in `dbt.c` and `dbt4.c`; the index lock in `ifile.c` (`xb_ifile_begin`,
  `xb_ifile_finish`), each format reading its header again there (`refresh`).
- **Cost**: an exclusive table takes no lock and makes no extra call (the index benchmark is unchanged). Shared, each
  index operation is a lock, one read of the header (NTX's 1 KB page, CDX's 8 bytes at offset 4, NDX's first 8 bytes,
  then its pages read again and the cursor's path checked from the root: one page a level, whatever the count of equal
  keys before it, which are walked only when the entry moved; MDX's 2 KB header, and a tag's header at its first
  operation, its cursor placed again by key and record) and an unlock, each navigation a look at the table's size and
  the current key read from its record, each record read from the file; measured once on one machine, the index
  benchmark's work in shared mode (with a lock per change) took less time than the reference's.

### Tasks, threads and async/await

A work area belongs to the flow that opened it (its table of areas, `xb_env.areas`), like its `SET` values
([concurrency.md](concurrency.md#contexts-and-flows)): an `ASYNC` function's areas stay with it across `AWAIT`, on
whichever thread resumes it, and a new flow (`TaskRun`, `ThreadStart`, an `ASYNC` call) starts with none open. What
the runtime shares between threads is the shared-file registry and the files' lock tables (a mutex each), the page
caches' total and budget (atomic words) and the drivers' registry (a lock); the synchronous operations block only
their thread.

*(Planned, [concurrency.md](concurrency.md#database))*:

- Handing an area from one flow to another explicitly (a function of xbase's own, the area closed in the first and
  open in the second with its position and locks).
- The shared page caches (reader-writer locks, [Inside the process](#inside-the-process)).
- Awaitable forms (`dbSkipAsync()`, `dbSeekAsync()`, `RLockAsync( [nRecord], [nTimeout], [oToken] )`, cursors as
  asynchronous enumerators, `AWAIT` forms of the commands) that run first on the blocking pool, then from the shared
  page cache with asynchronous read-ahead; a lock held inside the process then awaited instead of refused.

## Text and codepages

A table's bytes are kept as they are: the functions read them as `SET CODEPAGE` says. *(Planned)*: a codepage per
table (the header's codepage byte, a `USE ... CODEPAGE` clause) that converts on reading and writing.

## Queries

Queries (LINQ) over tables and work areas, an alias as an object (`cli:Where( ... )`) and `AREA` are in
[data.md](data.md); a query opened as a work area (`USE QUERY`) and the SQL engines are planned there.

## Tests

- Run tests create, change and read tables, memos and indexes (in a directory of their own, deleted at the end), with
  the expected results taken from the reference running the same programs.
- Cross tests: files the reference wrote (kept in the tests) read by xbase, and files xbase writes compared with the
  reference's bytes. Orders were also kept by both in turn (each changing the other's files) and checked by the other,
  the trees checked page by page (fill, order, every page reachable once, the free list). CDX files were also kept
  at once by programs of both, shared, each appending and changing keys while the others did, then walked by both
  (every tag's entries in order, one per record, each the record's key); so were NSX files with SMT memos (`DBFNSX`)
  and SIx's CDX files with FPT memos (`SIXCDX`), by two programs of each at once (every order in order, every memo
  its record's).
- The format matrices (`rdd_descending`, `rdd_descending_shared`, `rdd_index_composite`, `rdd_seek_matrix`,
  `rdd_order_extras`) run every order format through the same steps (NTX, CDX, NSX, SIx's CDX; NDX and MDX where they
  take them), the outputs alike but where a format differs on purpose; `rdd_lock_schemes` lists every driver's
  `rddInfo()`.
- Big-endian: the formats are cross-compiled for a big-endian target and, where an emulator is available, run there
  against the same files.
- SQL engines, each in three ways: as SQL alone (`CREATE TABLE`, `INSERT`, `SELECT` with conditions, joins and order,
  the results checked); as `DBF` (the same work on a `DBF` table and on the engine's, the lines compared); and mixed (a
  table made by SQL read with `USE`, navigation and fields, and one made with `dbCreate` and `REPLACE` read by
  `SELECT`), so that types, record numbers, deletion, blanks and `NULL`, widths and decimals agree both ways. SQLite's
  are `libs/sqlite/tests/`: `sqlite_engine` (SQL), `sqlite_areas` (mixed) and `sqlite_orders` (its orders as
  `DBFCDX`'s); *(planned)* the `DBF` tests themselves under `SET DATABASE`, and PostgreSQL's.

## Order of the work

1. Done: work areas, the driver interface, `DBF` without memos; the compiler's field references; `USE`, navigation,
   fields, `APPEND BLANK`, `REPLACE`, `DELETE`, `RECALL`, `PACK`, `ZAP`, `dbCreate`, `dbStruct`, `SET DELETED`,
   `LOCATE`, `SET FILTER`, `COUNT`, `SUM`; `dbstruct.ch`.
2. Done: `DBT` memos.
3. Done: `NTX` indexes: `INDEX ON` with its clauses, `SET INDEX`, `SET ORDER`, `SEEK`, `REINDEX`, `SET SOFTSEEK`,
   `SET UNIQUE`, conditions, scopes, key positions, `ordSkipUnique()`.
4. Done: sharing and locks: the shared-file registry, the lock manager, the file protocol (tables, memos, NTX), `SET
   EXCLUSIVE`, `RLock()`, `FLock()`, `dbRLock()`, `dbRUnlock()`, `dbRLockList()`, `UNLOCK`, `NetErr()`. Transient
   locks waited for between the flows of the process. *(Planned)*: shared page caches, handing areas between flows.
5. `DBFCDX`: done: the driver, `FPT` memos, Clipper's lock scheme, the order operations as an interface of the driver
   (`index.h`, NTX behind it), `CDX` indexes (tags, the production file, `ordDestroy()`, sharing).
6. Done: relations (`SET RELATION`), `AVERAGE`, `COPY`, `APPEND FROM`, `SDF`, `DELIM`, `CREATE`, `SORT`, `TOTAL`,
   `UPDATE`, `JOIN`, `LIST`, `DISPLAY` ([LIST and DISPLAY](#list-and-display)), `REPORT FORM`, `LABEL FORM` ([REPORT
   FORM and LABEL FORM](#report-form-and-label-form)).
7. Done: queries, the common data layer, the drivers' registry and drivers written in C or in xBase
   ([data.md](data.md#order-of-the-work), steps 1-4). Next, in the order of data.md: `USE QUERY`, `USE ... DATABASE`,
   `SET DATABASE`, then the SQL engines.
8. Done: Clipper 5.3's information functions, custom orders, `SET DESCENDING` and database settings ([Information
   functions](#information-functions), [Settings](#settings)), `DBFNDX` with its `NDX` orders, `DBFMDX` with its
   `MDX` orders and dBASE IV's `DBT` memos, values of every type in FlexFile memos, Clipper 5.3's `DBFMEMO` and
   `DBFBLOB` drivers (`DBV` files) and the values by pointer and the root (`BLOBDirect*()`, `BLOBRoot*()`).
