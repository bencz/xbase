# C functions (FFI)

A program calls a C function through its declaration, `EXTERN C FUNCTION`: the C types of its parameters and result,
and where it comes from. The compiler makes a thunk for it (a function of the xBase convention), which converts the
arguments to C values, calls the function with the target's C convention and converts what it gives back. No C code
is compiled for it: `xbc` never runs a C compiler ([projects.md](projects.md)).

```xbase
EXTERN C FUNCTION strlen( s AS CSTRING ) AS SIZE_T
EXTERN C FUNCTION crc32( nCrc AS ULONG, pBuf AS POINTER, nLen AS UINT ) AS ULONG LIBRARY "libz.so.1"
EXTERN C FUNCTION MessageBox( hWnd AS POINTER, cText AS WSTRING, cTitle AS WSTRING, nType AS UINT ) AS INT ;
   LIBRARY "user32.dll" NAME "MessageBoxW" STDCALL
EXTERN C FUNCTION sqlite3_open( cFile AS CSTRING, @pDb AS POINTER OWNED BY sqlite3_close ) AS INT ;
   LIBRARY "libsqlite3.so.0" BLOCKING
EXTERN C FUNCTION sqlite3_close( pDb AS POINTER ) AS INT LIBRARY "libsqlite3.so.0"
```

Structures, unions and pointers to them, and callbacks (C calling xBase functions) are planned
([roadmap.md](roadmap.md)); so are variadic C functions (`printf`). A variadic function declared with fixed parameters
is called wrongly on some targets (x86-64 tells such a function how many vector registers it gets, Apple's AArch64
passes the variadic arguments on the stack): never declare one.

## Declarations

`EXTERN C FUNCTION name( [@]param AS type [OWNED BY name], ... ) [AS type] [attributes]` at file level, as
`EXTERN FUNCTION` ([compiler.md](compiler.md#calls)). Every parameter has a C type; a function without `AS type` returns
nothing (`VOID`: the call gives NIL). A call may leave any argument out (NIL), never give more than the parameters
(checked when compiled, as `CHECKED`). An `@` parameter is one of the first 31 (the references a call passes are a mask
of 31 positions). The result's type is what the compiler's type inference counts, with the range of an integer of a
fixed width (`INT8`: -128 to 127). Attributes:

| Attribute | Meaning |
|---|---|
| `LIBRARY "file"` | the function is in that shared library, loaded at the first call of the function; without it the linker resolves the symbol (the C library, a library given with `-l`) |
| `NAME "symbol"` | the C symbol, when it differs from the name the program calls (the `A`/`W` variants of the Windows API, a name the runtime has already: `GetEnv`); without it the name as written in the declaration. With `LIBRARY`, a `STDCALL` function of 32-bit x86 Windows is also looked for under the decorated names a DLL may export it by, `name@N` (MinGW) and `_name@N` (MSVC), `N` the bytes of its arguments |
| `CDECL`, `STDCALL` | the calling convention: `STDCALL` is the Windows API's on 32-bit x86 Windows and the C convention everywhere else; `CDECL`, the default, is the target's C convention |
| `BLOCKING` | the call may wait (a database, the network): other threads, and the collector, go on while it runs (`xb_ffi_blocking`, which runs it as `xb_blocking_run`); so do the calls of an owner declared `BLOCKING` that release owned pointers |
| `OWNED BY name` | after `AS POINTER` (the result's) or after an `@` `POINTER` parameter: the C function that frees the pointer; see [Owned pointers](#owned-pointers) |

The name is a function of the module like any other: a module that defines a function of the same name, or a second
declaration of the name that differs, is an error, and so is a name the runtime declares (`GetEnv`: give the C function
another name and `NAME "getenv"`). The library's file differs from one system to another: the predefined names
(`__PLATFORM__WINDOWS`, ..., [preprocessor.md](preprocessor.md#predefined-names)) choose it. A file name without a
folder is looked for where the system looks (`dlopen`, `LoadLibraryW`).

## Types

| Type | C type | From xBase | To xBase |
|---|---|---|---|
| `INT8`, `INT16`, `INT32`, `INT64`, `UINT8`, `UINT16`, `UINT32` | the fixed-width integers | a number | an integer |
| `UINT64` | `uint64_t` | a number | an unsigned integer |
| `SHORT`, `USHORT`, `INT`, `UINT`, `LONG`, `LONGLONG` | C's | a number | an integer |
| `ULONG`, `ULONGLONG` | C's | a number | an unsigned integer |
| `SSIZE_T`, `INTPTR` | the pointer-sized signed integers | a number | an integer |
| `SIZE_T`, `UINTPTR` | the pointer-sized unsigned integers | a number | an unsigned integer |
| `FLOAT`, `DOUBLE` | `float`, `double` | a number | a number (`SET DECIMALS` decimals) |
| `BOOL` | `int` | a logical | a logical (any value but 0 is `.T.`) |
| `CSTRING` | `const char *` | a string, its bytes followed by a NUL | a new string of the bytes up to the NUL |
| `WSTRING` | `const uint16_t *` (`wchar_t` on Windows) | a string as UTF-16 | a new string of the UTF-16 up to the 0 |
| `BUFFER` | `char *` | a copy of a string's bytes, followed by a NUL, C may write into | (a parameter only) |
| `POINTER` | `void *` | a pointer, an owned pointer | a pointer |

- The widths are the target's C ABI's: `INT` is 32 bits, `LONG` 32 bits on Windows and on 32-bit targets and 64 bits
  elsewhere, `SIZE_T` and the `INTPTR` types the pointer's width (`CodeGen::cType`).
- NIL is 0, 0.0, `.F.` or NULL, for every type: an argument left out is NIL.
- A number goes to an integer type toward zero, as C converts a `double`, and keeps the type's low bits, as C does
  (300 as a `UINT8` is 44, -1 as a `UINT32` is 4294967295); one that a 64-bit integer cannot hold (from -2^63, up to
  2^64 - 1 for an unsigned type) is the argument error; an unsigned integer goes as its bits.
- `UINT64`, `ULONGLONG`, `ULONG`, `SIZE_T` and `UINTPTR` give an unsigned integer
  ([runtime.md](runtime.md#unsigned-integers)) on every target, whatever their width there (`ULONG` and `SIZE_T` are
  32 bits on some): a program behaves alike on each, and arithmetic on them is C's (`strlen( s ) - 10` wraps when the
  string is shorter); declare `INT64` or `SSIZE_T` for a signed one (`cGivesUnsigned`, `common/CTypes.h`). The narrower
  unsigned types give integers.
- A string goes to `CSTRING` as its own bytes, which C must not change, and to `BUFFER` and `WSTRING` as a copy; a
  `CSTRING` copy is made too for a `BLOCKING` call, for an `@` parameter and for a string that is a view, whose bytes
  have no NUL after them. A NUL inside a string ends it for C. A `POINTER` goes to the three of them as it is (memory C
  gave). `WSTRING` converts from and to the program's codepage (`SET CODEPAGE`); a character the codepage has not
  becomes `?`, a lone surrogate U+FFFD.
- A NULL result is NIL for `CSTRING`, `WSTRING` and `POINTER`.
- A value of another type is the argument error `BASE/9054` ([Errors](#errors)).

## `@` parameters

`@name` before a parameter: C receives the address of a cell that holds the argument's value converted (`int *` for an
`@` `INT`, `void **` for an `@` `POINTER`, `const char **` for an `@` `CSTRING`), and after the call the variable the
argument designates (`@x`, `@a[ 2 ]`) gets what C left there, converted back. An argument written without `@` passes its
value the same way, and nothing comes back. `@` before a `BUFFER` adds no indirection: C receives the buffer, and the
variable gets the string's length of bytes back (C may write a NUL among them).

## Pointers

A `POINTER` value is an address C gave (`XB_T_POINTER`, [runtime.md](runtime.md#values)): `ValType()` and `Type()` give
`P`, `ClassName()` gives `POINTER`, `?` shows it in hexadecimal (`0x1234`), `==`, `=`, `<` and the other comparisons
compare the addresses, and `Empty()` is `.F.`. NULL is NIL, never a pointer value. The collector neither follows nor
frees a pointer: it is the program's to free, through the C function that does it.

### Owned pointers

A `POINTER` with `OWNED BY name` is an owned pointer: an object of the runtime's class `OWNEDPOINTER` (`ValType()` `O`)
that holds the address, the owner (`name`, declared `EXTERN C FUNCTION` with one `POINTER` parameter) and a function the
compiler makes that calls it (`xb.ffi.release.NAME`). The owner runs once on the address, whichever comes first:

- `oPointer:Release()`;
- the program calls the owner itself with it (`sqlite3_close( pDb )`): the call takes the address, and nothing else
  frees it;
- the collector finds the object unreachable (its destructor, `rtl/ffi.c`).

An owned pointer goes to a `POINTER` parameter as its address; once released, it is the error `BASE/9057` `Owned pointer
released` instead of a dangling address. A NULL result gives NIL, no object. The owner's address is found before the
call (`LIBRARY`): an owner that is missing fails the call before the resource is made.

An `@` `POINTER` with `OWNED BY` is what C gives: the variable's value goes in (an owned pointer as its address), and
what C leaves becomes a new owned pointer, unless it is the address of the owned pointer the variable holds, which
then stays (one owner for one address: `xb_ffi_out_owned`). An owned pointer the variable held before, given another
address, keeps its own: C that frees the address it receives (as `realloc` does) is no `OWNED BY` parameter.

## Libraries

`LIBRARY "file"`: the thunk keeps the function's address in a slot of the module (`xb.ffi.slot.<file>.<symbol>`). The
first call asks the runtime (`xb_ffi_symbol`), which loads the library (`xb_platform_library_open`: `dlopen` with
`RTLD_NOW | RTLD_LOCAL`, `LoadLibraryW`) and finds the symbol; a library is never unloaded. A library that cannot be
loaded, or a symbol that is not in it, is an error of the call ([Errors](#errors)), never a program that fails to start;
the next call tries again.

## Errors

An error of a call is raised before the call is made, which then is not: in the C function's frame (`ProcName( 1 )` in
the error block gives its name), with the call's arguments (`Args`: their values, an `@` argument's too) and its name
as the operation. The error block may give the call's result instead (`canSubstitute`). The codes are xbase's own
(`XB_CODE_FFI_*`, `types/types.h`):

| Error | Code | Description |
|---|---|---|
| an argument of a type its parameter does not take | `BASE/1` (`EG_ARG`) 9054 | `Argument error` |
| a library that cannot be loaded | `BASE/21` (`EG_OPEN`) 9055 | `Cannot load <file>: <the system's reason>`; `filename` the file |
| a function not in the library | `BASE/12` (`EG_NOFUNC`) 9056 | `No function <symbol> in <file>`; `filename` the file |
| an owned pointer released | `BASE/1` (`EG_ARG`) 9057 | `Owned pointer released` |

## Calls

Each module that calls a C function makes its thunk (`xb.ffi.NAME`, internal, `codegen/Ffi.cpp`), with the xBase
convention, so a function reference (`@strlen()`) and `Eval()` reach it too. The thunk:

1. finds the address (above) and the owners';
2. converts each argument (`xb_ffi_int`, `xb_ffi_double`, `xb_ffi_bool`, `xb_ffi_pointer`, `xb_ffi_cstring`,
   `xb_ffi_buffer`, `xb_ffi_wstring`, `rtl/ffi.c`): an argument error ends the call there. No conversion allocates
   collected memory, so no collection moves a string whose bytes an earlier argument gave; the copies are `malloc`'d,
   freed after the call;
3. calls the function with the target's convention: the integers narrower than 64 bits extended as the caller must
   (`signext` and `zeroext`, for 32 bits where the target asks it: PowerPC 64, RISC-V, ...), `STDCALL` on 32-bit x86
   Windows; with `BLOCKING` from a function of its own that `xb_ffi_blocking` runs, with the address, arguments and
   result in a frame on the thunk's stack;
4. stores what C left in the `@` parameters into their variables (`xb_ffi_out`, `xb_ffi_out_buffer`,
   `xb_ffi_out_owned`), then the result (`xb_ffi_give_*`).

A C function is not in the program's symbol table: a macro (`&( "strlen()" )`) or `Do( "STRLEN" )` does not find it.

The declaration's signature (`CSignature`, `common/CTypes.h`) goes with each call in xIR (`Callee::c`) and into a
library's module file with its functions' bodies ([projects.md](projects.md#bodies)): a program that runs a library's
function in place makes the thunks of the C functions it calls.

## Where it is

| Part | Code |
|---|---|
| The C types, signatures and owners | `compiler/src/common/CTypes.h` |
| The declaration | `Parser::parseExternC` (`parser/Parser.cpp`); `ExternDecl::c` (`parser/AST.h`) |
| The owners found, the checks | `CallResolver::resolveOwners`, `CallResolver::run` (`sema/Calls.cpp`) |
| The call in xIR, in module files | `Callee::c` (`xir/IR.h`), `writeCallee`/`readCallee` (`xir/Serialize.cpp`) |
| The thunks | `codegen/Ffi.cpp` |
| The conversions, the owned pointers, the errors | `runtime/src/rtl/ffi.c`, declared in `xbrt.h` |
| Loading a library, finding a symbol | `xb_platform_library_open`, `xb_platform_library_symbol` (`platform/<platform>/platform.c`) |
| Tests | `tests/ffi` ([testing.md](testing.md)) |
