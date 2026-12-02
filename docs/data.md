# Data access

*(Done: [expression trees](#expression-trees). The rest is planned: the design the work follows.)*

One layer of classes over every database engine, `DBF` included, on which queries (LINQ) run, with the commands of the
language (`USE`, `SKIP`, `SEEK`, `REPLACE`, `INDEX ON` and the rest, [rdd.md](rdd.md)) unchanged and working beside
it: a work area can be queried, and a query can be opened as a work area. SQL engines (SQLite, PostgreSQL) come as
libraries on the same layer, and run a query in the database when it can be translated into SQL.

## Layers

1. **Expression trees** (the compiler, done): every codeblock literal of one expression is kept as data as well as
   compiled, so that a provider can read what it says ([Expression trees](#expression-trees)).
2. **Queries**: `IQueryable`, `IQueryProvider` and `Queryable`, whose operators add to an expression tree that a
   provider runs ([Queries](#queries)); the query syntax as rules of `std.ch` ([Query syntax](#query-syntax)).
3. **The common layer**: `Database`, `Table`, `Row` and the cursor, in xBase classes in the runtime, with the `DBF`
   engine over the existing drivers ([The common layer](#the-common-layer)).
4. **Work areas and queries together**: an alias as an object (`cli:Where( ... )`), `AREA`, `USE QUERY`,
   `USE ... DATABASE`, `SET DATABASE` ([Work areas and queries](#work-areas-and-queries)).
5. **Drivers by name**: a registry of the work areas' drivers and an interface for drivers written in xBase, so that a
   library's engine serves the commands ([Drivers](#drivers)).
6. **SQL engines** as libraries: `libs/sqlite`, then `libs/pgsql` ([SQL engines](#sql-engines)).

## Expression trees

Every codeblock of one expression carries its tree, like C#'s `Expression<Func<...>>`, with nothing to declare: a
block's receiver is not known when compiling, so no declaration could say where a tree is wanted, and a tree costs
nothing until it is asked for. The compiler writes the tree of each block literal from its syntax tree, as constant
bytes of the module beside the block's function ([compiler.md](compiler.md#syntax-tree-to-xir)); the macro compiler
does the same for the blocks it makes from text ([runtime.md](runtime.md#codeblocks)). A block of more than one
expression, or an extended one, has none. `b:Expression()` builds the tree when asked (`rtl/expressions.prg`), a new
one each time: a `LambdaExpr` (its `Parameters`, the names; its `Body`; its `Block`), or NIL for a block without
one. The block runs as any block (`Eval()`); a provider runs it, in memory, for what it does not translate.

| Node | Holds |
|---|---|
| `ParameterExpr` | a parameter of the block (`c` in `{| c | ... }`): `Position` (from 1), `Name` |
| `ConstantExpr` | a literal: `Value`, `Unsigned` (written `1U`) |
| `VariableExpr` | a variable: `Name`, `Scope` and `Value`. A variable the block captures (`"LOCAL"`) or a `STATIC` (`"STATIC"`) holds its value of when the tree was built (SQL gets it as a bound parameter, never as text); a memory variable (`"MEMVAR"`) and a name nothing declares (`"NAME"`: a field of the current work area, else a memory variable) are read when evaluated |
| `FieldExpr` | `alias->name`, `FIELD->name` (`Alias` empty): `Alias`, `Name` |
| `UnaryExpr`, `BinaryExpr` | an operator, as its message (`XB_OPERATOR_*`: `u-`, `!`, `~`; `+`, `==`, `=`, `$`, `.AND.`, `.OR.`, ...): `Operator`, `Operand`, `Left`, `Right` |
| `IIfExpr` | `IIF()`: `Condition`, `IfTrue`, `IfFalse` |
| `CallExpr` | a function call (`Upper( c:NOME )`): `Name` (as the function's symbol spells it), `Arguments`, `Bound`: a call only the block makes as written, of a `STATIC` or C function (which no name reaches at run time) or of one that reads or changes its caller's activation (`PCount()`, ...: `ARGS`, `PARAMS`, `PRIVATES` in `rtl.ch`) |
| `MemberExpr` | a message without arguments (`c:CIDADE`: a field of a row): `Object`, `Message` |
| `SendExpr` | a message with arguments: `Object`, `Message`, `Arguments` |
| `IndexExpr` | `base[ index ]`: `Object`, `Index` |
| `ArrayExpr`, `HashExpr` | an array or hash literal (`{ "NOME" => c:NOME }`): `Elements`; `Keys` and `Values` |
| `OtherExpr` | what a tree does not show: an assignment, `++`, a macro, a codeblock, a macro message, an alias given by an expression, `Super`, `@` |

Every node answers `Kind()` (`"BINARY"`, ...), `Children()`, `ToString()` (the expression as it would be written, names
in upper case) and `IsValue()`, whether it depends on none of the block's parameters: such a node's `Evaluate()` gives
what the block would compute for it (a call through `__CallWith()`, a message through `__SendWith()`), and another's
is an error (`BASE/1`, "Expression depends on the block's parameters"), as is a bound call's. Unary plus is its
operand; constants are folded as the compiler folds them (numbers, strings, logicals, and what a folded `IIF()`,
`.AND.`, `.OR.` or list chooses); a literal whose decimals are SET DECIMALS' takes them when the tree is built. The
trees of the same text are the same compiled at any level or by the macro compiler, but for the names a program
declares (`MEMVAR`, `FIELD`), which only compiled code knows (a macro's are names), so that a provider can compare an
order's key expression (kept as text by the order) with a query's.

## Queries

Interfaces (beside `IEnumerable`, `IEnumerator` and `IOrderedEnumerable`, [roadmap.md](roadmap.md#enumeration)):

- `IQueryable INHERIT IEnumerable`: `Provider` and `Expression` (the tree of the whole query).
- `IQueryProvider`: `CreateQuery( oExpr )` (a new query of the tree) and `Execute( oExpr )` (a single value: `Count`,
  `First`, `Any`, `Sum`, ...).

`Queryable` inherits `Enumerable` and implements `IQueryable`. Its operators take blocks (their trees) and only add a
node to the tree: `Where`, `Select`, `SelectMany`, `OrderBy`, `OrderByDescending`, `ThenBy`, `ThenByDescending`,
`Join`, `GroupJoin`, `GroupBy`, `Distinct`, `Skip`, `Take`, `DefaultIfEmpty`; the ones that give a value (`Count`,
`Any`, `All`, `First`, `Last`, `Sum`, `Min`, `Max`, `Average`, `Contains`) ask the provider to execute the tree;
`GetEnumerator()` asks it for the rows. `Join`, `GroupJoin` and `DefaultIfEmpty` are added to `Enumerable` as well, so
that collections in memory have them.

Rows:

- A table's rows are `Row` objects: a field by its name as a message (`r:NOME`) or by name or position in brackets
  (`r["NOME"]`, `r[1]`); `r:Fields()` gives their names.
- A `Select` whose block gives a hash literal with constant keys names the columns of its rows: the rows are `Row`s
  with those names (`{ "NOME" => c:NOME, "TOTAL" => p:TOTAL }`, read as `r:NOME`, `r:TOTAL`). A `Select` that gives
  another kind of value yields those values; its rows have no columns.
- After a `Join` (without a `Select`), the later blocks take one argument per range variable: `{| c, p | ... }`.
- A column's type, length and decimals (what `USE QUERY` needs) come from where its value comes from: a field keeps its
  field's, an SQL column its column's; a computed value's are deduced from the expression (its type, the widths of its
  operands), or given with `AsField( xValue, cType, nLen, [nDec] )`, which is `xValue` when run in memory.

A provider runs what it can where the data is and the rest in memory, on the rows it gave: a query has one meaning
whatever runs it. A part whose meaning would change when translated (a comparison whose SQL collation, blanks or
`SET EXACT` rule differs from xBase's) is not translated. Providers:

- **Memory**: an `Enumerable` source (an array, a hash, a generator); every operator as `Enumerable` runs it. It is the
  reference the other providers' results are tested against.
- **DBF** ([The common layer](#the-common-layer)).
- **SQL**, one per engine ([SQL engines](#sql-engines)).

### Query syntax

Rules of `std.ch` (`#xtranslate`, as a query is an expression) turn the syntax into the chain of methods; the compiler
knows nothing of it:

```xbase
q := FROM c IN cli ;
     JOIN p IN ped ON c:ID == p:CLIENTE ;
     WHERE p:TOTAL > 1000 ;
     ORDER BY p:DATA DESCENDING, c:NOME ;
     SELECT { "NOME" => c:NOME, "DATA" => p:DATA, "TOTAL" => p:TOTAL }
```

is

```xbase
q := cli:Join( ped, {| c | c:ID }, {| p | p:CLIENTE }, {| c, p | { c, p } } ) ;
        :Where( {| c, p | p:TOTAL > 1000 } ) ;
        :OrderByDescending( {| c, p | p:DATA } ):ThenBy( {| c, p | c:NOME } ) ;
        :Select( {| c, p | { "NOME" => c:NOME, "DATA" => p:DATA, "TOTAL" => p:TOTAL } } )
```

Clauses: `FROM <x> IN <source>` (first), any number of `JOIN <y> IN <source> ON <outer key> == <inner key>` and `LEFT
JOIN` (a `GroupJoin` with `DefaultIfEmpty`: the inner variable is NIL where no row matches), `WHERE <condition>`,
`GROUP BY <key> INTO <g>` (later clauses see the group `g`: `g:Key`, `g:Count()`, `g:Sum( {| r | ... } )`), `ORDER BY
<key> [DESCENDING], ...`, and `SELECT <expression>` (last; without it, the rows of `FROM`).

## The common layer

Classes in the runtime (`runtime/src/rtl/`), so that every program has them with the `DBF` engine; libraries add
engines by name.

- **`Database`**: a source of data. `Database():Open( cEngine, cWhere, [hOptions] )` gives the engine's subclass:
  `"DBF"` takes a directory (`hOptions`: `"DRIVER"`, `DBFNTX` or `DBFCDX`; `"SHARED"`, `"READONLY"`), an SQL engine
  its database or connection string. Methods: `Table( cName )`, `Tables()`, `Create( cName, aStruct )` (the structure
  as `dbCreate()` takes it), `Drop( cName )`, `Exists( cName )`, `Supports( cFeature )`, `Close()`; transactions
  (`Begin()`, `Commit()`, `Rollback()`, `Transaction( bBlock )`) where the engine has them; SQL engines also
  `Query( cSql, [aParams] )` (a `Queryable` of the rows, parameters bound) and `Execute( cSql, [aParams] )` (the rows
  changed).
- **`Table`**: a `Queryable` of a table's rows (its provider the engine's), and its changes: `Structure()` (as
  `dbStruct()`), `Insert( hValues )`, and over a query of one table `Update( hValues | bChange )` and `Delete()`
  (`oCli:Where( {| c | c:CIDADE == "SP" } ):Delete()`; an SQL engine runs them as one statement when the query
  translates).
- **`Row`**: a row ([Queries](#queries)).
- **The cursor**: the navigation the work areas and the providers share: first, last, next, previous, go to a
  position, seek a key, count, the current row's fields read and written, append, delete. A `DBF` table's cursor is
  the existing driver and its orders ([rdd.md](rdd.md)), unchanged and as fast as today; an engine of a library gives
  its own.
- **What an engine supports** (`Supports()`): transactions, record locks, orders by expression, SQL text, deleted
  marks. An operation an engine does not have raises an error that says so; nothing is imitated.

The `DBF` provider runs a query on the table's cursor: a `Where` whose condition, or one of its `.AND.` terms, compares
the key of an open order (its key expression the same tree as the term's left side) with a value or a range seeks it
and sets the order's scope; an `OrderBy` whose key is an open order's navigates in that order; the other terms are
evaluated with the compiled block on each record, as `SET FILTER` does. A `Join` whose inner key is an open order's key
of the inner table seeks it for each outer row (what `SET RELATION` does); without one, the smaller side goes into a
hash table in memory.

## Work areas and queries

The commands stay as they are. The two worlds meet both ways:

```xbase
USE clientes ALIAS cli NEW
SET INDEX TO cidade

aSP := cli:Where( {| c | c:CIDADE == "SP" } ):Select( {| c | c:NOME } ):ToArray()   // seeks in CIDADE

USE QUERY FROM c IN cli WHERE c:CIDADE == "SP" SELECT { "NOME" => c:NOME } ALIAS sp NEW
DO WHILE ! sp->( Eof() )
   ? sp->NOME
   SKIP ALIAS sp
ENDDO
```

- **An alias as an object.** A name nothing declares is read as a field of the current work area, else as a memory
  variable (Clipper's rule, [rdd.md](rdd.md#field-references)); when it is neither and an open work area has that
  alias, the name is that area's `WorkArea` object (a `Table` over the area's cursor, with its orders, filter and
  scope), where today the read is error 1003. A `LOCAL`, a memory variable or a field of the name still comes first,
  and a program that works today reads the same values. The object belongs to the table open then: once the area is
  closed, or another table is opened in it, using it is "Workarea not in use" (DBCMD/2001). `Area( [xArea] )` gives
  the same object for an alias or a number in a variable (the current area without an argument). The macro compiler
  follows the same rule.
- **`AREA <alias>, ...`** declares names as aliases, as `FIELD` and `MEMVAR` declare (before the first function for
  the whole file, or in a function): the compiler then reads the name as the area's object directly (cached as
  `alias->field` is), with no "undeclared" warning.
- **`USE QUERY <query> [ALIAS <a>] [NEW]`** opens a query as a work area: its columns are the fields (names, types,
  lengths and decimals as [Queries](#queries) says), `SKIP`, `GO TOP`, `LIST`, `COPY TO` and the rest work on its rows,
  `RecNo()` is the row's position. The query of one table without computed columns can be changed (`REPLACE`, `DELETE`,
  `APPEND BLANK` go to the table); another (a join, a `GroupBy`, a computed column) is read-only ("Write not allowed").
  On an SQL engine the rows come in blocks as the area moves; on `DBF`, the area moves through the table's cursor as
  the provider found it (the order seeked, the scope, the condition), with no copy.
- **`USE <table> DATABASE <oDb> [ALIAS ...] [...]`** opens a table of a `Database` as a work area, with the clauses of
  `USE`. **`SET DATABASE TO <oDb>`** makes `USE`, `dbCreate()`, `INDEX ON` and the other commands work in that
  database when no other is named (`SET DATABASE TO` without one: the files of the current directory, as today); it
  replaces the `SET DB ENGINE` that [rdd.md](rdd.md#drivers) planned. Programs written for `DBF` run on another engine
  with that one line.

All three are clauses of `std.ch` rules over functions (`dbUseQuery()`, `dbUseArea()` with a database); the parser
gains only the `AREA` declaration.

## Drivers

The work areas' drivers (`xb_rdd`, [rdd.md](rdd.md#drivers)) get a registry by name, as the terminal's drivers have
([terminal.md](terminal.md)): the runtime registers `DBFNTX`, `DBFCDX`, `SDF` and `DELIM` at start; a library
registers its drivers in its initialization, before the program's code, replacing a driver of the same name or adding
one (linking the library is all it takes); `USE ... VIA`, `RddSetDefault()` and the engines of `Database` find them by
name. A driver is written either in C, against an interface moved into `xbrt.h` (versioned with the ABI), or in xBase,
by inheriting a base class whose methods the runtime calls through an adapter, as the terminal's object drivers are.

A work area over a library's engine moves on that engine's cursor. What only the file formats have (the file protocol's
locks, `PACK` of deleted records, order files) is the driver's to have or not, and `Supports()` tells; how `RecNo()`,
`DELETE` and `RLock()` map onto each SQL engine is decided with that engine ([SQL engines](#sql-engines)).

## SQL engines

Libraries in `libs/`, in xBase, calling the engine's C library through the FFI ([ffi.md](ffi.md)); each has three
parts:

- the binding: `EXTERN C FUNCTION` declarations and the classes over them (a connection, a prepared statement, its
  results), freed through `OWNED BY`;
- the engine of the common layer: its `Database` subclass, its cursor, its SQL provider with the engine's dialect
  (quoting, types, functions, paging);
- its work-area driver, registered by name.

The SQL provider translates fields, constants, captured variables (always bound), comparisons, `.AND.`, `.OR.`,
`.NOT.`, arithmetic, string concatenation, `$`, and a fixed table of functions with an exact SQL equivalent per dialect
(`Upper()`, `Lower()`, `AllTrim()`, `SubStr()`, `Left()`, `Year()`, ...); a `Where` is split at its `.AND.` terms, the
terms it translates run in the database and the others in memory on the rows that come back; after an operator that
runs in memory, the operators that follow run there too. `INDEX ON` translates its key the same way (an index of the
engine on that expression, navigation in its order, `SEEK` a bound comparison); a key it cannot translate is an error
that says so.

Engines in order: SQLite (`libs/sqlite`, the system's `libsqlite3`), then PostgreSQL (`libs/pgsql`, `libpq`; tests
against a temporary container). Each one decides, with the owner, `RecNo()` (SQLite's row id;
PostgreSQL's), `DELETE` and `PACK`, and locks.

## Tests

- Every provider's result is compared with the memory provider's for the same query over the same data: the same rows
  in the same order, whatever ran where (matrices of conditions, orders, joins, groups, `SET EXACT` on and off, blanks,
  empty dates, numbers at their widths).
- Work areas and queries: an alias as an object, `AREA`, `USE QUERY` (navigation, changes through a query of one
  table, the read-only errors), `USE ... DATABASE`, `SET DATABASE`; programs written for `DBF` run under `SET DATABASE`
  with the same output.
- SQL engines, as [rdd.md](rdd.md#tests) lists: as SQL alone, as `DBF`, and mixed.

## Order of the work

1. Done: expression trees: the compiler's and the macro compiler's, the `Expression` classes.
2. `IQueryable`, `IQueryProvider`, `Queryable`, the memory provider, `Join`, `GroupJoin`, `DefaultIfEmpty`, `Row`, the
   query syntax.
3. The common layer with the `DBF` engine and provider; the alias as an object, `AREA`, `USE QUERY`, `USE ... DATABASE`,
   `SET DATABASE`.
4. The drivers' registry and the interface of drivers written in xBase (and in C, in `xbrt.h`).
5. `libs/sqlite`.
6. `libs/pgsql`.
