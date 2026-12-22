# Data access

*(Done: [expression trees](#expression-trees), [queries](#queries) and their [syntax](#query-syntax), [the common
layer](#the-common-layer) with the `DBF` engine, an alias as an object and `AREA`, [the drivers'
registry](#drivers) with drivers written in C or in xBase, and SQLite's engine with its work areas and their orders
([SQL engines](#sql-engines)). The rest is planned: the design the work follows.)*

One layer of classes over every database engine, `DBF` included, on which queries (LINQ) run, with the commands of the
language (`USE`, `SKIP`, `SEEK`, `REPLACE`, `INDEX ON` and the rest, [rdd.md](rdd.md)) unchanged and working beside
it: a work area can be queried, and a query can be opened as a work area. SQL engines (SQLite, PostgreSQL) come as
libraries on the same layer, and run a query in the database when it can be translated into SQL.

## Layers

1. **Expression trees** (the compiler, done): every codeblock literal of one expression is kept as data as well as
   compiled, so that a provider can read what it says ([Expression trees](#expression-trees)).
2. **Queries** (done in memory): `IQueryable`, `IQueryProvider` and `Queryable`, whose operators add to an expression
   tree that a provider runs, at once or awaited ([Queries](#queries)); the query syntax as rules of `std.ch` ([Query
   syntax](#query-syntax)).
3. **The common layer** (done with `DBF`): `Database`, `Table` and `Row`, in xBase classes in the runtime, with the
   `DBF` engine over the existing drivers ([The common layer](#the-common-layer)).
4. **Work areas and queries together**: an alias as an object (`cli:Where( ... )`) and `AREA` (done); `USE QUERY`,
   `USE ... DATABASE`, `SET DATABASE` ([Work areas and queries](#work-areas-and-queries)).
5. **Drivers by name** (done): a registry of the work areas' drivers and an interface for drivers written in xBase, so
   that a library's engine serves the commands ([Drivers](#drivers)).
6. **SQL engines** as libraries: `libs/sqlite` (done: the engine, work areas, orders), then `libs/pgsql` (planned)
   ([SQL engines](#sql-engines)).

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

Interfaces (`rtl/queries.prg`, beside `IEnumerable`, `IEnumerator` and `IOrderedEnumerable`,
[roadmap.md](roadmap.md#enumeration)):

- `IQueryable INHERIT IEnumerable`: `Provider()` and `Expression()`, the tree of the whole query: a `QueryExpr` per
  operator (`Operator`, its name: `"WHERE"`, `"JOIN"`, `"COUNT"`, ...; `Source`, the query before it; `Arguments`,
  as given: blocks, collections, values; `Variables()`, how many arguments the blocks after it receive), over a
  `SourceExpr` (`Value`: the collection queried). `ToString()` shows it, each block by its tree.
- `IQueryProvider`: `CreateQuery( oExpr )` (a query of a tree), `Execute( oExpr )` (the elements, or a value: `Count`,
  `First`, `Any`, `Sum`, ...), `ExecuteAsync( oExpr )` (a task of what `Execute` gives) and `EnumerateAsync( oExpr )`
  (an asynchronous enumerator of the elements). The abstract `QueryProvider` gives a provider all but `Execute`: an
  `OrderedQueryable` after `OrderBy` and `ThenBy`, `ExecuteAsync` as an `ASYNC` method over `Execute` (a task ended
  already when it suspends nowhere; an error fails the task), `EnumerateAsync` as an asynchronous generator over
  `ExecuteAsync`'s elements. A provider that reaches its data through I/O (DBF, SQL) gives its own, which do not hold
  the thread.
- `IGrouping INHERIT IEnumerable`: `Key()`; a `Grouping` (`GroupBy`'s) also answers `Len()`, `Count()` and
  `ToArray()` without going through its elements.

`Queryable` inherits `Enumerable` and implements `IQueryable`; `Queryable():From( xCollection )`, as
`xCollection:AsQueryable()` (an `Enumerable`'s), queries a collection in memory. Its operators keep their blocks as
given (a provider reads their trees when it runs the query, so the variables they capture are read then) and only add
a node to the tree: `Where`, `Select`, `SelectMany`, `OrderBy( bKey, [lDescending] )`, `OrderByDescending`, `ThenBy(
bKey, [lDescending] )` and `ThenByDescending` (an `OrderedQueryable`'s), `Join( xInner, bOuterKey, bInnerKey,
[bResult], [lLeft] )`, `LeftJoin`, `GroupJoin`, `GroupBy( bKey, [bElement] )`, `Distinct( [bKey] )`, `Skip`, `Take`,
`DefaultIfEmpty`. The ones that give a value ask the provider for it: `Count`, `Any`, `All`, `First`, `Last`, `Sum`,
`Min`, `Max`, `Average`, `Contains`, `ToArray`, `ToHash`, each also as a task (`CountAsync`, `AnyAsync`, ...,
`ToArrayAsync`, `ToHashAsync`); `GetEnumerator()` and `GetAsyncEnumerator()` (`FOR EACH`, `AWAIT FOR EACH`) give its
elements. `Enumerable`'s other methods (`Reverse`, `Zip`, `Aggregate`, ...) go through the elements in memory.

`Enumerable` has `Join`, `LeftJoin`, `GroupJoin` and `DefaultIfEmpty` too, so that collections in memory have them:
a join pairs each element with each element of the inner collection whose key is equal, in the order of the elements,
then of the inner ones (the inner collection gone through once); without a result block an element and an inner one
come as `{ element, inner }`. `LeftJoin` gives an element no inner one matches once, with NIL; `GroupJoin` gives each
element with the array of its inner ones.

Keys are equal by one rule, the runtime's (`rtl/values.c`), which `Distinct`, `GroupBy` and the joins share: strings by
their bytes (a memo is a string), numbers and dates as hash keys compare them (1, 1.0 and 1U are one key; other doubles
by their exact value), logicals and NIL by value (NIL matching NIL), arrays element by element, hashes by their pairs
whatever their order, rows by their columns and values; any other object, a block or a pointer only itself. The keys are
the runtime's (`__ValueKeys()` makes them, `__ValuePosition()` finds a key's position or adds it at the next one;
`rtl/values.c`): strings, numbers and dates are found through a hash, the other values through their exact encoding
(`__ValueKey()`), and values that hold something compared by identity one by one (`__ValueEqual()`). `ValueLookup` is a
class over them for the joins and `GroupBy`; `Distinct` calls them itself, so that it names nothing of its module and
runs in its caller's loop, its key block inlined there (`fuse-generators`, [xir.md](xir.md)). Values compared by
identity are kept as `{ value, position }` pairs, one append each, so threads sharing a `ValueLookup` never see half a
pair.

Rows:

- A query's rows are `Row` objects (`rtl/rows.c`): a runtime class per list of column names, made at its first row and
  kept, whose variables are the columns, so that a column is a message (`r:NOME`, `r:NOME := x`) as fast as any object's
  variable; `r[ "NOME" ]` (any letter case) and `r[ 1 ]` read one (another name or position is `BASE/1132`),
  `r:Fields()` gives the names, `r:Values()` the values, `r:ToHash()` both. A column named `FIELDS`, `VALUES` or
  `TOHASH` hides that method. The runtime's xBase code makes them with `__RowTemplate( aNames )` (a row of those
  columns, strings, not empty, each named once in any letter case, `NIL` in each: its class) and `__RowNew( oTemplate,
  aValues )` (a row of the template's columns holding the values, `NIL` past them).
- A `Select` whose block's tree is a hash literal whose keys are strings that differ in more than letter case names the
  columns of its rows: the rows are `Row`s with those names (`{ "NOME" => c:NOME, "TOTAL" => p:TOTAL }`, read as
  `r:NOME`, `r:TOTAL`); any other `Select` yields the values its block gives.
- After a `Join` without a result block, the later blocks take one argument per range variable (`{| c, p | ... }`),
  and so do the outer key blocks of the joins after it; a `Select` or a `GroupBy` gives elements of one variable again.
- `GroupBy` gives groups in the order their keys first came, and `Distinct` its elements.
- `Enumerable`'s other methods on a query after a join without a result block (`TakeWhile`, `Aggregate`, ...) receive
  the array of the range variables as the element.
- A column's type, length and decimals, as `USE QUERY` makes its field ([Work areas and
  queries](#work-areas-and-queries)), come from where its value comes from: a `Select`'s `c:NAME` of a range variable
  that is a table's row keeps that field's (through a join too: each range variable is its table's); `AsField( xValue,
  cType, [nLen], [nDec] )`, which is `xValue` when it runs, gives them (its type and sizes as constants; a date's,
  logical's or memo's size the one `DBF` gives them); another value
  takes those its values need (the longest string, a memo when the record cannot hold it as a character field, the
  widest first; a number's most digits before and after its point, as `Str()` shows them with `SET FIXED` off; a date; a
  logical; a column of NIL alone, a character field of 1). *(Planned, with the SQL engines)*: an SQL column keeps its
  column's.

A provider runs what it can where the data is and the rest in memory, on the rows it gave: a query has one meaning
whatever runs it. A part whose meaning would change when translated (a comparison whose SQL collation, blanks or
`SET EXACT` rule differs from xBase's, a join on NIL keys) is not translated. Providers:

- **Memory** (`MemoryQueryProvider`): each operator is `Enumerable`'s on what the query before it gives (another
  query is gone through by its own provider); the blocks after a join without a result block receive the range
  variables spread from the element that holds them. It is the reference the other providers' results are tested
  against.
- **DBF** ([The common layer](#the-common-layer)).
- **SQL**, one per engine ([SQL engines](#sql-engines)).

### Query syntax

Rules of `std.ch` (`#xtranslate`, as a query is an expression) turn the syntax into the chain of methods; the compiler
knows nothing of it:

```xbase
q := FROM c IN cli ;
     JOIN p IN ped ON c:ID EQUALS p:CLIENTE ;
     WHERE p:TOTAL > 1000 ;
     ORDER BY p:DATA DESCENDING, c:NOME ;
     SELECT { "NOME" => c:NOME, "DATA" => p:DATA, "TOTAL" => p:TOTAL }
```

is

```xbase
q := ( cli ):AsQueryable():Join( ped, {| c | c:ID }, {| p | p:CLIENTE } ) ;
        :Where( {| c, p | p:TOTAL > 1000 } ) ;
        :OrderBy( {| c, p | p:DATA }, .T. ):ThenBy( {| c, p | c:NOME }, .F. ) ;
        :Select( {| c, p | { "NOME" => c:NOME, "DATA" => p:DATA, "TOTAL" => p:TOTAL } } )
```

Clauses, read left to right: `FROM <x> IN <source>` first; then any of `JOIN <y> IN <source> ON <outer key> EQUALS
<inner key>` (`EQUALS`, as C#'s, so that the two keys are two expressions), `LEFT JOIN ...` (the inner variable NIL
where no element matches), `WHERE <condition>`, `GROUP BY <key> INTO <g>` (the clauses after it see the group `g` alone:
`g:Key()`, `g:Count()`, `g:Sum( {| r | ... } )`), `ORDER BY <key> [DESCENDING], ...` (a comma after it goes on with its
keys); `SELECT <expression>` last, which every query has (`SELECT x` gives the elements as they are); a message after
its expression is that expression's (`SELECT { ... }:Take( 3 )` sends `Take` to the hash), so a query whose result takes
one more method is written in parentheses or kept in a variable. Each clause is a rule that reads what came before it as
`__QueryWithoutSelect( { range variables }, query )` (`__OrderedQueryWithoutSelect` after `ORDER BY`), so every block
takes the variables in scope there; what a query without `SELECT` leaves is a call of those, which take no argument: a
compile error that names them. A query used as a source (`IN`) or in `SELECT` is written in parentheses.

## The common layer

Classes in the runtime (`rtl/database.prg`; the `DBF` engine in `rdd/tables.prg`, its C side in `rdd/query.c`), so
that every program has them; libraries add engines by name.

- **`Database`**: a source of data. `Database():Open( cEngine, cWhere, [hOptions] )` gives the engine's subclass, by the
  engine's name (any letter case; a name of none is `DATA/1001`); an engine registers itself with `Database():Register(
  cEngine, bOpen )` (`bOpen( cWhere, hOptions )` gives its `Database`; the runtime registers `"DBF"` in an `INIT`
  procedure). Methods: `Engine()`, `Table( cName )`, `Tables()`, `Create( cName, aStruct )` (the structure as
  `dbCreate()` takes it; the new table), `Drop( cName )`, `Exists( cName )`, `Supports( cFeature )`, `AreaFile(
  cName )` and `Placed( cName, lWrite )` ([Work areas and queries](#work-areas-and-queries)), `Close()` (`Dispose()`);
  transactions (`Begin()`, `Commit()`, `Rollback()`, `Transaction( bWork )`: committed when `bWork`
  ends, rolled back when it fails, the error going on) where the engine has them; *(planned, SQL engines)* `Query(
  cSql, [aParams] )` (a `Queryable` of the rows, parameters bound) and `Execute( cSql, [aParams] )` (the rows changed).
  What the base class gives for an operation its engine does not have is `DATA/1001` `Operation not supported`
  (`__DataUnsupported()`), the operation `ENGINE:OPERATION`: nothing is imitated.
- **`Table`**: a `Queryable` of a table's rows (its provider the engine's), and its changes: `Name()`, `Structure()` (as
  `dbStruct()`), `Insert( hValues )` (the fields by name, any letter case; a name of no field is `DBCMD/1003` before
  anything is written), and over a query of the table's `Where`s alone `Update( hValues | bChange )` (`bChange( row )`
  gives the hash of each record's) and `Delete()`, which give how many records they changed (`UpdateAsync`,
  `DeleteAsync` as tasks). Over anything else (a `Select`, a join), and over a collection in memory, they are
  `DATA/1001`.
- **`Row`**: a row ([Queries](#queries)).
- **What an engine supports** (`Supports()`): `"RECORD LOCKS"`, `"ORDERS"`, `"DELETED"` (DBF), `"TRANSACTIONS"`,
  `"SQL"` (SQL engines).

The `DBF` engine: `DbfDatabase` is a directory (`cWhere`; `""`: its tables' names as given, so `SET DEFAULT` and `SET
PATH` place them as `USE` and `dbCreate` do, and `Tables()` lists `SET DEFAULT`'s directory,
[runtime.md](runtime.md#files); `"."` the current one; `hOptions`: `"DRIVER"`, the driver of its tables, without it
(or `""`) the default one when that is a driver of `.dbf` tables, else `DBFNTX`; `"SHARED"`, .T. without it;
`"READONLY"`, .F. without it, its `Create()` and `Drop()` then `DATA/1006`).
`Tables()` gives the names of its tables (upper case, sorted; `dbTableExt( cDriver )`), `Drop()` erases a table with its
memo file and production order file (`dbDrop()`; not while an area of the program has one of them open). A `DbfTable`
opens its table for each query and each change in an area of its own, without an alias, never the current area's number
(`__dbOpenOwn()`: read-only to read, shared as the database says to write, the file locked first while `Update` and
`Delete` change it), closed when it ends however it ends; a table that cannot be opened, its open error handled
(`NetErr()`), is `DATA/1002` `Table not open`. `Insert` and `Update` check every value against its field first
(`__dbFieldsFit()`: the errors of a field's read and write, nothing written).

`TableQueryProvider` (`rtl/database.prg`), the provider of a `Table` whose engine gives `Rows( aTests )` and `Change(
aTests, xChanges, lDelete )` (a `DbfTable`, a `WorkArea`, a library's tables), runs a query's leading `Where`s (each of
one parameter, `__QueryTests()`) on the table's rows and the operators after them in memory on the rows kept. The `DBF`
engine's rows: each record the table's navigation reaches (`SET DELETED`, an area's filter and scope applying) gives a
row of its fields (`__dbRow()`), and the blocks then run on the rows, with the area current where the query runs and its
record where it was, as in memory, so a name in them reads what it would there. An order of the table spares reading
records no block keeps: a `.AND.` term of a block's tree that compares an order's key (the same tree, `r:NAME` standing
for the field `NAME`, the key text compiled by the macro compiler) with a value (`==`, `=`, `>=`, `>`, `<=`, `<`, the
key on either side, a value of the key's type, a number within the key's width; the value evaluated before the table is
read) bounds the order's scope; the blocks still decide, so the scope only has to hold every record they keep. The
orders a `DbfTable` may use are its production file's ascending ones without a condition, not unique; its rows come in
the record order whatever order was read. A `WorkArea` uses its controlling order only, when it is ascending and has no
scope of the program's, so its rows keep the area's order; it leaves the area's record, controlling order and scope as
they were however the query ends, and `Update` and `Delete` change the records the area itself reaches.

Its awaitable forms (`ToArrayAsync()`, `AWAIT FOR EACH`, ...) run the query as a task on the scheduler's pool, returned
at once (`TableQueryProvider:ExecuteAsync()`, `TaskRun()`: in a snapshot of the caller's environment without its work
areas, where its blocks run too), so that `AWAIT` suspends the caller and its worker serves other tasks; a call that
waits (a file's read, a library's `BLOCKING` call) hands its worker's place to another
([concurrency.md](concurrency.md#scheduler)). That is when every table the query reaches (its source, a `Join`'s inner
one, a query an operator takes) may be queried in another flow (a table's `Movable()`: a `DbfTable`'s and a library's
tables' do); a query that reaches a `WorkArea` runs at once in the caller's flow, whose work areas it needs, and its
task has ended (an `ASYNC` function is a flow of its own, which sees none of them). A `Database`'s `QueryAsync( cSql,
[aParams] )` and `ExecuteAsync()` are `Query()` and `Execute()` as such tasks. *(Planned)*: a `Join` whose inner key is
an open order's key of the inner table seeking it for each outer row; an `OrderBy` on an order's key read in that order.

## Work areas and queries

The commands stay as they are. The two worlds meet both ways:

```xbase
USE clientes ALIAS cli NEW
SET ORDER TO TAG cidade

aSP := cli:Where( {| c | c:CIDADE == "SP" } ):Select( {| c | c:NOME } ):ToArray()   // scopes the order CIDADE
```

- **An alias as an object.** A name nothing declares is read as a field of the current work area, else as a memory
  variable (Clipper's rule, [rdd.md](rdd.md#field-references)); when it is neither and an open work area has that alias
  (an alias, not an area's letter or number), the name is that area's `WorkArea` object (a `Table` over the area, with
  its order, filter and scope), where Clipper's read is error 1003 (`xb_mv_field`). A `LOCAL`, a memory variable or a
  field of the name still comes first, and a program that works in Clipper reads the same values. The area keeps its
  object while its table stays open (`xb_area.object`): the same object each time, which also answers `Alias()` and
  `Number()` (the area's). Once the area is closed, or another table is opened in it, using the object is `DBCMD/2001`
  `Workarea not in use`. `dbArea( [xArea] )` gives the object of an alias or a number in a variable (the current area
  without an argument; `__AreaObject()`). The macro compiler follows the same rule.
- **`AREA <alias>, ...`** declares names as aliases, as `FIELD` and `MEMVAR` declare (before the first function for
  the whole file, or in a function before its executable statements): the compiler reads the name as the area's
  object directly (`__AreaObject( "ALIAS" )`), with no "undeclared" warning; it cannot be assigned nor passed by
  reference. `AREA` is the declaration only when a name follows it (`area := 1`, `Area()` stay a variable and a call).
- **`USE QUERY <query> [ALIAS <a>] [NEW]`** opens a query as a work area (`__dbUseQuery()`, through the driver `QUERY`,
  written in xBase: `rdd/queryarea.prg`; a library that registers a driver of that name takes its opens, its `Open()`
  given the token the query waits under), its alias `QUERY` without one; with `NEW` the new area is current even when
  the query gives none, as `USE ... NEW`'s (a table named `QUERY` is still opened by `USE query`, its clauses too). The
  query runs as the area opens; its elements are the records, `RecNo()` an element's position, and `SKIP`, `GO`, `LIST`,
  `COPY TO` and the rest work on them (no orders: `INDEX ON` is the driver's `Operation not supported`). A query of one
  writable table (an alias's `WorkArea`, a `Database`'s table) of `Where`, `OrderBy`, `ThenBy`, `Skip` and `Take` alone
  has the table's fields, and its records are the table's: the area reads a record's values and deleted mark from the
  table as it moves to it (what the table holds then, other users' changes too), and `REPLACE`, `DELETE`, `RECALL` and
  `APPEND BLANK` change the table's records. An alias's table is changed in the alias's area, with its settings and
  order files (the orders it has open keep their keys, a key that names the alias too), which keeps its record
  (`RecNo()`, the end; not `Found()` nor `Bof()`); the query's area is shared when it is, and its `RLock()`, `FLock()`
  and `UNLOCK` lock and release the alias's records and file as they would there: those locks are the alias's (one lock,
  taken through either; `FLock()` releases the record locks, as there), and closing the query releases those taken
  through it. A `Database`'s table is changed in an area of its own, as its other operations (no order file open in it),
  the query then another user of the table; that area is an area without an alias, and another table opened in it is
  `DBCMD/2001` to the query. An `APPEND BLANK` another user's lock keeps from the table is the query area's append lock
  error (`NetErr()` with the default handler). Once the table is packed or zapped (its records renumbered), moving to a
  record of the query is `DATA/1003` (with a handler that goes on, the blank record's values). Without `NEW`, the
  current area must not be the alias's (opening the query there would close it: `DATA/1003`). Another query, or one of a
  table open `READONLY`, is read-only (`EG_READONLY`, the read-only area's error), its elements kept as the query gave
  them: rows of one list of columns (a `Select` of a hash literal of names, or a table's rows: their fields the
  table's), whose fields [Queries](#queries) gives, checked as a table's (names of variables, without the blanks around
  them, of 10 letters at most once cut, sizes, how many) and holding what such fields hold (`__dbFieldHeld()`: a number
  too wide for its field 0, as its stars read back). A value that is no query, elements that are not rows of one list of
  columns, a column of values of two types or of one no field holds, of numbers too wide for a field, fields no table
  has, and an `AsField()` of no field are `DATA/1003` (the description says which). *(Planned)*: on an SQL engine the
  rows come in blocks as the area moves.
- **`USE <table> DATABASE <oDb> [ALIAS <a>] [NEW] [EXCLUSIVE | SHARED] [READONLY] [INDEX <bags>]`** opens a table of a
  `Database` as a work area (`__dbUseDatabase()`, `DATABASE` right after the name): `dbUseArea()` and `dbSetIndex()`
  with `oDb` as `SET DATABASE`'s database while they run; a value that is no `Database` is `DATA/1004`. **`SET DATABASE
  TO <oDb>`** (`Set( _SET_DATABASE )`, [runtime.md](runtime.md#functions)) makes the commands work in that database: a
  table or file named without a directory and without a driver, by `USE`, `dbCreate()`, `COPY TO`, `APPEND FROM`,
  `SORT`, `TOTAL`, `dbExists()`, `dbDrop()` and `dbRename()`, is the database's. Its `Placed( cName, lWrite )` gives the
  place: `AreaFile( cName )`'s `{ cDriver, cPath, lReadonly }` (the engine's: the driver its tables open through, the
  name for that driver, whether they refuse writes; `DBF`: the database's driver, its directory before the name, its
  `READONLY` option), checked (another value is `DATA/1005`), and for a file a command makes, erases or renames, a
  read-only database's refusal, `DATA/1006` (as its `Create()` and `Drop()`); a read-only database's tables open
  read-only. `AreaFile()` runs with no database set, so it may use the commands on the files' own places. A name with a
  directory, or with a driver named (`USE ... VIA`, `COPY TO ... SDF`, `dbExists()` with a driver), keeps its own place;
  `SHARED` and `EXCLUSIVE` follow the clauses and `SET EXCLUSIVE` as `USE` does. A table opened through a database keeps
  its order bags beside it: `INDEX ON`, `SET INDEX`, `ordListAdd()` and the other functions of order bags find and make
  a bag named without a directory in the directory of the path the database gave the table, whatever `SET DATABASE` says
  later. `SET DATABASE TO` alone returns to the files' own places (`SET DEFAULT`, `SET PATH`). An engine without work
  areas has no `AreaFile()` (`DATA/1001`). Programs written for `DBF` run on another engine with that one line, as its
  driver serves the names `AreaFile()` gives (SQLite's does, [SQL engines](#sql-engines)).

## Drivers

The work areas' drivers (`xb_rdd`, [rdd.md](rdd.md#drivers)) have a registry by name (done), as the terminal's drivers
have ([terminal.md](terminal.md)): the runtime's `DBFNTX` (also named `DBF`), `DBFCDX`, `SDF` and `DELIM`; a library
registers its drivers in its initialization, before the program's code, replacing a driver of the same name or adding
one (linking the library is all it takes), or, registered to keep, giving way to another library's driver of that
name; `USE ... VIA` and `RddSetDefault()` find them by name. A driver is written either in C, against the interface of
`xbrt.h` (versioned with the ABI), or in xBase, by inheriting `DatabaseDriver`, whose messages the runtime sends
through an adapter, as it does the terminal's object drivers ([rdd.md](rdd.md#drivers-written-in-xbase)).

A work area over a library's engine moves on that engine's rows (SQLite's: a record read by its row id, an ordered
move one statement on an index of the engine's). What only the file formats have (the file protocol's locks, `PACK` of
deleted records, order files) is the driver's to have or not, and `Supports()` tells; how `RecNo()`, `DELETE` and
`RLock()` map onto each SQL engine is decided with that engine ([SQL engines](#sql-engines)).

## SQL engines

Libraries in `libs/`, in xBase, calling the engine's C library through the FFI ([ffi.md](ffi.md)); each has three
parts:

- the binding: `EXTERN C FUNCTION` declarations and the classes over them (a connection, a prepared statement, its
  results), freed through `OWNED BY`;
- the engine of the common layer: its `Database` subclass, its cursor, its SQL provider with the engine's dialect
  (quoting, types, functions, paging);
- its work-area driver, registered by name.

The SQL provider translates fields, constants, captured variables (always bound), comparisons, `.AND.`, `.OR.`, `.NOT.`,
arithmetic, string concatenation, `$`, and a fixed table of functions with an exact SQL equivalent per dialect
(`Upper()`, `Lower()`, `AllTrim()`, `SubStr()`, `Left()`, `Year()`, ...); a `Where` is split at its `.AND.` terms, the
terms it translates run in the database and the others in memory on the rows that come back; after an operator that runs
in memory, the operators that follow run there too. A statement awaited runs as a task on the pool (`ExecuteAsync`), and
*(planned)* `EnumerateAsync` fetches its rows in blocks as `AWAIT FOR EACH` asks for them. Done: the narrowing of the
leading `Where` blocks (comparisons of a field with a value, the blocks deciding). *(Planned)*: the exact translation (a
`Where` whose terms all translate decided by the database alone), and with it `OrderBy`, `ThenBy`, `Skip`, `Take` and
`Count` as `ORDER BY`, `LIMIT` and `count(*)`, one translator per dialect shared with the orders.

Orders of a work area over an SQL engine (`INDEX ON`, `SEEK`, an ordered `SKIP`, scopes, `SET RELATION`, `REINDEX`,
`ordDestroy()`): an index format of the runtime's, the orders of the drivers written in xBase (`rdd/objindex.c`), sits
where NTX and CDX sit, so the work area does with such an order all it does with a file's; its operations (make, open
and remove an order, first, last, next, previous, seek, find, count, select, a record's entry changing) are messages to
the driver's table ([rdd.md](rdd.md#drivers-written-in-xbase)), which answers them in SQL:

- the keys travel as their bytes in hexadecimal (the bytes of the `CDX` format, whose order is the key's), and the
  order's SQL key is those bytes in hexadecimal too, so the engine compares them as the work area does, for every type
  and codepage;
- a key whose bytes the dialect computes exactly as xBase does, for every row whoever wrote it, is an index of the
  engine on that expression, kept by the engine whoever writes the table: in SQLite, character fields (one, or several
  joined with `+`) in a database of UTF-8 text, a field's bytes those of its column's text as the work area reads it
  (a number's text as SQLite writes it, a blob's bytes up to a NUL) padded with blanks and cut to its width, built over
  every record (no scope, `WHILE`, `NEXT` or `EVAL` stopped it) with no `FOR`, not unique;
- any other key (`Upper()`, `Str()`, a number, a date, a function of the program's, ...), a key with a `FOR` condition,
  a unique order and an order built over part of the records, is computed by xBase, as `DBF` computes its keys, into a
  column of the table's for the order (NULL for a record it leaves out), with an index of the engine on it. The work
  areas keep it. Rows others write are found by triggers of the order's on the table (`XB_TI_<n>` on inserts,
  `XB_TU_<n>` on changes of the fields or of the deleted mark), which every program's writes fire: they mark the row
  in the table `XB_DIRTY` (the order's number and the rowid; a rowid no work area numbers is none of its records)
  unless a work area wrote it, which changes the table's column `XB_W` as it writes and keeps the keys of the orders
  it has open (another program, a `Table`'s `Insert()`, `Update()` or `Delete()`, leaves `XB_W` as it was; a bag no
  area has open misses an area's writes, as an order file not open does, until `REINDEX`). Each read of such an order
  (a move, a seek, a count) asks in the same statement whether records of the order are marked, so it sees what the
  database holds then, the area's own connection's open transaction included; when there are some the work area
  gives each its key again, as a change of the record does (the record read and its key computed, the area put back
  where it was, its relations' children left alone; a read-only area uses the order as it is), the mark going with
  it, and reads again. The question is one lookup in an index per read (some 1,300 instructions a move, 0.6% of a
  program that appends 20,000 records and moves through them all, measured). *(Planned)*: a `FOR` the provider
  translates exactly as the index's `WHERE`, with the translator of the queries;
- the cursor is SQL in the index's order, equal keys by record number: a move is one statement (`WHERE key >= ? AND
  (key > ? OR rowid > ?) ORDER BY key, rowid LIMIT 1`, a range the engine's index serves, as it does not a row value
  over an expression), made once per order and shape and kept prepared; a seek of the key's first bytes compares the
  whole key with the bytes or with their successor (the first text after all that start with them), so the index serves
  it too. A descending order is the index walked backwards. A unique order keeps the entries it has as a `DBF` order
  does: its key column holds a key for the first record of each key as it was made, a record whose new key another
  record has gets none, and none takes the place of an entry that went, until `REINDEX`;
- the orders' definitions (bag, tag, key and `FOR` texts, unique, descending, the key's SQL, length and decimals) are
  rows of the database's table `XB_ORDERS`, by table and bag, in the order they were made: `SET INDEX TO` opens a
  bag's, and the table's own bag, named as the table, opens with it as a production file does. A definition's number
  `<n>` names its key column `XB_K_<n>`, its index `XB_I_<n>` and its triggers, never another order's (no number is
  given twice); `REINDEX` keeps the bag's order, an `INDEX ON` of a tag the bag has puts it last, as `DBFCDX` does.
  `PACK` numbers the marks again with their rows, `ZAP` removes them; a key column's order of a catalog without its
  triggers gets them as its bag opens, every record marked. Names that start with `XB_` are xbase's, left out of the
  tables and fields the engine lists. Making a table again (`dbCreate()`, `Create()`) or dropping it forgets its
  orders. Custom orders are none;
- a work area sees what another area of its database made of its orders since it last used one (the database counts
  the changes of its orders' definitions): an order made again with the same definition is used as it is now (its new
  key column), and one removed, or defined anew under its name, is `SQLITE/0` `Order changed by another user`. One
  made again through another connection (another program, another `Database():Open()` of the file) is found when SQL
  refuses the key column or index that is no longer there: the catalog read again, the move made once more (the
  failure is kept, not raised, so a move pays nothing for it), never another order's keys.

Engines in order: SQLite (`libs/sqlite`, the system's `libsqlite3`, [libraries.md](libraries.md#sqlite)), then
PostgreSQL (`libs/pgsql`, `libpq`; tests against a temporary container). SQLite's, as decided with the owner: `RecNo()`
is the row id (a table its engine makes has an `INTEGER PRIMARY KEY` column for it, which `VACUUM` keeps); `DELETE`
marks a row in a deleted-mark column of a table its engine makes (`RECALL` unmarks it, `PACK` removes the marked rows
and numbers the rest from 1 again, `SET DELETED` hides them), and removes it at once in a table without the column
(`RECALL` then `DATA/1001`); `RLock()`, `FLock()` and `UNLOCK` succeed without locking (`Supports( "RECORD LOCKS" )` is
`.F.`: SQLite serializes the writes itself). Done: the binding, the engine of the common layer (its `Database` and its
tables, queries narrowed in SQL) and the work-area driver `SQLITE` (`USE`, `SET DATABASE`, `USE ... DATABASE`) with its
orders; *(planned)* `dbExists()`, `dbDrop()` and `dbRename()` of its tables (an entry of the driver's for each), and the
provider's translation beyond the narrowing comparisons.

## Tests

- Every provider's result is compared with the memory provider's for the same query over the same data: the same rows
  in the same order, whatever ran where (matrices of conditions, orders, joins, groups, `SET EXACT` on and off, blanks,
  empty dates, numbers at their widths).
- Work areas and queries: an alias as an object, `AREA` (`tests/run/data_dbf.prg`); `USE QUERY` (navigation, changes
  through a query of one table and of a `Database`'s, the fields of a `Select`, a join and a collection in memory, the
  errors: `tests/run/data_use_query.prg`); `USE ... DATABASE`, `SET DATABASE` (each command's files, the names that
  keep their places, a read-only database, threads, the errors: `tests/run/data_set_database.prg`); *(planned)*
  programs written for `DBF` run under `SET DATABASE` of an SQL engine with the same output.
- SQL engines, as [rdd.md](rdd.md#tests) lists: as SQL alone, as `DBF`, and mixed.

## Order of the work

1. Done: expression trees: the compiler's and the macro compiler's, the `Expression` classes.
2. Done: `IQueryable`, `IQueryProvider`, `Queryable` and their awaitable forms, the memory provider, `Join`,
   `LeftJoin`, `GroupJoin`, `DefaultIfEmpty`, `Row`, the query syntax.
3. Done: the common layer with the `DBF` engine and provider; the alias as an object, `dbArea()`, `AREA`.
4. Done: the drivers' registry and the interface of drivers written in xBase and in C, in `xbrt.h`
   ([rdd.md](rdd.md#drivers)); `USE QUERY`, its rows served by a driver written in xBase; `USE ... DATABASE`, `SET
   DATABASE`.
5. `libs/sqlite`.
6. `libs/pgsql`.
