/*
 * xbrt - xbase runtime: public ABI shared with the xbc compiler.
 *
 * Everything in this header that the compiler mirrors is marked [ABI].
 * The compiler never hard-codes sizes or offsets: it describes these
 * structures as LLVM types and lets the target DataLayout lay them out,
 * exactly as the C compiler does for the runtime. Every module's registration
 * (its constructor, before the program runs) calls xb_abi_check() first, so a
 * mismatch of any module (a library's, an object another xbc compiled) is
 * caught instead of corrupting memory.
 *
 * [ABI] Every 32-bit parameter of an entry point used by compiled code is
 * uint32_t and every 32-bit result is int32_t: the compiler relies on this to
 * apply the target's argument-extension rules.
 *
 * Endianness rule: in-memory structures are always native; on-disk formats
 * (DBF, NTX, CDX, ...) are only ever read/written through explicit
 * little/big-endian helpers, never by copying structs.
 */
#ifndef XBRT_H
#define XBRT_H

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "xbmath.h" /* ^, Exp(), Log(): the same doubles on every system */

#ifdef __cplusplus
extern "C" {
#endif

#define XB_ABI_VERSION 82u

/* xbase's version: the project's (the top CMakeLists.txt reads it here), __XBASE__'s and Version()'s. */
#define XB_VERSION_MAJOR 0
#define XB_VERSION_MINOR 1
#define XB_VERSION_PATCH 0

/* [ABI] item type tags */
typedef enum xb_type {
  XB_T_NIL     = 0,
  XB_T_LOGICAL = 1,
  XB_T_INT     = 2,   /* numeric, integral (int64)        */
  XB_T_DOUBLE  = 3,   /* numeric, floating point           */
  XB_T_STRING  = 4,
  XB_T_ARRAY   = 5,   /* v.p: runtime array                       */
  XB_T_BLOCK   = 6,   /* v.p: xb_block                             */
  XB_T_CELL    = 7,   /* v.p: xb_cell; in the frame slot of a variable that
                         lives in a cell (captured by a codeblock, or passed
                         by reference), and as an argument passed by
                         reference: that variable */
  XB_T_REF     = 8,   /* v.p: a reference to an element (the variable of a
                         FOR EACH loop, an argument @a[i]) */
  XB_T_OBJECT  = 9,   /* v.p: an object (an instance of a class)   */
  XB_T_HASH    = 10,  /* v.p: a hash (keys to values, in insertion order) */
  XB_T_DATE    = 11,  /* v.i: Julian day number, 0 for the empty date  */
  XB_T_SYMBOL  = 12,  /* v.p: the xb_funcref of a function reference
                         (@Name()), static: never collected */
  XB_T_POINTER = 13,  /* v.p: an address C gave (the FFI's POINTER, docs/ffi.md), never NULL (NULL is NIL); not
                         collected, not followed */
  XB_T_UINT    = 14,  /* numeric, an unsigned 64-bit integer (v.u): the FFI's unsigned 64-bit and pointer-sized
                         types, a literal with U, UInt64(); arithmetic on it wraps (docs/runtime.md, Unsigned) */
  XB_T_COUNT_
} xb_type;
/* ValType() of each tag, by tag (a cell or a reference, which ValType never
 * sees, as NIL). */
#define XB_TYPE_LETTERS "ULNNCABUUOHDSPN"
/* [ABI] The `width` of a string item that is a memo field's value: ValType()
 * "M". Every copy of the item keeps it; a string made from it is plain. */
#define XB_STR_MEMO 1u
#define XB_MEMO_LETTER 'M'

/* [ABI] The tags whose v.p is a heap object form one range, so that one
 * unsigned comparison tells whether storing an item can make an old object
 * refer to a young one (the write barrier is needed only then). */
#define XB_T_HEAP_FIRST XB_T_STRING
#define XB_T_HEAP_LAST  XB_T_HASH
static inline int xb_type_is_heap(uint32_t type) {
  return type - (uint32_t)XB_T_HEAP_FIRST <= (uint32_t)(XB_T_HEAP_LAST - XB_T_HEAP_FIRST);
}

/* [ABI] string header. Strings are immutable: they can be shared freely
 * between items and threads. A plain string's bytes follow its header and are
 * NUL terminated (len excludes the terminator), so they can be handed to C
 * without copying; a view's (XB_STR_VIEW) are the first `len` bytes of a
 * buffer, which a longer view of it may go on past, so C code that reads up
 * to a NUL takes them through xb_item_cstr (types/types.h). */
#define XB_STR_STATIC 0x1u   /* not a heap object, never freed: literals, the empty and one-byte strings */
#define XB_STR_APPEND 0x2u   /* made by xb_op_append and seen only by its variable: may grow in place;
                                `hash` then holds the bytes it has room for (its length at least) */
#define XB_STR_VIEW   0x4u   /* a view of a buffer (xb_strbuf): where the bytes would be, the buffer's
                                address; never empty, never XB_STR_APPEND nor XB_STR_STATIC */

typedef struct xb_str xb_str;
typedef struct xb_strbuf xb_strbuf;
#ifndef __cplusplus
/* The compiler mirrors these layouts as LLVM types and never uses the C++ view
 * of them (a flexible array member is not standard C++). */
struct xb_str {
  uint32_t flags;
  uint32_t hash;
  size_t   len;
  char     bytes[];
};

/* [ABI] The bytes that views share, a heap object of its own: `cap` bytes of
 * room, the first `used` written (the tip), followed by a NUL. An appending
 * `+` (xb_op_add_grow) whose left operand is a view ending at the tip writes
 * the right operand's bytes there and moves the tip (xb_str_add): views of one
 * buffer are each a prefix of what was written, and bytes below the tip never
 * change. */
struct xb_strbuf {
  size_t cap;  /* room for the bytes and the NUL that follows the tip */
  size_t used; /* changed only by an atomic compare-and-swap: two threads may append to one view */
  char   bytes[];
};

/* The buffer of a view. */
static inline xb_strbuf *xb_str_view_buffer(const xb_str *s) {
  xb_strbuf *b;
  memcpy(&b, s->bytes, sizeof b);
  return b;
}

/* Sets the buffer of a view: one being made, or moved by the collector. */
static inline void xb_str_view_set_buffer(xb_str *s, xb_strbuf *b) { memcpy(s->bytes, &b, sizeof b); }

/* The bytes of a string: those after the header, or a view's in its buffer.
 * Every read goes through here, never through the member. */
static inline const char *xb_str_data(const xb_str *s) {
  return s->flags & XB_STR_VIEW ? xb_str_view_buffer(s)->bytes : s->bytes;
}

/* The writable bytes of a string being built: one the caller has just
 * allocated and not yet shared, or an XB_STR_APPEND string that only its
 * variable sees. Such a string is never a view. */
static inline char *xb_str_buffer(xb_str *s) { return s->bytes; }
#endif

/* [ABI] the dynamic value. Copying an item is a plain memcpy: memory is
 * managed by a tracing GC, so there is no reference counting. */
typedef struct xb_item {
  uint32_t type;      /* xb_type                                    */
  uint16_t width;     /* numeric display width (0 = default); a
                         string's XB_STR_MEMO                       */
  uint16_t dec;       /* numeric decimals                           */
  union {
    int32_t  l;       /* XB_T_LOGICAL                               */
    int64_t  i;       /* XB_T_INT                                   */
    uint64_t u;       /* XB_T_UINT                                  */
    double   d;       /* XB_T_DOUBLE                                */
    xb_str  *s;       /* XB_T_STRING                                */
    void    *p;
  } v;
} xb_item;

/* [ABI] `pending` is tested by compiled code after every call that can
 * fail and in every loop (on each back edge, or once every 1024 passes of an
 * innermost loop without calls), with an atomic load: other threads set
 * bits there (a collection's safepoint request, objects to finalize), and
 * every change is an atomic read-modify-write. When it is non-zero the code
 * calls xb_pending_gc(), which parks the thread while another thread's
 * collection runs (a safepoint) and runs the destructors of the objects to
 * finalize, and returns non-zero when the function must unwind (a BREAK or a
 * QUIT; an error that is not recovered ends in one; an error while Type()
 * evaluates its text ends that evaluation, a TRAP no BEGIN SEQUENCE catches).
 * Parking and destructors may collect, so after an operation whose error may
 * substitute its result while that result waits where the collector does not
 * see it, the code calls xb_pending() instead, which never collects nor parks
 * and leaves both to a later test (the runtime's C code calls it too). The
 * common case costs one load and one predictable branch, works on every
 * target, and survives AWAIT (unlike setjmp/longjmp). */
enum {
  XB_PENDING_NONE      = 0,
  XB_PENDING_BREAK     = 1u << 1,
  XB_PENDING_QUIT      = 1u << 2,
  XB_PENDING_SAFEPOINT = 1u << 3,
  XB_PENDING_TRAP      = 1u << 4,
  XB_PENDING_FINALIZE  = 1u << 5, /* objects to finalize: xb_pending_gc runs their destructors */
  XB_PENDING_FAIL      = 1u << 6, /* a task fails (its value in break_value): no sequence takes it, its end does */
};
#define XB_PENDING_UNWIND (XB_PENDING_BREAK | XB_PENDING_QUIT | XB_PENDING_TRAP | XB_PENDING_FAIL)

/* [ABI] An array: `len` elements at `data`, which start in the same
 * allocation (`inline_items`); when it grows past that, they move to an
 * object of their own. That storage always has room for `cap` items, and
 * the form of the elements, bits XB_GC_STATE_ELEMS of the array's GC state
 * byte (xb_gc_write below), says how they are stored in it:
 * - XB_ELEMS_ITEMS: as items, any values;
 * - XB_ELEMS_NIL: not at all, every element is NIL;
 * - XB_ELEMS_LOGICAL: one byte each, 0 for NIL, XB_ELEMS_FALSE, XB_ELEMS_TRUE;
 * - XB_ELEMS_INT: an int64_t each, XB_ELEMS_INT_NIL for NIL.
 * The compact forms hold only items whose header word is their type's with no
 * width or decimals (xb_header_word( type, 0, 0 )): NIL, a logical, an
 * integer other than XB_ELEMS_INT_NIL. A store of any other value turns the
 * array into one of items first, in place (the room is there: it allocates
 * nothing); nothing turns it back. A new array of the program (Array( n )
 * of one dimension, an empty literal) starts as XB_ELEMS_NIL, which the first
 * value stored in it makes logical, integer or items; a literal of logicals or
 * integers alone starts in their form, one with a NIL (a placeholder) and any
 * other in items (xb_array_new, and compiled code's literals made in place);
 * the runtime's own arrays, and every array other threads may reach, hold
 * items. Compiled code reads `len`, `data` and the state byte to access
 * elements in place: one test of the byte tells a local array of items (the
 * usual one) from all the others; AAdd() into a local array within `cap`
 * writes the element past `len`, then `len`, as xb_array_append does. */
enum {
  XB_ELEMS_ITEMS   = 0,
  XB_ELEMS_NIL     = 1,
  XB_ELEMS_LOGICAL = 2,
  XB_ELEMS_INT     = 3,
};
#define XB_ELEMS_INT_NIL INT64_MIN
#define XB_ELEMS_FALSE   1 /* XB_ELEMS_LOGICAL's bytes; 0 is NIL */
#define XB_ELEMS_TRUE    2
typedef struct xb_array xb_array;
#ifndef __cplusplus
struct xb_array {
  size_t   len;
  size_t   cap;
  void    *data;
  xb_item  inline_items[];
};
#endif

/* [ABI] What the call stack shows of a function (ProcName(), the "Called
 * from" lines): its name, "(b)NAME" for a codeblock of NAME; its number of
 * parameters, the first slots of its frame when it keeps its arguments
 * (XB_PROC_ARGS; a typed copy may keep a parameter out of its frame); its
 * flags; the name of its source file, without directories (ProcFile(); NULL
 * for the runtime's functions); and the positions in the bodies inlined into
 * it (NULL: none). Compiled code emits one constant per function.
 *
 * A body inlined into a function links no frame of its own: where it runs,
 * the frame's `line` is XB_LINE_INLINE with the index of a position, whose
 * entry tells the inlined function and its line, and `caller`, the line of the
 * code it was inlined into there (a plain line of the frame's function, or
 * another position, for bodies inlined into inlined bodies). */
typedef struct xb_inline_pos xb_inline_pos;
typedef struct xb_proc {
  const char *name;
  uint32_t nparams;
  uint32_t flags;
  const char *file;
  const xb_inline_pos *inlines;
} xb_proc;
struct xb_inline_pos {
  const xb_proc *proc;
  uint32_t line;
  uint32_t caller;
};
#define XB_LINE_INLINE 0x80000000u

/* xb_proc.flags. XB_PROC_ARGS: the frame's `argc` and `argv` hold the
 * arguments received; only a function or codeblock that calls PCount() or
 * PValue() stores them, nothing else can read them. XB_PROC_HIDDEN: a STATIC
 * function or a codeblock of the runtime's own xBase code, which the call
 * stack does not show (PCount() and PValue() still read its frame). */
#define XB_PROC_ARGS 1u
#define XB_PROC_HIDDEN 2u
/* XB_PROC_METHOD: a method, whose first argument is the object (Self):
 * PCount() and PValue() count the arguments after it. */
#define XB_PROC_METHOD 8u
/* xb_proc.flags the runtime alone sets: XB_PROC_TRANSPARENT, a frame that
 * evaluates a macro, which is not an activation of its own (PRIVATEs it
 * creates belong to the one below it, RELEASE ALL acts there). */
#define XB_PROC_TRANSPARENT 4u
/* The start of a codeblock's xb_proc.name, before the name of the function
 * that made it (what the call stack shows). */
#define XB_BLOCK_PREFIX "(b)"

/* [ABI] A compiled function's item frame (parameters, LOCALs, temporaries):
 * on the machine stack, linked into its context's chain while the function
 * runs. The collector scans the frames of every chain; slots are NIL or valid
 * items whenever something can allocate. `proc` (NULL: a frame the call stack
 * does not show) and `line`, the source line of the statement running, set
 * before each call and before an operation can raise an error, make the call
 * stack. `argc` and `argv` (with XB_PROC_ARGS) are the arguments as the
 * function received them (PCount(), PValue(), the arguments past its
 * parameters), owned by its caller, which keeps them alive and rooted during
 * the call; the callee may replace them, so the caller does not read them
 * again after the call. The runtime links frames without slots or arguments
 * for its own functions while what they do can be seen: an error block they
 * run, a codeblock they call. Compiled code links one too, over its own,
 * while the body of a function or codeblock it runs in place (inlined) runs:
 * `argc` and `argv` are not set (its proc has no XB_PROC_ARGS). */
typedef struct xb_frame xb_frame;
#ifndef __cplusplus
struct xb_frame {
  xb_frame *prev;
  const xb_proc *proc;
  uint32_t nslots;
  uint32_t line;
  xb_item *argv;
  uint32_t argc;
  xb_item slots[];
};
#endif

/* [ABI] Garbage-collected objects (gc/gc.c). An 8-byte header precedes every object: its size in bytes (saturating),
 * kind, state byte (xb_gc_write below) and flags (XB_GC_HDR_*, gc/gc.h). */
typedef enum xb_gc_kind {
  XB_GC_STRING = 1,
  XB_GC_ARRAY,
  XB_GC_BLOCK,
  XB_GC_CELL,
  XB_GC_ITEMS,              /* the items of an array that outgrew its own storage */
  XB_GC_REF,                /* xb_ref, the target of an XB_T_REF item */
  XB_GC_OBJECT,             /* xb_object */
  XB_GC_HASH,               /* xb_hash */
  XB_GC_HSTORE,             /* the entries, hashes, tree and index of a hash */
  XB_GC_VIEW,               /* a string that is a view (XB_STR_VIEW): its buffer's address after the header */
  XB_GC_STRBUF,             /* xb_strbuf, the bytes of views: no references; its bytes past the tip change */
} xb_gc_kind;
typedef struct xb_gc_hdr {
  uint32_t size;            /* object bytes: the lines a block object covers, statistics (saturates for large) */
  uint8_t  kind;            /* xb_gc_kind */
  uint8_t  state;           /* XB_GC_STATE_* below and the collector's own bits (gc/gc.h) */
  uint16_t flags;           /* XB_GC_HDR_LARGE, XB_GC_HDR_MOVED, XB_GC_HDR_FULL */
} xb_gc_hdr;
/* Objects are XB_GC_ALIGN-aligned; one of at most XB_GC_SMALL_MAX bytes, header included, may take its place in the
 * thread's hole (xb_tlab), larger ones go to the runtime. */
#define XB_GC_ALIGN 8u
#define XB_GC_SMALL_MAX 256u

/* [ABI] The hole the thread allocates in (gc/gc.c): an object of `total` bytes (its header and its size rounded up to
 * XB_GC_ALIGN, at most XB_GC_SMALL_MAX) takes the bytes at `cursor` when `limit - cursor` is at least that, moves
 * `cursor` past them and adds them to `allocated`; its header is {size, kind, 0, birth} (`birth`: the flags a new
 * object takes, the full collections' polarity). Compiled code allocates so through the context's `tlab` (NULL: the
 * thread allocates through the runtime alone), with no call; the runtime moves the hole when it is full. */
typedef struct xb_tlab {
  char *cursor, *limit;
  size_t allocated;
  uint16_t birth;
} xb_tlab;

/* [ABI] A thread's context (core/context.h). Compiled code uses its first
 * fields, which the context starts with in this order: `uint32_t pending`
 * (requests tested after every operation that can fail), `int32_t
 * set_decimals` (SET DECIMALS, the decimals of `/` and `%`, as 16 bits),
 * `xb_frame *frames` (the innermost frame of the chain), `const char
 * *stack_limit` (a function whose frame lies below it calls xb_stack_deep
 * and, unless that lets it go on, xb_stack_overflow before its body runs,
 * then returns unwinding; NULL: no limit), `xb_item *lent` (the arguments a
 * compiled caller lends for the call it makes, NULL after it: a compiled
 * function with a direct entry called with them as its argv reads the items it
 * has parameters for, sets them to NIL and `lent` to NULL, so that it alone
 * holds what only they held; one without a direct entry ends the loan. Runtime
 * code may pass the argv it received on whole only if it reads none of it after
 * the call, as a send does; otherwise it sets `lent` to NULL first), `xb_tlab
 * *tlab` (the thread's hole, above). */
typedef struct xb_ctx xb_ctx;

/* [ABI] dynamic calling convention used by every xBase-callable function:
 * arguments are an array of items owned by the caller, the result is
 * written to `ret`, which the caller sets to NIL before the call. */
typedef void (*xb_func)(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

/* [ABI] A direct entry of compiled code: the parameters' items passed as the two words of each (its first 8 bytes,
 * then its value's 8), none past its parameters, its result into `ret` (set to NIL by the caller), `caller` the frame
 * the context's chain has at the call. Only compiled code calls one, through the pointer: opaque here, its signature
 * depends on what it takes. A function's (a method's, Self its first parameter): void direct(xb_ctx *ctx,
 * xb_item *ret, xb_frame *caller, uint64_t header0, uint64_t value0, ...), or, returning its result's words (a
 * result that refers to no heap object), {uint64_t header, uint64_t value} direct(xb_ctx *ctx, xb_frame *caller,
 * ...); a codeblock's below (xb_block). */
typedef void (*xb_direct)(void);

/* [ABI] Symbols of xBase-callable functions: the upper-cased name with a
 * prefix. The runtime's functions (declared with EXTERN FUNCTION) and those of
 * the program get different prefixes, so a program may define a function of
 * the same name as a runtime one that is not RESERVED without a clash at link
 * time. */
#define XB_RUNTIME_FUNC_PREFIX "xbf_"
#define XB_PROGRAM_FUNC_PREFIX "xbp_"
/* [ABI] The other functions of a module of the runtime written in xBase (its methods, generators' resume functions,
 * STATIC functions), which a program reaches once the compiler ran a body of the runtime's in place (a method of a
 * runtime class, docs/xir.md): this prefix, the module's name, '$', and the function's name with ':' and '.' as '$'. */
#define XB_LIBRARY_FUNC_PREFIX "xbl_"
/* [ABI] The public functions of an xbase library (xbc --library, docs/projects.md): this prefix, the library's name,
 * '$', the function's name, so that neither the program's functions nor another library's clash with them; and its
 * stamp, xbx_LIBRARY$source$HASH (HASH the FNV-1a 64 of its sources), which every program compiled with it requires. */
#define XB_XBLIB_FUNC_PREFIX "xbx_"
/* The format of a module file (.xbm, docs/projects.md), which xbc reads and writes and the runtime's build writes for
 * the runtime. */
#define XB_MODULE_FILE_FORMAT 3

/* [ABI] Whether a class of the program answers the messages to values of type t before the runtime's own class of the
 * type (a SCALAR CLASS of the program, or a class ClassAssociate() associated with the type): 0 while the runtime's
 * alone does. Compiled code that calls a method of the runtime's class of a type directly (its Enumerable methods, say)
 * tests it first: a byte each, set once and never cleared, read unordered. */
extern uint8_t xb_scalar_replaced[XB_T_COUNT_];

/* [ABI] A variable captured by a codeblock lives in a cell (value at offset 0)
 * shared by the function and its blocks. */
typedef struct xb_cell {
  xb_item value;
} xb_cell;

/* [ABI] What an XB_T_REF item designates: element `index` of `coll`. For a
 * string, `value` holds the one-character element (assigning it leaves the
 * string unchanged); for any other value that is no array or hash, `value` is
 * the element. For a hash, the entry of `key` when it is not NIL (@h[k], the
 * current element of a loop taken by a block or a reference), else the entry
 * at position `index` (a FOR EACH loop). `loop`: the reference of a FOR EACH
 * loop, else an element passed by reference (@a[i]). Compiled code reads the
 * element of an array, or of a hash without holes, in place, and moves a
 * loop's reference to the next one (types/ref.c finds the others). */
typedef struct xb_ref {
  xb_item coll;
  int64_t index;
  xb_item value;
  xb_item key;
  uint32_t loop;
} xb_ref;

/* [ABI] A hash (types/hash.c): its entries in order, in `entries`; without
 * holes (`used` == `len`), position k is entry k - 1, which compiled code
 * reads in place. */
typedef struct xb_hentry {
  xb_item key;
  xb_item value;
} xb_hentry;

typedef struct xb_hash {
  uint32_t len;       /* live entries */
  uint32_t used;      /* entries taken, holes included */
  uint32_t cap;       /* entries that fit */
  uint32_t flags;
  uint32_t imask;     /* index slots - 1; 0: no index (a small store, searched in order) */
  uint32_t hint;      /* the entry a lookup found last, plus one (0: none), tried first */
  xb_hentry *entries; /* the store (its other tables follow the entries); NULL while cap is 0 */
} xb_hash;

/* [ABI] A codeblock: its function, its direct entry, and the cells of the variables it captured. The block function
 * receives the block itself. The direct entry (xb_direct; NULL: none, a macro's block, one without parameters or that
 * reads its arguments as received) takes exactly `nparams` arguments: void direct(xb_ctx *ctx, xb_item *ret,
 * uint64_t header0, uint64_t value0, ..., xb_frame *caller, xb_block *self); none is a reference (XB_T_CELL,
 * XB_T_REF) when the block's parameters are not all shared.
 * Compiled code's Eval calls it when it fits; the function of a compiled block with one does the same for any other
 * caller. */
typedef struct xb_block xb_block;
typedef void (*xb_block_fn)(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, xb_block *self);
#ifndef __cplusplus
struct xb_block {
  xb_block_fn fn;
  xb_direct direct;
  uint32_t nparams;
  uint32_t ncells;
  xb_cell *cells[];
};
#endif

int32_t  xb_pending(xb_ctx *ctx);
int32_t  xb_pending_gc(xb_ctx *ctx);

/* The layout the module was compiled for: offsets of xb_str.bytes, xb_block.nparams (after fn and direct),
 * xb_block.cells, xb_frame.slots, xb_ctx.frames, xb_ctx.set_decimals, xb_ctx.stack_limit, xb_ctx.lent, xb_ctx.tlab,
 * xb_array.data, xb_array.inline_items (after len and cap), xb_ref.value (after coll and index), xb_hash.entries
 * (after its six counts), xb_object.vars (after cls and nvars), xb_strbuf.bytes (after cap and used) and
 * xb_class_method_def.direct (after message, fn, flags and nparams). */
void     xb_abi_check(uint32_t version, uint32_t item_size, uint32_t str_hdr_size, uint32_t block_params_offset,
                      uint32_t block_cells_offset, uint32_t frame_slots_offset, uint32_t ctx_frames_offset,
                      uint32_t ctx_decimals_offset, uint32_t ctx_stack_limit_offset, uint32_t ctx_lent_offset,
                      uint32_t ctx_tlab_offset, uint32_t array_data_offset, uint32_t array_items_offset,
                      uint32_t ref_value_offset, uint32_t hash_entries_offset, uint32_t object_vars_offset,
                      uint32_t strbuf_bytes_offset, uint32_t method_direct_offset);
/* A frame (its address) below the context's stack_limit: xb_stack_deep gives
 * 1 when that limit was only the mark of a deep stack (core/ctx.c), whose
 * pages go back to the system once it is shallow again, and the frame lies
 * above the stack error's limit, which the context now has: the function goes
 * on; 0: the stack error is due, which xb_stack_overflow raises (EG_LIMIT,
 * "Stack overflow"). xb_stack_deep reads and writes the context alone (the
 * compiler declares it so). */
int32_t  xb_stack_deep(xb_ctx *ctx, uintptr_t frame);
void     xb_stack_overflow(xb_ctx *ctx);

void     xb_op_add(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
/* a + b whose result goes back where `a` came from: `x += b` or `x := x + b + ...` on an element, a hash value, an
 * instance variable, a memory variable, a STATIC or a captured LOCAL (the compiler marks it). The same as xb_op_add,
 * except that a long string result is a view with room to grow (xb_str_add, types/types.h): such appends copy O(n)
 * bytes in all, not O(n^2). xb_op_add gives a string of the exact size. */
void     xb_op_add_grow(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
/* A step of a chain of `+` (a + b + c ...: the compiler's join-strings), each in the place of its `+`: `pieces` are the
 * chain's first n operands, `prev` the step before (NULL for the first: pieces 0 and 1). While the pieces are strings
 * a step gives the pending mark (a NIL of width XB_JOIN_PENDING: no string made) and the `last` one the sum, one new
 * string; a step whose piece is no string is the `+` of the sum so far and that piece (xb_op_add, its error included),
 * and so is every step after it. The mark is only ever a step's operand. */
#define XB_JOIN_PENDING 0xFFFFu
void     xb_op_join(xb_ctx *ctx, xb_item *r, const xb_item *prev, uint32_t n, const xb_item *const *pieces,
                    uint32_t last);
void     xb_op_sub(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
/* ++ and -- (also the step of a FOR without STEP): a + 1 and a - 1 for a
 * number or a date; anything else is their own argument error (1086, 1087),
 * with the operand as its only argument. */
void     xb_op_inc(xb_ctx *ctx, xb_item *r, const xb_item *a);
void     xb_op_dec(xb_ctx *ctx, xb_item *r, const xb_item *a);
void     xb_op_mul(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_div(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_mod(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_pow(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
/* [ABI] e^x and ln( x ) of doubles (xbmath.h): what Exp() and Log() compute, called by the code xbc makes inline for
 * them; they write no memory, and what they read (the processor's features, known before the program runs) never
 * changes their result. */
double   xb_exp(double x);
double   xb_log(double x);
void     xb_op_neg(xb_ctx *ctx, xb_item *r, const xb_item *a);
void     xb_op_eq(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);      /* =  */
void     xb_op_exacteq(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b); /* == */
void     xb_op_ne(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_lt(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_le(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_gt(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_ge(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_in(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);      /* $  */
void     xb_op_not(xb_ctx *ctx, xb_item *r, const xb_item *a);
/* var := var + b for a variable that nothing else sees (a LOCAL the compiler
 * keeps in its frame): a string the call made earlier (XB_STR_APPEND) takes
 * b's bytes in its spare room; another string result is made with room to
 * grow; anything else is xb_op_add. Compiled code does the first case in
 * place, and clears XB_STR_APPEND (and `hash`, the room) when it reads the
 * variable otherwise, so a string that escapes is immutable. */
void     xb_op_append(xb_ctx *ctx, xb_item *var, const xb_item *b);
/* The order of two compared values: -1 (less), 0 (equal), 1 (greater), or
 * XB_ORDER_UNORDERED when a number is NaN, which IEEE 754 orders with
 * nothing. xb_order_is tells whether an order satisfies a comparison that
 * holds for the orders it names: `<` is (1, 0, 0), `<=` (1, 1, 0), `=` and
 * `==` (0, 1, 0), `>=` (0, 1, 1), `>` (0, 0, 1); `!=` is not `=`. So every
 * comparison with NaN is false but `!=`. Shared by the runtime's operators
 * and the compiler's constant folding. */
#define XB_ORDER_UNORDERED 3
static inline int xb_order_double(double x, double y) {
  return x < y ? -1 : x > y ? 1 : x == y ? 0 : XB_ORDER_UNORDERED;
}
static inline int xb_order_is(int order, int less, int equal, int greater) {
  return (order == -1 && less) || (order == 0 && equal) || (order == 1 && greater);
}

/* The bit operators & | ^^ << >> and ~ (xb_bit_apply's rules; numbers are
 * taken as integers like the bit functions take them). */
void     xb_op_bitand(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_bitor(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_bitxor(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_shl(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_shr(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b);
void     xb_op_bitnot(xb_ctx *ctx, xb_item *r, const xb_item *a);

/* A double whose decimals are the current SET DECIMALS (constant-folded `/`,
 * `%` on doubles and `^`). */
void     xb_num_default_dec(xb_ctx *ctx, xb_item *r, double value);

/* Non-logical value used as a condition: raises the error, returns 0. */
int32_t  xb_cond_error(xb_ctx *ctx, const xb_item *a);
/* [ABI] The truth of the operand `a` of a .NOT. in a condition, `a` no
 * logical: an object whose class overloads .NOT. gives the negation of its
 * result's truth, 0 or 1 (the caller negates it back); a result that is no
 * logical, and anything but such an object, raise the condition's error:
 * XB_COND_NOT_FAILED, after which the caller unwinds, as after
 * xb_cond_error. */
#define XB_COND_NOT_FAILED 2
int32_t  xb_cond_not(xb_ctx *ctx, const xb_item *a);

/* Arrays (1-based). xb_array_new copies `n` items (consecutive frame slots). */
void     xb_array_new(xb_ctx *ctx, xb_item *r, uint32_t n, const xb_item *elems);
void     xb_op_index(xb_ctx *ctx, xb_item *r, const xb_item *base, const xb_item *idx);
void     xb_op_index_set(xb_ctx *ctx, const xb_item *base, const xb_item *idx, const xb_item *value);
/* A hash literal: `n` keys and values alternating in `kv` (2n consecutive
 * frame slots); a key that is not a string, a number or a date is an error. */
void     xb_hash_new(xb_ctx *ctx, xb_item *r, uint32_t n, const xb_item *kv);

/* Sends `message` (upper-cased; "_NAME" assigns the variable NAME) to argv[0]
 * with the arguments argv[1 .. argc-1]; argc is at least 1. */
void     xb_op_send(xb_ctx *ctx, xb_item *r, const char *message, uint32_t argc, xb_item *argv);

/* Write barrier after storing into element `index` of an array: for a value
 * that refers to a young object (to any object in a shared array) in an old
 * array, a large array records the element's card, another the whole array.
 * Compiled code that stores an element in place calls it for heap values only.
 * xb_gc_write_items is the barrier after storing items `from` .. `to` - 1: each
 * card they cover recorded when one of its items among them refers to a young
 * object (any object, shared); compiled code calls it when the array's state
 * byte is old and not recorded (xb_gc_needs_record). */
void     xb_gc_write_item(xb_array *a, size_t index);
void     xb_gc_write_items(xb_array *a, size_t from, size_t to);
/* [ABI] Temporary roots of a context, as many as nested calls need (a vector that grows; growing it is the only
 * allocation, and never a collection): C code, and compiled code while it makes a codeblock's cells. */
void     xb_gc_root_push(xb_ctx *ctx, xb_item *it);
void     xb_gc_root_pop(xb_ctx *ctx, unsigned n);

/* References. An item that designates another item is an XB_T_CELL (a
 * variable in a cell) or an XB_T_REF (an element); xBase code never sees one,
 * compiled code goes through it. The tags are consecutive, so compiled code
 * tests for both with one unsigned comparison.
 * A variable's own item is its frame slot or STATIC storage; it moves into a
 * cell when it is first shared (a LOCAL or parameter captured by a codeblock,
 * any variable passed by reference). A LOCAL or parameter that holds the
 * reference of a FOR EACH loop is not moved: a codeblock that captures it
 * gets the current element, @var the loop's reference itself, and the
 * variable stays the loop's.
 * xb_cell_of returns the cell a codeblock captures for the variable whose own
 * item is `var` (`is_static`: a STATIC's, shared storage once threads run);
 * xb_ref_of stores in `r` the reference an argument @var passes (`is_static`:
 * a STATIC, always the variable itself);
 * xb_ref_elem the one @base[idx] passes, with the checks of xb_op_index.
 * A cell may hold an XB_T_REF (a FOR EACH variable); an element never holds
 * either. Compiled code reads and writes a local cell's value in place (a
 * cell's value is at offset 0, its write barrier inline); everything else (a
 * shared cell, an element) goes through xb_ref_load and xb_ref_store, given
 * the item's type (XB_T_CELL or XB_T_REF) and pointer: the whole item, under
 * the object's counter or lock when it is shared, its write barrier made (a
 * bound error if the element is gone). With the type XB_T_NIL the pointer is a
 * STATIC's own item, in the program's storage: read and written whole under
 * its stripe, through the cell or element it holds (xb_storage_shared). */
xb_cell *xb_cell_of(xb_ctx *ctx, xb_item *var, uint32_t is_static);
/* A new cell holding a copy of `value`: a codeblock's capture of a variable by its value (one never assigned after
 * the block is made), which the block alone refers to. */
xb_cell *xb_cell_new(xb_ctx *ctx, const xb_item *value);
/* [ABI] Nonzero once a second thread has attached: the program's storage (the STATICs, the class variables, the memory
 * variables visible then) is shared from then on (docs/concurrency.md, publication), so compiled code reads and writes
 * a STATIC through xb_ref_load and xb_ref_store with the type XB_T_NIL. Set while every other thread is stopped. */
extern uint32_t xb_storage_shared;
void     xb_ref_load(xb_ctx *ctx, uint32_t type, void *target, xb_item *dst);
void     xb_ref_store(xb_ctx *ctx, uint32_t type, void *target, const xb_item *v);
void     xb_ref_of(xb_ctx *ctx, xb_item *r, xb_item *var, uint32_t is_static);
void     xb_ref_elem(xb_ctx *ctx, xb_item *r, const xb_item *base, const xb_item *idx);

/* FOR EACH: a collection's length (-1 after an error). The loop works on a
 * base item: the variable's cell when it is shared, else `var`, its own item.
 * `in_cell` comes from xb_each_shared, when the loop starts (for a STATIC, at
 * every call: it is one variable for everyone; once the program's storage is
 * shared, it moves into a cell then); a variable holding an element passed to
 * it by reference moves into a cell then. `how` has XB_EACH_IN_CELL for that,
 * and XB_EACH_STATIC for a STATIC (whose own item, shared storage once threads
 * run, is read and written whole). xb_each_enter saves the base's value in
 * `saved` and puts a reference to the collection there; xb_each_move points it
 * at element `idx` (1-based); xb_each_leave restores the saved value. */
#define XB_EACH_IN_CELL 1u
#define XB_EACH_STATIC  2u
int64_t  xb_enum_len(xb_ctx *ctx, const xb_item *coll);
/* What a FOR EACH loop goes through, in `r`, once before it starts: the
 * collection itself, or for an object its enumerator (GetEnumerator(), else
 * the object when it answers MoveNext and Current, after Reset() when it has
 * one); with `descend`, that enumerator's elements in an array. */
void     xb_each_source(xb_ctx *ctx, xb_item *r, const xb_item *coll, uint32_t descend);
uint32_t xb_each_shared(xb_ctx *ctx, xb_item *var, uint32_t is_static);
void     xb_each_enter(xb_ctx *ctx, xb_item *saved, xb_item *var, uint32_t how, const xb_item *coll);
void     xb_each_move(xb_ctx *ctx, xb_item *var, uint32_t how, int64_t idx);
void     xb_each_leave(xb_item *var, uint32_t how, const xb_item *saved);
/* FOR EACH k => v: the key of the hash entry at `idx` (1-based), the index
 * itself for an array or a string. */
void     xb_each_key(xb_ctx *ctx, xb_item *r, const xb_item *coll, int64_t idx);

/* SWITCH: the value must be an integer or a string (else an error, whose
 * handler may substitute another value); xb_switch_check stores in `r` the
 * value the CASEs match exactly. */
void     xb_switch_check(xb_ctx *ctx, xb_item *r, const xb_item *value);
int32_t  xb_switch_match(const xb_item *value, const xb_item *c);

/* Whether argument position k is in `refs`, a mask of the positions that
 * receive references as passed (bit k: position k, bit 31: position 31 and
 * after); the others receive values. */
static inline int xb_refs_take(uint32_t refs, uint32_t k) { return (int)((refs >> (k < 31 ? k : 31)) & 1u); }

/* `...` in a call, a send or an array literal: copies the `n` items of `rest`
 * (the arguments the function received past its parameters) to `dst`, where
 * they are the list's positions `at` and on. A reference goes as it is to a
 * position in `refs` (xb_refs_take) and as its value elsewhere. `dst` may be
 * `rest` itself. Returns 0 when a reference's target is gone and the error
 * asks to unwind. */
int32_t  xb_args_rest(xb_ctx *ctx, xb_item *dst, xb_item *rest, uint32_t n, uint32_t at, uint32_t refs);

/* Modules. A compiled module registers, before main(), the function that
 * initializes its STATICs (which become GC roots) and its INIT and EXIT
 * procedures: `procs` holds `ninit` INIT procedures, then `nexit` EXIT ones,
 * each in source order. xb_program_run (called by the start module's
 * xb_app_main) runs the STATICs' initializations, ErrorSys() (found by name:
 * the program's own, else the runtime's), the INIT procedures (module by
 * module in registration order, each module's from its last; they receive
 * the command-line arguments), the start function, then the EXIT procedures
 * (module by module, each module's in order), also after a QUIT, a BREAK or
 * an error that ended the program. A request to unwind stops the
 * initializations, ErrorSys() and the INIT procedures (the start function does
 * not run) and the EXIT procedures. `symbols` are the module's public
 * functions, by upper-cased name, for lookups by name at run time (Do()). */
typedef void (*xb_module_init)(xb_ctx *ctx);
typedef struct xb_symbol {
  const char *name;
  xb_func fn;
} xb_symbol;
/* [ABI] What a function reference designates (@Name(), an XB_T_SYMBOL item's
 * v.p): the function's upper-cased name, its entry, and whether it is a
 * runtime function (written in C), which receives references only where
 * `byref` has a bit (bit k: argument k, the last bit for the rest); a compiled
 * function receives them all. Compiled code emits one, constant, for each
 * function it references; the symbol table holds one for each name (macros).
 * xb_funcref_call calls it with arguments, as Eval(), Do() and :exec() do. */
typedef struct xb_funcref {
  const char *name;
  xb_func fn;
  uint32_t native;
  uint32_t byref;
} xb_funcref;
void xb_funcref_call(xb_ctx *ctx, xb_item *ret, const xb_funcref *f, uint32_t argc, xb_item *argv);
/* The arguments the function receives as references (bits, as `byref`). */
static inline uint32_t xb_funcref_refs(const xb_funcref *f) { return f->native ? f->byref : UINT32_MAX; }

/* [ABI] The FFI (docs/ffi.md, rtl/ffi.c): what the thunk the compiler makes of an EXTERN C FUNCTION calls. `fn` is
 * the function's name as errors show it, `argc` and `argv` the thunk's own; argument `k` past `argc` is NIL, and one
 * that is a reference gives the value it designates.
 * xb_ffi_symbol: the address of a LIBRARY function, found once and kept in `*slot` (the library loaded the first
 * time); NULL with the error raised (EG_OPEN, EG_NOFUNC) and its result in `ret` when there is none. `file` is the
 * libraries to load, tried in order until one loads (its symbol looked for there only), and `symbol` the names to look
 * for in order (a STDCALL function's decorated names): each ended by a NUL, the list by an empty one.
 * The conversions of an argument, into `*out`: 1, or 2 when `*out` is memory the thunk gives to xb_ffi_free after
 * the call (a copy of a string's bytes), or 0 with the argument error raised (its result in `ret`). NIL is 0, NULL or
 * .F.; an integer type takes a number (xb_num_to_c_bits: a double toward zero, an unsigned integer as its bits),
 * `is_unsigned` one up to 2^64 - 1; a DOUBLE or FLOAT a number; a BOOL or BOOLEAN a logical; a pointer (`pointee` the
 * type a POINTER TO points at, NULL for a POINTER) a POINTER, an owned pointer, a structure's or C array's object of
 * the pointee's type (rtl/cstruct.c; the owner itself, `callee`, takes an owned one: the collector does not free it);
 * CSTRING, BUFFER and WSTRING a string or a POINTER, CSTRING the string's own bytes unless `copy` (a BLOCKING call's,
 * a reference's) or a view's, BUFFER and WSTRING always a copy (WSTRING in UTF-16, from the codepage). No conversion
 * allocates collected memory (a structure's object has its memory from the start): no collection moves the bytes one
 * gave before the call.
 * xb_ffi_give_*: the xBase value of a C value, into `to` (`is_unsigned`: an unsigned integer, XB_T_UINT, for the
 * unsigned 64-bit and pointer-sized types, every target alike; NULL is NIL). A pointer with a `pointee` becomes an
 * object of that type over the memory it points at (rtl/cstruct.c). A pointer with a `release` becomes an
 * owned pointer (an OwnedPointer object): `release(p)` calls the owner, at oPointer:Release() or once the collector
 * finds the object unreachable, whichever comes first, and never twice.
 * xb_ffi_out stores `v` into argument `k` when it is a reference (@); xb_ffi_out_buffer the bytes C left in a BUFFER's
 * copy, as many as the string had; xb_ffi_out_pointer the pointer C left in an `@` pointer parameter (`pointee`, and
 * `release` and `owner` for OWNED BY, as xb_ffi_give_pointer takes them): the variable keeps the structure's or array's
 * object C was given the address of when C left it, and an address inside memory an owned pointer has already (the
 * variable's: C gave it back, or a part of it) becomes a value that owned pointer keeps, never one of a second owner.
 * xb_ffi_blocking runs a BLOCKING call (`fn`, the thunk's, with its frame) as xb_blocking_run does (platform.h). */
typedef void (*xb_ffi_release)(void *p);

/* [ABI] The C types (docs/ffi.md): the compiler's CType (common/CTypes.h) numbers its scalar ones so, and a type's
 * descriptor (xb_ctype) names them by these. BOOL is C's int (Windows' BOOL), BOOLEAN C's 1-byte bool. */
enum {
  XB_CTYPE_VOID, XB_CTYPE_INT8, XB_CTYPE_INT16, XB_CTYPE_INT32, XB_CTYPE_INT64, XB_CTYPE_UINT8, XB_CTYPE_UINT16,
  XB_CTYPE_UINT32, XB_CTYPE_UINT64, XB_CTYPE_SHORT, XB_CTYPE_USHORT, XB_CTYPE_INT, XB_CTYPE_UINT, XB_CTYPE_LONG,
  XB_CTYPE_ULONG, XB_CTYPE_LONGLONG, XB_CTYPE_ULONGLONG, XB_CTYPE_SIZE_T, XB_CTYPE_SSIZE_T, XB_CTYPE_INTPTR,
  XB_CTYPE_UINTPTR, XB_CTYPE_FLOAT, XB_CTYPE_DOUBLE, XB_CTYPE_BOOL, XB_CTYPE_BOOLEAN, XB_CTYPE_CSTRING,
  XB_CTYPE_WSTRING, XB_CTYPE_BUFFER, XB_CTYPE_POINTER,
  XB_CTYPE_SCALARS_,                 /* the scalar types' count */
  XB_CTYPE_RECORD = XB_CTYPE_SCALARS_, /* a STRUCTURE or a UNION */
  XB_CTYPE_ARRAY,                    /* `count` of `element` */
  XB_CTYPE_TYPED,                    /* POINTER TO `element` */
  XB_CTYPE_CALLBACK                  /* an EXTERN C CALLBACK: a pointer to a C function, of its trampolines */
};
/* The integer types; those whose values C keeps unsigned; those whose values xBase gives as unsigned integers
 * (XB_T_UINT), every target alike: the 64-bit ones and those of a pointer's width on some (ULONG, SIZE_T, UINTPTR),
 * the narrower unsigned ones plain integers. The compiler's tests of its CType are these. */
static inline int xb_ctype_is_integer(uint32_t k) { return k >= XB_CTYPE_INT8 && k <= XB_CTYPE_UINTPTR; }
static inline int xb_ctype_gives_unsigned(uint32_t k) {
  return k == XB_CTYPE_UINT64 || k == XB_CTYPE_ULONGLONG || k == XB_CTYPE_ULONG || k == XB_CTYPE_SIZE_T ||
         k == XB_CTYPE_UINTPTR;
}
static inline int xb_ctype_is_unsigned(uint32_t k) {
  return xb_ctype_gives_unsigned(k) || k == XB_CTYPE_UINT8 || k == XB_CTYPE_UINT16 || k == XB_CTYPE_UINT32 ||
         k == XB_CTYPE_USHORT || k == XB_CTYPE_UINT;
}
#define XB_CTYPE_UNION  1u /* xb_ctype.flags (a RECORD's): a UNION (every field at 0) */
#define XB_CTYPE_OPAQUE 2u /* an OPAQUE STRUCTURE: no fields, no size: a pointer's pointee alone */
#define XB_CTYPE_STDCALL 4u /* a CALLBACK of 32-bit Windows' STDCALL */
#define XB_CALLBACK_CELL 8u /* the bytes of a cell of a trampoline's arguments and result (xb_callback_invoke) */
/* [ABI] A C type's descriptor, which the compiler lays out for the target (sizes and offsets from its DataLayout) and
 * emits as data of the module (its `cls` the runtime's): a scalar of `kind`, a RECORD's `count` fields (`fields`, in
 * declaration order) and `name`, an ARRAY's `count` elements of `element`, a TYPED pointer's pointee `element` (NULL:
 * none, void). `size` is C's sizeof. The runtime makes one class per RECORD name (rtl/cstruct.c), whose objects are its
 * values. A CALLBACK's (`size` a pointer's): its `count` parameters (`fields`: each one's offset in the block of
 * XB_CALLBACK_CELL cells its trampoline passes, xb_callback_invoke), its result `element` (NULL: none), `name`, its
 * flag XB_CTYPE_STDCALL, and its `slots` trampolines (`code`, C functions of its type, each bound to one slot of its
 * class: rtl/callback.c). */
typedef struct xb_ctype xb_ctype;
typedef struct xb_cfield {
  const char *name;          /* upper-cased */
  uint64_t offset;
  const xb_ctype *type;
} xb_cfield;
struct xb_ctype {
  uint32_t kind;             /* XB_CTYPE_* */
  uint32_t flags;            /* XB_CTYPE_UNION, XB_CTYPE_OPAQUE, XB_CTYPE_STDCALL */
  uint64_t size;
  uint64_t count;
  const xb_ctype *element;
  const xb_cfield *fields;
  const char *name;
  void *cls;                 /* the runtime's: a RECORD's or CALLBACK's class (xb_cstruct_register; NULL: a clash) */
  void *const *code;         /* a CALLBACK's trampolines, `slots` of them; else NULL */
  uint64_t slots;            /* a CALLBACK's slots; else 0 */
};
/* [ABI] The records whose descriptors a module emits (each STRUCTURE, UNION or CALLBACK it lays out), registered by
 * its constructor before the program runs: one class per name, every declaration of it describing the same type (else
 * using one of a later module is BASE/9060), an OPAQUE one any (the full one's fields its class's then). */
void  xb_cstruct_register(xb_ctype **records, uint32_t n);
/* [ABI] NAME() of a STRUCTURE or UNION: a new object of its record's class, its memory made zeroed (:New( ... ) sets
 * the fields in order); of a CALLBACK, a callback object, bound to a slot by :New( bTarget ). */
void  xb_cstruct_new(xb_ctx *ctx, xb_item *ret, const xb_ctype *record);
/* [ABI] A STRUCTURE a C function returns by value: a new object of it whose memory is a copy of `bytes`. */
void  xb_cstruct_copy(xb_ctx *ctx, xb_item *ret, const xb_ctype *record, const void *bytes);
void *xb_ffi_symbol(xb_ctx *ctx, xb_item *ret, void **slot, const char *file, const char *symbol, const char *fn,
                    uint32_t argc, xb_item *argv);
int   xb_ffi_int(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                 uint32_t is_unsigned, int64_t *out);
int   xb_ffi_double(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, double *out);
int   xb_ffi_bool(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, int32_t *out);
int   xb_ffi_pointer(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                     const xb_ctype *pointee, const void *callee, void **out);
int   xb_ffi_cstring(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                     uint32_t copy, const char **out);
int   xb_ffi_buffer(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, char **out);
int   xb_ffi_wstring(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                     uint16_t **out);
void  xb_ffi_free(void *p);
/* [ABI] Callbacks (rtl/callback.c, docs/ffi.md): xb_ffi_callback converts argument `k` for a parameter of CALLBACK `cb`
 * into the C function to pass: 1, or 2 with `*token` set (a codeblock or a function reference, bound to a slot for the
 * call alone: the thunk gives it back after the call, xb_ffi_callback_done), or 0 with the argument error raised.
 * xb_ffi_enter, before a C call, makes `ctx` the context callbacks on the thread run in (the one it replaces returned);
 * xb_ffi_leave, after it, puts that one back (an unwind a callback left, an error, BREAK or QUIT, stays pending: the
 * thunk returns with it, after the result and the `@` parameters were given, owned pointers among them).
 * xb_callback_invoke is a trampoline's body: slot `slot` of `cb` called with the arguments in the cells of `args` (each
 * in the first bytes of its XB_CALLBACK_CELL, as its C type) and its result written to `result` (zeroes when none can
 * be: the slot free, an error). */
int   xb_ffi_callback(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                      const xb_ctype *cb, void **out, void **token);
void  xb_ffi_callback_done(void *token);
void *xb_ffi_enter(xb_ctx *ctx);
void  xb_ffi_leave(void *previous);
void  xb_callback_invoke(const xb_ctype *cb, uint32_t slot, void *args, void *result);
void  xb_ffi_give_int(xb_item *to, int64_t v, uint32_t is_unsigned);
void  xb_ffi_give_double(xb_ctx *ctx, xb_item *to, double v);
void  xb_ffi_give_bool(xb_item *to, int32_t v);
void  xb_ffi_give_pointer(xb_ctx *ctx, xb_item *to, void *p, const xb_ctype *pointee, xb_ffi_release release,
                          const void *owner);
void  xb_ffi_give_cstring(xb_item *to, const char *s);
void  xb_ffi_give_wstring(xb_ctx *ctx, xb_item *to, const uint16_t *w);
void  xb_ffi_out(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, const xb_item *v);
void  xb_ffi_out_buffer(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, const char *bytes);
void  xb_ffi_out_pointer(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, void *p, const xb_ctype *pointee,
                         xb_ffi_release release, const void *owner);
void  xb_ffi_blocking(void (*fn)(void *), void *frame);
/* [ABI] The name of a memory variable a module uses (PRIVATE, PUBLIC,
 * PARAMETERS, MEMVAR, M->, an undeclared name): one per name and module,
 * numbered by the runtime when the module registers (`memvars`). */
typedef struct xb_memvar {
  const char *name;         /* upper-cased */
  uint32_t id;              /* set by xb_module_register */
} xb_memvar;
/* [ABI] A module's level, which orders the modules whatever order the system runs their constructors in: a module of
 * the runtime is 0, one of an xbase library 1 + the highest level of the libraries it uses (its module file's
 * `level`), one of the program XB_LEVEL_PROGRAM. Modules initialize (STATICs, then INIT procedures) from the lowest
 * level up and run their EXIT procedures from the highest down, registration order within a level; of the functions
 * (and classes) of one name, the highest level's is the name's (the program's over a library's). */
#define XB_LEVEL_PROGRAM UINT32_MAX
void     xb_module_register(xb_module_init init, xb_item *statics, uint32_t nstatics, const xb_func *procs,
                            uint32_t ninit, uint32_t nexit, const xb_symbol *symbols, uint32_t nsymbols,
                            xb_memvar *memvars, uint32_t nmemvars, uint32_t level);

/* Memory variables (core/memvar.c), per context. The name designates the
 * variable visible now: the latest PRIVATE of that name still alive (one
 * created by an activation running now), else the PUBLIC. A PRIVATE ends with
 * the activation (function or codeblock call) that created it: one that may
 * create some takes the mark at its start and releases to it at its end, also
 * when it unwinds, and the variables the PRIVATEs hid show again. Errors and
 * requests to unwind are in the pending flag, as for the operators.
 * - get: the value; no variable is error 1003 (Variable does not exist),
 *   which its block may retry. ref: what an argument @name passes, the same way.
 * - set: assigns it; with none visible, a PRIVATE of the activation running
 *   now is created first (PRIVATEs nest: the latest are its own).
 * - private: PRIVATE name: a new variable (NIL), unless the activation, whose
 *   mark is `mark`, has one of that name already. public: PUBLIC name: a new
 *   variable (.F.), unless one of that name is visible.
 * - param: PARAMETERS: a PRIVATE of the activation holding `arg`, the
 *   variable itself when it was passed by reference. */
uint32_t xb_mv_mark(xb_ctx *ctx);
void     xb_mv_release(xb_ctx *ctx, uint32_t mark);
void     xb_mv_get(xb_ctx *ctx, xb_item *r, const xb_memvar *m);
void     xb_mv_ref(xb_ctx *ctx, xb_item *r, const xb_memvar *m);
void     xb_mv_set(xb_ctx *ctx, const xb_memvar *m, const xb_item *v);
void     xb_mv_private(xb_ctx *ctx, const xb_memvar *m, uint32_t mark);
void     xb_mv_public(xb_ctx *ctx, const xb_memvar *m);
void     xb_mv_param(xb_ctx *ctx, const xb_memvar *m, const xb_item *arg);
void     xb_program_run(xb_ctx *ctx, xb_func start, uint32_t argc, xb_item *argv);

/* [ABI] Fields of work areas (rdd/field.c). A field reference of compiled code has its own cache, zeroed: the table
 * where it last found the field (the work area's generation) and the field's position there, in one 64-bit word read
 * and written at once (threads share it; the compiler aligns it to 8 bytes), so a reference to the same table looks
 * for nothing. get and set reach the field `name` of the work area of `alias` (NULL: the current
 * one), or of the one the item `area`, when not NULL, names (an alias or a number); a missing alias (1002) or field
 * (1003) is an error the block may retry; on the blank record after the last a write does nothing. mv_field reads
 * an undeclared name: the current work area's field of that name, else the memory variable, else the WorkArea object
 * of the open area of that alias, else the error of xb_mv_get. */
#ifdef __cplusplus
#define XB_ALIGN8 alignas(8)
#else
#define XB_ALIGN8 _Alignas(8)
#endif
typedef struct xb_field_cache {
  XB_ALIGN8 uint64_t key; /* the runtime's (rdd/field.c); compiled code only makes it, zero */
} xb_field_cache;
void     xb_field_get(xb_ctx *ctx, xb_item *r, const xb_item *area, const char *alias, const char *name,
                      xb_field_cache *cache);
void     xb_field_set(xb_ctx *ctx, const xb_item *area, const char *alias, const char *name, xb_field_cache *cache,
                      const xb_item *v);
void     xb_mv_field(xb_ctx *ctx, xb_item *r, const xb_memvar *m, xb_field_cache *cache);

/* [ABI] Classes compiled from xBase (types/class.c). A module describes each
 * of its classes (xb_class_def) and registers them when it registers
 * (xb_classes_register; a STATIC class, XB_CLASS_STATIC, is not registered:
 * it is known to its module only). A parent is the module's own class when it
 * has one of that name (`def`), else the class registered under the name,
 * found when the class is first used. A method is a function of the xBase
 * convention whose argv[0] is the object (Self); a variable is read by its
 * name as a message and assigned by "_NAME", an ACCESS method answers "NAME"
 * and an ASSIGN one "_NAME". A class variable (`classVars`) holds one value
 * for the class, another for each subclass, unless it is XB_MEMBER_SHARED:
 * then the class and its subclasses share it. A member's `flags`: the scope
 * (XB_SCOPE_*), and XB_MEMBER_READONLY for a variable assigned as if one
 * scope narrower (EXPORTED as PROTECTED, PROTECTED as HIDDEN). The friends (classes, whose own
 * methods, and functions, which with the codeblocks they make) reach the
 * class's HIDDEN and PROTECTED members and assign its READONLY ones. `init`
 * returns an array with the initial values (INIT) of the variables, then of
 * the class variables, evaluated once, the first time the class is used; each
 * new object gets its own copy of an array or a hash, each subclass the value
 * itself. `destructor` (a method of no arguments) runs once an object of the
 * class, or of a subclass, is unreachable. `interfaces` names the interfaces
 * the class implements (IMPLEMENTS; their `def` the module's own, else NULL):
 * an interface is a def of XB_CLASS_INTERFACE whose methods (no `fn`) are the
 * messages it requires and whose parents are the interfaces it inherits.
 * XB_MEMBER_ABSTRACT marks a method declared without a body (its `fn` raises
 * the error), XB_MEMBER_FINAL one no subclass may declare again. A class makes
 * objects when it is not ABSTRACT and breaks none of those rules
 * (xb_class_check, xbclass.h). `runtime` is the runtime's, NULL until then. */
#define XB_SCOPE_EXPORTED   0u
#define XB_SCOPE_PROTECTED  1u  /* the class's methods and its subclasses' */
#define XB_SCOPE_HIDDEN     2u  /* the class's own methods */
#define XB_SCOPE_MASK       3u
#define XB_MEMBER_READONLY  4u
#define XB_MEMBER_SHARED    8u  /* a class variable whose subclasses share it */
#define XB_MEMBER_ABSTRACT  16u /* a method without a body: a subclass that makes objects implements it */
#define XB_MEMBER_FINAL     32u /* a method no subclass declares again */
#define XB_MEMBER_ACCESS    64u /* an ACCESS method (reflection's MEMBER_ACCESS: a property) */
#define XB_CLASS_STATIC     1u  /* xb_class_def flags: STATIC CLASS */
#define XB_CLASS_SCALAR     2u  /* SCALAR CLASS: the class of the values of a type, named as ClassName() names it */
#define XB_CLASS_RUNTIME    4u  /* a class of the runtime (xbc --runtime): a program's SCALAR CLASS of a type answers
                                   first, whatever order the modules register in */
#define XB_CLASS_ABSTRACT   8u  /* ABSTRACT CLASS: it makes no objects (its subclasses do) */
#define XB_CLASS_FINAL      16u /* FINAL CLASS: no class inherits from it */
#define XB_CLASS_INTERFACE  32u /* INTERFACE: the messages a class that IMPLEMENTS it answers; no objects, no
                                   parent of a class */
/* What ClassName() gives for values that are not objects: the names of the types' classes (SCALAR CLASS). */
#define XB_TYPE_NAME_NIL       "NIL"
#define XB_TYPE_NAME_LOGICAL   "LOGICAL"
#define XB_TYPE_NAME_NUMERIC   "NUMERIC"
#define XB_TYPE_NAME_CHARACTER "CHARACTER"
#define XB_TYPE_NAME_ARRAY     "ARRAY"
#define XB_TYPE_NAME_BLOCK     "BLOCK"
#define XB_TYPE_NAME_DATE      "DATE"
#define XB_TYPE_NAME_HASH      "HASH"
#define XB_TYPE_NAME_SYMBOL    "SYMBOL"
#define XB_TYPE_NAME_POINTER   "POINTER"
/* The class name of a type's values (one of the above), or NULL for a tag no value shows (a cell, a reference) or an
 * object (its own class). */
static inline const char *xb_type_class_name(uint32_t type) {
  switch (type) {
  case XB_T_NIL: return XB_TYPE_NAME_NIL;
  case XB_T_LOGICAL: return XB_TYPE_NAME_LOGICAL;
  case XB_T_INT: case XB_T_DOUBLE: case XB_T_UINT: return XB_TYPE_NAME_NUMERIC;
  case XB_T_STRING: return XB_TYPE_NAME_CHARACTER;
  case XB_T_ARRAY: return XB_TYPE_NAME_ARRAY;
  case XB_T_BLOCK: return XB_TYPE_NAME_BLOCK;
  case XB_T_DATE: return XB_TYPE_NAME_DATE;
  case XB_T_HASH: return XB_TYPE_NAME_HASH;
  case XB_T_SYMBOL: return XB_TYPE_NAME_SYMBOL;
  case XB_T_POINTER: return XB_TYPE_NAME_POINTER;
  default: return NULL;
  }
}
/* The names of the value types an AS declaration writes, which the compiler's parser reads and reflection's forms
 * write (docs/runtime.md#reflection): each name, the name a reflection form gives it (synonyms written as one), and the
 * tags of the values it holds (0: ANY, any value). NULL past the last one. */
typedef struct xb_type_name {
  const char *name;
  const char *canonical;
  uint32_t tags;
} xb_type_name;
static inline const xb_type_name *xb_type_name_at(size_t k) {
  static const xb_type_name names[] = {
      {XB_TYPE_NAME_NIL, XB_TYPE_NAME_NIL, 1u << XB_T_NIL},
      {XB_TYPE_NAME_LOGICAL, XB_TYPE_NAME_LOGICAL, 1u << XB_T_LOGICAL},
      {"INTEGER", "INTEGER", 1u << XB_T_INT},
      {"DOUBLE", "DOUBLE", 1u << XB_T_DOUBLE},
      {"UNSIGNED", "UNSIGNED", 1u << XB_T_UINT},
      {XB_TYPE_NAME_NUMERIC, XB_TYPE_NAME_NUMERIC, (1u << XB_T_INT) | (1u << XB_T_DOUBLE)},
      {XB_TYPE_NAME_CHARACTER, XB_TYPE_NAME_CHARACTER, 1u << XB_T_STRING},
      {"STRING", XB_TYPE_NAME_CHARACTER, 1u << XB_T_STRING},
      {XB_TYPE_NAME_DATE, XB_TYPE_NAME_DATE, 1u << XB_T_DATE},
      {XB_TYPE_NAME_ARRAY, XB_TYPE_NAME_ARRAY, 1u << XB_T_ARRAY},
      {XB_TYPE_NAME_HASH, XB_TYPE_NAME_HASH, 1u << XB_T_HASH},
      {XB_TYPE_NAME_BLOCK, XB_TYPE_NAME_BLOCK, 1u << XB_T_BLOCK},
      {"CODEBLOCK", XB_TYPE_NAME_BLOCK, 1u << XB_T_BLOCK},
      {"OBJECT", "OBJECT", 1u << XB_T_OBJECT},
      {"CLASS", "CLASS", 1u << XB_T_OBJECT}, /* CLASS name */
      {XB_TYPE_NAME_SYMBOL, XB_TYPE_NAME_SYMBOL, 1u << XB_T_SYMBOL},
      {XB_TYPE_NAME_POINTER, XB_TYPE_NAME_POINTER, 1u << XB_T_POINTER},
      {"ANY", "ANY", 0},
      {"USUAL", "ANY", 0},
      {"ANYTYPE", "ANY", 0},
  };
  return k < sizeof names / sizeof names[0] ? &names[k] : NULL;
}
/* The type of a name in upper case, or NULL when it is no type's. */
static inline const xb_type_name *xb_type_name_find(const char *name) {
  const xb_type_name *t = NULL;
  for (size_t k = 0; (t = xb_type_name_at(k)) != NULL && strcmp(t->name, name) != 0; ++k) continue;
  return t;
}
/* Reflection (rtl/objects.c) reads a member's name as declared (`spelled`; NULL when it is the message itself), its
 * AS type's form (`type`: the type's names in upper case, CLASS followed by the class's name as written, ARRAY OF
 * type, alternatives joined by `|`; NULL without one), the classes of its module that the form names (`typeClasses`:
 * each CLASS name the compiler found among the module's own classes, a STATIC CLASS too, once, which ObjFromClass()
 * makes for the member) and its ATTRIBUTE list (`attributes`: 1 + the list's position in the array the class's
 * `attributes` function returns, an array of lists, each an array of { cName, aArgs }; 0 for none). */
typedef struct xb_class_var_def {
  const char *name;         /* upper-cased */
  uint32_t flags;
  uint32_t attributes;
  const char *spelled;
  const char *type;
  struct xb_class_def *const *typeClasses;
  uint32_t ntypeClasses;
} xb_class_var_def;
typedef struct xb_class_param_def {
  const char *spelled;
  const char *type;
} xb_class_param_def;
typedef struct xb_class_method_def {
  const char *message;      /* upper-cased; "_NAME" for an ASSIGN */
  xb_func fn;
  uint32_t flags;
  uint32_t nparams;         /* those `direct` takes, Self first */
  xb_direct direct;         /* the method's direct entry, or NULL */
  uint32_t direct_kind;     /* how `direct` returns: XB_SEND_DIRECT (into `ret`) or XB_SEND_DIRECT_WORDS */
  uint32_t attributes;
  const char *spelled;
  const char *type;         /* what it returns */
  const xb_class_param_def *params; /* its parameters as its declaration names them */
  uint32_t nparamDefs;
  struct xb_class_def *const *typeClasses;
  uint32_t ntypeClasses;
} xb_class_method_def;
typedef struct xb_class_parent {
  const char *name;         /* upper-cased */
  struct xb_class_def *def; /* the module's own class of the name, else NULL */
} xb_class_parent;
typedef struct xb_class_def {
  const char *name;         /* upper-cased */
  const xb_class_parent *parents;
  uint32_t nparents;
  const xb_class_var_def *vars;
  uint32_t nvars;
  const xb_class_method_def *methods;
  uint32_t nmethods;
  const xb_class_var_def *classVars;
  uint32_t nclassVars;
  const char *const *friendClasses;   /* upper-cased names */
  uint32_t nfriendClasses;
  const char *const *friendFunctions;
  uint32_t nfriendFunctions;
  xb_func init;             /* NULL: every variable starts as NIL */
  xb_func destructor;       /* DESTRUCTOR, or NULL */
  const xb_class_parent *interfaces; /* IMPLEMENTS */
  uint32_t ninterfaces;
  uint32_t flags;           /* XB_CLASS_* */
  void *runtime;
  void *make;               /* an xb_class_make once compiled code may make the class's objects itself, else NULL */
  xb_func attributes;       /* returns the ATTRIBUTE lists of the class and its members, or NULL: none */
  uint32_t classAttributes; /* the class's own list, as a member's `attributes` */
} xb_class_def;
/* [ABI] How a new object of a class is made, which the runtime publishes (a release store into xb_class_def.make)
 * once the class is ready, when making one takes nothing but memory (no destructor, not ABSTRACT, no rule broken, and
 * every initial value that each object copies an empty array): an object (XB_GC_OBJECT) whose `cls` is `cls`, `nvars`
 * `nvars`, and variables a copy of the `nvars` items at `model`, but for the `nempty` slots at `empty`, which each
 * hold a new empty array (XB_ELEMS_NIL) while the model's array there is empty still (an INIT value the program may
 * hold and fill: the runtime copies what it holds then). Compiled code reads it (an acquire load) and makes the object
 * and its arrays in the thread's hole (xb_tlab) when they fit, else calls xb_class_instance, which does the rest. */
typedef struct xb_class_make {
  const struct xb_class *cls;
  const xb_item *model;
  uint32_t nvars;
  uint32_t nempty;
  const uint32_t *empty;
} xb_class_make;
void     xb_classes_register(xb_class_def *defs, uint32_t n, uint32_t level);
/* The class function NAME(): a new object of the class, its variables at their
 * initial values (:New() then initializes it). */
void     xb_class_instance(xb_ctx *ctx, xb_item *r, xb_class_def *def);
/* The messages of the operators a class overloads (OPERATOR "+" ...): an
 * object that is the left (or only) operand receives the right operand as its
 * argument; [] receives the index, and the value when it assigns. "u-" is
 * unary minus (OPERATOR "-" UNARY); .AND. and .OR. receive the right side's
 * value, which they evaluate only for an object with the operator. None is a
 * name a method can have. */
#define XB_OPERATOR_ADD      "+"
#define XB_OPERATOR_SUB      "-"
#define XB_OPERATOR_MUL      "*"
#define XB_OPERATOR_DIV      "/"
#define XB_OPERATOR_MOD      "%"
#define XB_OPERATOR_POW      "^"
#define XB_OPERATOR_EQ       "="
#define XB_OPERATOR_EXACT_EQ "=="
#define XB_OPERATOR_NE       "!="
#define XB_OPERATOR_LT       "<"
#define XB_OPERATOR_LE       "<="
#define XB_OPERATOR_GT       ">"
#define XB_OPERATOR_GE       ">="
#define XB_OPERATOR_IN       "$"
#define XB_OPERATOR_NOT      "!"
#define XB_OPERATOR_INC      "++"
#define XB_OPERATOR_DEC      "--"
#define XB_OPERATOR_INDEX    "[]"
#define XB_OPERATOR_NEG      "u-"
#define XB_OPERATOR_AND      ".AND."
#define XB_OPERATOR_OR       ".OR."
#define XB_OPERATOR_BITAND   "&"
#define XB_OPERATOR_BITOR    "|"
#define XB_OPERATOR_BITXOR   "^^"
#define XB_OPERATOR_SHL      "<<"
#define XB_OPERATOR_SHR      ">>"
#define XB_OPERATOR_BITNOT   "~"
/* [ABI] Whether `a` is an object whose class (as a cast shows it) overloads
 * operator `op` (an XB_OPERATOR_* message): .AND. and .OR. test it on their
 * left side before anything else. */
int      xb_class_has_operator(const xb_item *a, const char *op);
/* [ABI] A message sent by compiled code: from a method of class `from` (its scope decides what the method may reach,
 * and a variable is first the one `from` sees), or from elsewhere (NULL); with `super`, the method or variable of
 * `from`'s ancestors (Super:message). `cache` (NULL: none) is the send's own, zeroed storage, which the runtime fills:
 * the members the message reached for the classes (xb_object.cls) of the last XB_SEND_CACHE_WAYS objects of different
 * classes it went to, the most recent first (a polymorphic inline cache), so that the next message to an object of
 * one of those classes skips the lookup and the checks. Threads share it: `version` is odd while one changes it (a
 * sequence lock, types/class.c). Every field is pointer-sized: the compiler emits it as XB_SEND_CACHE_WORDS words.
 * For compiled code, which performs a way in place for an object sent to as itself (an item width of 0: no cast),
 * `kind` tells what the member is: XB_SEND_GET reads instance variable `slot` and XB_SEND_SET writes it (with the
 * argument) when the object is local (not shared); XB_SEND_METHOD calls `fn`, the method's function; XB_SEND_DIRECT
 * and XB_SEND_DIRECT_WORDS call `fn`, the method's direct entry (xb_direct), which takes as many parameters as the
 * send passes arguments (a send performed in place passes as many each time; one with `...` is never), and returns
 * into `ret` or its words; XB_SEND_OTHER is left to the runtime. `flags`, which the compiler sets: XB_SEND_COMPACT,
 * a send that performs the newest way only and calls a method through its function (the runtime then keeps
 * XB_SEND_METHOD for it). XB_SEND_CACHE_* are the word positions of each array's first way and of `flags`. */
#define XB_SEND_CACHE_WAYS 8
#define XB_SEND_CACHE_WORDS (2 + 5 * XB_SEND_CACHE_WAYS)
#define XB_SEND_CACHE_CLS 1
#define XB_SEND_CACHE_SLOT (1 + 2 * XB_SEND_CACHE_WAYS)
#define XB_SEND_CACHE_KIND (1 + 3 * XB_SEND_CACHE_WAYS)
#define XB_SEND_CACHE_FN (1 + 4 * XB_SEND_CACHE_WAYS)
#define XB_SEND_CACHE_FLAGS (1 + 5 * XB_SEND_CACHE_WAYS)
#define XB_SEND_COMPACT 1u
enum {
  XB_SEND_OTHER = 0,
  XB_SEND_GET = 1,
  XB_SEND_SET = 2,
  XB_SEND_METHOD = 3,
  XB_SEND_DIRECT = 4,
  XB_SEND_DIRECT_WORDS = 5
};
typedef struct xb_send_cache {
  size_t version;
  void *cls[XB_SEND_CACHE_WAYS];
  void *member[XB_SEND_CACHE_WAYS];
  size_t slot[XB_SEND_CACHE_WAYS];
  size_t kind[XB_SEND_CACHE_WAYS];
  size_t fn[XB_SEND_CACHE_WAYS]; /* an xb_func or xb_direct as an integer (uintptr_t) */
  size_t flags;
} xb_send_cache;

/* [ABI] Instance variable `slot` of object `obj` (an XB_T_OBJECT item), read into `r`, or assigned `v` (the value
 * also into `r`), when it may be shared: under its lock (core/shared.h). Compiled code calls them for a send resolved
 * when compiling (the object's class known) on a shared object; it reads and writes a local one in place. */
void     xb_op_object_get(xb_item *r, const xb_item *obj, uint32_t slot);
void     xb_op_object_set(xb_item *r, const xb_item *obj, uint32_t slot, const xb_item *v);

/* [ABI] An object, an instance of a class: its class (a runtime structure, types/types.h) and its instance
 * variables, `nvars` items in the class's order. Compiled code reads `cls`, and reads and writes the items in place. */
typedef struct xb_class xb_class;
typedef struct xb_object xb_object;
#ifndef __cplusplus /* a flexible array member (the compiler mirrors the layout itself) */
struct xb_object {
  const xb_class *cls;
  uint32_t nvars;
  xb_item vars[];
};
#endif
void     xb_op_send_from(xb_ctx *ctx, xb_item *r, const char *message, xb_class_def *from, uint32_t super,
                         xb_send_cache *cache, uint32_t argc, xb_item *argv);

/* [ABI] Generators (types/generator.c): a function with YIELD returns an
 * enumerator (xb_gen_new: `resume`, the function's resume function, and its
 * arguments, which become slots 1 .. argc of the resume function's frame);
 * the resume function, whose argument (frame slot 0) is the enumerator,
 * starts with xb_gen_restore (its frame's other `nslots` - 1 slots back from
 * the enumerator; the state to resume in: 0 at the start), saves them and the
 * element with xb_gen_yield before it returns .T. (`state` goes on after that
 * YIELD), and calls xb_gen_done before it returns .F. at the end. The
 * enumerator's variables, which compiled code reads and writes in place while
 * it is local (XB_GC_STATE_SHARED clear): the element the last step yielded;
 * the state to resume in (an integer, XB_GEN_ENDED once it has ended and while
 * a step runs); the frame between steps (always an array, whose item k is slot
 * k: the arguments until the first YIELD saves them all, nothing after the
 * end); the resume function. */
#define XB_GEN_CURRENT 0u
#define XB_GEN_STATE   1u
#define XB_GEN_FRAME   2u
#define XB_GEN_RESUME  3u
#define XB_GEN_VARS    4u
#define XB_GEN_ENDED   (-1)
extern const xb_class xb_generator_class; /* the class of every generator's enumerator */
void     xb_gen_new(xb_ctx *ctx, xb_item *r, xb_func resume, uint32_t argc, const xb_item *argv);
int32_t  xb_gen_restore(xb_ctx *ctx, const xb_item *gen, xb_item *slots, uint32_t nslots);
void     xb_gen_yield(xb_ctx *ctx, const xb_item *gen, const xb_item *slots, uint32_t nslots, uint32_t state,
                      const xb_item *value);
void     xb_gen_done(xb_ctx *ctx, const xb_item *gen);

/* [ABI] Asynchronous functions (rtl/tasks.c, docs/concurrency.md#asynchronous-functions). Calling one runs its
 * first step at once, on the caller's thread (xb_async_new, from its entry `entry`: `resume`, the function's resume
 * function, and its arguments, slots 1 .. argc of the resume function's frame); `*r` is its task: made when the step
 * suspends, or made ended. The resume function, whose argument (frame slot 0) is the task, NIL in the first step,
 * starts with xb_async_restore (its frame's other `nslots` - 1 slots: the arguments, or the frame saved; the point to
 * resume at: 0 at the start). At an AWAIT of `*v`, xb_await_ready tells whether it goes on at once (no task, or one
 * that ended); if not, the function saves its slots with xb_async_suspend (`point` goes on after that AWAIT, `awaited`
 * the task) and returns: the task resumes once `awaited` ends, on a worker. xb_await_result gives the value (a task's
 * result; a failure or a cancellation raised as Result raises them). RETURN returns the task's result. xb_await_wait
 * is AWAIT outside an asynchronous function (the start procedure): it waits, then as xb_await_result.
 * AWAIT of a call to an asynchronous function: xb_await_fuse(entry) right before the call (NULL `entry`: a send, whose
 * compiled method is the entry) asks that function's first step, when it ends without suspending, for its result itself
 * instead of a task (no task made); xb_await_fused right after the call tells whether `*r` is that result (1) or a task
 * (0), and ends the request (an error ends it too).
 * An asynchronous generator (an ASYNC function with YIELD; rtl/agen.c): calling it makes its enumerator
 * (xb_agen_new: `resume` and the arguments kept) and runs nothing; its resume function is an asynchronous function's,
 * whose task drives the body, and a YIELD saves its slots with xb_async_yield (`point` goes on after it, `*value` the
 * element) and returns: the body goes on at the next MoveNextAsync(). */
void     xb_async_new(xb_ctx *ctx, xb_item *r, xb_func entry, xb_func resume, uint32_t argc, xb_item *argv);
void     xb_agen_new(xb_ctx *ctx, xb_item *r, xb_func resume, uint32_t argc, const xb_item *argv);
void     xb_async_yield(xb_ctx *ctx, const xb_item *slots, uint32_t nslots, uint32_t point, const xb_item *value);
int32_t  xb_async_restore(xb_ctx *ctx, xb_item *slots, uint32_t nslots);
void     xb_async_suspend(xb_ctx *ctx, const xb_item *slots, uint32_t nslots, uint32_t point, const xb_item *awaited);
int32_t  xb_await_ready(const xb_item *v);
void     xb_await_result(xb_ctx *ctx, xb_item *r, const xb_item *v);
void     xb_await_wait(xb_ctx *ctx, xb_item *r, const xb_item *v);
void     xb_await_fuse(xb_ctx *ctx, xb_func entry);
int32_t  xb_await_fused(xb_ctx *ctx);

/* The macro operator (macro/run.c): `text` holds an expression, compiled when
 * the code runs; it sees memory variables and functions by name, never the
 * caller's LOCALs. xb_macro_get stores its value in `r` (&text);
 * xb_macro_set assigns `value` to what it designates (&text := value);
 * xb_macro_ref stores in `r` a reference to the variable or element it
 * designates (@&text, an argument passed by reference);
 * xb_macro_call calls the function it names (&text( args ), references as
 * in Do()); xb_macro_send sends the message it names (o:&text( args ),
 * argv[0] the text, then the object and the arguments; `assign`: the
 * assignment o:&text := value, `from` and `super` as in xb_op_send_from;
 * no inline cache); xb_macro_private and xb_macro_public create the variable it
 * names (PRIVATE &text, `mark` the activation's, and PUBLIC &text). A text
 * that is not a string is error 1065, one that is not an expression (or a
 * name, or something assignable) error 1449; both may be substituted. */
void     xb_macro_get(xb_ctx *ctx, xb_item *r, const xb_item *text);
void     xb_macro_set(xb_ctx *ctx, const xb_item *text, const xb_item *value);
void     xb_macro_ref(xb_ctx *ctx, xb_item *r, const xb_item *text);
void     xb_macro_call(xb_ctx *ctx, xb_item *r, const xb_item *text, uint32_t argc, xb_item *argv);
void     xb_macro_send(xb_ctx *ctx, xb_item *r, xb_class_def *from, uint32_t super, uint32_t assign, uint32_t argc,
                       xb_item *argv);
void     xb_macro_private(xb_ctx *ctx, const xb_item *text, uint32_t mark);
void     xb_macro_public(xb_ctx *ctx, const xb_item *text);
/* Clipper's text substitution, for a string literal with `&name` in it and
 * for the text of a macro before it is compiled: each `&name` or `&name.`
 * whose name is a memory variable holding a string becomes that string (the
 * scan goes on through what was inserted); the rest stays as written. */
void     xb_macro_text(xb_ctx *ctx, xb_item *r, const xb_item *text);

/* Codeblocks. xb_block_new stores the new block in `r` and returns it; the
 * caller fills cells[0 .. ncells-1] (xb_cell_of of each captured variable,
 * obtained first) before anything else can allocate. `direct` and `nparams`:
 * the block function's direct entry (NULL: none) and the arguments it takes. */
xb_block *xb_block_new(xb_ctx *ctx, xb_item *r, xb_block_fn fn, xb_direct direct, uint32_t nparams,
                       uint32_t ncells);
void     xb_block_call(xb_ctx *ctx, xb_item *ret, const xb_item *block, uint32_t argc, xb_item *argv);

/* [ABI] A codeblock's expression tree (docs/data.md): what a codeblock literal of one expression says, written by the
 * compiler (and the macro compiler) as bytes, read only when asked (b:Expression()). The bytes: the parameters' count
 * and names, then the body's node. A node is an XB_TREE_* byte and its operands, children in prefix order: an unsigned
 * integer in LEB128 (`u`), a signed one zigzag-encoded so (`s`), a double its 8 bytes little-endian (`d`), a string its
 * length (`u`) and bytes (`str`). Operators are their messages (XB_OPERATOR_*). */
enum {
  XB_TREE_PARAM,   /* u: the block's parameter, from 0 */
  XB_TREE_NIL,
  XB_TREE_TRUE,
  XB_TREE_FALSE,
  XB_TREE_INT,     /* s value, u display width */
  XB_TREE_UINT,    /* u value */
  XB_TREE_DOUBLE,  /* d value, u display width, u decimals */
  XB_TREE_STRING,  /* str */
  XB_TREE_CAPTURE, /* u cell, str name: a variable the block captures (self->cells[cell]) */
  XB_TREE_STATIC,  /* u slot, str name: a STATIC of the module (its table of STATICs, xb_block_trees_register) */
  XB_TREE_MEMVAR,  /* str name: a memory variable (MEMVAR, M->name) */
  XB_TREE_NAME,    /* str name: a name nothing declares (a field of the current work area, else a memory variable) */
  XB_TREE_FIELD,   /* str alias, str name: alias->name, FIELD->name ("" alias), a FIELD-declared name */
  XB_TREE_UNARY,   /* str operator, node */
  XB_TREE_BINARY,  /* str operator, node, node (.AND. and .OR. among them) */
  XB_TREE_IIF,     /* node condition, node, node */
  XB_TREE_CALL,    /* str name, u flags (XB_TREE_CALL_BOUND), u count, the arguments' nodes */
  XB_TREE_SEND,    /* str message, u count, node receiver, the arguments' nodes: object:message( args ) */
  XB_TREE_MEMBER,  /* str message, node receiver: object:message, without arguments */
  XB_TREE_INDEX,   /* node, node: base[ index ] */
  XB_TREE_ARRAY,   /* u count, the elements' nodes */
  XB_TREE_HASH,    /* u count, each key's node and value's node */
  XB_TREE_OTHER    /* what a tree does not show (an assignment, a macro, a codeblock, ...) */
};
/* XB_TREE_CALL: a call only the block itself makes as written: of a STATIC function or a C function (EXTERN C
 * FUNCTION), which no name reaches at run time, or of one that reads or changes its caller's activation (ARGS, PARAMS,
 * PRIVATES in rtl.ch: PCount(), ...). */
#define XB_TREE_CALL_BOUND 1u
/* [ABI] The trees of a module's codeblocks, registered by its constructor (`statics`: the module's table of STATICs,
 * `nstatics` of them): each its block's function (xb_block.fn) and bytes. */
typedef struct xb_block_tree {
  xb_block_fn fn;
  const unsigned char *bytes;
  uint32_t size;
} xb_block_tree;
void     xb_block_trees_register(const xb_block_tree *trees, uint32_t n, xb_item *statics, uint32_t nstatics);

/* FOR ... TO ... STEP test: 1 = keep looping. */
int32_t  xb_for_test(xb_ctx *ctx, const xb_item *counter, const xb_item *limit, const xb_item *step);

/* BEGIN SEQUENCE. Where an operation of the sequence's body unwinds,
 * xb_seq_catch tells whether the request is a BREAK alone, and takes it (1);
 * otherwise the unwinding goes on (0). xb_seq_value then moves the BREAK value
 * into `r` (RECOVER USING). */
int32_t  xb_seq_catch(xb_ctx *ctx);
void     xb_seq_value(xb_ctx *ctx, xb_item *r);
/* BEGIN SEQUENCE WITH handler: xb_seq_with makes the handler (a block; any
 * other value changes nothing) the error block and gives the one it replaces,
 * which xb_seq_restore puts back however the body ends. ALWAYS, on the way out
 * of an unwinding: xb_seq_suspend sets the requests to unwind aside (returned;
 * the BREAK value is taken with xb_seq_value), and xb_seq_resume makes them
 * pending again with that value, unless the ALWAYS code made a request of its
 * own, which replaces them (a QUIT set aside stays). */
void     xb_seq_with(xb_ctx *ctx, xb_item *r, const xb_item *handler);
void     xb_seq_restore(xb_ctx *ctx, const xb_item *old);
uint32_t xb_seq_suspend(xb_ctx *ctx);
void     xb_seq_resume(xb_ctx *ctx, uint32_t requests, const xb_item *value);

xb_ctx  *xb_ctx_new(void);
void     xb_ctx_free(xb_ctx *ctx);
void     xb_ctx_raise(xb_ctx *ctx, uint32_t what);

/* [ABI] The 256 strings of one byte, never collected (XB_STR_STATIC): what
 * xb_str_new and xb_str_concat return for a one-byte result (Chr(),
 * SubStr( c, n, 1 ), ...) instead of a new string; compiled code takes them
 * from this table. The layout of xb_str with a two-byte payload. */
typedef struct xb_str1 {
  uint32_t flags;
  uint32_t hash;
  size_t   len;
  char     bytes[2];
} xb_str1;
extern const xb_str1 xb_str_bytes[256];

/* A string of `len` bytes from `p` (the shared empty or one-byte string for
 * up to one byte), and the concatenation of two. */
xb_str  *xb_str_new(const char *p, size_t len);
xb_str  *xb_str_concat(const xb_str *a, const xb_str *b);
/* [ABI] Left( s, n ), Right( s, n ) and SubStr( s, start [, count] ) in bytes, of a string and numbers already taken
 * as integers (xb_num_to_i64): `s` itself when the result is all of it, else a new string (the shared one for up to
 * a byte). They raise no error: compiled code that knows its arguments' types calls them in place of the functions,
 * which call them too (rtl/strings.c). */
xb_str  *xb_str_left(xb_str *s, int64_t n);
xb_str  *xb_str_right(xb_str *s, int64_t n);
xb_str  *xb_str_sub(xb_str *s, int64_t start, int has_count, int64_t count);

/* [ABI] Items are written as two 8-byte words, the header (type, width,
 * decimals) and the value, by the runtime and by compiled code alike: a load
 * is served by the store that wrote it (store-to-load forwarding) only when
 * that store covers it, and compiled code reads items by words; an item
 * written field by field would stall each read. The value bytes a member does
 * not use are zero. The byte order is the host's, found by xb_little_endian
 * (which compilers fold to a constant). */
static inline int xb_little_endian(void) {
  const union {
    uint16_t u;
    uint8_t b[2];
  } probe = {1};
  return probe.b[0] == 1;
}
static inline uint64_t xb_header_word(uint32_t type, uint16_t width, uint16_t dec) {
  return xb_little_endian() ? (uint64_t)type | (uint64_t)width << 32 | (uint64_t)dec << 48
                            : (uint64_t)type << 32 | (uint64_t)width << 16 | (uint64_t)dec;
}
/* The value word of a 4-byte member (a logical, a pointer on 32-bit hosts),
 * which starts at the first byte of the union. */
static inline uint64_t xb_short_value_word(uint32_t v) { return xb_little_endian() ? v : (uint64_t)v << 32; }
static inline uint64_t xb_pointer_word(const void *p) {
  return sizeof p == 8 ? (uint64_t)(uintptr_t)p : xb_short_value_word((uint32_t)(uintptr_t)p);
}
static inline void xb_put(xb_item *it, uint64_t header, uint64_t value) {
  memcpy(it, &header, 8);
  memcpy(&it->v, &value, 8);
}

static inline void xb_set_nil(xb_item *it) { xb_put(it, xb_header_word(XB_T_NIL, 0, 0), 0); }
static inline void xb_set_logical(xb_item *it, int b) {
  xb_put(it, xb_header_word(XB_T_LOGICAL, 0, 0), xb_short_value_word(b ? 1u : 0u));
}
static inline void xb_set_int(xb_item *it, int64_t n) { xb_put(it, xb_header_word(XB_T_INT, 0, 0), (uint64_t)n); }
static inline void xb_set_uint(xb_item *it, uint64_t n) { xb_put(it, xb_header_word(XB_T_UINT, 0, 0), n); }
static inline void xb_set_double(xb_item *it, double d, uint16_t dec) {
  uint64_t bits;
  memcpy(&bits, &d, 8);
  xb_put(it, xb_header_word(XB_T_DOUBLE, 0, dec), bits);
}
static inline void xb_set_str(xb_item *it, xb_str *s) {
  xb_put(it, xb_header_word(XB_T_STRING, 0, 0), xb_pointer_word(s));
}
/* An item of a heap type other than a string (an array, a block, a cell, a reference, an object). */
static inline void xb_set_ptr(xb_item *it, xb_type type, void *p) {
  xb_put(it, xb_header_word(type, 0, 0), xb_pointer_word(p));
}

/* [ABI] Write barrier of the generational collector. Every heap object is
 * preceded by a header; the byte XB_GC_STATE_BACK bytes before the object is
 * its state. An object that survived a collection is old; storing a pointer to
 * a newer object into an old one must record the old one (xb_gc_remember), so
 * that a young collection, which does not scan old objects, still sees the
 * store. Code that stores an item into a heap object (a cell, an array) calls
 * xb_gc_write on it after the store; compiled code inlines the same test. */
#define XB_GC_STATE_BACK     3u
#define XB_GC_STATE_OLD      1u   /* bit: survived a collection */
#define XB_GC_STATE_RECORDED 2u   /* bit: in the remembered set, to be traced whole */
#define XB_GC_STATE_SHARED   0x20u /* bit: reachable by more than one flow (docs/concurrency.md) */
#define XB_GC_STATE_ELEMS_SHIFT 6u
#define XB_GC_STATE_ELEMS_MASK 3u
#define XB_GC_STATE_ELEMS    (XB_GC_STATE_ELEMS_MASK << XB_GC_STATE_ELEMS_SHIFT) /* bits: an array's form */
void xb_gc_remember(void *obj);
/* The barrier's test on an object's state byte: an old object not yet recorded is recorded. */
static inline int xb_gc_needs_record(uint8_t state) {
  return (state & (XB_GC_STATE_OLD | XB_GC_STATE_RECORDED)) == XB_GC_STATE_OLD;
}
static inline void xb_gc_write(void *obj) {
  /* Other threads set bits of the byte (atomically): it is read atomically too. */
#if defined(__GNUC__) || defined(__clang__)
  uint8_t state = __atomic_load_n((const uint8_t *)obj - XB_GC_STATE_BACK, __ATOMIC_RELAXED);
#else
  uint8_t state = *((const volatile uint8_t *)obj - XB_GC_STATE_BACK);
#endif
  if (xb_gc_needs_record(state)) xb_gc_remember(obj);
}

/* Whether a double converts to int64_t without overflow (false for NaN and
 * infinities). 2^63 is exact in a double; INT64_MAX is not. */
static inline int xb_dbl_fits_i64(double d) { return d >= -9223372036854775808.0 && d < 9223372036854775808.0; }
/* Whether a double's integer part fits an unsigned 64-bit integer: from 0 below 2^64. */
static inline int xb_dbl_fits_u64(double d) { return d >= 0.0 && d < 18446744073709551616.0; }
/* A double as an integer: truncated toward zero, saturated to 64 bits, NaN
 * as 0 (how functions and the bit operators take a number as an integer). */
static inline int64_t xb_dbl_to_i64(double d) {
  if (xb_dbl_fits_i64(d)) return (int64_t)d;
  if (d != d) return 0;
  return d > 0 ? INT64_MAX : INT64_MIN;
}

/* ASCII letter case: other bytes pass unchanged (keywords, letter case aside
 * in hash keys; the compiler hashes literal keys with the same rule). */
static inline char xb_ascii_upper(char c) { return (char)(c >= 'a' && c <= 'z' ? c - ('a' - 'A') : c); }
static inline char xb_ascii_lower(char c) { return (char)(c >= 'A' && c <= 'Z' ? c + ('a' - 'A') : c); }

/* [ABI] Hashing (hash keys). xb_hash_mix64 scrambles 64 bits (the finalizer
 * of MurmurHash3). xb_hash_bytes is the hash of a string's bytes, read in a
 * fixed byte order so that every target computes the same value: the
 * compiler stores it in the `hash` field of the strings it emits, the
 * runtime computes it on demand for the others. It is never 0, which marks
 * a hash not computed yet. xb_hash_bytes_as hashes the bytes as given, or
 * with ASCII letters upper-cased (`upper`: keys compared letter case aside). */
static inline uint64_t xb_hash_mix64(uint64_t x) {
  x ^= x >> 33;
  x *= UINT64_C(0xff51afd7ed558ccd);
  x ^= x >> 33;
  x *= UINT64_C(0xc4ceb9fe1a85ec53);
  x ^= x >> 33;
  return x;
}
/* Bytes p[0] .. p[7] as a little-endian word: one load, and on a big-endian host its bytes swapped (shifts compilers
 * make one byte-swap instruction; xb_little_endian folds). */
static inline uint64_t xb_le64(const char *p) {
  uint64_t w;
  memcpy(&w, p, sizeof w);
  if (xb_little_endian()) return w;
  w = w >> 32 | w << 32;
  w = (w & UINT64_C(0xFFFF0000FFFF0000)) >> 16 | (w & UINT64_C(0x0000FFFF0000FFFF)) << 16;
  return (w & UINT64_C(0xFF00FF00FF00FF00)) >> 8 | (w & UINT64_C(0x00FF00FF00FF00FF)) << 8;
}
/* Bytes p[0] .. p[n - 1] (n at most 8) as a little-endian word; with `upper`, ASCII letters upper-cased. */
static inline uint64_t xb_hash_word(const char *p, size_t n, int upper) {
  if (n == 8 && !upper) return xb_le64(p);
  uint64_t w = 0;
  for (size_t i = 0; i < n; ++i) {
    unsigned char c = (unsigned char)(upper ? xb_ascii_upper(p[i]) : p[i]);
    w |= (uint64_t)c << (8 * i);
  }
  return w;
}
static inline uint32_t xb_hash_bytes_as(const char *p, size_t n, int upper) {
  uint64_t h = UINT64_C(0x9e3779b97f4a7c15) ^ (uint64_t)n;
  while (n > 0) {
    size_t take = n < 8 ? n : 8;
    uint64_t w = xb_hash_word(p, take, upper);
    h = (h ^ (w * UINT64_C(0x87c37b91114253d5))) * UINT64_C(0x4cf5ad432745937f);
    h = (h << 31) | (h >> 33);
    p += take;
    n -= take;
  }
  h = xb_hash_mix64(h);
  uint32_t r = (uint32_t)(h ^ (h >> 32));
  return r ? r : 1u;
}
static inline uint32_t xb_hash_bytes(const char *p, size_t n) { return xb_hash_bytes_as(p, n, 0); }

/* Default display width of the integer part of a number (Clipper rule):
 * 10 columns, 20 when the value does not fit in 10 (above XB_NUM_FITS_MAX or
 * below XB_NUM_FITS_MIN). Shared by the compiler (numeric literals, and the
 * width code it generates for Int()) and the runtime (computed values). */
#define XB_NUM_WIDTH 10
#define XB_NUM_WIDE_WIDTH 20
#define XB_NUM_FITS_MAX INT64_C(9999999999)
#define XB_NUM_FITS_MIN INT64_C(-999999999)
static inline uint16_t xb_num_int_width(int64_t i) {
  return (uint16_t)((i < XB_NUM_FITS_MIN || i > XB_NUM_FITS_MAX) ? XB_NUM_WIDE_WIDTH : XB_NUM_WIDTH);
}
static inline uint16_t xb_num_uint_width(uint64_t u) {
  return (uint16_t)(u > (uint64_t)XB_NUM_FITS_MAX ? XB_NUM_WIDE_WIDTH : XB_NUM_WIDTH);
}
static inline uint16_t xb_num_dbl_width(double d) {
  return (uint16_t)((d > (double)XB_NUM_FITS_MAX || d < (double)XB_NUM_FITS_MIN) ? XB_NUM_WIDE_WIDTH : XB_NUM_WIDTH);
}

/* xbase's bit functions (BitAnd, BitOr, BitXor, BitNor, BitNot, BitShl,
 * BitShr) and bit operators (& | ^^ ~ << >>) work on the 64-bit two's
 * complement form of integers. BitShr is a logical shift, >> an arithmetic
 * one (XB_BIT_SAR: the sign fills the vacated bits); a shift count outside
 * 0..63 shifts every bit out (0, or -1 for >> of a negative number). The
 * runtime, the compiler's folding of constants and its inline code share
 * these rules. */
typedef enum xb_bit_op {
  XB_BIT_AND, XB_BIT_OR, XB_BIT_XOR, XB_BIT_NOR, XB_BIT_NOT, XB_BIT_SHL, XB_BIT_SHR, XB_BIT_SAR
} xb_bit_op;
static inline int64_t xb_bit_apply(xb_bit_op op, int64_t a, int64_t b) {
  uint64_t x = (uint64_t)a, y = (uint64_t)b;
  uint64_t sign = a < 0 ? ~UINT64_C(0) : 0; /* SAR without relying on >> of a negative int64_t */
  switch (op) {
  case XB_BIT_AND: return (int64_t)(x & y);
  case XB_BIT_OR: return (int64_t)(x | y);
  case XB_BIT_XOR: return (int64_t)(x ^ y);
  case XB_BIT_NOR: return (int64_t)~(x | y);
  case XB_BIT_NOT: return (int64_t)~x;
  case XB_BIT_SHL: return y < 64 ? (int64_t)(x << y) : 0;
  case XB_BIT_SHR: return y < 64 ? (int64_t)(x >> y) : 0;
  case XB_BIT_SAR: return (int64_t)(y < 64 ? ((x ^ sign) >> y) ^ sign : sign);
  }
  return 0;
}

/* Each bit operation: the name of its function (upper-cased, as calls are
 * resolved; NULL without one), the symbol of its operator (NULL without one;
 * the message a class's overload of it answers, XB_OPERATOR_*),
 * its operand count and the BASE error code of both (xbase's own codes start
 * at 9001). Indexed by xb_bit_op; the runtime's functions and operators and
 * the compiler's folding and inline code read this table. */
typedef struct xb_bit_function {
  xb_bit_op op;
  const char *name;
  const char *symbol;
  uint32_t arity;
  int code;
} xb_bit_function;
#define XB_BIT_OP_COUNT (XB_BIT_SAR + 1)
static inline const xb_bit_function *xb_bit_function_of(xb_bit_op op) {
  static const xb_bit_function table[XB_BIT_OP_COUNT] = {
      {XB_BIT_AND, "BITAND", XB_OPERATOR_BITAND, 2, 9001}, {XB_BIT_OR, "BITOR", XB_OPERATOR_BITOR, 2, 9002},
      {XB_BIT_XOR, "BITXOR", XB_OPERATOR_BITXOR, 2, 9003}, {XB_BIT_NOR, "BITNOR", NULL, 2, 9004},
      {XB_BIT_NOT, "BITNOT", XB_OPERATOR_BITNOT, 1, 9005}, {XB_BIT_SHL, "BITSHL", XB_OPERATOR_SHL, 2, 9006},
      {XB_BIT_SHR, "BITSHR", NULL, 2, 9007},               {XB_BIT_SAR, NULL, XB_OPERATOR_SHR, 2, 9008},
  };
  return &table[op];
}

/* Display width of an integer constant in the program (a literal or a folded
 * expression): 10 columns plus one per digit beyond nine, 20 for values of
 * -1000000000 or less. Computed integers use xb_num_int_width instead. */
static inline uint16_t xb_num_const_int_width(int64_t i) {
  if (i <= -1000000000) return 20;
  uint16_t w = 10;
  for (; i >= 1000000000; i /= 10) ++w;
  return w;
}

/* 64-bit integer arithmetic reporting overflow (returns non-zero) instead of
 * invoking undefined behavior. */
static inline int xb_add_overflow(int64_t a, int64_t b, int64_t *r) {
#if defined(__GNUC__) || defined(__clang__)
  return __builtin_add_overflow(a, b, r);
#else
  if ((b > 0 && a > INT64_MAX - b) || (b < 0 && a < INT64_MIN - b)) return 1;
  *r = a + b;
  return 0;
#endif
}

static inline int xb_sub_overflow(int64_t a, int64_t b, int64_t *r) {
#if defined(__GNUC__) || defined(__clang__)
  return __builtin_sub_overflow(a, b, r);
#else
  if ((b < 0 && a > INT64_MAX + b) || (b > 0 && a < INT64_MIN + b)) return 1;
  *r = a - b;
  return 0;
#endif
}

static inline int xb_mul_overflow(int64_t a, int64_t b, int64_t *r) {
#if defined(__GNUC__) || defined(__clang__)
  return __builtin_mul_overflow(a, b, r);
#else
  if (a > 0 ? (b > 0 ? a > INT64_MAX / b : b < INT64_MIN / a)
            : (b > 0 ? a < INT64_MIN / b : (a != 0 && b < INT64_MAX / a)))
    return 1;
  *r = a * b;
  return 0;
#endif
}

/* A number known before the code runs, as the folding of constants computes
 * with it (the compiler's, on its syntax tree and its xIR, and the macro
 * compiler's): an integer with its display width (0: a computed one, as the
 * run-time operators make them, else a program constant's,
 * xb_num_const_int_width), or a double with the default width and its
 * decimals, XB_DEC_AT_RUN when they are SET DECIMALS when the code runs (a
 * quotient, a remainder, a power: the code sets them then). */
#define XB_DEC_AT_RUN 255
typedef struct xb_folded {
  int is_int;
  int64_t i;
  double d;
  uint16_t width, dec;
} xb_folded;
typedef enum xb_fold_op { XB_FOLD_ADD, XB_FOLD_SUB, XB_FOLD_MUL, XB_FOLD_DIV, XB_FOLD_MOD, XB_FOLD_POW } xb_fold_op;

static inline xb_folded xb_folded_int(int64_t v, int computed) {
  xb_folded r = {1, v, 0.0, 0, 0};
  if (!computed) r.width = xb_num_const_int_width(v);
  return r;
}
static inline xb_folded xb_folded_double(double v, uint16_t dec) {
  xb_folded r = {0, 0, v, 0, dec};
  return r;
}

/* `a op b` into *r, or 0 when it is left to run time (a division by zero).
 * Without `runtime`, as literals fold (Clipper's compile-time rules: an exact
 * division of two integers is an integer, an integer product that overflows a
 * double with no decimals, a quotient's decimals SET DECIMALS when the code
 * runs); with it, as the run-time operator makes it from two values (an
 * integer is a computed one, a remainder of two integers too; /, % of a
 * double, ^ and an integer product that overflows, whose decimals are SET
 * DECIMALS, and a product with more decimals than a literal holds, give 0). */
static inline int xb_fold_numbers(xb_fold_op op, const xb_folded *a, const xb_folded *b, int runtime, xb_folded *r) {
  int ints = a->is_int && b->is_int;
  int computed = runtime || (a->is_int && a->width == 0) || (b->is_int && b->width == 0);
  double x = a->is_int ? (double)a->i : a->d, y = b->is_int ? (double)b->i : b->d;
  int64_t v;
  switch (op) {
  case XB_FOLD_ADD:
  case XB_FOLD_SUB:
    if (!ints)
      *r = xb_folded_double(op == XB_FOLD_ADD ? x + y : x - y, (uint16_t)(a->dec > b->dec ? a->dec : b->dec));
    else if (!(op == XB_FOLD_ADD ? xb_add_overflow(a->i, b->i, &v) : xb_sub_overflow(a->i, b->i, &v)))
      *r = xb_folded_int(v, computed);
    else
      *r = xb_folded_double(op == XB_FOLD_ADD ? x + y : x - y, 0);
    return 1;
  case XB_FOLD_MUL:
    if (ints) {
      if (!xb_mul_overflow(a->i, b->i, &v)) *r = xb_folded_int(v, computed);
      else if (runtime) return 0; /* the run-time operator's double has SET DECIMALS decimals */
      else *r = xb_folded_double(x * y, 0);
      return 1;
    }
    if (runtime && a->dec + b->dec >= XB_DEC_AT_RUN) return 0; /* decimals no literal holds */
    *r = xb_folded_double(x * y, (uint16_t)(a->dec + b->dec < XB_DEC_AT_RUN ? a->dec + b->dec : XB_DEC_AT_RUN));
    return 1;
  case XB_FOLD_DIV:
    if (runtime || y == 0.0) return 0; /* a division by zero is the run-time error */
    if (ints && !(a->i == INT64_MIN && b->i == -1) && a->i % b->i == 0) *r = xb_folded_int(a->i / b->i, computed);
    else *r = xb_folded_double(x / y, XB_DEC_AT_RUN);
    return 1;
  case XB_FOLD_MOD:
    if (y == 0.0) return 0;
    if (ints) *r = xb_folded_int(b->i == -1 ? 0 : a->i % b->i, computed); /* INT64_MIN % -1 is undefined in C */
    else if (runtime) return 0;
    else *r = xb_folded_double(fmod(x, y), XB_DEC_AT_RUN);
    return 1;
  case XB_FOLD_POW:
    if (runtime) return 0;
    *r = xb_folded_double(xb_math_pow(x, y), XB_DEC_AT_RUN);
    return 1;
  }
  return 0;
}

/* The comparisons folding computes, of an order (-1, 0, 1: xb_order_is): = and == (the same for two numbers or
 * logicals), !=, <, <=, >, >=. */
typedef enum xb_fold_cmp { XB_FOLD_EQ, XB_FOLD_NE, XB_FOLD_LT, XB_FOLD_LE, XB_FOLD_GT, XB_FOLD_GE } xb_fold_cmp;
static inline int xb_fold_compare(xb_fold_cmp op, int order) {
  switch (op) {
  case XB_FOLD_EQ: return xb_order_is(order, 0, 1, 0);
  case XB_FOLD_NE: return !xb_order_is(order, 0, 1, 0);
  case XB_FOLD_LT: return xb_order_is(order, 1, 0, 0);
  case XB_FOLD_LE: return xb_order_is(order, 1, 1, 0);
  case XB_FOLD_GT: return xb_order_is(order, 0, 0, 1);
  case XB_FOLD_GE: return xb_order_is(order, 0, 1, 1);
  }
  return 0;
}
/* `a op b` when either is NIL (and neither an object, whose class may define the operator), into *r (0: an operator
 * other than = == != fails): = and == are true when both are NIL, != when one is not (the runtime's xb_op_eq,
 * xb_op_exacteq, xb_op_ne, and the folding of constants). */
static inline int xb_fold_nil(xb_fold_cmp op, int aNil, int bNil, int *r) {
  if (op != XB_FOLD_EQ && op != XB_FOLD_NE) return 0;
  *r = (aNil == bNil) == (op == XB_FOLD_EQ);
  return 1;
}
/* The order of two numbers: integers exactly, else as doubles (xb_order_double). */
static inline int xb_folded_order(const xb_folded *a, const xb_folded *b) {
  if (a->is_int && b->is_int) return (a->i > b->i) - (a->i < b->i);
  return xb_order_double(a->is_int ? (double)a->i : a->d, b->is_int ? (double)b->i : b->d);
}

/* Byte k of `s` (`n` bytes) read from its start, or from its end with `back` (the reversed string): the two-way search
 * below finds the last occurrence as the first one of the reversed strings. */
static inline unsigned char xb_find_at(const char *s, size_t n, size_t k, int back) {
  return (unsigned char)s[back ? n - 1 - k : k];
}

/* The critical factorization of x (`lx` bytes, read as xb_find_at reads them): where x splits for the two-way search,
 * and its period in `*period` (Crochemore and Perrin's maximal suffixes for both byte orders). */
static inline size_t xb_find_factor(const char *x, size_t lx, int back, size_t *period) {
  size_t suffix[2], per[2];
  for (int order = 0; order < 2; ++order) {
    size_t ms = (size_t)-1, j = 0, k = 1, p = 1; /* ms: the maximal suffix's start - 1 (-1: none yet) */
    while (j + k < lx) {
      unsigned char a = xb_find_at(x, lx, j + k, back), b = xb_find_at(x, lx, ms + k, back);
      if (order ? b < a : a < b) {
        j += k;
        k = 1;
        p = j - ms;
      } else if (a == b) {
        if (k != p) {
          ++k;
        } else {
          j += p;
          k = 1;
        }
      } else {
        ms = j++;
        k = p = 1;
      }
    }
    suffix[order] = ms + 1;
    per[order] = p;
  }
  int pick = suffix[1] > suffix[0];
  *period = per[pick];
  return suffix[pick];
}

/* The first occurrence of x in y (both read as xb_find_at reads them): its offset, or (size_t)-1. The two-way search
 * (linear in |y| whatever the bytes: no needle and haystack make it quadratic), for needles longer than a few bytes. */
static inline size_t xb_find_two_way(const char *x, size_t lx, const char *y, size_t ly, int back) {
  size_t period, suffix = xb_find_factor(x, lx, back, &period);
  int periodic = suffix + period <= lx;
  for (size_t i = 0; periodic && i < suffix; ++i)
    periodic = xb_find_at(x, lx, i, back) == xb_find_at(x, lx, i + period, back);
  if (periodic) { /* the needle repeats with its period: what matched already is remembered (`memory`) */
    size_t memory = 0, j = 0;
    while (j <= ly - lx) {
      size_t i = suffix > memory ? suffix : memory;
      while (i < lx && xb_find_at(x, lx, i, back) == xb_find_at(y, ly, i + j, back)) ++i;
      if (i < lx) {
        j += i - suffix + 1;
        memory = 0;
        continue;
      }
      i = suffix;
      while (i > memory && xb_find_at(x, lx, i - 1, back) == xb_find_at(y, ly, i - 1 + j, back)) --i;
      if (i <= memory) return j;
      j += period;
      memory = lx - period;
    }
    return (size_t)-1;
  }
  period = (suffix > lx - suffix ? suffix : lx - suffix) + 1;
  for (size_t j = 0; j <= ly - lx;) {
    size_t i = suffix;
    while (i < lx && xb_find_at(x, lx, i, back) == xb_find_at(y, ly, i + j, back)) ++i;
    if (i < lx) {
      j += i - suffix + 1;
      continue;
    }
    i = suffix;
    while (i > 0 && xb_find_at(x, lx, i - 1, back) == xb_find_at(y, ly, i - 1 + j, back)) --i;
    if (i == 0) return j;
    j += period;
  }
  return (size_t)-1;
}

/* Whether the bytes of a short needle x (lx >= 1 bytes) between its first and its last are at p + 1; and whether all
 * of it is at p, its first and last bytes first (the filter's). */
static inline int xb_find_rest(const char *p, const char *x, size_t lx) {
  return lx <= 2 || memcmp(p + 1, x + 1, lx - 2) == 0;
}
static inline int xb_find_here(const char *p, const char *x, size_t lx) {
  return p[0] == x[0] && p[lx - 1] == x[lx - 1] && xb_find_rest(p, x, lx);
}

/* The places among p .. p + 7 that may hold a short needle of lx bytes: where the byte there is its first one and the
 * byte lx - 1 further its last one (`first`, `last`: each byte repeated eight times). Bit 8k + 7 marks place p + k:
 * the zero bytes of (p's eight bytes ^ first) | (the eight lx - 1 further ^ last), read as little-endian words so that
 * the order of the bits is the order of the places on every target. The shorter test of whether there is a zero byte
 * comes first (most words have none); each one is then found exactly (no carry crosses a byte). */
#define XB_FIND_ONES UINT64_C(0x0101010101010101)
#define XB_FIND_LOW7 (XB_FIND_ONES * 0x7F)
static inline uint64_t xb_find_places8(const char *p, size_t lx, uint64_t first, uint64_t last) {
  uint64_t v = (xb_le64(p) ^ first) | (xb_le64(p + lx - 1) ^ last);
  if (!((v - XB_FIND_ONES) & ~v & ~XB_FIND_LOW7)) return 0;
  return ~(((v & XB_FIND_LOW7) + XB_FIND_LOW7) | v | XB_FIND_LOW7);
}
/* The place of the lowest mark of xb_find_places8: its bit alone, moved to bit 8k, times bytes 7, 6, .., 0 puts k in
 * the top byte. And of the highest. */
static inline size_t xb_find_first_place(uint64_t m) {
  return (size_t)((((m & (~m + 1)) >> 7) * UINT64_C(0x0001020304050607)) >> 56);
}
static inline size_t xb_find_last_place(uint64_t m) {
  size_t k = 0;
  if (m >> 32) {
    k += 4;
    m >>= 32;
  }
  if (m >> 16) {
    k += 2;
    m >>= 16;
  }
  return m >> 8 ? k + 1 : k;
}

/* xb_bytes_find for any needle. A short needle is looked for forward with memchr of its first byte (far fastest
 * where that byte is rare), each place it gives tested in place; where it comes back within XB_FIND_SPARSE bytes (a
 * common first byte, as in text) the next XB_FIND_STRETCH places go eight at a time (xb_find_places8: its first and
 * last bytes together, which in text rarely meet where the needle is not), then memchr again, in the shortest
 * haystacks too (a loop over their bytes stops where the data says, which the processor cannot predict:
 * At( c, "0123456789ABCDEF" ) takes 14.5 ns so, 4.1 with memchr). Backward, eight places at a time throughout. A
 * longer needle is looked for with the two-way search. */
#define XB_FIND_SHORT 16u
#define XB_FIND_SPARSE 64
#define XB_FIND_STRETCH 512
static inline size_t xb_find_general(const char *x, size_t lx, const char *y, size_t ly, int last) {
  if (lx == 0 || lx > ly) return 0;
  if (lx > XB_FIND_SHORT) {
    size_t at = xb_find_two_way(x, lx, y, ly, last);
    if (at == (size_t)-1) return 0;
    return last ? ly - lx - at + 1 : at + 1;
  }
  const char *end = y + ly - lx + 1; /* places are before `end`; one at p reads up to p + lx - 1 */
  uint64_t first = XB_FIND_ONES * (unsigned char)x[0], lastByte = XB_FIND_ONES * (unsigned char)x[lx - 1];
  if (last) {
    const char *p = end;
    for (; p - y >= 8;) {
      p -= 8;
      for (uint64_t m = xb_find_places8(p, lx, first, lastByte); m;) {
        size_t k = xb_find_last_place(m);
        if (xb_find_rest(p + k, x, lx)) return (size_t)(p + k - y) + 1;
        m &= ~((uint64_t)0x80 << (8 * k));
      }
    }
    while (p-- > y)
      if (xb_find_here(p, x, lx)) return (size_t)(p - y) + 1;
    return 0;
  }
  for (const char *p = y; p < end;) {
    const char *q = (const char *)memchr(p, *x, (size_t)(end - p));
    if (!q) return 0;
    if (xb_find_here(q, x, lx)) return (size_t)(q - y) + 1;
    int sparse = q - p >= XB_FIND_SPARSE;
    p = q + 1;
    if (sparse) continue;
    const char *stop = end - p > XB_FIND_STRETCH ? p + XB_FIND_STRETCH : end;
    for (; stop - p >= 8; p += 8)
      for (uint64_t m = xb_find_places8(p, lx, first, lastByte); m; m &= m - 1) {
        size_t k = xb_find_first_place(m);
        if (xb_find_rest(p + k, x, lx)) return (size_t)(p + k - y) + 1;
      }
  }
  return 0;
}

/* Where the bytes x occur in y: the 1-based position of the first occurrence (`last`: of the last one), 0 when
 * nowhere or x is empty (At(), RAt(), `$`, StrTran()). One byte looked for forward is memchr and nothing more,
 * decided here, ahead of xb_find_general: that search keeps eight values across its calls of memchr, which the
 * function it becomes part of saves, spills and restores at every search (7 cycles of the 18 of a search in 16
 * bytes). */
static inline size_t xb_bytes_find(const char *x, size_t lx, const char *y, size_t ly, int last) {
  if (lx == 1 && ly != 0 && !last) {
    const char *q = (const char *)memchr(y, *x, ly);
    return q ? (size_t)(q - y) + 1 : 0;
  }
  return xb_find_general(x, lx, y, ly, last);
}

/* `x op y` of two strings when SET EXACT cannot change it, into *r (0: left to run time): == compares the bytes;
 * = and != the bytes of strings of one length (SET EXACT changes only how a longer string compares with a shorter
 * one); $ finds x in y (an empty x nowhere). */
typedef enum xb_fold_str { XB_FOLD_STR_EXACT, XB_FOLD_STR_EQ, XB_FOLD_STR_NE, XB_FOLD_STR_IN } xb_fold_str;
static inline int xb_fold_strings(xb_fold_str op, const char *x, size_t lx, const char *y, size_t ly, int *r) {
  if (op == XB_FOLD_STR_IN) {
    *r = xb_bytes_find(x, lx, y, ly, 0) != 0;
    return 1;
  }
  if (op != XB_FOLD_STR_EXACT && lx != ly) return 0;
  int same = lx == ly && (lx == 0 || memcmp(x, y, lx) == 0);
  *r = op == XB_FOLD_STR_NE ? !same : same;
  return 1;
}

/* -n, folded as `xb_fold_numbers` folds (with `runtime`, as the run-time
 * operator makes it): a double keeps its decimals, -INT64_MIN is a double. */
static inline xb_folded xb_fold_negate(const xb_folded *n, int runtime) {
  if (!n->is_int) return xb_folded_double(-n->d, n->dec);
  if (n->i == INT64_MIN) return xb_folded_double(-(double)n->i, 0);
  return xb_folded_int(-n->i, runtime || n->width == 0);
}

/* Display width of a numeric literal's integer part, written with
 * `intDigits` integer digits and `dec` decimals: an integer is a program
 * constant; a double with 10 or more integer digits keeps its own width.
 * Shared by the compiler and the macro compiler. */
static inline uint16_t xb_num_literal_width(int isDouble, int64_t ival, double dval, size_t intDigits, uint16_t dec) {
  if (!isDouble) return xb_num_const_int_width(ival);
  if (intDigits < 10) return xb_num_dbl_width(dval);
  return (uint16_t)(intDigits + (dec == 0 ? 1 : 0));
}

/* Clipper's string `-`: the trailing blanks of `a` move after `b`. Writes
 * la + lb bytes to `out`. */
static inline void xb_str_minus(char *out, const char *a, size_t la, const char *b, size_t lb) {
  size_t keep = la;
  while (keep && a[keep - 1] == ' ') --keep;
  for (size_t i = 0; i < keep; ++i) out[i] = a[i];
  for (size_t i = 0; i < lb; ++i) out[keep + i] = b[i];
  for (size_t i = keep + lb; i < la + lb; ++i) out[i] = ' ';
}

/* The rules of the string functions that the compiler also evaluates on constants (opt/Fold.cpp), so that a call
 * with literal arguments gives the value the run-time function gives:
 * - xb_is_blank: the blanks that leading trimming, Empty() and Val() skip;
 * - xb_trim_range: the part trimming keeps of `len` bytes (`which`: XB_TRIM_LEADING drops leading blanks,
 *   XB_TRIM_TRAILING trailing spaces), from *from;
 * - xb_substr_range: SubStr()'s units of a text of `len` units from `start` (negative: counted from the end; before
 *   the first: the first), `count` of them (`hasCount` 0: to the end): how many (0: none), from *first (0-based);
 * - xb_take_count: how many units Left() and Right() take of `units` for `n`: none for n <= 0;
 * - xb_count_arg: a repetition count (Replicate(), Space()): none when not positive;
 * - xb_chr_byte: Chr()'s byte, the code's low 8 bits; xb_asc_code: Asc()'s code, 0 for "";
 * - xb_upper_folds: whether the language evaluates Upper() of a literal when compiling: when it holds ASCII letters,
 *   digits and spaces only (the compiler, and the macro compiler, then treat its result as a literal). */
static inline int xb_is_blank(char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }
enum { XB_TRIM_LEADING = 1, XB_TRIM_TRAILING = 2 };
static inline size_t xb_trim_range(const char *p, size_t len, int which, size_t *from) {
  size_t a = 0, b = len;
  if (which & XB_TRIM_LEADING)
    while (a < b && xb_is_blank(p[a])) ++a;
  if (which & XB_TRIM_TRAILING)
    while (b > a && p[b - 1] == ' ') --b;
  *from = a;
  return b - a;
}
static inline int64_t xb_substr_range(int64_t len, int64_t start, int hasCount, int64_t count, int64_t *first) {
  if (start < 0) start += len + 1;
  if (start < 1) start = 1;
  if (!hasCount) count = len;
  *first = start - 1;
  if (start > len || count <= 0) return 0;
  return count > len - start + 1 ? len - start + 1 : count;
}
static inline size_t xb_take_count(int64_t n, size_t units) {
  if (n <= 0) return 0;
  return (uint64_t)n > units ? units : (size_t)n;
}
static inline uint64_t xb_count_arg(int64_t n) { return n > 0 ? (uint64_t)n : 0; }
static inline char xb_chr_byte(int64_t code) { return (char)(unsigned char)(code & 0xFF); }
static inline int64_t xb_asc_code(const char *p, size_t len) { return len ? (unsigned char)p[0] : 0; }
static inline int xb_upper_folds(const char *p, size_t len) {
  for (size_t i = 0; i < len; ++i) {
    char c = p[i];
    if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == ' ')) return 0;
  }
  return 1;
}

/* Formats a value the way ? / QOut() shows it. Returns a new string. */
xb_str  *xb_item_display(const xb_ctx *ctx, const xb_item *it);

/* Terminal drivers (docs/terminal.md#drivers-written-in-c).
 *
 * A driver shows the screen model and gives its device's input. The runtime has the Stream, Dump and VT drivers; a
 * driver written in C registers itself (xb_term_register) before the terminal opens, which is after every library's
 * INIT procedures and before the program's (so from a constructor of its object, or a library's INIT procedure; a
 * registration after the terminal opened changes nothing): one registered under a name the runtime has replaces that
 * driver, and one registered as the default is the one the program uses unless //TERM: names another. These
 * structures and functions are part of the ABI (XB_ABI_VERSION). */

/* A codepage (SET CODEPAGE): how text reads; opaque to drivers. */
struct xb_codepage;
const struct xb_codepage *xb_codepage_utf8(void);
/* The character at byte `at` of `s` (`len` bytes): its code point (U+FFFD for a byte that starts no valid UTF-8
 * sequence, which counts as a character of its own), and in `*n` its length in bytes. */
uint32_t xb_cp_decode(const struct xb_codepage *cp, const char *s, size_t len, size_t at, size_t *n);
/* Code point `c` in the codepage, in `out`: its length, 0 when the codepage has no such character. */
size_t xb_cp_encode(const struct xb_codepage *cp, uint32_t c, char out[4]);

/* A cell of the screen: a character (a Unicode code point) with the mark that may follow it (a combining accent; 0:
 * none) and its color attribute. A wide character takes two cells: its first holds it, its second continues it. */
enum { XB_CELL_WHOLE, XB_CELL_WIDE_FIRST, XB_CELL_WIDE_SECOND };
typedef struct xb_screen_cell {
  uint32_t ch, mark;
  uint8_t attr, part;
} xb_screen_cell;

/* A driver: what shows the model (docs/terminal.md#drivers). Each function may be NULL (nothing to do).
 * - `open` takes the device when the terminal opens (0: it cannot be had, and the Stream driver is used); `size` then
 *   tells the device's size in rows and columns (0: it tells none), which the screen takes.
 * - `console` receives the console's text as the program wrote it, in its codepage, and puts it on the model too (1)
 *   or leaves that to the caller (0); a driver with `lines` gets none while the line output has the terminal.
 * - `show` shows the model's changes; with `force` also while updates are held (the standard output's text, an
 *   error's report, put on the screen).
 * - `stream` takes the text written to the standard output or error (`err`) when the device shows it (1; 0: it is
 *   written to the stream).
 * - `input` reads up to `n` of the device's bytes for the keys into `buf` once some are there, waiting up to `ns`
 *   nanoseconds (0: not at all), and returns their count, 0 when none came, -1 when the device gives none (its input
 *   ended, or it has none: its events come through xb_term_post_key and xb_term_post_mouse); a blocking operation,
 *   no lock is held. `erase` tells the byte its Backspace sends (DEL without it).
 * - `set_size` asks the device for a size (SetMode: without it the model takes any); `resizable` tells whether the
 *   user may change it (WindowResizable()); `suspend` gives the device back to the system while another program runs
 *   (RUN) and takes it again (1, 0); `title` shows a title (UTF-8, no control character).
 * - `snapshot` writes the screen when the program comes to a form feed of the input, which is then no key (the Dump
 *   driver's, for tests).
 * - `main_loop` runs on the process's first thread (a window system's loop, which some systems run there alone) from
 *   when the terminal opened, while the program runs on its own thread, until `end`, which runs when the program
 *   ends, makes it return.
 * - `lines`: the terminal starts with the line output (docs/terminal.md#the-line-output): the console's text and the
 *   standard output's go to it as a stream, until the driver takes the whole screen (xb_term_whole_screen).
 * `console`, `show`, `stream`, `resizable`, `suspend`, `title` and `snapshot` run under the output lock, which keeps
 * the outputs of threads whole and in order. */
typedef struct xb_term_driver {
  const char *name;
  int (*open)(void);
  int (*size)(int32_t *rows, int32_t *cols);
  int (*console)(const struct xb_codepage *cp, const char *text, size_t len);
  void (*show)(int force);
  int (*stream)(const struct xb_codepage *cp, int err, const char *text, size_t len);
  int64_t (*input)(void *buf, size_t n, int64_t ns);
  int (*erase)(void);
  int (*set_size)(int32_t rows, int32_t cols);
  void (*resizable)(int on);
  void (*suspend)(int suspended);
  void (*title)(const char *title);
  void (*snapshot)(void);
  void (*main_loop)(void);
  void (*end)(void);
  int lines;    /* it starts with the line output */
  int keyboard; /* the input is a terminal's keys (Escape and a key are Alt with it; `erase` is Backspace) */
  int mouse;    /* the device has a mouse (MPresent()) */
} xb_term_driver;

/* Registers a driver, kept for the program (the structure is not copied): it replaces a driver of the same name (any
 * letter case), and with `asDefault` it is the one the program uses unless //TERM: names another. */
void xb_term_register(const xb_term_driver *driver, int asDefault);

/* The screen as a driver shows it (xb_screen_read): its size, the cursor and its shape, SetBlink(), DispBegin()'s
 * depth, whether the program wrote on it other than through the console, a count of its changes, and the rows the
 * whole screen scrolled up (down: less) since the start. With a view, the rows that changed since the last read into
 * its cells (`whole`: every row), row by row, each row's flag in `changed`; the view grows as needed. */
typedef struct xb_screen_frame {
  int32_t rows, cols, row, col, held;
  int shape, blink, direct;
  uint32_t version;
  int64_t scrolled;
} xb_screen_frame;
typedef struct xb_screen_view {
  xb_screen_cell *cells;
  size_t cap;
  uint8_t *changed;
  size_t rowsCap;
} xb_screen_view;
void xb_screen_read(xb_screen_frame *f, xb_screen_view *v, int whole);
void xb_screen_size(int32_t *rows, int32_t *cols);
void xb_screen_cursor(int32_t *row, int32_t *col);
/* The console's output on the model: the text read in codepage `cp`, at the cursor (first brought within the
 * screen), as a terminal shows a stream: Chr(13) back to the line's start, Chr(10) to the next line's, Chr(8) one
 * character back (both columns of a wide one), blanking it (from a line's start, to the last column of the line
 * before; at the top left, nothing; a mark right after it goes on no character), Chr(7) nothing, any other character
 * in its cell; the line wraps once its last cell is written, and the screen scrolls up past the bottom one. A UTF-8
 * character the text ends inside of is completed by the next text. */
void xb_screen_console(const struct xb_codepage *cp, const char *text, size_t len);
/* The device changed its size (a driver's): the model takes it (term/screen.c), the mouse's bounds follow, and a
 * K_RESIZE comes in the queue. */
void xb_term_resized(int32_t rows, int32_t cols);
/* A device's events that come as such, not as bytes (a window's): a key's Inkey() code (inkey.ch; K_WINDOW_CLOSE when
 * the user closes the window; 0 is none: not posted, 0 returned) and where it came from (`kind`, terminal.ch's
 * TERM_KEY_TYPED for a character or a control key, else a named key), and the mouse's report: `action` moved,
 * pressed or released (terminal.ch's TERM_MOUSE_*), `button` which one, at (row, col), from which the queue makes
 * Clipper's mouse events. Any thread. */
int xb_term_post_key(int32_t code, int kind);
void xb_term_post_mouse(int action, int button, int32_t row, int32_t col);
/* The driver took the whole screen: the line output ends, the console's text goes on the model alone and the standard
 * output's on the screen (a driver with `lines`, from its `show`). */
void xb_term_whole_screen(void);

/* [ABI] Database drivers (docs/rdd.md#drivers). A work area (xb_area, the runtime's) holds an open table of a driver;
 * a driver written in C registers itself (xb_rdd_register) from a constructor of its object or a library's INIT
 * procedure, before the program's code: one registered under a name the runtime has replaces that driver; one
 * registered with `keep` gives way to a driver of its name, not the runtime's, registered before or after it; one
 * registered as the default (or a replacement of it) is the one USE takes without VIA. Drivers written in xBase
 * inherit DatabaseDriver (rdd/drivers.prg). */
typedef struct xb_area xb_area;
#define XB_FIELD_NAME_SIZE 11 /* 10 characters and a NUL */
#define XB_LASTREC_FRESH UINT32_MAX /* xb_rdd.lastrec: the count read again whatever is known */
enum { XB_LOCKS_CLIPPER, XB_LOCKS_FOXPRO, XB_LOCKS_DBASE };

typedef struct xb_field_info {
  char name[XB_FIELD_NAME_SIZE]; /* upper case */
  char type;                     /* C N D L M */
  uint32_t len;                  /* bytes in the record */
  uint32_t dec;
  uint32_t offset;               /* from the start of the record, whose first byte is the deletion flag */
} xb_field_info;

/* Field writes: done, a value of the wrong type (nothing written), a number too wide (stars written), a file that
 * could not be written (a memo; the error's code given). */
enum { XB_PUT_OK, XB_PUT_TYPE, XB_PUT_WIDTH, XB_PUT_FAILED };

/* Why a table could not be opened: the FError() code, and the file that failed with the generic code and subcode of
 * its error (an Open error, or Corruption detected for a file the driver cannot read; `file` NULL: the table itself,
 * 1001; else a file of the table's, malloc'ed, as its memo file, 1002). */
typedef struct xb_open_failure {
  int32_t oscode;
  int32_t gencode;
  int32_t subcode;
  char *file;
} xb_open_failure;

/* A driver. The operations work on the raw table; those that fail give the FError() code of the failure (an
 * operation that raised its own error, which is then pending, gives none: the work area raises nothing more). A
 * driver of the runtime's own files (DBF, SDF, DELIM) has `memo`, `index`, `text` and `open_with`; another sets them
 * NULL and 0, keeps its state with xb_area_set_state and gives its fields with xb_area_set_fields. */
typedef struct xb_rdd {
  const char *name;
  const char *ext;                   /* its files' extension (dbTableExt()), added to a name without one */
  int text;                          /* a text file's (SDF, DELIM): it keeps no structure, records are lines */
  int delimited;                     /* DELIM's: fields separated, character ones delimited */
  const struct xb_memo_format *memo; /* the memos of the tables it creates (rdd/memo.h); NULL: none in files */
  const struct xb_index_format *index; /* their format (rdd/index.h); NULL: no order of the program's */
  int lockScheme;                    /* XB_LOCKS_CLIPPER, XB_LOCKS_FOXPRO, XB_LOCKS_DBASE */
  /* Whether the driver can make a table of these fields (types, lengths, decimals, sizes), completing them as it
   * stores them (the length of a date, ...); the caller has checked the names. */
  int (*check)(xb_ctx *ctx, const struct xb_rdd *rdd, xb_field_info *fields, uint32_t count);
  /* Creates the table (`count` fields, checked), overwriting a file of the name. */
  int (*create)(xb_ctx *ctx, const struct xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count,
                int32_t *err);
  /* Opens the table into `a` (its state, fields and field count), `exclusive` or shared with other users (a sharing
   * they do not allow: 32), with its memo file. */
  int (*open)(xb_ctx *ctx, xb_area *a, const char *path, int readonly, int exclusive, xb_open_failure *why);
  /* A text driver's open: the file with the fields given (offsets set here), `create`d to be written in record
   * order, or read; `delimiter` DELIM's delimiter and separator (NIL or NULL: the defaults). */
  int (*open_with)(xb_ctx *ctx, xb_area *a, const char *path, const xb_field_info *fields, uint32_t count, int create,
                   const xb_item *delimiter, xb_open_failure *why);
  /* Writes what is pending and frees the state. */
  int (*close)(xb_ctx *ctx, xb_area *a, int32_t *err);
  /* The number of records. A shared table's grows with other programs' appends: it is read again from the file when
   * the count known is below `upTo` (XB_LASTREC_FRESH: always), so a move to a record known to exist reads nothing. */
  uint32_t (*lastrec)(xb_ctx *ctx, xb_area *a, uint32_t upTo);
  /* Makes record `recno` current (outside 1 .. lastrec: the blank record after the last), its bytes unread. */
  int (*go)(xb_ctx *ctx, xb_area *a, uint32_t recno, int32_t *err);
  /* Writes the current record when it changed; with `header`, the header too when the table changed (COMMIT). */
  int (*flush)(xb_ctx *ctx, xb_area *a, int header, int32_t *err);
  /* Has the system write to the disk what it holds of the files the area writes (COMMIT, after flush). */
  int (*sync)(xb_ctx *ctx, xb_area *a, int32_t *err);
  /* Adds a blank record after the last and makes it current (its number in `recno`); shared, it is written at once
   * and locked (unless the file is). */
  int (*append)(xb_ctx *ctx, xb_area *a, uint32_t *recno, int32_t *err);
  /* Takes (`on`) or releases record `recno`'s lock, 0 the file's, not waiting: held by another user, 0 with 33. An
   * exclusive table's locks cost nothing (always 1). */
  int (*lock)(xb_ctx *ctx, xb_area *a, uint32_t recno, int on, int32_t *err);
  int (*get)(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r, int32_t *err);
  int (*put)(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v, int32_t *err);
  /* The bytes of a field in the current record, as stored (`len` of them; after load). */
  const unsigned char *(*field_bytes)(xb_ctx *ctx, xb_area *a, uint32_t field);
  /* The fields' bytes of the current record, side by side past the deleted mark (record_size() - 1 of them, a field's
   * at its offset - 1; a text file's memos take none; after load), and all of them replaced at once: a record copied
   * between two tables of the same fields. */
  const unsigned char *(*record_bytes)(xb_ctx *ctx, xb_area *a);
  int (*put_record_bytes)(xb_ctx *ctx, xb_area *a, const unsigned char *bytes, int32_t *err);
  /* Reads the current record, which navigation leaves unread until it is used: before deleted(), set_deleted() and
   * field_bytes() (get() and put() read it themselves). A record that cannot be read leaves the blank one. */
  int (*load)(xb_ctx *ctx, xb_area *a, int32_t *err);
  /* Shared: the current record is read again at its next use (another program may have changed it), unless it has
   * changes not yet written. */
  void (*refresh)(xb_ctx *ctx, xb_area *a);
  int (*deleted)(xb_ctx *ctx, xb_area *a);
  void (*set_deleted)(xb_ctx *ctx, xb_area *a, int deleted);
  /* Removes the deleted records; removes every record. */
  int (*pack)(xb_ctx *ctx, xb_area *a, int32_t *err);
  int (*zap)(xb_ctx *ctx, xb_area *a, int32_t *err);
  uint32_t (*header_size)(xb_ctx *ctx, xb_area *a);
  uint32_t (*record_size)(xb_ctx *ctx, xb_area *a);
  int64_t (*last_update)(xb_ctx *ctx, xb_area *a); /* a day number, 0 when the table says none */
  /* Marks in the table's header whether it has a production order file (FoxPro's flag), written at once. */
  int (*set_production)(xb_ctx *ctx, xb_area *a, int on, int32_t *err);
  /* Marks the items the driver keeps for the area (NULL: none), for the collector. */
  void (*mark)(xb_area *a, int (*mark)(xb_item *));
} xb_rdd;

/* Registers a driver, kept for the program (the structure is not copied); see above. Whether it is its name's driver
 * (not, with `keep`, when another has the name). */
int   xb_rdd_register(const xb_rdd *rdd, int asDefault, int keep);
/* A driver's state of an open area (NULL until set); its fields, an array the driver keeps (freed by it at close:
 * xb_area_fields gives it back). */
void *xb_area_state(const xb_area *a);
void  xb_area_set_state(xb_area *a, void *state);
void  xb_area_set_fields(xb_area *a, xb_field_info *fields, uint32_t count);
xb_field_info *xb_area_fields(const xb_area *a);
/* The area's current record number, and whether it was opened shared or read-only. */
uint32_t xb_area_recno(const xb_area *a);
int   xb_area_is_shared(const xb_area *a);
int   xb_area_is_readonly(const xb_area *a);

/* [ABI] Program entry, emitted by xbc in the start module: `argv` holds the
 * command-line arguments after the program's name, as strings, which it
 * passes to the start function as its arguments. */
void     xb_app_main(xb_ctx *ctx, uint32_t argc, xb_item *argv);

#ifdef __cplusplus
}
#endif
#endif /* XBRT_H */
