// The C types of the FFI (docs/ffi.md): what a C function declared with EXTERN C FUNCTION takes and gives, and the
// structures and unions declared with STRUCTURE and UNION. One table: the parser reads the names, the xIR keeps the
// types (and a library's module file writes them), the code generator lays them out for the target (the widths of INT,
// LONG, SIZE_T ... are the target's C ABI's; a structure's offsets its DataLayout's).
#pragma once

#include "xbrt.h" // XB_CTYPE_*: the runtime numbers the scalar types alike

#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace xb {

enum class CType : uint8_t {
  Void = XB_CTYPE_VOID,
  Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64,
  Short, UShort, Int, UInt, Long, ULong, LongLong, ULongLong, SizeT, SSizeT, IntPtr, UIntPtr,
  Float, Double,
  Bool,    // C's int, as a logical: .T. for any value but 0 (Windows' BOOL)
  Boolean, // C's bool (1 byte), as a logical
  CString, // const char *: a string's bytes, ended by a NUL (NIL: NULL); a result copied into a new string
  WString, // const uint16_t *: UTF-16 (the Windows API's wide strings) of a string in the program's codepage
  Buffer,  // char *: a copy of a string's bytes C may write into (with @, the variable gets them back)
  Pointer, // void *: an address (XB_T_POINTER; NIL: NULL)
  Count_
};
static_assert((int)CType::UIntPtr == XB_CTYPE_UINTPTR && (int)CType::Boolean == XB_CTYPE_BOOLEAN &&
              (int)CType::Pointer == XB_CTYPE_POINTER && (int)CType::Count_ == XB_CTYPE_SCALARS_);

// The name of each type, as declarations write it (upper case), by CType.
inline constexpr const char *kCTypeNames[] = {
    "VOID",    "INT8",    "INT16",   "INT32",  "INT64",  "UINT8",  "UINT16",   "UINT32",    "UINT64", "SHORT",
    "USHORT",  "INT",     "UINT",    "LONG",   "ULONG",  "LONGLONG", "ULONGLONG", "SIZE_T", "SSIZE_T", "INTPTR",
    "UINTPTR", "FLOAT",   "DOUBLE",  "BOOL",   "BOOLEAN", "CSTRING", "WSTRING",  "BUFFER",  "POINTER"};
static_assert(sizeof kCTypeNames / sizeof kCTypeNames[0] == (size_t)CType::Count_);

// The type a name (upper case) names, or Count_ for none.
inline CType cTypeOf(std::string_view upper) {
  for (size_t k = 0; k < (size_t)CType::Count_; ++k)
    if (upper == kCTypeNames[k]) return (CType)k;
  return CType::Count_;
}

// The integer types, the unsigned ones, and those whose values are unsigned integers in xBase (xbrt.h's rules).
inline bool isCInteger(CType t) { return xb_ctype_is_integer((uint32_t)t); }
inline bool isCUnsigned(CType t) { return xb_ctype_is_unsigned((uint32_t)t); }
inline bool cGivesUnsigned(CType t) { return xb_ctype_gives_unsigned((uint32_t)t); }

// A C type as a declaration writes it: a scalar, a STRUCTURE or UNION by its name (by value), an array of `count`
// elements of a type (a field's: `AS INT32[4]`), or POINTER TO a type. `of` holds the element or pointee (one).
struct CTypeRef {
  enum class Kind : uint8_t { Scalar, Record, Array, Typed };
  Kind kind = Kind::Scalar;
  CType scalar = CType::Void;
  std::string record;              // Record: upper-cased
  std::vector<CTypeRef> of;        // Array, Typed
  uint64_t count = 0;              // Array
  bool operator==(const CTypeRef &) const = default;
  bool is(CType t) const { return kind == Kind::Scalar && scalar == t; }
  // A C pointer: POINTER, or POINTER TO a type.
  bool isPointer() const { return is(CType::Pointer) || kind == Kind::Typed; }
};
inline CTypeRef cScalar(CType t) {
  CTypeRef r;
  r.scalar = t;
  return r;
}

// A field of a STRUCTURE or UNION.
struct CFieldDef {
  std::string name;                // upper-cased
  CTypeRef type;
  bool operator==(const CFieldDef &) const = default;
};

// STRUCTURE name ... ENDSTRUCTURE, UNION name ... ENDUNION, OPAQUE STRUCTURE name (no fields, no size: what a pointer
// points at). A structure nested in another's declaration is one of its own, named OUTER.FIELD. EXTERN C CALLBACK
// name( params ) AS type is one too (`callback`): its parameters are its fields, and a type that names it is a pointer
// to a C function of its type (docs/ffi.md, Callbacks).
struct CStructDef {
  std::string name;                // upper-cased
  bool isUnion = false;
  bool opaque = false;
  std::vector<CFieldDef> fields;
  bool callback = false;
  CTypeRef result;                 // a CALLBACK's (VOID: none)
  bool stdcall = false;            // a CALLBACK of 32-bit Windows' STDCALL
  uint32_t slots = 0;              // a CALLBACK's trampolines: how many of its objects and calls at once
  bool operator==(const CStructDef &) const = default;
};
inline constexpr uint32_t kCallbackSlots = 32;      // a CALLBACK's slots unless SLOTS says
inline constexpr uint32_t kCallbackSlotsMax = 4096; // SLOTS at most (a trampoline each)

// OWNED BY name: the C function that frees a POINTER a C function gives (its result, or an `@` parameter's), itself
// declared EXTERN C FUNCTION with one POINTER parameter (sema/Calls finds where it comes from).
struct COwner {
  std::string name;     // as declared, upper-cased (empty: none)
  std::string symbol;   // its CSignature's
  std::string file;
  bool stdcall = false;
  bool blocking = false;
  bool operator==(const COwner &) const = default;
};

// Where a C function comes from and how it is called (EXTERN C FUNCTION's attributes); or, with `structure`, NAME() of
// a STRUCTURE or UNION, which makes an object of it (no C function).
struct CSignature {
  std::vector<CTypeRef> params;
  std::vector<bool> out;        // per parameter, `@name`: the variable's value goes in, C's comes back into it
  std::vector<COwner> owners;   // per parameter, an `@` pointer's OWNED BY
  CTypeRef result;              // VOID: none
  COwner resultOwner;           // the result's OWNED BY (a pointer)
  std::string symbol;           // NAME "symbol", else the declared name as written
  std::string file;             // LIBRARY "file", ...: loaded at the first call, the files tried in order, each ended
                                // by a NUL but the last (empty: the linker resolves the symbol)
  bool stdcall = false;         // STDCALL (32-bit Windows' API); else the target's C convention
  bool blocking = false;        // BLOCKING: other threads (and the collector) go on while it runs
  std::string structure;        // NAME() of a STRUCTURE: its name (upper-cased)
  std::vector<CStructDef> records; // every structure the types reach, each once (sema/Calls): what lays them out
  bool operator==(const CSignature &) const = default;
};

// The records a module or a signature declares, by name; a fault found in them or in a type, its message.
using CRecordsByName = std::map<std::string, const CStructDef *>;
using CFault = std::function<void(const std::string &message)>;

// Whether `t` names records of `byName` only, an OPAQUE one through a pointer only (`byValue`: `t` is held whole, a
// field's, an element's, a parameter's or a result's), its arrays of one element at least and nothing of VOID; each
// fault into `fault` (common/CTypes.cpp).
bool checkCType(const CTypeRef &t, bool byValue, const CRecordsByName &byName, const CFault &fault);

// What a record declaration is, for messages: "STRUCTURE ", "UNION ", "OPAQUE STRUCTURE ", "CALLBACK ".
std::string kindOf(const CStructDef &d);

// Whether the records are sound: an OPAQUE one has no fields; every other one has fields, of names its own and of
// sound types (checkCType), and holds itself by value neither directly nor through a field's record. Each fault into
// `fault` with the name of the record it is in. Sema checks a module's declarations so, and the reader of a module file
// what a signature carries: what reaches the code generator is sound whichever wrote it.
bool checkCRecords(const CRecordsByName &byName, const std::function<void(const std::string &record,
                                                                          const std::string &message)> &fault);

} // namespace xb
