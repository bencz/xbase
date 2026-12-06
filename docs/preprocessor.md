# Preprocessor

Code: `compiler/src/preprocessor/`, `include/std.ch`. Tests: `tests/pp`. `Lexer.*` tokenizes; the `Preprocessor` class
(`Preprocessor.h`) is implemented by topic: `Preprocessor.cpp` (files and includes, statement rewriting, output text),
`Directives.cpp` (directives and `#if` expressions), `RuleParse.cpp`, `RuleMatch.cpp` and `RuleResult.cpp` (defining,
matching and applying `#command`/`#translate` rules); `Internal.h` holds the preprocessor's limits and the token helpers
its files use.

The preprocessor owns tokenization. The parser only sees its output: statements separated by end-of-statement tokens.
Every command of the language (`?`, `DO WHILE`, `STORE`, `QUIT`, ...) is a rule in `include/std.ch`; the compiler has
no knowledge of commands.

## Tokenization

The lexer delivers one logical line at a time. A UTF-8 byte order mark at the start of a file is skipped.

- A `;` followed only by blanks and comments up to the newline continues the line; so does one followed by a block
  comment that crosses a newline (the line goes on after the comment). Any other `;` separates statements, but where a
  command's wild marker takes it ([Match markers](#match-markers)).
- Blanks are spaces, tabs, carriage returns, form feeds and Ctrl-Z (the end-of-file mark of DOS editors).
- Comments: `//` and `&&` to the end of the line; `/* ... */` (may span lines); `*` when it is the first token of a
  line; `NOTE` when it is the first token of a statement.
- Strings: `"..."`, `'...'` and `[...]`. A `[` starts a string unless it follows something that can be indexed (an
  identifier, a literal or a closing bracket), and only when a `]` follows on the same line.
- Logical literals and operators: `.T.` `.Y.` `.F.` `.N.` `.AND.` `.OR.` `.NOT.`, case-insensitive.
- Operators of several characters are one token each, the longest first: `:=`, the compound assignments (xbase's
  `&=` `|=` `^^=` `<<=` `>>=` among them), `==` `!=` `<>` `<=` `>=` `=>` `++` `--` `->` `**` `::` `??` `...`, and
  xbase's `^^` `<<` `>>`; `~` is a token of its own. In a rule definition the operators made of `<`, `>` and `=` are
  split into their characters before the markers are found, and the characters left as literals next to each other
  are joined again afterwards, so a marker written next to one keeps its brackets: `<a><<b>` is `<a>`, `<`, `<b>`;
  `<n>>2` is `<n>`, `>>`, `2`; `<x,...>>1` and `<a>>=<b>` work alike.
- Numbers: decimal with optional fraction, and `0x` hexadecimal. A hexadecimal literal of up to 64 bits is the
  integer those bits make in two's complement, as in Clipper's descendants (`0xFFFFFFFFFFFFFFFF` is `-1`,
  `0x8000000000000000` the lowest integer); a longer one is an error, where the reference keeps its low 64 bits. An
  integer, decimal or hexadecimal, followed by `U` or `u` (and no other name character) is one token, an unsigned
  integer up to 2^64 - 1 (`42U`, `0xFFu`; [runtime.md](runtime.md#unsigned-integers)); past that it is an error, and so
  is one past 2^63 - 1 in `#if`, which computes with integers. The
  lexer computes the display width of numeric literals (see [compiler.md](compiler.md#numeric-literals)).
- A line whose first token is `#` is a directive line. There `[` never starts a string, `\` escapes the next token, and
  `#` followed by `<` is a dumb-stringify result marker.
- Identifiers keep their spelling (for `#define` and stringification) plus an upper-cased form used for keywords and
  names.
- Operators and logical words take one spelling whatever the source wrote, and stringification and `-E` output show
  it: `!=` is `<>`, `**` is `^`, `**=` is `^=`, `.NOT.` is `!`, `.AND.` and `.OR.` are upper case, `.Y.` is `.T.` and
  `.N.` is `.F.`. So the text an index keeps for its `FOR` condition is the same whichever form the program used. `#`
  keeps its spelling.

## Directives

Directive names may be abbreviated to four letters, like dBASE keywords (`#ifde`, `#endi`, `#xtra`).

| Directive | Behavior |
|---|---|
| `#define NAME [value]` | Object-like macro. Names are case-sensitive. Redefining with a different body warns. |
| `#define NAME(a, b) body` | Function-like when `(` follows the name with no space. A use with another number of arguments is not a macro call and is left as written. |
| `#undef NAME` | Removes a define. |
| `#ifdef`, `#ifndef`, `#if`, `#elif`, `#else`, `#endif` | Conditional compilation; nesting is tracked inside skipped regions. |
| `#include "file"` | An absolute path is used as is; otherwise searched in the including file's directory, then `-I` directories, then the default include directories. |
| `#command`, `#xcommand`, `#translate`, `#xtranslate` | Rules (below). |
| `#uncommand`, `#xuncommand`, `#untranslate`, `#xuntranslate` | Remove the latest rule with the same pattern. |
| `#error`, `#warning`, `#stdout` | Report an error, a warning, or print the text. |
| `#pragma` | Accepted and ignored. |

`#if` expressions support integers, `.T.`/`.F.`, `defined(NAME)`, `!`/`.NOT.`, unary `+` `-` `~`, `*` `/` `%` (the
remainder with the dividend's sign, 0 for a divisor of -1, as the operator gives it at run time) `+` `-`, the shifts
`<<` `>>`, comparisons (`=` `==` `!=` `<>` `#` `<` `<=` `>` `>=`), the bit operators `&` `^^` `|` (with the language's
precedence and rules, `xb_bit_apply`), `.AND.` and `.OR.`, on 64-bit integers. Defines are expanded first; names that
remain are 0. Overflow, division by zero, a number outside the 64-bit range, or more than 256 nested operators make the
expression invalid.

Include files nest up to 64 levels.

### Predefined names

Every source starts with these names defined from the target (`--target`, or the host), before `-D` options; a `-D`
option replaces one, and `#undef` removes it (`compiler/src/driver/main.cpp`, `targetDefines`; the platform families
are `platformFamilies` in `compiler/src/driver/Project.cpp`, which project files share). Tests: `tests/pp/target`.

| Name | Value |
|---|---|
| `__XBASE__` | the compiler's version, major * 10000 + minor * 100 + patch (`100` for 0.1.0) |
| `__PLATFORM__WINDOWS` | `1` on Windows |
| `__PLATFORM__LINUX` | `1` on Linux (Android included) |
| `__PLATFORM__DARWIN` | `1` on macOS and the other Apple systems |
| `__PLATFORM__BSD` | `1` on FreeBSD, NetBSD, OpenBSD and DragonFly |
| `__PLATFORM__UNIX` | `1` on Linux, the Apple systems, the BSDs, Solaris and AIX |
| `__ARCH64BIT__` or `__ARCH32BIT__` | `1`, from the target's pointer width (neither on a 16-bit target) |
| `__LITTLE_ENDIAN__` or `__BIG_ENDIAN__` | `1`, from the target's byte order |
| `__XBASE_CPU__` | the CPU family as a string, LLVM's name for it: `"x86_64"`, `"i386"`, `"aarch64"`, `"arm"`, `"powerpc"`, `"ppc64"`, `"s390x"`, `"riscv64"`, ... |

## Rules

A rule is `#command <pattern> => <result>`; the pattern must start with a literal token.

- `#command` matches a whole statement; `#translate` matches anywhere inside a statement.
- Keywords compare case-insensitively. `#command`/`#translate` accept dBASE abbreviations: at least four letters of a
  pattern word longer than four. The `#x...` variants require the full word. The same rule applies to pattern
  literals, restricted-marker words and stop tokens.
- `!=` and `<>` are the same token; `#` is a different one.
- The latest defined rule is tried first.
- Optional clauses nest at most 64 levels deep in a rule (`kMaxOptionalNesting`); deeper is an error.

### Match markers

| Marker | Matches |
|---|---|
| `<x>` | One expression. |
| `<x,...>` | A comma-separated list of expressions; empty elements are allowed. |
| `<x: w1, w2>` | One of the listed words (each may be several tokens). `&` in the list accepts a macro (`&var`, `&var.`, `&( expr )`). An empty word, from a leading or doubled comma, always matches; a trailing comma adds none. |
| `<*x*>` | The rest of the line, its `;` too (`SET PATH TO a;b`, `RUN a;b`, `ENDIF; x := 1` are one statement each, as in Clipper); at least one token. |
| `<(x)>` | An extended expression: a parenthesized expression, or a run of adjacent tokens with no blanks between them (`customer.dbf`, `&cFile`). |
| `<!x!>` | One identifier. |
| `[ ... ]` | An optional clause. Consecutive optional clauses match in any order and any number of times. |

An expression ends at a comma or closing bracket at nesting level 0, where two operands meet with no operator between
them (`a b`, `x TO`), or at the token that follows the marker in the pattern. Inside an optional clause, the token that
follows the run of optional clauses is the stop token. A rule matches only if it uses the whole statement (a command)
or the tokens it covers; otherwise the next rule is tried, and a statement no rule matches goes to the parser as it
is (`? 1 abc` is a syntax error).

A `;` of a line ends a statement for everything in a pattern but a wild marker, which takes the rest of the line, its
`;` too (`Preprocessor::wildTakesLine`, as Clipper's preprocessor does): at the start of each statement the commands
are tried against the rest of the line, and the first one that matches up to a `;` or to the end of the line decides.
`SET PATH TO a;b` is `Set( _SET_PATH, "a;b" )`, `RUN a;b` runs `a;b`, and `ENDIF; x := 1` is `endif` alone, while
`SET PATH TO ; x := 1` is two statements (the rule without a marker matches up to the `;`). A comment still ends the
line, and the line a trailing `;` continues joins it after one blank (Clipper keeps two).

- A marker can take several values (its optional clause matched more than once) only if every use of it in the
  result is inside an optional result clause, which repeats for each value; a second value of any other marker, from
  an optional clause that matches, makes the whole rule not match, whatever other order of its optional clauses could
  have been tried (`#command T [<a>] => F( <a> )` does not match `T 1 2`). A clause tried where it does not match
  counts for nothing (`[<f> WITH <x>] [ALL]` matches `a WITH 1 ALL`: `<f>` is not tried as `ALL`). A marker outside
  optional clauses matches at most once.
- In a run of optional clauses, a clause without a keyword (a literal word, or a restricted marker `<x: w1, w2>`) is
  tried after the next clause that has one, so it never takes that keyword as an expression: `[<a>] [TO <b>]` matches
  like `[TO <b>] [<a>]`. Two optional clauses in a row without a keyword make the rule ambiguous, an error.
- The first token of each repetition of an optional result clause keeps its own space before it, or takes the space
  before the clause's `[`; a comma keeps only its own.

### Result markers

| Marker | Produces |
|---|---|
| `<x>` | The matched tokens. |
| `#<x>` | The matched text as one string; `""` when nothing matched. |
| `<"x">` | Each comma-separated element as a string. A macro element becomes its variable (`&cVar` gives `cVar`) and `&( expr )` gives `( expr )`. |
| `<(x)>` | Like `<"x">`, and an element that starts with a string or with `(` is kept as is. |
| `<{x}>` | Each comma-separated element as a codeblock `{|| element }`; existing codeblocks are kept. |
| `<.x.>` | `.T.` when the marker matched, `.F.` otherwise. |
| `<-x->` | Nothing (the marker is matched and dropped). |
| `[ ... ]` | Repeated once per match of the markers it contains directly, never when none matched. A marker that matched once supplies its value to every repetition. |

The element rules apply to any marker, not only to lists: a match is split at its top-level commas.

A result may contain `;`, which splits it into several statements.

### Extended codeblocks

A line that ends with `{| params |` (an extended codeblock) takes the lines that follow, up to one that starts with `}`:
they are preprocessed as statements of their own (directives too), and what they produce goes into the line as one token
(`Tok::BlockBody`), followed by the rest of the closing line, which may open another codeblock. A rule therefore sees
the codeblock whole, as one operand inside its braces (`? Eval( {| a | ... }, 1 )`); the output puts the statements back
between the end of the opening line and the `}`; stringified, the codeblock gives them on one line, separated by `;`.
Lines of a skipped `#if` part close nothing. A codeblock without its closing line is an error.

### TEXT blocks

A statement that comes out of the rewriting as `text <lineFunc> [, <endFunc>]` (Clipper's form, which `std.ch`'s
`TEXT` gives) takes, once the other statements of its line are done, the physical lines after that line, as written,
up to the one that ends them: `ENDTEXT` as a whole word, in any letter case, followed by nothing but blanks, a comment
(`//`, `&&`, `/*`) or a `;` and statements, which are compiled (`ENDTEXT is here` is a line of text). Nothing in the
lines is tokenized, so blanks, quotes, comments, `;` and `#` stay. Each becomes the statement
`<lineFunc>( "line" )`, a string literal (so `&name` in it is substituted when the code runs,
[compiler.md](compiler.md#grammar)), and `ENDTEXT` the statement `<endFunc>()`; these are rewritten like any statement,
so a `#translate` of `QOut` applies to them (`Lexer::rawLine`, `Preprocessor::textBlock`). A file that ends first is an
error. Inside an extended codeblock it works the same; inside a skipped `#if` part the lines are read as source lines
(an apostrophe there starts a string), as the reference does.

### Rescanning

Each statement is processed in this order: expand defines, apply translates from left to right, apply a command; then
again, until nothing changes. A statement that expands to nothing is dropped. A rewrite that produces the same tokens
counts as no change.

Everything one source statement (one `;`-separated statement of a line) expands into, including the statements a `;`
in a result splits off, shares one set of limits: 4096 rewrites, 65536 tokens per statement, and 64 levels of
splitting. Exceeding a limit reports one error for the source statement (circular rules) and drops the rest of its
expansion. A rule whose result starts with a word its own pattern accepts (`#command SHOW <x> => Show(<x>)`) is
circular, as in Clipper.

## std.ch

`include/std.ch` is processed before every source file. `-u` compiles without it, `-u<file>` uses another file (a
path relative to the current directory, or a name found in the include directories). It lists only commands whose
runtime support exists and grows with the runtime; [coverage.md](coverage.md) gives each command's status. Its rules,
by topic: the block endings and loops, `STORE`, `REQUEST`, `SYNCHRONIZED`, the query syntax, memory variables
(`RELEASE`, `SAVE`, `RESTORE`, `CLEAR MEMORY`), `ASSOCIATE CLASS`, work areas, tables, copies between files and orders
([rdd.md](rdd.md)), commands over a scope of records, `LIST` and `DISPLAY`, `REPORT FORM` and `LABEL FORM`
([rdd.md](rdd.md#report-form-and-label-form)), the screen, `GET` and `READ`, the menus and
the keyboard ([terminal.md](terminal.md)), `TEXT`, the console's destinations and the printer, the files and directories
(`SET DEFAULT`, `SET PATH`, `ERASE`, `DELETE FILE`, `RENAME`, `COPY FILE`, `DIR`: [runtime.md](runtime.md#files)), the
`SET` commands of the settings, `QUIT`, `RUN` and `BREAK`, and Clipper's commands of procedure files (`SET PROCEDURE`,
`CLOSE PROCEDURE`, `DO <proc>.PRG`), `CALL` and `TEXTBLOCK`. Some of them:

| Command | Becomes |
|---|---|
| `DO WHILE <exp>` | `while <exp>` |
| `END <x>`, `ENDDO <*x*>`, `ENDIF <*x*>`, `ENDCASE <*x*>` | `end`, `enddo`, `endif`, `endcase` |
| `ENDFOR [<*x*>]`, `NEXT <v> [TO <x>] [STEP <s>]` | `next` |
| `STORE <v> TO <v1> [, <vN>]` | `<v1> := [ <vN> := ] <v>` |
| `REQUEST <vars,...>` | `EXTERNAL <vars>` |
| `? [<list,...>]`, `?? [<list,...>]` | `QOut( <list> )`, `QQOut( <list> )` |
| `TEXT` ... `ENDTEXT` | `QOut( "line" )` for each line as written, then `QQOut()` ([TEXT blocks](#text-blocks)) |
| `TEXT TO FILE <f>` ... `ENDTEXT`, `TEXT TO PRINTER` ... `ENDTEXT` | `__TextSave( <f>, , ".prn" )` (`__TextSave( , .T. )`), then the lines through `QOut()`, then `__TextRestore()` |
| `SET DECIMALS TO [<x>]` | `Set( _SET_DECIMALS, <x> )` (0 without a value) |
| `SET EXACT ON \| OFF \| &var`, `SET EXACT (<x>)` | `Set( _SET_EXACT, ... )` |
| `SET DATE [TO] AMERICAN \| ANSI \| BRITISH \| FRENCH \| GERMAN \| ITALIAN \| JAPANESE \| USA` | `Set( _SET_DATEFORMAT, ... )`, the picture with `yyyy` or `yy` as `SET CENTURY` says (`_DFSET`) |
| `SET DATE FORMAT [TO] <f>` | `Set( _SET_DATEFORMAT, <f> )` |
| `SET CENTURY ON \| OFF \| &var`, `SET CENTURY (<x>)` | `__SetCentury( ... )` |
| `SET EPOCH TO <y>` | `Set( _SET_EPOCH, <y> )` |
| `SET PATH TO [<*path*>]`, `SET DEFAULT TO [<(path)>]` | `Set( _SET_PATH, <(path)> )`, `Set( _SET_DEFAULT, <(path)> )` (`""` without one) |
| `ERASE <(f)>`, `DELETE FILE <(f)>`, `RENAME <(f)> TO <(f2)>` | `FErase( <(f)> )`, `FRename( <(f)>, <(f2)> )` |
| `COPY FILE <(f)> TO <(f2)>`, `DIR [<(spec)>]` | `__CopyFile( <(f)>, <(f2)> )`, `__Dir( <(spec)> )` |
| `QUIT`, `CANCEL` | `__Quit()` |
| `BREAK [<x>]` | `__Break( <x> )` |
| `REPORT FORM <(f)> [<clauses>]`, `LABEL FORM <(f)> [<clauses>]` | `__ReportForm( <(f)>, ... )`, `__LabelForm( <(f)>, ... )` |
| `SET ECHO`, `SET HEADING`, `SET MENU`, `SET SAFETY`, `SET STATUS`, `SET STEP`, `SET TALK` (`<*x*>`) | nothing (dBASE settings Clipper drops) |
| `SET PROCEDURE TO [<*f*>]`, `CLOSE PROCEDURE` | nothing: Clipper's compiler takes the file in, here a module of the program ([projects.md](projects.md)) |
| `DO <proc>.PRG [WITH <list,...>]` | `DO <proc> [WITH <list>]` |
| `CALL <proc>[()] [WITH <list,...>]` | `<proc>( <list> )`: a function of the program or one `EXTERN C FUNCTION` declares ([ffi.md](ffi.md)) |
| `TEXTBLOCK [<*x*>]` | nothing (a comment) |
| `FROM <x> IN <s> [JOIN ...] [WHERE ...] [GROUP BY ...] [ORDER BY ...] SELECT <e>` (anywhere in an expression) | the chain of `Queryable`'s methods, clause by clause ([data.md](data.md#query-syntax)) |

`std.ch` includes `include/set.ch`, which defines the `_SET_*` numbers for `Set()`. It contains only `#define` lines
and C comments, so the runtime includes the same file and the numbers are defined once. It also includes
`include/rtl.ch`, the runtime's `EXTERN FUNCTION` declarations ([compiler.md](compiler.md#calls)); a program
compiled with `-u` or a custom standard file includes `rtl.ch` itself to call runtime functions.

## Inspecting the output

`xbc -E file.prg` prints the preprocessed statements of the source, one per line (what `std.ch` and its includes
produce, such as the declarations of `rtl.ch`, is parsed but not listed); `-p` also writes them to `file.ppo` and
continues compiling. Strings are written with a delimiter they do not contain; a string that contains `"`, `'` and
`]` is written as a concatenation.
