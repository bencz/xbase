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

C's structures and unions are declared with `STRUCTURE` and `UNION` ([Structures](#structures)), and pass by pointer or
by value. `samples/platformer` is a whole program on a C library this way: a game on SDL3, its opaque handles owned by
their destroy functions, its rectangles and events structures, its keyboard state a typed pointer
([projects.md](projects.md)). C calls xBase code back through `EXTERN C CALLBACK` ([Callbacks](#callbacks)). Variadic C
functions (`printf`) are planned ([roadmap.md](roadmap.md)). A variadic function declared with fixed parameters is
called wrongly on some targets (x86-64 tells such a function how many vector registers it gets, Apple's AArch64 passes
the variadic arguments on the stack): never declare one.

## Declarations

`EXTERN C FUNCTION name( [@]param AS type [OWNED BY name], ... ) [AS type] [attributes]` at file level, as
`EXTERN FUNCTION` ([compiler.md](compiler.md#calls)). Every parameter has a C type; a function without `AS type` returns
nothing (`VOID`: the call gives NIL). A call may leave any argument out (NIL), never give more than the parameters
(checked when compiled, as `CHECKED`). An `@` parameter is one of the first 31 (the references a call passes are a mask
of 31 positions). The result's type is what the compiler's type inference counts, with the range of an integer of a
fixed width (`INT8`: -128 to 127). Attributes:

| Attribute | Meaning |
|---|---|
| `LIBRARY "file", ...` | the function is in that shared library, loaded at the first call of the function; several files are tried in order, the first that loads being the one (`"libssl.3.dylib", "/opt/homebrew/lib/libssl.3.dylib"`: where the systems or their package managers put a library); without it the linker resolves the symbol (the C library, a library given with `-l`) |
| `NAME "symbol"` | the C symbol, when it differs from the name the program calls (the `A`/`W` variants of the Windows API, a name the runtime has already: `GetEnv`); without it the name as written in the declaration. With `LIBRARY`, a `STDCALL` function of 32-bit x86 Windows is also looked for under the decorated names a DLL may export it by, `name@N` (MinGW) and `_name@N` (MSVC), `N` the bytes of its arguments |
| `CDECL`, `STDCALL` | the calling convention: `STDCALL` is the Windows API's on 32-bit x86 Windows and the C convention everywhere else; `CDECL`, the default, is the target's C convention |
| `BLOCKING` | the call may wait (a database, the network): other threads, and the collector, go on while it runs (`xb_ffi_blocking`, which runs it as `xb_blocking_run`); so do the calls of an owner declared `BLOCKING` that release owned pointers |
| `OWNED BY name` | after a pointer result (`AS POINTER`, `AS POINTER TO` a type) or after an `@` pointer parameter: the C function that frees the pointer; see [Owned pointers](#owned-pointers) |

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
| `BOOL` | `int` (Windows' `BOOL`) | a logical | a logical (any value but 0 is `.T.`) |
| `BOOLEAN` | `bool` (1 byte) | a logical | a logical |
| `CSTRING` | `const char *` | a string, its bytes followed by a NUL | a new string of the bytes up to the NUL |
| `WSTRING` | `const uint16_t *` (`wchar_t` on Windows) | a string as UTF-16 | a new string of the UTF-16 up to the 0 |
| `BUFFER` | `char *` | a copy of a string's bytes, followed by a NUL, C may write into | (a parameter only) |
| `POINTER` | `void *` | a pointer, an owned pointer, a structure's or C array's object (its memory) | a pointer |
| `POINTER TO` type | a pointer to it | as `POINTER` (a structure of another name, an array of another type: the argument error) | an object of what it points at ([Structures](#structures)), NIL for NULL |
| a `STRUCTURE`'s or `UNION`'s name | the structure by value | its object (NIL: zeros) | a new object of it, a copy ([Structures by value](#structures-by-value)) |

- The widths are the target's C ABI's: `INT` is 32 bits, `LONG` 32 bits on Windows (not Cygwin), UEFI and 32-bit
  targets and 64 bits elsewhere, `SIZE_T` and the `INTPTR` types the pointer's width (`CodeGen::cType`).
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

## Structures

```xbase
STRUCTURE SDL_FRect
   x AS FLOAT
   y AS FLOAT
   w AS FLOAT
   h AS FLOAT
ENDSTRUCTURE

STRUCTURE Shape
   kind   AS UINT8
   pts    AS SDL_FRect[3]        // an array of 3 (`[2][3]`: 2 arrays of 3)
   next   AS POINTER TO Shape
   UNION u                       // a nested type of its own, SHAPE.U, a field of Shape
      n AS INT64
      d AS DOUBLE
   ENDUNION
ENDSTRUCTURE

OPAQUE STRUCTURE SDL_Window     // no fields, no size: what a POINTER TO points at

oShape := Shape():New( 1 )       // its memory, zeroed; the fields given set in order
oShape:pts[ 2 ]:w := 32          // [] is xBase's: the second element, C's pts[1]
oShape:u:d := 1.5
? oShape:SizeOf(), oShape:OffsetOf( "u.d" )
```

- `STRUCTURE name` / `UNION name`, a field a line (`name AS type`, a C type of [Types](#types) or another structure's
  name, `[n]` after it for an array), `ENDSTRUCTURE` / `ENDUNION` (or `END STRUCTURE`, `END UNION`), at file level; a
  nested `STRUCTURE field` / `UNION field` is a field of a type of its own, named OUTER.FIELD. `OPAQUE STRUCTURE name`
  declares one whose layout the program does not know: only a pointer to it. Errors of the compilation: a structure or
  union of no fields, two fields of one name, a name a C type has (`INT`, `POINTER`), a structure that holds an OPAQUE
  one or itself by value (a `POINTER TO` it may), one larger than the target's largest object (C's `PTRDIFF_MAX`); a
  name declared twice is one declaration (the same text again), else an error (an OPAQUE one and the full one are the
  same). Sema checks them (`checkCRecords`, `common/CTypes.cpp`; the code generator the size, `CodeGen::cTooLarge`),
  and the reader of a library's module file checks the structures its signatures carry by the same rules.
- The compiler lays each out as the target's C compiler does, from its `DataLayout` (sizes, alignments, offsets; a
  union's size its largest field's rounded up to the largest alignment: `codegen/CLayout.cpp`), and describes it to the
  runtime (`xb_ctype`, `xb_cfield` in `xbrt.h`); each module registers the structures it lays out when it starts,
  before the program runs (`xb_cstruct_register`), which makes the runtime's class of each name (`rtl/cstruct.c`): one
  class for the program however many modules declare the type, each declaration checked to describe the same one (a
  use of one that differs is `BASE/9060`), an OPAQUE one's class given the fields of the full one wherever that is.
  The class keeps the name each field's operation shows in its errors (`RECORD:FIELD`), made with it, not at each
  access: a loop that reads and writes a structure's fields took 71% fewer cycles than with the name formatted at each
  one.
- `NAME()` of a STRUCTURE or UNION (not a nested one) makes an object of it, of that class, with its memory: C's
  (calloc'd, zeroed, never moved by the collector), which an owned pointer keeps and frees once nothing reaches it;
  `:New( ... )` sets the fields in order (more values than fields is the argument error).
- A field is a message: `o:x` reads it, `o:x := v` assigns it, converted as an argument or a result of its C type is
  ([Types](#types)); a value of a type it takes not is `BASE/9054`, and nothing is written of a value that fails
  (`:New()` checks every value before it writes any, an array every element). A field is answered before a method: a
  C field named `address` or `new` hides that method. C's names with a leading `_` are fields too: a message `_X`
  assigns field X when there is one, else reads field `_X` (`__X` assigns it). A nested structure's field gives an
  object of its type that is part of the same memory, which keeps it alive; an array field an array's object (below);
  a `POINTER TO` field an object of what it points at, or NIL.
- A pointer field takes no string (its bytes would not outlive it: a POINTER C made does). It takes a structure's or
  array's object, or an owned pointer, whose memory the structure's memory then keeps alive while it lives (what each
  pointer stored in it points at, by its offset: the owned pointer's `HOLDS`, `xb_ffi_owned_hold`; a copy of the
  bytes, `:Copy()` or an assignment of a nested structure or array, keeps it too); the field read back gives an
  object kept by the same (`xb_ffi_owned_held`). Memory C keeps (a `POINTER TO` result without `OWNED BY`) keeps
  nothing alive: an object stored there is `BASE/9054`, and `o:Address()`, a POINTER, stores its address with the
  program keeping the object. An `OWNED BY` owner that frees a structure must not read memory of the program's its
  pointers point at: what a structure keeps alive and the structure itself may be finalized in the same collection,
  in no set order.
- An object's methods: `:New( ... )`, `:SizeOf()` (C's sizeof), `:OffsetOf( cPath )` (C's offsetof of a field, a
  nested one by its path, `"_sifields._kill.si_uid"`, in any case), `:Address()` (a POINTER), `:Copy()` (a new object,
  a copy of its memory), `:AsArray( n )` (the n structures from its address on, an array). ValType() is `O`,
  ClassName() the structure's name.
- A C array (an array field, the elements a typed pointer points at) is an object of the runtime's class `CARRAY`:
  `[]` reads and assigns an element **from 1, as an xBase array**, within its length (else `BASE/1132`, `1133`);
  `:AtC( n )` and `:PutC( n, x )` take C's index, from 0, for an index C gives (a scancode); `Len()`, `FOR EACH`
  (`:GetEnumerator()`), `:ToArray()` (an xBase array of the values), `:ToString()` (an array of 8-bit integers: its
  bytes up to the first 0), `:Address()`. A pointer's elements have no count: `[]`, `Len()`, `FOR EACH`, `:ToArray()`
  and `:ToString()` are `BASE/9061` until `:AsArray( n )` tells it (`:AtC()` and `:PutC()` take any index, C's way).
  `:AsArray( n )` of memory `NAME()` made stays within it (else the argument error), and so does every index of an
  array there (`:AtC()` too, else `BASE/1132`); of C's memory, whose size the program does not know, they take any.
  An owned pointer of memory `NAME()` made goes to a `POINTER TO` (or by value) only of a type that fits in it.
- A structure's or array's object goes to a `POINTER TO` parameter of its type (or to a `POINTER`) as its memory's
  address. A `POINTER TO` result is an object of what it points at, whose memory is C's: the program must not use it
  once C frees it; with `OWNED BY`, an owned pointer keeps it (freed when the object is unreachable, at the owner
  called with the object, and every use of an object whose memory was so released, a field, an element, `:Address()`,
  a copy, is `BASE/9057`). An OPAQUE structure's object only points at C's memory (`NAME()` of one is no function).
- After a call, an `@` pointer parameter (`POINTER`, `POINTER TO`) whose variable held a structure's or array's object
  keeps that object when C left its address; an address inside memory an owned pointer has already (the variable's:
  C gave it back, or moved to a part of it; or one that memory keeps alive: the next node of a list) becomes an
  object, or a POINTER when the structure would reach past that memory, kept by that owned pointer, never one of a
  second owner (`OWNED BY` makes a new owned pointer for any other address: `xb_ffi_out_pointer`).
- A program that releases memory (`:Release()`, the owner called) while another thread uses an object of it races as
  C does: the check that the memory is there (`BASE/9057`) and its use are not one step.

### Structures by value

A parameter or a result of a structure's type passes the structure itself, as the target's C convention does
(`codegen/CAbi.cpp`, decided from the declaration: a union's every member counts):

| Target | Argument | Result |
|---|---|---|
| x86-64 System V (Linux, macOS, the BSDs) | up to 16 bytes in parts of 8 bytes: an integer of the bytes when one holds an integer or a pointer, else a `double`, a `float` or two; whole on the stack (`byval`) when larger, or when the registers left do not hold the parts | the parts, or through a pointer the caller gives (`sret`) |
| x86-64 Windows, UEFI | of 1, 2, 4 or 8 bytes an integer of them; else a pointer to a copy | the same integer, or `sret` |
| x86 32-bit | whole on the stack (`byval`) | `sret`; on Windows, macOS, FreeBSD, OpenBSD and DragonFly, of 1, 2, 4 or 8 bytes and so each field and element all the way down, in registers: a FLOAT or DOUBLE alone in ST0 (not MSVC's), else in EAX (and EDX) |
| AArch64 (Linux, Apple, Windows) | of 1 to 4 FLOATs or DOUBLEs alone (a homogeneous aggregate) in floating-point registers (each in a stack slot of 8 bytes past them, but on Apple's and Windows); else up to 16 bytes in one or two 64-bit words; else a pointer to a copy | likewise (up to 8 bytes an integer of its size, a 64-bit word on big-endian), else `sret` |
| PowerPC 64 ELFv1 (big-endian Linux) | a FLOAT or DOUBLE alone in a floating-point register; else up to 64 bytes in 64-bit words (smaller: one integer of its size); else whole (`byval`) | `sret` |
| PowerPC 64 ELFv2 (little-endian, big-endian FreeBSD, OpenBSD, musl) | a FLOAT or DOUBLE alone as ELFv1; up to 8 FLOATs or DOUBLEs alone in floating-point registers; else as ELFv1 | likewise, else up to 16 bytes in registers, else `sret` |

Each is what clang gives the same C declarations (`codegen.ffi_byvalue_*` checks it target by target). On any other
target (AIX's PowerPC among them) a structure by value is an error of the compilation: pass a `POINTER TO` it. The
argument is a copy of the object's memory (NIL: zeros; a POINTER: the bytes it points at); a result a new object whose
memory is a copy of what C returned (`xb_cstruct_copy`). `@` before a structure by value is an error: C changes its own
copy; a `POINTER TO` is what C changes.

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
that holds the address, the owner (`name`, declared `EXTERN C FUNCTION` with one pointer parameter, `POINTER` or
`POINTER TO` a type, not `@`) and a function the compiler makes that calls it (`xb.ffi.release.NAME`). The owner runs
once on the address, whichever comes first:

- `oPointer:Release()`;
- the program calls the owner itself with it (`sqlite3_close( pDb )`): the call takes the address, and nothing else
  frees it;
- the collector finds the object unreachable (its destructor, `rtl/ffi.c`).

An owned pointer goes to a `POINTER` parameter as its address; once released, it is the error `BASE/9057` `Owned pointer
released` instead of a dangling address. A NULL result gives NIL, no object. The owner's address is found before the
call (`LIBRARY`): an owner that is missing fails the call before the resource is made.

An `@` `POINTER` with `OWNED BY` is what C gives: the variable's value goes in (an owned pointer as its address), and
what C leaves becomes a new owned pointer, unless it is the address of the owned pointer the variable holds, which
then stays (one owner for one address: `xb_ffi_out_pointer`, [Structures](#structures) for addresses inside memory
an owned pointer has). An owned pointer the variable held before, given another address, keeps its own: C that frees
the address it receives (as `realloc` does) is no `OWNED BY` parameter.

## Libraries

`LIBRARY "file", ...`: the thunk keeps the function's address in a slot of the module (`xb.ffi.slot.` and each file,
then the symbol, each written as its length, `:` and its bytes, so that only declarations of the same files and symbol
share one). The first call asks the runtime (`xb_ffi_symbol`), which loads the library (`xb_platform_library_open`:
`dlopen` with `RTLD_NOW | RTLD_LOCAL`, `LoadLibraryW`), the files in order until one loads, and finds the symbol in
that one only: the first file that loads is the function's library, and one without the symbol is the error, the next
files not tried (two declarations of one list then never take functions from two installations). A library is never
unloaded. A library none of whose files loads, or a symbol that is not in the one that loaded, is an error of the call
([Errors](#errors)), never a program that fails to start; the next call tries again.

A file with a folder is loaded from there; a name alone is looked for as the system looks for libraries:

- Linux: the program's run path, `LD_LIBRARY_PATH`, the system's library folders (`ld.so`'s cache, `/lib`,
  `/usr/lib`), as `dlopen` documents; never the current folder. Other POSIX systems: their dynamic linker's search.
- macOS: `DYLD_LIBRARY_PATH`, the program's run paths, then the current folder (for a process that is not restricted),
  then the fallback folders, as `dlopen` documents: a library that must not come from the current folder is named by
  its path (`@executable_path/...` is the program's folder).
- Windows: the program's folder, the system folders (`System32`, `System`, the Windows folder), then `PATH`, never the
  current folder: the runtime removes it from the search at its start (`SetDllDirectoryW( L"" )`, which programs the
  process starts inherit). A name without an extension gets `.dll`. A system DLL that is one of Windows' known DLLs
  (`crypt32.dll`, `kernel32.dll`, `ws2_32.dll`, ...) is mapped from `System32` whatever the order; the runtime's own
  system libraries (the spooler's `winspool.drv`) are loaded from `System32` alone (`LOAD_LIBRARY_SEARCH_SYSTEM32`).

## Errors

An error of a call is raised before the call is made, which then is not (but a result's: `BASE/9060` of a structure
that comes back, after it): in the C function's frame (`ProcName( 1 )` in
the error block gives its name), with the call's arguments (`Args`: their values, an `@` argument's too) and its name
as the operation. The error block may give the call's result instead (`canSubstitute`). The codes are xbase's own
(`XB_CODE_FFI_*`, `XB_CODE_CSTRUCT_*`, `XB_CODE_CALLBACK_SLOTS`, `types/types.h`):

| Error | Code | Description |
|---|---|---|
| an argument of a type its parameter does not take | `BASE/1` (`EG_ARG`) 9054 | `Argument error`, or what was wrong: `More values than fields`, `No such field`, `More elements than an array holds`, `Memory C keeps keeps no object alive: store oValue:Address()` |
| a library that cannot be loaded | `BASE/21` (`EG_OPEN`) 9055 | `Cannot load <file>: <the system's reason>`, each file so (`; ` between them); `filename` the first file |
| a function not in the library | `BASE/12` (`EG_NOFUNC`) 9056 | `No function <symbol> in <file>`, the file that loaded; `filename` that file |
| an owned pointer released, or the memory it kept used | `BASE/1` (`EG_ARG`) 9057 | `Owned pointer released` |
| a STRUCTURE, UNION or CALLBACK another module declares otherwise | `BASE/1` (`EG_ARG`) 9060 | `<STRUCTURE, UNION or CALLBACK> <name> declared otherwise elsewhere` |
| a pointer's elements of no count indexed, counted or enumerated | `BASE/1` (`EG_ARG`) 9061 | `Pointer of no count: AsArray( n ) first` |
| a CALLBACK whose slots are all taken | `BASE/1` (`EG_ARG`) 9062 | `No slot of CALLBACK <name> left (<n>: SLOTS n declares more)` |
| a callback object released passed | `BASE/1` (`EG_ARG`) 9057 | `Callback released` |
| a callback object never given a target passed | `BASE/1` (`EG_ARG`) 9057 | `Callback of no target: New() it` |

## Callbacks

```xbase
EXTERN C CALLBACK SDL_EventFilter( pData AS POINTER, pEvent AS POINTER TO SDL_Event ) AS BOOLEAN
EXTERN C FUNCTION SDL_AddEventWatch( bFilter AS SDL_EventFilter, pData AS POINTER ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION qsort( p AS POINTER, n AS SIZE_T, nSize AS SIZE_T, bCompare AS Compare )
EXTERN C CALLBACK Compare( a AS POINTER TO INT32, b AS POINTER TO INT32 ) AS INT

qsort( aInts:Address(), 5, 4, {| a, b | a:AtC( 0 ) - b:AtC( 0 ) } )   // a codeblock for the call
oWatch := SDL_EventFilter():New( {| p, e | OnEvent( e ) } )           // kept: C calls it later
SDL_AddEventWatch( oWatch, NIL )
```

- `EXTERN C CALLBACK name( param AS ctype, ... ) [AS ctype] [CDECL | STDCALL] [SLOTS n]` at file level declares the type
  of a C function C calls back: its parameters' and result's C types ([Types](#types), a `POINTER TO` a structure, a
  pointer; no structure by value, no `BUFFER` and no `@` parameter, no string result: what C gives a callback it
  takes as a pointer, and no memory would hold a string's bytes once the callback returned), its convention (`STDCALL`
  as for functions: the Windows API's `WNDPROC`) and how many of it may be live at once (`SLOTS`, 32 by default, from 1
  up to 4096). Its name is a C type then, for a parameter of a C function, a structure's field, an element of a C
  array, a `POINTER TO` or another callback's parameter: a pointer to a C function of that type (its descriptor's
  `size` a pointer's, its `slots` apart); `@` before a C function's parameter of a callback's type is an error of the
  compilation (C gets a function's address and gives none back that way). Two modules that declare one name otherwise
  share no class: the one registered second raises `BASE/9060` at a use of it, as for a structure.
- The compiler makes, for each declaration a module uses, that many trampolines: C functions of the callback's type and
  convention (`codegen/CCallback.cpp`, internal to the module: a few instructions each; no code made while the program
  runs), each bound to one slot of the callback's class in the runtime (`rtl/callback.c`, the first registered
  module's). A trampoline stores its arguments into cells of `XB_CALLBACK_CELL` bytes and calls `xb_callback_invoke`,
  which converts them as a structure's fields are read, runs the slot's target with them, and converts what it gives
  back as a field is written (`xb_cvalue_read`, `xb_cvalue_write`): as into memory nothing holds, so a result `POINTER`
  or `POINTER TO` takes an object only when its memory is C's (a structure's argument, given back), and otherwise its
  `:Address()`, which C must use only while what it points at lives.
- The value a callback parameter takes: a codeblock or a function reference (`@Name()`), bound to a free slot for the
  call alone and given back after it (C must not keep it: `qsort`'s comparison, an enumeration's); an object of the
  callback's class, `NAME():New( bTarget )`, which holds its slot while it lives (C may keep it: an event watch, a
  timer), runs another target after another `:New( b )`, and gives the slot back at `:Release()` or once the collector
  finds it unreachable; a POINTER (a C function's address), or NIL (NULL). C must call a slot given back no more: such a
  call runs nothing and returns zeroes while the slot is free, and the target of whichever object or call takes it
  next once one does. `:Address()` gives the C function's address. A structure's field of a callback's type takes
  an object (which the structure's memory keeps alive, as a pointer field keeps what it points at), a POINTER or NIL,
  and reads as a POINTER.
- A callback runs in the context of the C call it comes from (`xb_ffi_enter` and `xb_ffi_leave` around every C call, an
  owner's call when an owned pointer is released among them). During a call that is not `BLOCKING` nothing the collector
  moves moves while a callback runs (`xb_gc_hold`: C may keep the address of a string's bytes or a structure's memory it
  was given where no scan sees it); during a `BLOCKING` call, whose arguments are copies, the thread leaves the blocking
  operation for the callback (`xb_gc_unblock`, after a collection that runs) and goes back to it after
  (`xb_gc_reblock`). C code of the program's own (a `NATIVE` function, [compiler.md](compiler.md#calls)) that calls C
  that calls back wraps that call the same way: a callback on a thread that runs xBase code out of such a call ends the
  program with that message. On a thread no xBase code started (one the C library made: an audio thread), the runtime
  attaches the thread to the collector for each callback and makes a context for it the first time, kept while the
  thread lives (freed at its end: `xb_thread_value_new`, `platform.h`), with the settings a new program starts with
  (`SET` values, no work area open), which runs the destructors a collection there gives it before the thread detaches;
  objects reached from there are shared objects ([concurrency.md](concurrency.md#shared-objects)). Such a thread
  attaching stops the program's other threads for a moment, as a collection does: a C function that waits for a thread
  that calls back (joins it, waits on it, waits on a lock it holds while it calls back) must be `BLOCKING`, else the
  program waits forever.
- An error in a callback (and a `BREAK`, a `QUIT`) cannot pass through C's frames: the callback returns zeroes to C and
  the unwind stays pending, so a callback C calls again meanwhile runs nothing, and the C call, once it has given its
  result and its `@` parameters (an owned pointer among them gets its owner), raises it where it returns to xBase (the
  error block ran already, in the callback, as for any error). On a thread C made, a `QUIT` ends the program and the
  rest ends with the callback; while the program ends (a `QUIT` raised on every context) a callback there runs
  nothing.

## Calls

Each module that calls a C function makes its thunk (`xb.ffi.NAME`, internal, `codegen/Ffi.cpp`), with the xBase
convention, so a function reference (`@strlen()`) and `Eval()` reach it too. The thunk:

1. finds the address (above) and the owners';
2. converts each argument (`xb_ffi_int`, `xb_ffi_double`, `xb_ffi_bool`, `xb_ffi_pointer`, `xb_ffi_cstring`,
   `xb_ffi_buffer`, `xb_ffi_wstring`, `xb_ffi_callback`, `rtl/ffi.c`): an argument error ends the call there. No
   conversion allocates collected memory, so no collection moves a string whose bytes an earlier argument gave (nor
   one in a callback during the call: [Callbacks](#callbacks)); the copies are `malloc`'d, freed after the call;
3. calls the function with the target's convention: the integers narrower than 64 bits extended as the caller must
   (`signext` and `zeroext`: 8 and 16 bits always, 32 bits where the target asks it: PowerPC 64, RISC-V, ...;
   `CodeGen::cExtension`, by which a trampoline relies on its 8 and 16-bit arguments extended except on AArch64,
   Apple's but, and 64-bit Windows, as clang does, and extends its result),
   `STDCALL` on 32-bit x86 Windows; with `BLOCKING` from a function of its own that `xb_ffi_blocking` runs, with the
   address, arguments and result in a frame on the thunk's stack;
4. stores what C left in the `@` parameters into their variables (`xb_ffi_out`, `xb_ffi_out_buffer`,
   `xb_ffi_out_pointer`), then the result (`xb_ffi_give_*`), and gives back the slots the call's codeblocks took; an
   unwind a callback left pending ([Callbacks](#callbacks)) goes on from there (no error of these steps is raised
   then).

A C function is not in the program's symbol table: a macro (`&( "strlen()" )`) or `Do( "STRLEN" )` does not find it.

The declaration's signature (`CSignature`, `common/CTypes.h`) goes with each call in xIR (`Callee::c`) and into a
library's module file with its functions' bodies ([projects.md](projects.md#bodies)): a program that runs a library's
function in place makes the thunks of the C functions it calls.

## Where it is

| Part | Code |
|---|---|
| The C types, signatures and owners; structures | `compiler/src/common/CTypes.h` |
| STRUCTURE, UNION, OPAQUE STRUCTURE | `Parser::parseStructure`, `CallResolver::declareStructures` (`sema/Calls.cpp`: NAME(), each signature's structures), `checkCRecords` (`common/CTypes.cpp`) |
| Layouts and descriptors; structures by value | `codegen/CLayout.cpp`; `codegen/CAbi.cpp` |
| Structures' and C arrays' objects | `runtime/src/rtl/cstruct.c` |
| EXTERN C CALLBACK: the declaration, the trampolines; the slots, the objects, a callback's call | `Parser::parseCallback`; `codegen/CCallback.cpp`; `runtime/src/rtl/callback.c` |
| The declaration | `Parser::parseExternC` (`parser/Parser.cpp`); `ExternDecl::c` (`parser/AST.h`) |
| The owners found, the checks | `CallResolver::resolveOwners`, `CallResolver::run` (`sema/Calls.cpp`) |
| The call in xIR, in module files | `Callee::c` (`xir/IR.h`), `writeCallee`/`readCallee` (`xir/Serialize.cpp`) |
| The thunks | `codegen/Ffi.cpp` |
| The conversions, the owned pointers, the errors | `runtime/src/rtl/ffi.c`, declared in `xbrt.h` |
| Loading a library, finding a symbol | `xb_platform_library_open`, `xb_platform_library_symbol` (`platform/<platform>/platform.c`) |
| Tests | `tests/ffi` ([testing.md](testing.md)) |
