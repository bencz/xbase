# JSON

Code: `runtime/src/rtl/json.c` (the functions), `runtime/src/core/numfmt.c` (numbers to text and back),
`runtime/src/types/class.c` (`xb_object_fields`: the variables of an object), `runtime/src/core/codepage.c` (strings
in the codepage), `runtime/src/rtl/jsonserializer.prg` (the serializer, [below](#jsonserializer)). Declared in
`include/rtl.ch`. Tests: `tests/run/json_encode`, `json_decode`, `json_objects`, `json_roundtrip`, `json_threads`,
`json_serializer`, `json_serializer_errors`.

JSON text (RFC 8259) is written and read by the runtime, in C: `JsonEncode( xValue, [lPretty] )` gives the text of a
value, `JsonDecode( cJson, [oObject] )` the value of a text, or fills an object's variables from it through its class's
reflection. Both walk the values with a stack of their own (not the C stack), each level's container a root of the
collector while it is walked, and every 1024 values serve a collection another thread asks for: writing runs no
destructor meanwhile (`xb_pending_safepoint`: the objects to finalize wait for the next poll after it), as one could
change a hash being written; reading, and filling an object, run them. Filling an object recurses, as deep as the text
nests (512 levels at most), and serves collections every 1024 keys too.

## JsonEncode

`JsonEncode( xValue, [lPretty] )` returns a string:

| Value | JSON |
|---|---|
| `NIL` | `null` |
| logical | `true`, `false` |
| integer, unsigned integer | its digits, exact over all 64 bits |
| double | its shortest digits that read back to it, always with a point or an exponent ([Numbers](#numbers)) |
| string | a string ([Strings](#strings)) |
| date | `"YYYY-MM-DD"`; the empty date `null` |
| array | an array |
| hash | an object of its entries in order; a key that is a number is its text (`"1"`, `"2.5"`), a date `"YYYY-MM-DD"` (the empty date `""`); such a name that a string key of the hash has too (`{ 1 => "a", "1" => "b" }`) is an error, as the text would hold it twice |
| object | an object of its variables ([Objects](#objects)) |

With `lPretty` `.T.` the text has one value a line, indented two blanks a level, a blank after each key's colon, and
`[]` and `{}` for empty ones; lines end with a line feed. Without it (`NIL` or `.F.`) the text has no blanks.

A value that contains itself (an array, hash or object met again inside itself) is an error; one met twice elsewhere
is written twice. An array or hash other threads may reach is written as one read saw it (a copy:
`xb_array_snapshot`, `xb_hash_snapshot`), so that what they change meanwhile writes no key twice; an object's
variables are read one by one, each whole. Text past the longest string stops the writing there, the string
overflow error, before it takes the memory; a text no memory holds is `BASE/9032` `Memory low`.

### Numbers

An integer or an unsigned integer is its digits. A double is the shortest decimal that reads back to the same double
(the nearest one when several are as short, the even digit at a tie), always written with a point or an exponent, so
that reading it gives a double again: `0.1`, `0.30000000000000004`, `2.0`, `-0.0`, `123456789012345680.0`; plainly from
`0.000001` up to below `1e21`, else with an exponent: `1e21`, `1.5e-7`, `5e-324`, `1.7976931348623157e308` (no `+`
before it). The display width and decimals of the number are not written. An infinity or a NaN is an error.

The digits (`xb_num_shortest`, `core/numfmt.c`) come first from the fewest decimals j for which the double times
10^j, rounded to an integer below 2^51, reads back to it (both exact doubles: one division, correctly rounded, is how
the text reads; the product is off by less than a quarter, so that integer is the nearest and no fewer decimals have
one); else (17 digits, very large or very small doubles) from exact integer arithmetic on the double and the midpoints
to its neighbors, one digit at a time until the digits lie between the midpoints (Burger and Dybvig's free-format
algorithm), in 64-bit integers while the scaled values stay below 2^59, else in 32-bit limbs. Nothing depends on the C
locale. The text is `xb_num_round_trip_text`. The output was compared with an independent shortest-digits
implementation over 727,566 doubles (random bit patterns, random significands of every exponent from 2^-80 to 2^70,
subnormals, powers of two and their neighbors, short decimals, large integers): the same digits for every one.

### Strings

A string's characters are written as UTF-8, not as `\u` escapes, but for these: `"` and `\` as `\"` and `\\`,
backspace, form feed, line feed, carriage return and tab as `\b`, `\f`, `\n`, `\r`, `\t`, and the other bytes below
0x20 as `\u00XX` (lowercase hexadecimal); `/` and DEL are written as they are. The string is read in the codepage
(`SET CODEPAGE`, [runtime.md](runtime.md#codepages)): in UTF-8 its valid sequences are copied, and a byte that starts
no valid sequence (an overlong form, a surrogate, past U+10FFFF) is U+FFFD, as everywhere in the runtime; in a
single-byte codepage each byte is its character's UTF-8.

### Objects

An object is written as a JSON object of the instance variables a message from outside its class reads
(`xb_object_fields`): of a compiled class the EXPORTED ones the class's table answers with a variable, its own first
and then those of each class of its line ([runtime.md](runtime.md#classes)), READONLY ones included; not HIDDEN or
PROTECTED ones, nor class variables, nor ACCESS methods. Of the runtime's classes (`Error`, a query's rows) the
variables a message names. The names are spelled as declared (`MEMBER_DECLARED` of `ObjVars( oObject, .T. )`,
[runtime.md](runtime.md#reflection); `ObjVars()` gives them in upper case, as messages). An object of a C `STRUCTURE`
or `UNION` ([ffi.md](ffi.md#structures)) is an error.

`__JsonEncodePlain( xValue, [nMaxDepth] )` is `JsonEncode( xValue )` in its one walk for a value that holds no
object (at any depth of its arrays and hashes) and nests at most `nMaxDepth` levels (from 1; 512 at most, and without
it); at an object, past those levels, or for any value `JsonEncode` would refuse (a codeblock, a value that contains
itself, text past the longest string) it stops and gives `NIL`, raising nothing. Given `JsonSerializer`'s `MaxDepth`
(64 with the default options), the text it gives is the serializer's for that value: a program writes the value by
it and, at `NIL`, by `JsonSerializer`, which writes the objects or raises its own error (the web server's choice,
[libraries.md](libraries.md#xbws)). An `nMaxDepth` that is no number from 1 is `BASE/9063` `Argument error`.

## JsonDecode

`JsonDecode( cJson )` returns the value of the text: an object as a hash (its keys strings, in the order of the text,
letter case mattering), an array as an array, a string, a number, `true` and `false` as logicals, `null` as `NIL`.

The text is strict RFC 8259 and every byte is checked: one value, then only blanks (space, tab, line feed, carriage
return); no comments, trailing commas, single quotes, `NaN` or `Infinity`, leading zeros, `+` signs, hexadecimal or
bare points. A UTF-8 byte order mark before the value is skipped, as RFC 8259 allows.

- Numbers: without a fraction or an exponent, an integer when it fits 64 bits signed, an unsigned integer up to 2^64 -
  1, else a double; with one, a double, the nearest to the text (`xb_num_decimal`, Val()'s: one exact product or
  quotient for up to 15 significant digits and a power of ten below 10^23, else `strtod`), whose decimals are the
  fraction's digits less the exponent, at least 0 (`1.50` 2, `1.5e1` 0, `1e-3` 3), as Val() gives them, up to the 65535
  a number keeps (`5e-324` shows 324 decimals); `-0` is the integer 0, `-0.0` the double. One past the doubles' range
  (`1e400`) is an error; one below their smallest is 0.
- Strings: a control character (below 0x20) is an error, and so is a byte that is no part of valid UTF-8 (overlong
  forms, encoded surrogates, past U+10FFFF). The escapes are RFC 8259's; a `\u` escape of a high surrogate followed by
  one of a low surrogate is their character, and a surrogate alone is U+FFFD (RFC 8259 leaves it open; the FFI reads
  UTF-16 the same way). The string is written in the codepage: in UTF-8 as it is, in a single-byte codepage each
  character as its byte, `?` for one it has not (`xb_cp_put`, CPConvert's rule). A string is measured, then written
  once into its own memory; one without escapes in UTF-8 is a copy of its bytes.
- Keys: a key twice in one object is an error. RFC 8259 says the names should be unique; readers that keep the first
  or the last one silently let two readers of one text see two values.
- Nesting: 512 levels of arrays and objects (as writing); deeper is an error, found as it is read (100,000 `[` are the
  error, not a stack overflow).

### Into an object

`JsonDecode( cJson, oObject )` reads the text, which must be a JSON object, into the object's variables and returns
the object. Each key, in order, assigns the instance variable an assignment from outside its class reaches named as it
is, in any letter case (`xb_object_fields`: of a compiled class an EXPORTED one, not READONLY; of a runtime class one
not read-only); other keys are left alone, as are HIDDEN, PROTECTED and READONLY variables and class variables. The
value is assigned through the message `_NAME`, so a runtime class's rules apply (`Error`'s `subCode` takes numbers
only), except:

- a variable that holds an object (not a C structure) takes a JSON object into that object, the same way;
- a variable that holds a date takes a date from a string `"YYYY-MM-DD"`, the empty date from `""` or `null`; another
  string is an error.

Arrays of objects are read as arrays of hashes: the text does not say the class of an element (the serializer reads
them by the members' `AS` types).

## JsonSerializer

`JsonSerializer` (`runtime/src/rtl/jsonserializer.prg`, xBase over the classes' reflection,
[runtime.md](runtime.md#reflection); constants in `include/json.ch`) maps objects to JSON as .NET's `System.Text.Json`
does, by their classes' declarations and attributes. It makes of a value the hashes, arrays and scalars `JsonEncode`
writes and passes them to it, and makes objects of what `JsonDecode` reads: the text, its escapes and numbers are those
two functions'.

- `JsonSerializer():Serialize( xValue, [oOptions] )` returns the text of a value. Arrays, hashes, strings, numbers,
  logicals, dates and `NIL` are written as `JsonEncode` writes them; an object as a JSON object of its members (its
  class's contract, below). A value with no JSON form (a codeblock, a function reference, a pointer, an object of the
  runtime's own classes: an error, a thread, a C structure's object, unless a converter writes it) is an error, as is
  a value that contains itself (an array, a hash or an object inside itself; the same value twice side by side is
  written twice).
- `JsonSerializer():Deserialize( cJson, xTarget, [oOptions] )` reads the text as `JsonDecode` does (`__JsonRead`:
  the same reader, its errors `JsonDecode`'s, but `-0` is the double `-0.0`, as .NET reads it) and returns the value
  `xTarget` asks for: a class's name (`"Person"`) or a type's form as reflection gives it (`"ARRAY OF CLASS Person"`,
  `"DATE"`, `"NUMERIC|CHARACTER"`): a value of that type; an object: that object, its members filled (or what its
  class's converter reads, below); a function reference: the object its call returns, filled; `NIL`: the value as
  read (as `JsonDecode` gives it, but a `-0` is `-0.0`). In a type form a name that is no type's is a class's
  (`"ARRAY OF Person"` is `ARRAY OF CLASS Person`).

A class's contract is, as .NET's public fields and properties, its instance variables that are EXPORTED or marked
`JsonInclude()` (HIDDEN and PROTECTED ones are otherwise left out, and so are class variables), in the order of their
slots (the class's own variables first, then the inherited ones), then its properties: its EXPORTED `ACCESS` methods
without parameters, in the order `ObjMethods()` gives them; less those marked `JsonIgnore()`. A property is written with
the value its `ACCESS` returns, and read through the `ASSIGN` of its name when the class has an EXPORTED one (or an
EXPORTED variable of its name that is not READONLY: what `o:Name := x` reaches from outside); without one it is read
only, as a get-only property, and left alone. A property hides an instance variable of its name (an `ACCESS` declared
over an inherited `VAR`): the member is the property's. The attributes of a property are its `ACCESS`'s; the `ASSIGN`'s
are not read. Each member's JSON name is its `JsonName( cName )`, else its name as declared transformed by the naming
policy; two members of one name are an error. A member is read by its type: `CLASS name` makes an object of the class
(`ObjFromClass( cName, oObject, xMember )`, a variable by its slot, a property by its name: the class of the name the
member's module has, a `STATIC CLASS` too, else the class registered under the name; a type `Deserialize` is given names
registered classes only) and fills it from a JSON object; `ARRAY OF type` reads each element as the type; `DATE` takes
`"YYYY-MM-DD"` (the empty date `""` or `null`); `INTEGER` and `UNSIGNED`, as .NET's integer types, a number written as
an integer (no point, no exponent: `2.0` and `1e2` are none; `-0` is 0), which the reader reads exactly over 64 bits, an
`INTEGER` one within 64 bits signed, an `UNSIGNED` one not negative (up to 2^64 - 1); `DOUBLE` any number as a double
(`-0` and `-0.0` keep their sign); `NUMERIC` any number as read (`__JsonNumber`); `CHARACTER`, `LOGICAL`, `HASH` and
`OBJECT` (a JSON object, kept a hash) their kind; `ANY` anything; alternatives (`A|B`) the first that takes the value:
of its kind, and a number its numeric type takes (`"INTEGER|DOUBLE"` reads `2.0` as a double; what JSON value a type
reads follows from the values it holds, `__TypeLetters`). `null` is `NIL` for any type, but the empty date for a `DATE`.
A member without a type takes the value as read, but one that holds an object takes the JSON value into that object
(through its class's converter, the options' or its `JsonConverter`, when it has one; else a JSON object fills it), and
one that holds a date takes a date, as `JsonDecode( cJson, oObject )` does. An EXPORTED member is assigned through its
message (its class's `ASSIGN` runs); a READONLY one is left alone; one marked `JsonInclude()` is assigned in its slot
(`__ObjSetSlot`), whatever its scope and READONLY. A variable that a subclass's member of its name hides is no member
(as .NET leaves out a property a `new` one hides); `ObjFromClass( cName, oObject, nSlot )` reaches it. Keys that name no
member are left alone, `JsonRequired()` members the text lacks are an error.

Options, as .NET's, are set until a call first uses them: from then on they change no more (an assignment or
`AddConverter` is an error, `Converters` gives a copy), so every call, thread and converter that shares them sees the
same options (a converter is given them, and cannot change them). The first use checks them: options that hold a
value of another kind are the call's error and stay unused, to be set right. A call given none uses one set of
default options, made once, which change no more either. What a call reads of its options (`JsonUse`, a `STATIC
CLASS`) is taken at their first use under a lock (one, which every options object shares, held only then and while a
contract is kept), and only the serializer's module reaches it: `Use()` takes a key that only that module holds, and
a call's options must be of the class `JsonSerializerOptions` itself (`ObjClassNumber()`; a `FINAL CLASS`), not of
another class of its name.

Contracts are made once per class and options object: the options keep them, by class (`ObjClassNumber()`: two
classes of one name, `STATIC CLASS`es of two modules, have two), for every later call given the same options. A
contract is complete before it is kept and never changed after; it is kept under the options' lock, and when another
call kept one for the class first (two threads, or tasks, that make it at once), that one is used: the converter
objects of `JsonConverter` attributes belong to the contracts, one object per class or member, shared by the calls
(and threads) that use the options, as .NET's converters are. The table of contracts is a hash, which threads read
under its own lock ([concurrency.md](concurrency.md#shared-objects)).

The attributes ([compiler.md](compiler.md#grammar)), names in any letter case:

| Attribute | On | Meaning |
|---|---|---|
| `JsonName( cName )` | variable, property | its JSON name, whatever the naming policy |
| `JsonIgnore( [nCondition] )` | variable, property | `JSON_IGNORE_ALWAYS` (the default): never written nor read; `JSON_IGNORE_WHEN_NULL`, `JSON_IGNORE_WHEN_DEFAULT`: not written when `NIL` (or the default value, below), read always; `JSON_IGNORE_NEVER`: always written, whatever `DefaultIgnoreCondition` says |
| `JsonRequired()` | variable, property | reading a JSON object without it is an error |
| `JsonInclude()` | variable | a HIDDEN or PROTECTED variable written and read; one READONLY is read into too (a property is EXPORTED or none) |
| `JsonConverter( cClass )` | variable, property, class | an object of class `cClass` (`ObjFromClass`) writes and reads the member's values, or the class's objects |

A converter is an object with two methods: `Write( xValue, oOptions )` returns the value to write instead (written as
any value: it may be a hash, an array, a scalar, another object; but no converter of its own class, the options' or its
class's, converts it again, so a converter that returns the value it was given has it written as without converters;
the values inside it are converted as usual), and `Read( xJson, cType, oOptions )` the value to assign, given the
value `JsonDecode` read and the member's type form (`NIL` without one; `CLASS name` for a class's converter; the target
type for `Deserialize`'s own). A member's `JsonConverter` comes first; then, for writing, the options' converter of the
value's class (`ClassName()`: a class's name, or a type's, `DATE`, `NUMERIC`, `CHARACTER`, ...) and, for reading, the
options' converter of the member's type (a class's name for `CLASS name`, else the type's name: `DATE`, `INTEGER`,
...), or, for a member without a type that holds an object, and for `Deserialize`'s object target, the options'
converter of that object's class; then the class's `JsonConverter`.

`JsonSerializerOptions()` holds the options, each a property (`AddConverter( cClass, oConverter )` returns the
options), set until the options are first used:

| Property | Default | Meaning |
|---|---|---|
| `PropertyNamingPolicy` | `JSON_NAMING_DECLARED` | the JSON names of members without `JsonName`: as declared; `JSON_NAMING_CAMEL` (`firstName`; `URLPath` `urlPath`, `ID` `id`, as .NET); `JSON_NAMING_PASCAL` (`FirstName`); `JSON_NAMING_SNAKE` (`first_name`; `URLPath` `url_path`: a word starts at an upper-case letter after a lower-case letter or a digit, or before a lower-case letter after another upper-case one; `_` and `-` separate words); `JSON_NAMING_KEBAB` (`first-name`); `JSON_NAMING_LOWER`; `JSON_NAMING_UPPER`; or a codeblock given the declared name that returns the JSON name |
| `DefaultIgnoreCondition` | `JSON_IGNORE_NEVER` | members not written: `JSON_IGNORE_WHEN_NULL` those holding `NIL`, `JSON_IGNORE_WHEN_DEFAULT` those holding `NIL`, `.F.`, `0`, `""` or the empty date |
| `WriteIndented` | `.F.` | the text indented, as `JsonEncode( x, .T. )` writes it |
| `PropertyNameCaseInsensitive` | `.F.` | a key matches a member's JSON name in any letter case (an exact match first) |
| `NumberHandling` | `JSON_NUMBERS_STRICT` | flags: `JSON_NUMBERS_WRITE_STRING` writes numbers as strings of their JSON text (`"2.5"`); `JSON_NUMBERS_READ_STRING` lets a numeric member (`NUMERIC`, `INTEGER`, `DOUBLE`, `UNSIGNED`) take such a string |
| `UnmappedMemberHandling` | `JSON_UNMAPPED_SKIP` | `JSON_UNMAPPED_DISALLOW`: a key that names no member is an error |
| `MaxDepth` | 64 | values nested deeper are an error: when writing, arrays, hashes and objects; when reading, the JSON objects read into objects and the arrays read by an `ARRAY OF` type (`JsonEncode` and `JsonDecode` stop at 512 levels themselves) |
| `Converters` | `{ => }` | converters by class name in upper case (`AddConverter`); once the options are used, a copy |

The serializer's errors are raised as the runtime's ([Errors](#errors)): subsystem `BASE`, subcode
`JSON_ERROR_SERIALIZE` (9065) or `JSON_ERROR_DESERIALIZE` (9066), the operation `JSONSERIALIZER:SERIALIZE` or
`JSONSERIALIZER:DESERIALIZE`, the method's arguments as `args`; the description ends with ` at ` and the path of the
value at hand (`$` the whole value, `.name` a member or a key whose name is a word, letters, digits and `_` not first
a digit, `["name"]` another name as a JSON string, `[n]` an element from 0: `$.Lines[0].Qty`, `$["a.b"]`). The handler
may substitute: its value is then the method's result. Errors of `JsonEncode` and `JsonDecode` (a text that is not
JSON) are theirs, and errors of a converter's methods, a class's `ACCESS` or `ASSIGN` are their own (as .NET lets a
getter's or a setter's exception through).

## Errors

Every error is raised as the runtime raises errors ([runtime.md](runtime.md#errors-and-pending-requests)): an `Error`
object of subsystem `BASE`, the function as its operation (`JSONENCODE`, `JSONDECODE`) and its arguments as `args`,
which the handler may substitute: its value is then the function's result.

| Function | Subcode | Generic code | Description |
|---|---|---|---|
| `JsonEncode` | 9063 | `EG_ARG` (1) | `JSON has no form for a codeblock` (also `a function reference`, `a pointer`, `a C structure`, `an infinity or a NaN`, `a date outside the years 0 to 9999`), `A value contains itself: JSON has no form for it`, `Two keys of a hash have one name in JSON`, `Argument error` (a second argument neither logical nor `NIL`) |
| `JsonEncode` | 9063 | `EG_LIMIT` (31) | `Nesting deeper than 512 levels` |
| `JsonDecode` | 9064 | `EG_SYNTAX` (7) | what is wrong and where: `Expected a value`, `Expected a string key`, `Expected ':'`, `Expected ',' or ']'`, `Expected ',' or '}'`, `Text after the value`, `Unterminated string`, `Control character in a string`, `Invalid escape`, `Invalid \u escape`, `Invalid UTF-8`, `Leading zero in a number`, `Digit expected in a number`, `Duplicate key`, followed by ` at byte N (line L, column C)` (counted from 1, in bytes) |
| `JsonDecode` | 9064 | `EG_NUMOVERFLOW` (4) | `Number out of range at byte N (line L, column C)` |
| `JsonDecode` | 9064 | `EG_LIMIT` (31) | `Nesting deeper than 512 levels at byte N (line L, column C)` |
| `JsonDecode` | 9064 | `EG_DATATYPE` (33) | `An object takes a JSON object`; `A date variable takes a date as YYYY-MM-DD` (the operation `CLASS:VARIABLE`) |
| `JsonDecode` | 9064 | `EG_ARG` (1) | `Argument error`: a first argument that is no string, a second neither an object nor `NIL`, or a C structure |
| `JsonSerializer:Serialize` | 9065 | `EG_ARG` (1) | `JSON has no form for a value of class BLOCK` (`SYMBOL`, `POINTER`, ...), `JSON has no form for an object of the runtime's class CLASS` (`ERROR`, a C structure's class, ...), `A value contains itself: JSON has no form for it`; and, as for `Deserialize`, the options' and the attributes' errors |
| `JsonSerializer:Serialize` | 9065 | `EG_LIMIT` (31) | `Nesting deeper than N levels (MaxDepth)` |
| `JsonSerializer:Deserialize` | 9066 | `EG_DATATYPE` (33) | `Expected TYPE, found KIND` (`found a number (1.5)`, `found an object`, ...), `A date takes a date as YYYY-MM-DD`, `The JSON object lacks NAME, which class CLASS requires (JsonRequired)`, `Class CLASS has no member for this key` (`JSON_UNMAPPED_DISALLOW`) |
| `JsonSerializer:Deserialize` | 9066 | `EG_LIMIT` (31) | `Nesting deeper than N levels (MaxDepth)` |
| `JsonSerializer:Deserialize` | 9066 | `EG_ARG` (1) | `Argument error: ...` (a text that is no string, a target of another type, a function reference that gives no object, options that are no `JsonSerializerOptions` or hold a value of another kind), `No class NAME makes objects to read a JSON value into`, `JSON has no value of type TYPE` (a declared `BLOCK`, `SYMBOL`, ...), `JSON has no form for an object of the runtime's class CLASS` (an object target or member of one), `JsonConverter of CLASS:MEMBER names no class that makes objects`, `JsonName of CLASS:MEMBER takes a name`, `JsonIgnore of CLASS:MEMBER takes a JSON_IGNORE_* condition`, `Two members of class CLASS have the JSON name NAME`, `PropertyNamingPolicy gave no name for NAME`, `PropertyNamingPolicy is no JSON_NAMING_* nor a codeblock` |
| `JsonSerializerOptions:AddConverter` | 0 | `EG_ARG` (1) | `Argument error`: a class name that is no string, or a converter that is no object |
| `JsonSerializerOptions:_NAME`, `JsonSerializerOptions:ADDCONVERTER` | 0 | `EG_READONLY` (39) | `The options were used: they change no more` (an assignment of an option, or `AddConverter`, after a call used the options; nothing changes) |
| `JsonSerializerOptions:USE` | 0 | `EG_ARG` (1) | `Argument error`: called without the serializer's key |

A text no memory holds (a value met many times over is written each time) is `BASE/9032` (`Memory low`), and one
longer than the longest string `BASE/1234` (`String overflow`): the program may handle both.

## Performance

Measured on x86-64 (Release build): 200,000 hashes of five entries (an integer, a short string, a double of 16 or 17
digits, a logical, an array of two strings), 18 MB of text, are written in about 80 ms and read back in about 140 ms.
Writing goes into a growing buffer of the C heap (`xb_buffer`, its bytes copied in place while they fit), made a string
once at the end. An array of a million numbers is written in 16 ms as integers, 31 ms as doubles of up to 15 digits (the
fast path) and 117 ms as doubles of 16 or 17 digits. `__JsonEncodePlain()` writes those 200,000 hashes in the time
`JsonEncode` takes (60 to 90 ms), and `JsonSerializer():Serialize()` writes them, the same text, in 300 to 450 ms.
