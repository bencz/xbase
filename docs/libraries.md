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

## tls

TLS over any byte stream, client and server, through OpenSSL 3 (or 4) and the FFI ([ffi.md](ffi.md)):
`libs/tls/openssl.ch` declares the C functions it calls, `libs/tls/tls.prg` its classes, `include/tls.ch` (a standard
header) its codes. OpenSSL never touches the stream: each connection's SSL object reads and writes two memory BIOs, and
the library moves their bytes to and from the stream with the stream's own methods, so a `TlsStream` over a `Socket`
waits in the I/O reactor as the socket does ([concurrency.md](concurrency.md#io-reactor)), and a `TlsStream` may wrap
any stream of the contract below (another `TlsStream` too).

```
#include "tls.ch"
oCtx := TlsClientContext():New( { "ALPN" => { "h2", "http/1.1" } } )   // once, for every connection
oSock := Socket():New()
oSock:Connect( "example.com", 443 )
oTls := TlsStream():New( oSock )
IF AWAIT oTls:AuthenticateAsClientAsync( "example.com", oCtx )
   AWAIT oTls:SendAsync( cRequest )
   cAnswer := AWAIT oTls:ReceiveAsync()   // "" once the server sent its close_notify
ENDIF
```

**The stream contract**, which `Socket` follows and `TlsStream` follows over the stream it wraps, so that code written
for one takes the other: `ReceiveAsync( [nMax], [oToken] )` (a task of up to nMax bytes once some came: when nMax is
no number `SOCKET_RECEIVE_DEFAULT` (4096), at most `SOCKET_RECEIVE_MOST` (16 MB), a smaller nMax than 1 is
`SOCKET_EINVALID`; `""` once the other side ended the stream; NIL after an error), `SendAsync( cData, [oToken] )`
(a task of the bytes sent: all of them unless an error, -1 after an error before any), `Receive( [nMax], [nTimeout] )`
and `Send( cData, [nTimeout] )` (the same, blocking, nTimeout in milliseconds), `Shutdown( [nHow] )`, `Close()` (and
`Dispose()`), `IsOpen()`, `Error()`, `SystemError()`, `ErrorText()`, `LocalAddress()`, `RemoteAddress()`. A stream
serves its `SendAsync()` calls in the order they came, and its `ReceiveAsync()` calls likewise; a canceled
`ReceiveAsync()` loses no bytes.

| `TlsStream` | Does |
|---|---|
| `New( oStream )` | TLS over oStream, a connected stream of the contract |
| `AuthenticateAsClientAsync( cHost, [oContext], [oToken] )`, `AuthenticateAsClient( cHost, [oContext], [nTimeout] )` | the client's handshake with the host cHost (what the certificate must be for: an address, IPv6's in brackets or not, or a host name, which SNI sends), with the context oContext (without it, one of the system's trust, made once for the program): `.T.`, or `.F.` with the error kept |
| `AuthenticateAsServerAsync( oContext, [oToken] )`, `AuthenticateAsServer( oContext, [nTimeout] )` | the server's handshake, with its `TlsServerContext` |
| `TlsServerContext:WrapAsync( oStream, [oToken] )`, `TlsClientContext:WrapAsync( oStream, cHost, [oToken] )` | a task of a new `TlsStream` over oStream once its handshake with the context succeeded (as a server; as the client of cHost), of NIL when it failed or oToken ended it (the `TlsStream` closed, oStream with it; `HandshakeError()`); an error raised meanwhile (a stream without the contract's methods) closes them and is raised again: the hooks of a web server and an HTTP client ([HTTPS](#https)) |
| `HandshakeError()` (both contexts) | `{ nError, nSystemError, cText }` of the last handshake of `WrapAsync()` that failed, as its `TlsStream` had them (`{ TLS_OK, 0, "" }` before any), for a report: the connections of a context share it |
| the contract's methods | over the protected connection, once authenticated |
| `NegotiatedProtocol()` | the ALPN protocol the handshake chose (`"h2"`, `"http/1.1"`), on both sides; `""` when none |
| `UpdateKeys( [lPeerToo] )` | a TLS 1.3 key update: new keys for what this side sends, and with `.T.` for what the other side sends too; `.T.` once it went to the stream, `.F.` with `TLS_ESTATE` under TLS 1.2 |
| `Version()`, `HostName()`, `IsAuthenticated()`, `InnerStream()` | the protocol's version (`"TLSv1.3"`); the host name (a client's, given; a server's, the one the client asked for, `""` when none); whether the handshake succeeded; the stream underneath |

`TlsClientContext():New( [hOptions] )` and `TlsServerContext():New( cCertFile, cKeyFile, [hOptions] )` hold what many
connections share, made once: OpenSSL's `SSL_CTX`, its trust, certificate, key and protocols. A context that could not
be made says why (`IsValid()`, `Error()`, `ErrorText()`), and a handshake with it fails with that error. The options
(keys in upper case, matched whole: another key, a known one's start too, or a value of another type is an error of
the context):

| Option | Of | Meaning |
|---|---|---|
| `"CAFILE"`, `"CADIR"` | client | a PEM file of the authorities to trust, a folder of them as OpenSSL reads one (named by their hashes) |
| `"SYSTEMCA"` | client | a logical: whether the system's authorities are trusted (by default when neither `CAFILE` nor `CADIR` is given) |
| `"UNSAFE_NO_VERIFICATION"` | client | a logical, `.T.`: neither the peer's certificate nor its name is checked. For tests only: anyone between the two sides reads and changes everything |
| `"ALPN"` | both | the protocols' names (1 to 255 bytes each, a byte each before them in the list): a client's offered in its order, 49152 bytes at most (its ClientHello's extensions share 65535 bytes, the 16-bit length: the list leaves 16 KB to the others, the key shares, a post-quantum one above 1 KB, the host name, a retry's cookie); a server's in its order of preference, 65535 bytes at most (the list is never sent whole) |
| `"MINVERSION"`, `"MAXVERSION"` | both | `TLS_VERSION_12` (the oldest, by default) or `TLS_VERSION_13`; without `MAXVERSION`, the newest OpenSSL speaks |
| `"PASSWORD"` | server | the password of an encrypted key (without it such a key does not load: never a prompt) |

- A client checks the server's certificate chain against its trust, and the certificate's names against cHost. cHost
  is an address when OpenSSL reads it as one (`X509_VERIFY_PARAM_set1_ip_asc`; IPv6's brackets taken off), checked
  against the certificate's addresses, and SNI names none; else it must be a host name as DNS writes it (labels of 1
  to 63 ASCII letters, digits, `-` or `_` between dots, 253 bytes at most, the last label not of digits alone),
  checked against the certificate's names (`X509_VERIFY_PARAM_set1_host`, without partial wildcards) and sent by SNI;
  one dot after it (an absolute name, `example.com.`) is taken off first. Anything else (a port, an IPv6 zone, a
  wildcard, a space, a NUL, `1.2.3`) is `TLS_ENAME` before the handshake starts: a check without an identity would
  take any trusted certificate; an empty cHost, or no string, is `SOCKET_EINVALID`. The stream stays unauthenticated:
  another handshake may follow.
- The system's trust is OpenSSL's default places (`SSL_CTX_set_default_verify_paths`: its installation's `cert.pem`
  and `certs/`, which a Linux distribution points at its bundle and Homebrew and MacPorts fill with theirs); on Windows
  it is the certificates of the system store `ROOT` alone (through `crypt32.dll`, one of the system's known DLLs,
  which Windows maps from `System32` whatever the search order): OpenSSL does not read the store, and
  its default places there are folders under the `OPENSSLDIR` its build named, which the system does not keep and
  whoever may write there could add an authority to, so the library does not ask for them (`CAFILE` and `CADIR` name
  other authorities).
- A server's `cCertFile` is its certificate chain (PEM: its own certificate, then the intermediate authorities'),
  `cKeyFile` its private key (PEM, encrypted or not), checked against the certificate. `AddHost( cName, oContext )`
  serves the clients that ask for cName (SNI: a name in any letter case, or `*.domain` for the names one label longer)
  with oContext's certificate and protocols; `ForHost( cName )` gives the context a name gets (this one for any other).
  The choice runs in OpenSSL's server name callback (`EXTERN C CALLBACK`), one for every context, set at `New()`
  before the context can serve a handshake (`AddHost()` changes only the context's hosts, under a `Mutex`): it finds
  the stream whose handshake runs by a number in the SSL object's ex_data, which a table of the library's maps to the
  stream's context while `SSL_do_handshake` runs, and keeps the context it chose in the stream for the connection's
  life (its ALPN list is in that context's memory), though `AddHost()` replaces it meanwhile. The contexts refer to
  each other as any objects do (one that serves a name itself, two that serve each other's): no table keeps them, and
  one that nothing else refers to goes; any number of contexts may have hosts.
- ALPN: the server picks the first of its protocols the client offers (`SSL_select_next_proto`); none in common ends
  the handshake with the `no_application_protocol` alert, `TLS_EALPN` on both sides. Without the server's protocols, or
  the client's, no protocol is chosen (`""`).
- Renegotiation is refused; TLS 1.3's messages after the handshake (session tickets, key updates) are read by the
  receives as they come, and an answer OpenSSL makes to one goes out in its place among the records, the receive not
  waiting for it to go (it may wait behind a writer's send): a failure to send it fails the connection, which the next
  operation gives. Once nothing may be sent (a canceled send cut a record short, this side's close_notify went), what
  OpenSSL makes for the other side (such an answer, the alert of an error) is dropped, never sent after it.

**Errors.** An operation that fails gives NIL, `.F.` or -1 and keeps why, as a socket does: `Error()` is a code of
`tls.ch` (from 101), or the code of the stream underneath when that failed (`socket.ch`'s `SOCKET_*`, which a closed
`TlsStream` (`SOCKET_EINVALID`), a time limit (`SOCKET_ETIMEOUT`) and a send after this side's close_notify
(`SOCKET_ECLOSED`) give too); `ErrorText()` its text (OpenSSL's reason, with the certificate check's for those
errors); `SystemError()` OpenSSL's error code, or the certificate check's (`X509_V_ERR_*`). An error of OpenSSL's ends
the connection: every operation after it gives that error again.

| Code | Meaning |
|---|---|
| `TLS_ELIBRARY` | OpenSSL 3 (or 4) cannot be loaded (a context's error) |
| `TLS_ECONTEXT` | a context's certificate, key, authorities or option is wrong |
| `TLS_EHANDSHAKE` | the handshake failed: no version or cipher in common, the peer's alert (a client that refused the certificate), the stream ended during it |
| `TLS_EUNTRUSTED`, `TLS_ENAME`, `TLS_EEXPIRED` | the peer's certificate leads to no trusted authority; is not for the name or address asked for (or the host asked for is neither); has expired or is not valid yet (when the context checks the certificate: else a failure is never one of these) |
| `TLS_EALPN` | no ALPN protocol in common |
| `TLS_ETRUNCATED` | the other side ended the stream without a close_notify: what came may be cut short (OpenSSL 3's rule) |
| `TLS_EPROTOCOL` | an error of the protocol after the handshake (a record that does not decrypt, an alert) |
| `TLS_ESTATE` | not allowed now: before the handshake, a second handshake, a send after a canceled one, a key update under TLS 1.2 |

**Closing.** `Shutdown( [nHow] )` sends the close_notify (`SOCKET_SHUT_WRITE` or `SOCKET_SHUT_BOTH`, the default;
not after a canceled send broke the records), then shuts the stream down as nHow says: receives go on until the other
side's close_notify, which a receive gives as `""`. `Close()` sends the close_notify (waiting up to a second for it to
go), frees the SSL object and closes the stream: an operation that waits on it ends, with the stream's error.

**Concurrency.** A `TlsStream` takes one reader and one writer at once (HTTP/1.1, WebSocket and HTTP/2 do both), as a
socket does; more receives (or sends) at once wait in line, served in the order they came, a send going whole before
the next one's first byte. OpenSSL's SSL object is not safe for two threads at once: the stream's `Mutex` is held for
each call into OpenSSL (a handshake step, a read, a write, a shutdown) and never across an `AWAIT`, and the records a
call made are handed to the stream underneath (`SendAsync()`, which queues them) before the lock is released, so they
go out in the order OpenSSL made them whichever flow made them: a writer's data, a reader's answer to a key update.
The two lines are `Mutex`es held across the `AWAIT`s of an operation (`HoldAsync()`, which the token cancels). A
receive reads what OpenSSL has decrypted already, else awaits the stream for up to a record's bytes (16 KB), writes
them into the input BIO and reads again; a send encrypts 64 KB at a time and awaits each part's send, so a large one
holds no more than that. A memory BIO takes every byte, renegotiation is refused and a receive does not wait for the
answers it queues, so a read never waits for a write nor a write for a read.

**Cancellation and time limits.** A token cancels a handshake (the connection then failed), a receive (nothing is lost:
the bytes still to come are the next receive's) or a send: one canceled once its records went to the stream (OpenSSL
counted them sent) may leave the other side a part of a record, and the stream takes no more sends (`TLS_ESTATE`).
The asynchronous methods are `ASYNC` methods: `AWAIT` of a canceled one raises the cancellation (`BASE/9026`), which
fails its task, as with a socket's `ConnectAsync()`. The blocking forms run the asynchronous ones with a token
canceled after nTimeout milliseconds and wait for them; the time running out gives `SOCKET_ETIMEOUT`.

**Platforms.** The library is loaded at the first call (`LIBRARY` with the files tried in order, the first that loads
being the library, [ffi.md](ffi.md#libraries)), OpenSSL 3's first, then OpenSSL 4's (whose functions this library calls
are the same), by OpenSSL's own names:

- Linux: `libssl.so.3`, `libssl.so.4`, through the system's search. FreeBSD's own OpenSSL 3: `libssl.so.30`
  (FreeBSD 14) and `libssl.so.35` (FreeBSD 15). Other systems (OpenBSD's LibreSSL, NetBSD's) are not covered.
- macOS, by full path only (`dlopen` looks for a name alone in the current folder too): `libssl.3.dylib` beside the
  program (`@executable_path`), Homebrew's (`/opt/homebrew/opt/openssl@3/lib`, `/usr/local/opt/openssl@3/lib`),
  MacPorts' (`/opt/local/libexec/openssl3/lib`, `/opt/local/lib`), then `libssl.4.dylib` beside the program and
  Homebrew's (`openssl@4`).
- Windows, the DLLs the program ships beside its executable (the runtime never loads one from the current folder):
  `libssl-3-x64.dll` (x64), `libssl-3-arm64.dll` (ARM64 built by Visual C++), `libssl-3.dll` (32-bit x86, ARM64 built by
  MinGW), then the same of OpenSSL 4 (`libssl-4-x64.dll`, ...), each with its `libcrypto`.

On Windows libcrypto's functions come from its DLL, its list in libssl's order; elsewhere through libssl's handle
(`dlsym` finds the symbols of the libraries a library needs), so both come from one installation. A system without them
gets `TLS_ELIBRARY` from every context.

Its tests are `libs/tls/tests/` (the library tests of [testing.md](testing.md)), skipped where the FFI loads none of
these libraries (a test that gets `TLS_ELIBRARY` says "TLS tests skipped" and ends, which ctest counts skipped): a
server and a client in one program over loopback sockets, with the certificates
of `libs/tls/tests/certs/`, made for the tests only (their keys are public: never trust `ca.pem` anywhere else). These
`openssl` commands (OpenSSL 3.4 or later), run in that folder with `$T` a scratch folder, make them again with new
keys:

```sh
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout $T/ca.key -out ca.pem \
  -not_before 20250101000000Z -not_after 21250101000000Z -subj "/CN=xbase TLS test CA (test only)" \
  -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign,cRLSign
# For each n: server (names DNS:localhost,IP:127.0.0.1,IP:::1, CN localhost, valid 2025 to 2125), other
# (DNS:other.test,DNS:*.wild.test, CN other.test, 2025 to 2125), expired (as server, 2020 to 2021):
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout $n.key -out $T/$n.csr \
  -subj "/CN=$cn (xbase TLS test only)"
printf "subjectAltName=$names\nbasicConstraints=CA:FALSE\nextendedKeyUsage=serverAuth\n" > $T/ext.cnf
printf "keyUsage=critical,digitalSignature\n" >> $T/ext.cnf
openssl x509 -req -in $T/$n.csr -CA ca.pem -CAkey $T/ca.key -set_serial 0x$(openssl rand -hex 8) -out $n.pem \
  -not_before $from -not_after $to -extfile $T/ext.cnf
# Then the server's key, encrypted:
openssl pkey -in server.key -out server-pass.key -aes-256-cbc -passout pass:xbase-test
```

*(Planned)*: client certificates (a server that asks for them, a client context that gives one), certificates and
keys from memory, session resumption on the client.

## xbws

A web server and an HTTP client over the runtime's asynchronous sockets ([concurrency.md](concurrency.md)): HTTP/1.0
and HTTP/1.1, routes with parameters and constraints, middleware, results, and `HttpClient` (`libs/xbws/`: `util.prg`
the shared helpers and the one place JSON is chosen, `reader.prg` the parsing of heads and bodies, `http1.prg` the
HTTP/1.x connection and its exchanges, `context.prg` the request, the response and the middleware chain, `results.prg`,
`router.prg`, `app.prg` the application, `client.prg`; `samples/webapi` is a small JSON API).

```
PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oApi
   oApp:Use( @Logged() )                                  // middleware: ( oCtx, oNext )
   oApp:Get( "/", {|| "hello" } )                          // a string: text/plain
   oApp:Get( "/users/{id:int}", @GetUser() )               // a hash, an array, an object: JSON
   oApi := oApp:Group( "/api" )
   oApi:Post( "/items", {| oCtx | Results():Created( "/api/items/1", oCtx:Request():Json() ) } )
   oApp:Run( "http://127.0.0.1:8080" )                     // or AWAIT oApp:RunAsync( ... ), or Start() and Stop()
RETURN

STATIC ASYNC FUNCTION GetUser( oCtx )
   LOCAL hUser := AWAIT FindUser( oCtx:Route( "id" ), oCtx:Token() )
RETURN IIF( hUser == NIL, Results():NotFound(), hUser )
```

### The application

`WebApplication():New()` holds the options, the routes and the middleware. Every connection is one `ASYNC` task and
each of its reads and writes an `...Async` call of its stream, so a few hundred connections at once are a few hundred
tasks.

| Method | Does |
|---|---|
| `Options()` | the `WebServerOptions` (below), changed before `Start()` |
| `Services()` | a hash the requests share (a database, settings): `oCtx:Services()` |
| `Use( xMiddleware )` | middleware for every request, in the order added: a block or function reference evaluated with `( oCtx, oNext )`, or an object answering `Invoke( oCtx, oNext )`; it returns what a handler would, `oNext:Invoke( oCtx )` (a task) running the rest of the chain |
| `Map( cMethods, cPattern, xHandler )` | a route (a `RouteEndpoint`) for the methods (`"GET"`, `"PUT,PATCH"`; `"*"` or `""`: any); `Get`, `Post`, `Put`, `Delete`, `Patch` the one method's |
| `Group( cPrefix )` | a `RouteGroup`: routes under the prefix (its `Map`, `Get` ..., `Group`) with middleware of their own (`Use`) that runs after the application's for its routes alone; a group made from a group adds its prefix and middleware after its parent's |
| `UseHttps( bWrap )` | the hook of `https://` URLs ([The stream contract](#the-stream-contract)) |
| `AddProtocol( cName, bServe )` | another protocol of the connections ([Protocols](#protocols)) |
| `OnError( bReport )` | the report of an error no handler took (a 500): `bReport` with `( oError, oCtx )`; by default a line `xbws: ...` on the standard error (also when `bReport` fails itself, with that failure's line before it) |
| `Start( xUrls )` | listens on the URLs (a string or an array; default `http://127.0.0.1:8080`) and accepts in the background; `.F.` when one cannot be listened on (`ErrorText()`: a bad URL, a port in use, `https` without `UseHttps()`) or while a stop runs. The middleware chains are built here: routes and middleware are added before it |
| `RunAsync( xUrls )`, `Run( xUrls )` | `Start()` (unless started), then a task that ends when the server has stopped; `Run()` waits for it |
| `StopAsync( [nTimeout] )`, `Stop( [nTimeout] )` | stops ([Stopping](#stopping)): a task of `.T.` when every connection ended in time or the server was not running, `.F.` when some were aborted or a `Start()` runs on another flow |
| `Addresses()`, `Port()` | `{ { cScheme, cHost, nPort }, ... }` listened on; the first one's port (port 0 in a URL: one the system picks) |
| `IsRunning()`, `Connections()`, `ErrorText()` | whether it runs, the connections open (those whose `UseHttps()` stream is being made too; not those handed to an `Upgrade`), why `Start()` failed |
| `StoppingToken()`, `AbortToken()` | canceled when a stop begins, and when it aborts |
| `HandleAsync( oExchange )` | answers one request of any transport ([Exchanges](#exchanges)) |

A URL is `scheme://host[:port][/]`: the scheme `http` or `https`; the host an IPv4 address, a name, `[ipv6]`, or `*`,
`+`, `0.0.0.0` or nothing for any IPv4 address, `[::]` for any IPv6 one; the port 80 or 443 by default. The host and
the port follow the one rule of an authority the server's `Host` and the client's URLs follow too
(`HttpUtility():ParseAuthority( cAuthority )`: `{ cHost, nPort }`, NIL for none): a name of letters, digits,
`-._~!$&'()*+,;=` and `%XX` escapes, an IPv4 address or a bracketed IPv6 one (RFC 3986's `IPv6address`, checked by its
grammar, `HttpUtility():IsIPv6()`: eight groups of 1 to 4 hexadecimal digits, one `::` for one or more groups of
zeros, the last two groups possibly an IPv4 address of four numbers 0 to 255 without leading zeros, `IsIPv4()`; no
zone, no `IPvFuture`), then `:` and at most 5 digits, 65535 at most (`:` alone: the scheme's port). The host may be
empty there; each caller says whether that is allowed.

`WebServerOptions` (exported variables; times in milliseconds):

| Option | Default | Past it |
|---|---|---|
| `MaxRequestLineSize` | 8192 | 414 |
| `MaxHeaderSize` | 32768 (the head's bytes, the request line included) | 431 |
| `MaxHeaderCount` | 100 | 431 |
| `MaxBodySize` | 30000000 | 413 (a `Content-Length` past it before any byte is read) |
| `HeaderTimeout` | 30000: a head's arrival, and the wait for a connection's first request | 408 (a connection that sent nothing is closed) |
| `KeepAliveTimeout` | 120000: the wait for a kept connection's next request | the connection is closed |
| `BodyTimeout` | 30000: each wait for a body's bytes | 408 |
| `WriteTimeout` | 30000: each send | the connection is closed |
| `MinDataRate` | 240: bytes a second, after the grace (0: no rate) | a body: 408; a response: the connection is closed |
| `MinDataRateGrace` | 5000: the time the rate is not asked for | |
| `MaxConnections` | 10000: the connections open at once | a new one is closed as soon as it is accepted |
| `HandshakeTimeout` | 10000: the making of `UseHttps()`'s stream | the connection is closed |
| `ShutdownTimeout` | 30000: `Stop()`'s default | the connections are aborted |
| `ServerName` | `"xbws"`: the `Server` field (`""`: none) | |
| `Development` | `.F.`: a 500 says `Internal Server Error`; `.T.`: its error's text | |
| `Backlog` | 511: the listen queue | |

The time limits are each read's or write's (`CancellationTokenSource:CancelAfter`), not the handler's: a handler takes
the time it needs, and sees its client go away through `oCtx:Token()`. A client that sends or reads a byte now and
then, each in time, still holds its connection only as long as `MinDataRate` allows: a request body's reads, and a
connection's sends, count the bytes moved and the time spent waiting for them (the time between them, the handler's
own, does not count), and each wait's limit is cut to what keeps the average at the rate once `MinDataRateGrace` of
such time passed (at least 1 ms). A connection over `MaxConnections` (counted at its accept, as `Connections()`) is
closed at once, without a response: the server keeps no queue of its own beyond the listener's `Backlog`.

### Routes

A pattern is `/` and segments: a literal (matched in any letter case) or a parameter in braces that takes the whole
segment: `{name}`, `{name:constraint...}`, `{name?}` (optional), `{name=default}` (optional, with a value), `{*name}`
(a catch-all: the rest of the path, its segments joined with `/`, `""` when nothing is left). The parameters after an
optional one are optional too; a catch-all is the last segment. A trailing `/` of a pattern or a path changes nothing.
A path's segments are decoded one by one (`%2F` stays inside its segment); a wrong escape is 400.

| Constraint | A segment that | Value |
|---|---|---|
| `int`, `long` | is an optional `-` and up to 18 digits | the number |
| `double`, `decimal`, `float` | is an optional `-`, digits, and optionally `.` and digits | the number |
| `bool` | is `true` or `false`, in any letter case | the logical |
| `alpha` | is ASCII letters | the text |
| `guid` | is 8-4-4-4-12 hexadecimal digits | the text |
| `min(n)`, `max(n)`, `range(n,m)` | is a number in the range (an integer, after no constraint that converts) | the number |
| `length(n)`, `length(n,m)`, `minlength(n)`, `maxlength(n)` | has as many bytes | |

At each segment a literal is tried first, then the parameters with constraints, then those without, then the
catch-alls, each kind in the order mapped; a branch that leads to no route for the request's method gives way to the
next. A path some route matches, but not with the request's method, is 405 with `Allow` (`HEAD` beside `GET`); none is
404. `HEAD` runs `GET`'s route when it has none of its own (the body left out, its `Content-Length` kept). The values
are `oCtx:Route( cName, [xDefault] )` and `oCtx:RouteValues()`. A pattern that is wrong, an unknown constraint, a
default its constraints refuse, a handler of another type, or a route mapped twice for a method is the error `HTTP/0`
when it is mapped.

A handler is a block or function reference evaluated with `oCtx` (an `ASYNC` function too), or `{ xTarget, cMethod }`:
the method of an object, or of the object `xTarget` (a block or function reference) makes for each request; this is
how controllers (*planned*: classes whose methods are handlers) plug in. `RouteEndpoint` has `WithName( cName )`,
`Name()`, `WithMetadata( cKey, xValue )` and `Metadata( cKey )` for the program's own use, `Pattern()`, `MethodList()`,
`Handler()`, `ParentGroup()`.

### Handlers and results

`HttpContext`: `Request()`, `Response()`, `Route()`, `RouteValues()`, `Items()` (the request's own hash, shared by its
middleware and handler), `Services()`, `Endpoint()`, `Token()` (canceled when the client goes away or the server
aborts), `Exchange()`, `App()`.

`HttpRequest`: `Method()`, `Version()`, `Scheme()`, `Host()`, `Path()` (decoded), `RawPath()`, `RawTarget()`,
`QueryString()`, `Query( cName, [xDefault] )` (the first value), `QueryValues( cName )`, `QueryAll()` (a hash of arrays;
`+` is a blank; a parameter with a wrong escape is left out), `Header( cName )` (the first value, any letter case; NIL),
`Headers()` (`{ cName, cValue }` in order), `ContentType()`, `ContentLength()`, `Body()` (its bytes),
`Json( [xTarget] )` (the body's value, of xTarget's type when it is given, below; a body that is no JSON, or does
not fit xTarget, is 400; the program's own errors are not, below), `Form()` and
`FormValue( cName, [xDefault] )` (the fields of an `application/x-www-form-urlencoded` body), `Cookies()` and
`Cookie( cName, [xDefault] )`, `RemoteAddress()` (`{ cAddress, nPort }`). The body is read whole before the middleware
runs (`MaxBodySize`).

What a handler returns is the response: `NIL` leaves it as the handler made it through `oCtx:Response()`, a string is
text (`text/plain; charset=utf-8`), an object with `ExecuteAsync( oCtx )` (a result) writes itself, and any other value
(a hash, an array, a number, an object) is JSON. `HttpJson` in `util.prg` is the one place the serializer is chosen
([json.md](json.md)): every value is written as `JsonSerializer` writes it (its classes' declarations and attributes:
`JsonName`, `JsonIgnore`, their `ACCESS` properties, as .NET's web APIs write objects), so that no member a class hides
is ever sent, whatever depth of hashes and arrays the object is at. A value without an object, within the serializer's
`MaxDepth`, is written in one walk by `__JsonEncodePlain()`, which gives the serializer's text as fast as `JsonEncode`;
at the first object it stops and the serializer writes the value. A body is read by `JsonDecode`, or, given a target
(`Json( xTarget )`: an object to fill, a class's name, a type's form such as `"ARRAY OF CLASS Person"`), by
`JsonSerializer:Deserialize()`, which makes the objects its `AS` types name. Only the errors of the client's text are
400: `JsonDecode`'s (text that is no JSON, a number out of range, nesting past the limit) and the data errors of
`Deserialize()` (`EG_DATATYPE`, `EG_LIMIT`: a value of another type than the target's, a `JsonRequired` member missing),
each about the body itself (the error's first argument: a converter's own `JsonDecode()` of other text is not). Any
other failure is the program's (a class that does not exist, a bad attribute, a converter's own error, a `Break()`
value) and goes on as the handler's error: a 500, reported, its text sent only with `Development`.

| `Results():` | Response |
|---|---|
| `Ok( [xBody] )` | 200: a string as text, another value as JSON |
| `Json( xValue, [nStatus] )` | JSON whatever the value (a string as a JSON string) |
| `Text( cText, [cContentType], [nStatus] )`, `Bytes( cData, [cContentType] )` | text; bytes (`application/octet-stream`) |
| `Created( cLocation, [xBody] )`, `Accepted( [xBody] )`, `NoContent()` | 201 with `Location`, 202, 204 |
| `BadRequest`, `Unauthorized`, `Forbidden`, `NotFound`, `Conflict`, `UnprocessableEntity` `( [xBody] )` | 400, 401, 403, 404, 409, 422 |
| `Status( nStatus, [xBody] )` | any status (an error's without a body: its reason as text) |
| `Redirect( cUrl, [lPermanent], [lPreserveMethod] )` | 302 or 301; 307 or 308 with `lPreserveMethod` |
| `File( cPath, [cContentType], [cDownloadName] )` | a file's bytes, its media type by its extension; `Content-Disposition: attachment` with a name; 404 when it is no regular file or does not open |
| `FileIn( cRoot, cRelative, [cContentType], [cDownloadName], [hOptions] )` | `File()` of `cRelative` beneath the folder `cRoot`, never outside it (below); `hOptions`: `"Hidden"` `.T.` serves dot files and hidden or system entries, `"HardLinks"` `.T.` a file of several names |
| `Stream( xSource, [cContentType] )` | a body sent as the strings of an enumerable come (an array, a generator, an asynchronous generator, a `Channel`): chunked to HTTP/1.1 |

`File()` uses its path as it is (a symbolic link followed): a path that comes from the request (a route's catch-all,
a query) goes through `FileIn()`. Both open the file with `FOpenRegular()` ([runtime.md](runtime.md#files)) and check
the handle they opened, so nothing can be swapped in between a check and the opening: a folder, a device, a pipe (not
waited on) or a socket is 404, and so is a path with NUL (which would cut the name the system sees).

What `FileIn()` serves is exactly this: a regular file reached from `cRoot` (a non-empty string; a link in its own path
is followed) through the segments of `cRelative`, between `/` or `\` (empty and `.` ones skipped), each one a name in
the folder before it and none a symbolic link (nor on Windows a junction or a short 8.3 name: the path the system opened
must be the root's followed by those names, and the file itself is no symbolic link or junction, dangling or not), so a
link inside the root is never followed, whether it leads out of it or stays inside. Anything else is 404: a path that
starts with `/` or `\`, a segment that is `..`, holds a control character (NUL too) or one of `:*?"<>|` (a drive, a
Windows stream, a mask), ends with `.` or a blank (which Windows drops, reaching another name), or is a Windows device
name (`CON`, `PRN`, `AUX`, `NUL`, `COM0` to `COM9` and `LPT0` to `LPT9`, with the superscript digits 1 to 3 too,
`CONIN$`, `CONOUT$`, in any letter case and with any extension: `nul.txt`, `COM1 .log`), on every system so that a site
behaves the same wherever it is served. By default, as ASP.NET Core's static files do, a segment that starts with `.`
(`.env`, `.git/config`) is refused, and so is a segment whose entry `Directory()` marks hidden or system (`H`, `S`: on
Windows the file system's attributes, on POSIX systems a name starting with a dot); `"Hidden"` `.T.` serves them. A file
with more than one name (a hard link, which may give another place's file a name inside the root) is 404 too unless
`"HardLinks"` is `.T.`; `File()` serves it. `hOptions` other than a hash or NIL, a key other than those two (spelled so,
as the [tls](#tls) contexts take theirs) or a value that is not logical is the handler's error (`HTTP/0`, a 500
reported). A name is taken as spelled beneath the root (no search apart from letter case: on Windows the file system's
own rules). A download name goes into `Content-Disposition` as RFC 6266 writes it: `filename="..."` with each control
character, byte past 126, `"` and `\` as `_` (for clients that read no other), then `filename*=UTF-8''` and the name's
bytes percent-encoded.

A result's `WithHeader( cName, cValue )` adds a field. `HttpResponse`: the variable `StatusCode`, `SetHeader`,
`AddHeader`, `Header`, `RemoveHeader`, `Headers`, `ContentType( [cType] )`, `SetCookie( cName, cValue, [hOptions] )`
(`Path`, `/` by default, `Domain`, `MaxAge`, `Expires` in Unix seconds, `Secure`, `HttpOnly`, `SameSite`: `Strict`,
`Lax` or `None` in any letter case; a cookie RFC 6265 does not allow is the error `HTTP/0`: a name that is no token,
a value with a blank, `"` (but a pair around it), `,`, `;`, `\`, a control character or a byte past 126, a `Path`
with `;` or a control character, a `Domain` that is no host name, a `MaxAge` or `Expires` that is no integer of 0 to
253402300799, 9999-12-31 23:59:59 UTC, `HttpUtility():IsSeconds()`: the range `HttpDate()` writes, NIL for any other
time),
`DeleteCookie( cName, [hOptions] )`, `Write( cText )` and `Body()` (a body kept, sent with its length),
`Redirect( cUrl, [lPermanent] )`, `Clear()`; for a body sent as it is made `StartAsync()`, `WriteAsync( cData )` (a
task of the bytes, -1 when the client is gone), `CompleteAsync()`, `HasStarted()`. A field whose name is no token or
whose value holds CR, LF or NUL (which would split the response) is the error `HTTP/0` when it is set (a 500, reported);
so is a head the exchange refuses when it is written (a `StatusCode` that is no integer of 100 to 599 or is 1xx but
101, a `Content-Length` that is no length or comes twice). The application's responses carry `Date` and `Server`.
`HttpUtility():Reason( nStatus )` gives the reason phrase of the status line, `""` for a status without one of its
own: 418, which RFC 9110 marks unused, has none and no other handling.

An error a handler or middleware does not take ends the chain: the `HTTP` subsystem's error of a status 400 to 599
(`HttpUtility():Fail( nStatus, cText )`) answers that status with its text; any other is reported (`OnError()`) and
answered 500. The error's response replaces what the response held (the fields middleware set too); when the head went
out already, the connection ends instead.

### HTTP/1.x

The requests of a connection are answered in their order, pipelined ones too: each response is sent before the next
request's handler runs. A response's body is framed by `Content-Length` when its head has one (a result's always does),
else chunked to an HTTP/1.1 client and delimited by the connection's end to an HTTP/1.0 one. A request's body comes by
`Content-Length` (decimal digits alone) or chunked: a chunk's size line is hexadecimal digits from its first byte, then
extensions as RFC 9112 writes them (`;`, a token, optionally `=` and a token or a quoted string; blanks only around `;`
and `=`; no control character, no bare CR or LF); the trailer fields follow the rules of a head's fields,
`MaxHeaderSize` bytes and `MaxHeaderCount` fields at most (each line read within the bytes left of it), and are dropped.
`Transfer-Encoding` with chunked twice, or anywhere but last, is refused (400); a request's coding before its chunked
(`gzip, chunked`), which the server does not undo, is 501 (RFC 9112 6.1). Up to 8 empty lines before a request line are
skipped. The buffer of a connection is read through an offset, compacted when the bytes taken pass those left, so a body
of many tiny chunks costs what it is. `Expect: 100-continue` of a 1.1 request sends `100 Continue` when the body is
first read (not when a `Content-Length` past `MaxBodySize` refuses it first); a 1.0 request's `Expect` is ignored (RFC
9110 10.1.1). An HTTP/1.1 connection stays open unless `Connection: close`; an HTTP/1.0 one only with `Connection:
keep-alive`, which the response repeats. `Host` is required of 1.1 (exactly one) and optional in 1.0; its value is an
authority (`ParseAuthority()`, empty allowed), and so is an absolute URL's (not empty, without user information). The
status line says `HTTP/1.1` to both. A target is a path, an absolute URL (whose authority is `Host()`), or `*` for
`OPTIONS` (no route: after the middleware, 200 without a body). A body written past its head's `Content-Length` is cut
there. After a body not read to its end, a response shorter or longer than its `Content-Length`, a response its handler
left unended (it failed after the head went out: a chunked body then lacks its last chunk), a 101 whose stream nobody
took (`TakeStreamAsync()`), or a failed write, the connection ends. When it ends after a request refused early its
sending side is shut down and the bytes still coming are read and dropped first, 64 KB (`DRAIN_BYTES`) and one second
(`DRAIN_TIME`) at most, so that the client reads the response instead of losing it to a reset. The early refusals are: a
head the reader refuses (400 for the empty lines before it, 414, 431); a head the exchange refuses (400, 417, 431 past
`MaxHeaderCount`, 501, 505); and any response whose head goes out before the request's body was read to its end (413 for
a `Content-Length` past `MaxBodySize`, the 400 or 408 of a body that failed, a handler's that left the body unread). A
head that did not come in time (408) is answered without the drain: nothing more is coming.

| Status | When |
|---|---|
| 400 | a request line or field that is malformed (a method or field name that is no token, a blank or control character in the target, no colon, a folded line, a bare CR or LF, a NUL), no `Host` in 1.1 or two, a `Host` or absolute URL authority that is none, more than 8 empty lines before the request line, a body whose framing contradicts itself (`Transfer-Encoding` with `Content-Length`, differing lengths, a coding that does not end in chunked or has it twice, `Transfer-Encoding` in 1.0, a length that is no number), a malformed chunk or trailer (or trailer fields past `MaxHeaderSize` or `MaxHeaderCount`), a wrong escape in the path |
| 404, 405 | no route; a route without the method (`Allow`) |
| 408 | the head or a body's bytes did not come in time, or slower than `MinDataRate` |
| 413, 414, 431 | `MaxBodySize`; `MaxRequestLineSize`; `MaxHeaderSize` or `MaxHeaderCount` |
| 417 | an `Expect` other than `100-continue` (of a 1.1 request) |
| 500 | an error no handler took; a transport's user that wrote no head ([Exchanges](#exchanges)) |
| 501 | a request's `Transfer-Encoding` with a coding before chunked |
| 505 | a version `HTTP/x.y` other than 1.0 and 1.1 |

The statuses of the protocol (400, 408, 413, 414, 417, 431, 501, 505) are answered without running the middleware, and
but for a request read whole (a wrong escape in its path) with `Connection: close`.

### Stopping

`StopAsync( [nTimeout] )` cancels `StoppingToken()`, closes the listeners, ends the idle connections, and gives the
requests under way (each answered with `Connection: close`) `nTimeout` milliseconds (`ShutdownTimeout`); then it cancels
`AbortToken()` and aborts the others: their streams closed, their handlers' tokens canceled (a handler that ignores its
token runs on, its connection no longer counted). The connections whose `UseHttps()` stream is being made are closed at
once. The task's result is `.T.` when all ended in time. A stopped application may `Start()` again, once the stop ended:
`Start()` while it runs is `.F.` (`the server is stopping`); the stop works on the listeners, tokens and task it took
when it began. The application's state (stopped, starting, running, stopping) changes under its lock alone: `Start()`
and `StopAsync()` each claim it first, so two starts, or a start and a stop on different flows, never mix (a stop while
a start runs elsewhere does nothing: `.F.`). The end of a stop's wait lives under the lock: a stop while another runs
brings it forward to its own `ElapsedMs() + nTimeout` when that is earlier (never later), then waits for the server to
stop and gives the same result; no stop returns before the server stopped.

### The stream contract

The server and the client use only these methods of a connection's stream, so that any object that has them carries
HTTP (a TLS stream, a test's wrapper); `Socket` has them all:

| Method | Gives |
|---|---|
| `ReceiveAsync( [nMax], [oToken] )` | a task of a string: the bytes that came, `""` at the end, NIL on an error |
| `SendAsync( cData, [oToken] )` | a task of the bytes sent, -1 on an error |
| `Receive`, `Send`, `Shutdown`, `Close`, `IsOpen`, `Error`, `SystemError`, `ErrorText`, `LocalAddress`, `RemoteAddress` | as `Socket`'s ([concurrency.md](concurrency.md#sockets)) |
| `NegotiatedProtocol()` | optional: the protocol TLS's ALPN chose (`"h2"`), `""` when none |

`oApp:UseHttps( bWrap )` makes the stream of each connection accepted on an `https://` URL: `bWrap` is evaluated with
`( oSocket, oApp, oToken )` and gives the stream, a task of it (a TLS handshake), or NIL (the connection is closed).
After it the server calls no method that only `Socket` has. The making of the stream counts among `Connections()` and
has `HandshakeTimeout`: past it, or when the server stops, `oToken` is canceled and the socket is closed (which ends a
handshake waiting on it) and the connection with it. `HttpClient`'s `UseHttps( bWrap )` does the same for `https://`
URLs, with `( oSocket, cHost, oToken )` (the name a certificate is checked against; the request's token, canceled
with the caller's or at `Timeout`, when the socket is closed too), so a server that never answers the handshake ends
the request at its `Timeout`.

### HTTPS

xbws does not depend on the [tls](#tls) library: a program that serves or asks for `https://` URLs links both and
wires them through the hooks, one line each, with the contexts' `WrapAsync()` (a `TlsStream` over the socket once its
handshake succeeded, NIL when it failed):

```
#include "tls.ch"
oServerCtx := TlsServerContext():New( "server.pem", "server.key", { "ALPN" => { "http/1.1" } } )
oApp:UseHttps( {| oSocket, oServer, oToken | oServerCtx:WrapAsync( oSocket, oToken ) } )
oApp:Start( "https://127.0.0.1:8443" )

oClientCtx := TlsClientContext():New( { "CAFILE" => "ca.pem", "ALPN" => { "http/1.1" } } )   // without CAFILE:
oClient:UseHttps( {| oSocket, cHost, oToken | oClientCtx:WrapAsync( oSocket, cHost, oToken ) } )   // system trust
? oClient:Get( "https://127.0.0.1:8443/" ):Body()
```

A project names both libraries (`libs = xbws tls`, [projects.md](projects.md)). ALPN decides the protocol of a TLS
connection: the server picks the first of its protocols the client offers; one the application serves through
`AddProtocol()` (`"h2"`) goes to it, `"http/1.1"`, `"http/1.0"` or none is HTTP/1.x. A server's context lists `"h2"`
only together with `oApp:AddProtocol( "h2", ... )`: the TLS context's ALPN list must match `AddProtocol()`, which xbws
cannot check at `Start()` (it does not see the context). A protocol ALPN chose that nothing serves is refused, each such
connection closed, never answered in HTTP/1.x, and the mistake reported once per application and protocol
(`HTTP_EPROTOCOL`). A client whose certificate check fails (a server whose certificate is for another name) gets
`HTTP_ECONNECT` (`no secure stream`). A kept connection over TLS is reused as over a socket: its idle check's canceled
receive fails the `TlsStream`'s `ASYNC` task instead of canceling it, and the client and the server's watch for a client
gone (`Token()`) both take that for a connection that still waits.

### Exchanges

`HandleAsync( oExchange )` answers one request whatever its transport, building the request and the response from
these methods alone. The HTTP/1.x connection makes an `Http1Exchange` per request; another transport (HTTP/2's
streams) makes its own:

| Method | Gives |
|---|---|
| `Version()` | `"HTTP/1.0"`, `"HTTP/1.1"` or `"HTTP/2"` |
| `Method()`, `Scheme()`, `Authority()`, `Path()` | the request's; `Path()` is the target with its query string |
| `Headers()`, `Header( cName )` | `{ cName, cValue }` in arrival order; the first value (any letter case), NIL when missing |
| `ReadAsync( [nMax], [oToken] )` | a task of the body's next bytes, `""` at its end, NIL on an error (optional `ReadFailure()`: its status, 400 or 408; `HandleAsync()` answers a body past `MaxBodySize` 413 itself) |
| `WriteHeadAsync( nStatus, aHeaders, [oToken] )` | a task of `.T.`, `.F.` when it cannot (written already, a status that is no integer of 100 to 599, a field that cannot be written, a `Content-Length` that is no length or comes twice); the transport frames the body by the fields. A 1xx status but 101 is an interim response, sent at once, after which the final head is still to come: 103 (Early Hints) and the others; 100 only while the client waits for it; none to an HTTP/1.0 client |
| `WriteAsync( cData, [oToken] )` | a task of the bytes written, -1 on an error; -1, nothing sent, before the head or after the end |
| `EndAsync( [aTrailers], [oToken] )` | a task: `.T.`, the response is ended; `.F.` before the head or after the end |
| `Token()` | canceled when the client goes away |
| `IsHeadWritten()` | whether the head was written (sent, or queued to go with the body) |
| `RemoteAddress()` | optional: `{ cAddress, nPort }` |

Every transport follows these rules of the contract:

- A user of the exchange (`HandleAsync()`, another protocol's code) that ends without writing a final head gets `500`
  from the transport (`Internal Server Error` as text, with the application's `Date` and `Server`), when nothing but
  interim responses went out; the connection then goes on as the request's framing allows (an HTTP/1.x connection is
  kept, but after a body left unread, which closes it as any response does). A stream taken from the connection
  (`TakeStreamAsync()`) is another protocol's: nothing is written on it, not even that 500.
- `WriteAsync()` and `EndAsync()` before the head are refused (-1, `.F.`) and send nothing: the head always comes
  first.
- An interim response carries none of the fields that frame a message or speak of the connection: `Content-Length`,
  `Transfer-Encoding`, `Connection`, `Keep-Alive` and `Upgrade` are dropped from it (a final head's `Transfer-Encoding`,
  `Keep-Alive` and, but for a 101, `Connection` are the transport's own too).

`Http1Exchange` adds `TakeStreamAsync()`: a task of `{ oStream, cAlreadyRead }`, the connection's stream and the bytes
read past the request (those `Token()`'s watch received too), taken from the connection (what was queued is sent
first), which then ends without closing it.
A handler that answers an `Upgrade` writes the 101 head (`WriteHeadAsync( 101, { { "Upgrade", ... }, { "Connection",
"Upgrade" } } )`) and goes on with the stream in the new protocol: the way a WebSocket (*planned*) takes over.

### Protocols

`oApp:AddProtocol( cName, bServe )` gives connections to another protocol: `bServe` is evaluated with `( oStream,
cAlreadyRead, oApp )` and returns a task, the connection's life (the stream is closed when it ends). `"h2"` takes a TLS
stream whose `NegotiatedProtocol()` is `"h2"` (`cAlreadyRead` is `""`), and a cleartext connection whose first bytes
are HTTP/2's preface `PRI * HTTP/2.0` CRLF CRLF `SM` CRLF CRLF (`cAlreadyRead` holds it and what followed); without
the protocol the preface is 505. An `Upgrade: h2c` field is ignored. A protocol ends its connections' idle waits by
`oApp:StoppingToken()` and answers their requests through `HandleAsync()`.

### HttpClient

```
LOCAL oClient := HttpClient():New(), oResp
oResp := oClient:Get( "http://127.0.0.1:8080/users/7" )            // or AWAIT oClient:GetAsync( cUrl, [oToken] )
? oResp:StatusCode(), oResp:Header( "Content-Type" ), oResp:Json()[ "name" ]
oResp := oClient:Post( cUrl, { "name" => "Ana" } )                  // a hash: JSON; a string: text/plain
oResp := oClient:Send( HttpRequestMessage():New( "PATCH", cUrl, cBody, "text/csv" ):SetHeader( "X-Key", "1" ) )
```

| Member | Does |
|---|---|
| `GetAsync( cUrl, [oToken] )`, `PostAsync( cUrl, xBody, [cContentType], [oToken] )`, `PutAsync`, `DeleteAsync`, `SendAsync( oRequest, [oToken] )` | a task of an `HttpResponseMessage`; `Get`, `Post`, `Put`, `Delete` and `Send` wait for it |
| `Timeout` | 100000: the milliseconds of a request, its redirects included |
| `MaxRedirects` | 10 (0: a redirect is the response) |
| `MaxResponseSize` | 100000000: the bytes of a body |
| `PoolSize` | 16 idle connections kept per scheme, host and port |
| `Version` | `"HTTP/1.1"`; `"HTTP/1.0"`: a connection per request |
| `UserAgent` | `"xbws"` (`""`: none) |
| `SetDefaultHeader( cName, cValue )` | a field of every request (the request's own wins) |
| `UseHttps( bWrap )` | the hook of `https://` URLs ([The stream contract](#the-stream-contract)) |
| `IdleConnections( [cKey] )`, `Close()` | the connections kept (of one `scheme://host:port`); closes them |

A response comes by `Content-Length`, chunked, or up to the connection's end (also with a `Transfer-Encoding` that
does not end in chunked); `Transfer-Encoding` with `Content-Length` is refused; interim responses (1xx) are skipped. A
connection is kept when both sides keep it and the body had a length of its own. A kept one the server ended while it
waited is passed over before the request goes; one that fails before any byte of the response sends the request
again, once, on a new connection when its method is idempotent (`GET`, `HEAD`, `OPTIONS`, `PUT`, `DELETE`, `TRACE`),
and fails otherwise (the server may have done it). An error or a cancellation closes the connection it was on.
Redirects (301, 302, 303, 307 and 308 with a `Location`: a URL, `//host/...`, a path, a relative path or a query) are
followed: 303, and 301 and 302 after a `POST`, ask again with `GET` and no body; 307 and 308 with the same method and
body. A redirect to another origin (scheme, host, port) drops the request's `Authorization`, `Proxy-Authorization` and
`Cookie`, the request's and the `SetDefaultHeader()` ones, on that hop and every later one (back to the first origin
too); one from `https` to `http` is not followed (it is the response). A `Location` is a URL when it starts with a
scheme (a letter, then letters, digits, `+`, `-`, `.`) and `:`, so a path whose query holds `://` stays a path. A
request of another method than those idempotent ones is never sent again, as .NET's `HttpClient` does not.
`HttpResponseMessage`: `StatusCode()`,
`Reason()`, `Version()`,
`IsSuccess()`, `Headers()`, `Header( cName )`, `Cookies()` (the `Set-Cookie` values), `Body()`, `Text()`,
`Json( [xTarget] )` (as a request's, an error instead of 400), `Url()` (the last one, after redirects).

A request that fails raises an error of the subsystem `HTTP`; the caller's token canceled raises `BASE/9028`
(`ThrowIfCancellationRequested()`'s). The codes are `include/http.ch`'s (`HTTP_SUBSYSTEM`, `HTTP_ECONNECT` 1 ...
`HTTP_EREQUEST` 9), installed with the other headers:

| Code | Failure |
|---|---|
| 1 | cannot connect, or no stream from the https hook |
| 2 | `Timeout` passed |
| 3 | a response that is no HTTP/1.x one, a head past 64 KB, a field that is none, a body framed wrongly |
| 4 | more than `MaxRedirects` redirects |
| 5 | the request could not be sent, or the connection ended before the response or its body |
| 6 | `https` without `UseHttps()` |
| 7 | a body past `MaxResponseSize` |
| 8 | not an `http://` or `https://` URL (a blank or a control character in it too), or a redirect to none |
| 9 | a request that cannot be sent: a method that is no token, a field name that is no token, a value with CR, LF or NUL |

Its tests are `libs/xbws/tests/` (the library tests of [testing.md](testing.md)): servers and clients in one program
on loopback, on ports the system picks; `xbws_https` links the tls library too (its `xbws_https.libs`) and is
skipped where OpenSSL cannot be loaded. `libs/xbws/xbws.ch` names what the modules share: the protocol's bytes,
HTTP/2's name and preface (`H2_PROTOCOL`, `H2_PREFACE`, `H2_PREFACE_HEAD`), the limits' defaults and the drain's.
*(Planned)*: controllers, WebSocket (on `TakeStreamAsync()`), HTTP/2 (`libs/xbws/http2*.prg`, through
`AddProtocol( "h2" )` and the exchange), multipart forms, compression, range requests, a cookie jar and proxies for
the client.
