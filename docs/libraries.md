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
