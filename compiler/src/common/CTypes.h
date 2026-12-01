// The C types of the FFI (docs/ffi.md): what a C function declared with EXTERN C FUNCTION takes and gives, by name.
// One table: the parser reads the names, the xIR keeps the types (and a library's module file writes them), the code
// generator gives each its machine type for the target (the widths of INT, LONG, SIZE_T ... are the target's C ABI's).
#pragma once

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace xb {

enum class CType : uint8_t {
  Void,
  Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64,
  Short, UShort, Int, UInt, Long, ULong, LongLong, ULongLong, SizeT, SSizeT, IntPtr, UIntPtr,
  Float, Double,
  Bool,    // C's int, as a logical: .T. for any value but 0
  CString, // const char *: a string's bytes, ended by a NUL (NIL: NULL); a result copied into a new string
  WString, // const uint16_t *: UTF-16 (the Windows API's wide strings) of a string in the program's codepage
  Buffer,  // char *: a copy of a string's bytes C may write into (with @, the variable gets them back)
  Pointer, // void *: an address (XB_T_POINTER; NIL: NULL)
  Count_
};

// The name of each type, as declarations write it (upper case), by CType.
inline constexpr const char *kCTypeNames[] = {
    "VOID",  "INT8",  "INT16", "INT32", "INT64",    "UINT8",     "UINT16", "UINT32",  "UINT64",  "SHORT",   "USHORT",
    "INT",   "UINT",  "LONG",  "ULONG", "LONGLONG", "ULONGLONG", "SIZE_T", "SSIZE_T", "INTPTR",  "UINTPTR", "FLOAT",
    "DOUBLE", "BOOL", "CSTRING", "WSTRING", "BUFFER", "POINTER"};
static_assert(sizeof kCTypeNames / sizeof kCTypeNames[0] == (size_t)CType::Count_);

// The type a name (upper case) names, or Count_ for none.
inline CType cTypeOf(std::string_view upper) {
  for (size_t k = 0; k < (size_t)CType::Count_; ++k)
    if (upper == kCTypeNames[k]) return (CType)k;
  return CType::Count_;
}

inline bool isCInteger(CType t) { return t >= CType::Int8 && t <= CType::UIntPtr; }
inline bool isCUnsigned(CType t) {
  return t == CType::UInt8 || t == CType::UInt16 || t == CType::UInt32 || t == CType::UInt64 ||
         t == CType::UShort || t == CType::UInt || t == CType::ULong || t == CType::ULongLong || t == CType::SizeT ||
         t == CType::UIntPtr;
}

// The unsigned C types whose values are unsigned integers (XB_T_UINT) in xBase, on every target alike: the 64-bit ones
// and those of a pointer's width on some (ULONG, SIZE_T, UINTPTR). The narrower unsigned ones are plain integers.
inline bool cGivesUnsigned(CType t) {
  return t == CType::UInt64 || t == CType::ULongLong || t == CType::ULong || t == CType::SizeT || t == CType::UIntPtr;
}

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

// Where a C function comes from and how it is called (EXTERN C FUNCTION's attributes).
struct CSignature {
  std::vector<CType> params;
  std::vector<bool> out;        // per parameter, `@name`: the variable's value goes in, C's comes back into it
  std::vector<COwner> owners;   // per parameter, an `@` POINTER's OWNED BY
  CType result = CType::Void;
  COwner resultOwner;           // the result's OWNED BY (a POINTER)
  std::string symbol;           // NAME "symbol", else the declared name as written
  std::string file;             // LIBRARY "file": loaded at the first call (empty: the linker resolves the symbol)
  bool stdcall = false;         // STDCALL (32-bit Windows' API); else the target's C convention
  bool blocking = false;        // BLOCKING: other threads (and the collector) go on while it runs
  bool operator==(const CSignature &) const = default;
};

} // namespace xb
