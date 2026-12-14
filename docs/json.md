# JSON

Code: `runtime/src/rtl/json.c` (the functions), `runtime/src/core/numfmt.c` (numbers to text and back),
`runtime/src/types/class.c` (`xb_object_fields`: the variables of an object), `runtime/src/core/codepage.c` (strings
in the codepage). Declared in `include/rtl.ch`. Tests: `tests/run/json_encode`, `json_decode`, `json_objects`,
`json_roundtrip`, `json_threads`.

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
variables a message names. The names are upper case, as the compiler keeps them (`ObjVars()`'s). An object of a C
`STRUCTURE` or `UNION` ([ffi.md](ffi.md#structures)) is an error.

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

Arrays of objects are read as arrays of hashes: the text does not say the class of an element.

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

A text no memory holds (a value met many times over is written each time) is `BASE/9032` (`Memory low`), and one
longer than the longest string `BASE/1234` (`String overflow`): the program may handle both.

## Performance

Measured on x86-64 (Release build): 200,000 hashes of five entries (an integer, a short string, a double of 16 or 17
digits, a logical, an array of two strings), 18 MB of text, are written in about 80 ms and read back in about 140 ms.
Writing goes into a growing buffer of the C heap (`xb_buffer`, its bytes copied in place while they fit), made a string
once at the end. An array of a million numbers is written in 16 ms as integers, 31 ms as doubles of up to 15 digits
(the fast path) and 117 ms as doubles of 16 or 17 digits.
