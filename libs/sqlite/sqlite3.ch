// The SQLite C library's functions libs/sqlite calls (docs/libraries.md#sqlite), through the FFI (docs/ffi.md): the
// system's libsqlite3, loaded at the first call. The values are the C header's (sqlite3.h).
#ifndef SQLITE3_CH
#define SQLITE3_CH

#ifdef __PLATFORM__WINDOWS
   #define SQLITE_LIBRARY LIBRARY "sqlite3.dll"
#else
   #ifdef __PLATFORM__DARWIN
      #define SQLITE_LIBRARY LIBRARY "libsqlite3.dylib"
   #else
      #define SQLITE_LIBRARY LIBRARY "libsqlite3.so.0"
   #endif
#endif

#define SQLITE_OK               0
#define SQLITE_BUSY             5
#define SQLITE_LOCKED           6
#define SQLITE_ROW              100
#define SQLITE_DONE             101

#define SQLITE_INTEGER          1
#define SQLITE_FLOAT            2
#define SQLITE_NULL             5

#define SQLITE_OPEN_READONLY    0x00000001
#define SQLITE_OPEN_READWRITE   0x00000002
#define SQLITE_OPEN_CREATE      0x00000004
#define SQLITE_OPEN_FULLMUTEX   0x00010000

// sqlite3_bind_text()'s destructor argument that has SQLite copy the bytes (the header's SQLITE_TRANSIENT, the
// pointer -1, passed as the pointer-sized integer it is).
#define SQLITE_TRANSIENT        -1

EXTERN C FUNCTION sqlite3_open_v2( cFile AS CSTRING, @pDb AS POINTER OWNED BY sqlite3_close_v2, nFlags AS INT, ;
                                   pVfs AS POINTER ) AS INT BLOCKING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_close_v2( pDb AS POINTER ) AS INT BLOCKING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_busy_timeout( pDb AS POINTER, nMs AS INT ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_errmsg( pDb AS POINTER ) AS CSTRING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_total_changes( pDb AS POINTER ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_last_insert_rowid( pDb AS POINTER ) AS INT64 SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_prepare_v2( pDb AS POINTER, cSql AS CSTRING, nBytes AS INT, ;
                                      @pStmt AS POINTER OWNED BY sqlite3_finalize, pTail AS POINTER ) AS INT ;
                                      BLOCKING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_finalize( pStmt AS POINTER ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_sql( pStmt AS POINTER ) AS CSTRING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_bind_parameter_count( pStmt AS POINTER ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_step( pStmt AS POINTER ) AS INT BLOCKING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_reset( pStmt AS POINTER ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_clear_bindings( pStmt AS POINTER ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_bind_int64( pStmt AS POINTER, nAt AS INT, nValue AS INT64 ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_bind_double( pStmt AS POINTER, nAt AS INT, nValue AS DOUBLE ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_bind_text( pStmt AS POINTER, nAt AS INT, cValue AS CSTRING, nBytes AS INT, ;
                                     nDestructor AS INTPTR ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_bind_null( pStmt AS POINTER, nAt AS INT ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_column_count( pStmt AS POINTER ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_column_name( pStmt AS POINTER, nColumn AS INT ) AS CSTRING SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_column_type( pStmt AS POINTER, nColumn AS INT ) AS INT SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_column_int64( pStmt AS POINTER, nColumn AS INT ) AS INT64 SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_column_double( pStmt AS POINTER, nColumn AS INT ) AS DOUBLE SQLITE_LIBRARY
EXTERN C FUNCTION sqlite3_column_text( pStmt AS POINTER, nColumn AS INT ) AS CSTRING SQLITE_LIBRARY

#endif
