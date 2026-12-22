# Libraries

The libraries xbase provides, in `libs/<name>/`, built and installed with the compiler; a program uses one with
`libs = <name>` in its project file or `--lib=<name>` ([projects.md](projects.md)), and links `gt` whatever it names
(the runtime's module file's `defaults`). Each is classes only: a function that is not a method is a `STATIC` helper
of its module, or an `INIT` procedure.

## cli

`CommandLine` reads a program's command line: the options it declares (`--name value`, `--name=value`, `-x value`),
its flags (`--name`, `-x`) and its positional arguments, and makes the help text from the declarations
(`libs/cli/cli.prg`; `samples/wordfreq` uses it).

```
PROCEDURE Main( ... )
   LOCAL oCmd := CommandLine():New( "wordfreq", "Shows the most frequent words of text files." )
   oCmd:AddOption( "top", "n", "how many words to show", "10" )
   oCmd:AddFlag( "ignore-case", "i", "counts words without letter case" )
   oCmd:AddArgument( "file", "a text file", .T. )
   IF ! oCmd:Parse( { ... } )
      ...   // oCmd:HelpRequested(), oCmd:ErrorText(), oCmd:Usage()
```

| Method | Does |
|---|---|
| `New( cProgram, [cDescription] )` | the program's name and description, for the help text |
| `AddOption( cName, [cShort], [cHelp], [cDefault] )` | an option taking a value: `--name value`, `--name=value` (an empty value too), and `-x value` when `cShort` is its letter; `cDefault` is its value when not given |
| `AddFlag( cName, [cShort], [cHelp] )` | a flag: `--name`, `-x`; giving it a value is an error |
| `AddArgument( cName, [cHelp], [lRequired] )` | a positional argument, taken in the order declared |
| `Parse( aArgs )` | reads the arguments (the strings a program's `Main( ... )` receives, `{ ... }`); `.F.` when they are wrong or `--help` (`-h`) is among them. Each call starts afresh |
| `Value( cName )` | an option's value (its default when not given), a flag's `.T.` or `.F.`, a positional argument's value (`NIL` when not given); `NIL` for a name not declared |
| `IsSet( cName )` | whether the option, flag or argument was given |
| `Rest()` | the positional arguments after the declared ones (a copy) |
| `ErrorText()` | why `Parse()` failed: `unknown option --x`, `the flag --x takes no value`, `the option --x needs a value`, `missing <name>` |
| `HelpRequested()` | whether `Parse()` stopped at `--help` or `-h` |
| `Usage()` | the help text: the usage line, the description, the arguments and options with their help, one a line (separated by `Chr( 10 )`) |

An option given twice keeps the last value. After `--` every argument is positional, whatever it starts with; a lone
`-` is positional. Options and positional arguments may come in any order. An option's value is the next argument
whatever it starts with (`--top -5`). The names of the options, flags and arguments are one set: a name declared twice
shares one value.

## gt

The terminal's drivers, written in xBase over the runtime's `TerminalDriver`, `TerminalDevice` and `ConsoleDevice`
([terminal.md](terminal.md#the-drivers-in-the-gt-library)), which every program links: `VtDriver` (`libs/gt/vt/`,
with `VtScreen`, what the terminal shows and the rows to draw, and `VtSequences`, the bytes it sends), the terminal's
driver the runtime opens on POSIX systems when nothing chose another; `ConsoleDriver` (`libs/gt/console/`, with
`ConsoleKeys`, the console's input events as a terminal's bytes), the Windows console's, the default there
([terminal.md](terminal.md#the-console-driver)); `DumpDriver` (`libs/gt/dump/`), the screen written as text for tests
(`//TERM:DUMP`); and `CellText` (`libs/gt/celltext.prg`), what the drivers share. Its `INIT` procedure
(`libs/gt/gt.prg`) registers them as `VT`, `CONSOLE` and `DUMP`, each giving way to a driver another registered under
its name. Its tests (`libs/gt/tests/`) are the library tests of [testing.md](testing.md).

## sqlite

SQLite as an engine of the data layer ([data.md](data.md#sql-engines)), through the system's SQLite library and the FFI
([ffi.md](ffi.md)): `libs/sqlite/sqlite3.ch` declares the C functions it calls (`LIBRARY` `libsqlite3.so.0`,
`libsqlite3.dylib` or `sqlite3.dll`; the waiting ones `BLOCKING`), `libs/sqlite/sqlite.prg` its classes. Its `INIT`
procedure registers the engine `SQLITE`: `Database():Open( "SQLITE", cFile, [hOptions] )` opens a database file (made
when it is not there; `hOptions`: `"READONLY"`, `"TIMEOUT"`, the milliseconds a statement waits for another connection's
lock, 5000 without it), a `SqliteDatabase`. One connection serves every flow that uses the object: its `Mutex` keeps
each statement whole with what it leaves on the connection (the rows it changed, the rowid an insert made); a
transaction (`Begin()`, `Transaction()`) is the connection's, so flows that share the object share it (a `Database` per
flow keeps them apart; *(planned)* a connection per flow).

`Execute( cSql, [aParams] )` runs the statements of `cSql` one after the other (the rows they inserted, changed or
deleted), `Query( cSql, [aParams] )` gives the rows they give (a `Queryable` of rows of their columns: integers and
doubles as numbers, text and blobs as strings, NULL as NIL); the parameters are bound to the `?` in turn across the
statements (numbers, strings, dates as `YYYY-MM-DD`, an empty one as NULL, logicals as 1 or 0, NIL as NULL), never
written into the SQL; parameters left over, a value of another type and a string with a NUL byte (SQLite's text would
end there) are `SQLITE/0`. `QueryAsync()` and `ExecuteAsync()` are tasks on the pool
([data.md](data.md#the-common-layer)); `Begin()`, `Commit()`, `Rollback()` and `Transaction( bWork )` its transactions;
`Tables()` (but SQLite's own, sorted), `Exists()` (any letter case), `Drop()`, `Supports()` (`TRANSACTIONS`, `SQL`,
`DELETED`, `ORDERS`); `Close()`, after which it is `DATA/1007` `Database closed`. `Create( cName, aStruct )` makes a
table of a structure as `dbCreate()` takes it: its fields as columns `CHARACTER( n )`, `NUMERIC( l, d )`, `DATE`,
`BOOLEAN`, `TEXT`, between the record number `XB_RECNO` (`INTEGER PRIMARY KEY`) and the deleted mark `XB_DELETED`.

Its tables (`Table( cName )`, a `SqliteTable`; a view's rows too) are `Table`s of the common layer: `Structure()` gives
a column's declared type as a field (`CHARACTER( n )` and the like a character field, `NUMERIC( l, d )` and `DECIMAL` a
number's of their sizes, the `INT` types a number of 20 digits, the floating-point types 20 with 6 decimals, `DATE` a
date, `BOOLEAN` a logical, any other a memo), leaving the record number and the deleted mark out; a table it has not is
`DATA/1002`. A row reads a value as its field holds it when the field can (a character field's padded to its length, a
number with the field's decimals), else as SQL keeps it (a longer string, a number of more digits or decimals: nothing
is lost), and keeps it as SQL does (a character field's trailing blanks left out, an empty date as NULL). Its queries
run on `TableQueryProvider`: the leading `Where` blocks keep the rows a `SELECT` reads, narrowed by the comparisons of
their trees to a set that holds every row they keep (a field `r:NAME` with a number, a date with `==`, `=`, `>=` or `>`,
a logical with `==`, a string with `==`; each term holding the rows whose stored value SQL would compare otherwise than
the row does) and by `SET DELETED`, the blocks still deciding; the rest of the query runs in memory, as with any table.
`Insert( hValues )`, and over `Where` alone `Update()` and `Delete()` (marking the rows, in a table with the deleted
mark), check every value first (a name of no field `BASE/1003`, a value of another type `SQLITE/1020`; a read-only
database `DATA/1006`) and read and change the rows in one savepoint with the connection the object's alone; a view, and
a table `WITHOUT ROWID`, are `DATA/1001`. An error SQLite reports is `SQLITE/<its result code>`, its message the
description.

Its work-area driver `SQLITE` opens a table as a work area: a database's `AreaFile( cName )` gives the driver and a path
`SQLITE<n>/<cName>` (the database's name in the process, then the table's, which is the alias without one, as
`AreaFile()` was given it whatever `SET FILECASE` makes of the path; a closed database's is `DATA/1007`), so `USE` and
`dbCreate()` under `SET DATABASE` of a `SqliteDatabase`, and `USE <table> DATABASE oDb`, open and make its tables
([data.md](data.md#work-areas-and-queries)); `dbCreate()` (and `Create()`) replaces a table of the name, as it replaces
a file; `COPY TO`, `APPEND FROM`, `SORT` and `TOTAL` copy into and from them, and to and from `DBF` with `VIA`. A
database whose tables were opened as work areas is kept until its `Close()`, which is refused while one of its
statements runs (`SQLITE/0`). `RecNo()` is the rowid, `LastRec()` the largest; a table with a rowid outside 1 ..
4294967294, the record numbers of a work area, does not open (`SQLITE/0`). A rowid without a row (removed by another
program, or by `DELETE` in a table without the deleted mark) is a blank deleted record, which `SET DELETED` hides; each
one is a step of a move, as a deleted record of a `DBF` table is. A record is read as the area moves to it, each value
as a `DBF` field of its column's field holds it (a longer string cut, a number rounded to the field's decimals, one too
wide 0; a character field's column read as its text, a number's as SQLite writes it, a blob's bytes up to a NUL); a
field's name is its column's, in upper case and cut to 10 letters (two that become one are the area's open error).
`REPLACE` changes the record, written as one `UPDATE` when the area leaves it, commits or closes (a row no longer there,
removed meanwhile or renumbered by a `PACK` in another area: `SQLITE/0`); `APPEND BLANK` inserts a row of
the columns' defaults (a column that takes no NULL and has no default refuses it: `SQLITE/19`). `DELETE` and `RECALL`
set the deleted mark (in a table without it `DELETE` removes the row and `RECALL` is `DATA/1001`); `PACK` removes the
marked rows and numbers the others from 1 again, in their order, in one savepoint (a table without the mark: nothing),
so a record number another area or table kept may name another row after it; `ZAP` removes every row. `RLock()` and
`FLock()` succeed without locking, and `EXCLUSIVE` keeps no one out: SQLite serializes the writes itself. A view and a
table `WITHOUT ROWID` are no work areas (`DATA/1001`), nor is a table the database has not (`DATA/1002`). Statements of
one SQL statement stay prepared (the 64 used last, per database) to run again, as moving from record to record does;
each change is SQLite's own transaction, so a copy of many records runs much faster between `Begin()` and `Commit()`.
Its tables keep orders (`INDEX ON`, `SET INDEX`, `SEEK`, scopes, relations, `REINDEX`, `ordDestroy()`) as indexes of
SQLite's, on the key's expression when SQLite computes its bytes as xBase does (character fields, in a database of
UTF-8 text, not unique), else on a key column xBase fills (the rows other programs write marked by triggers, and
given their keys by the work areas), their definitions in the table `XB_ORDERS` ([data.md](data.md#sql-engines)); a
database's changes that span several statements (an order made or removed, `PACK`, `ZAP`, `Create()`, `Drop()`, a
table's `Insert()` and `Change()`) run in one savepoint with the connection held
(`Atomic( bWork )`: kept, or undone when the work gives `.F.` or ends in an error or a `BREAK`, which goes on to the
caller). Names that start with `XB_` are xbase's: no table or field of the program's has one. It needs SQLite 3.35 or
later (`UPDATE ... FROM`, `ALTER TABLE ... DROP COLUMN`). *(Planned)*: `dbExists()`, `dbDrop()` and `dbRename()` of its
tables, cancellation of a statement through a task's token (`sqlite3_interrupt`), blobs with NUL bytes; a table whose
name has `/`, `\` or `:` is no work area.

Its tests are `libs/sqlite/tests/` (the library tests of [testing.md](testing.md)), left out of a build that finds no
`sqlite3` library.
