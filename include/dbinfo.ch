/*
 * dbinfo.ch - what dbInfo(), dbRecordInfo() and dbFieldInfo() tell (docs/rdd.md#information-functions), with
 * Clipper's numbers. Only #define lines and C comments: the runtime (C) includes this same file.
 */

#ifndef _DBINFO_CH

/* dbRecordInfo() */
#define DBRI_DELETED       1  /* the record's deleted mark */
#define DBRI_LOCKED        2  /* whether the area holds its lock */
#define DBRI_RECSIZE       3  /* the record's length */
#define DBRI_RECNO         4  /* its number */
#define DBRI_UPDATED       5  /* whether it has changes not yet written */

/* dbInfo() */
#define DBI_ISDBF          1  /* the table is a DBF file */
#define DBI_CANPUTREC      2  /* records can be written */
#define DBI_GETHEADERSIZE  3  /* Header() */
#define DBI_LASTUPDATE     4  /* LUpdate() */
#define DBI_GETDELIMITER   5  /* a text file's delimiter */
#define DBI_SETDELIMITER   6
#define DBI_GETRECSIZE     7  /* RecSize() */
#define DBI_GETLOCKARRAY   8  /* dbRLockList() */
#define DBI_TABLEEXT       9  /* the table's extension */
#define DBI_FULLPATH       10 /* the table's path, as opened */
#define DBI_ISFLOCK        20 /* whether the area holds the file lock */
#define DBI_CHILDCOUNT     22 /* the relations from the area */
#define DBI_FILEHANDLE     23 /* the table's file handle */
#define DBI_BOF            26 /* Bof() */
#define DBI_EOF            27 /* Eof() */
#define DBI_DBFILTER       28 /* dbFilter() */
#define DBI_FOUND          29 /* Found() */
#define DBI_FCOUNT         30 /* FCount() */
#define DBI_LOCKCOUNT      31 /* the record locks the area holds */
#define DBI_VALIDBUFFER    32 /* whether the current record's bytes are read */
#define DBI_ALIAS          33 /* Alias() */
#define DBI_GETSCOPE       34
#define DBI_LOCKOFFSET     35
#define DBI_SHARED         36 /* whether the table is open shared */
#define DBI_MEMOEXT        37 /* the memo file's extension */
#define DBI_MEMOHANDLE     38 /* the memo file's handle */
#define DBI_MEMOBLOCKSIZE  39 /* the memo file's block size */
#define DBI_DB_VERSION     101 /* the runtime's version */
#define DBI_RDD_VERSION    102 /* the driver's version */
#define DBI_USER           1000 /* the first number a driver of the program's may tell about */

/* The binary large objects of memo files, through dbInfo() (blob.ch) */
#define DBI_BLOB_DIRECT_EXPORT  201
#define DBI_BLOB_DIRECT_GET     202
#define DBI_BLOB_DIRECT_IMPORT  203
#define DBI_BLOB_DIRECT_PUT     204
#define DBI_BLOB_ROOT_GET       205
#define DBI_BLOB_ROOT_PUT       206
#define DBI_BLOB_ROOT_LOCK      207
#define DBI_BLOB_ROOT_UNLOCK    208
#define DBI_BLOB_DIRECT_LEN     209
#define DBI_BLOB_DIRECT_TYPE    210
#define DBI_BLOB_INTEGRITY      211
#define DBI_BLOB_OFFSET         212
#define DBI_BLOB_RECOVER        213

/* ... and through dbFieldInfo() (dbstruct.ch's DBS_NAME to DBS_DEC tell the rest) */
#define DBS_BLOB_GET            201 /* a memo's bytes from a position */
#define DBS_BLOB_LEN            202 /* its length */
#define DBS_BLOB_OFFSET         203
#define DBS_BLOB_POINTER        204
#define DBS_BLOB_TYPE           205 /* its value's type letter */

/* The modes of BLOBDirectExport() and dbFileGet() */
#define BLOB_EXPORT_APPEND      1
#define BLOB_EXPORT_OVERWRITE   0
#define FILEGET_APPEND          1
#define FILEGET_OVERWRITE       0

/* The subcodes of the drivers' errors */
#define ERDD_OPEN_MEMO     1002
#define ERDD_CREATE_MEMO   1005
#define ERDD_OUTOFMEMORY   1104
#define ERDD_READ          1010
#define ERDD_WRITE         1011
#define ERDD_DATATYPE      1020
#define ERDD_UNLOCKED      1022
#define ERDD_OPEN_FILE     1101
#define ERDD_CREATE_FILE   1102

#define _DBINFO_CH
#endif
