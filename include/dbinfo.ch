/*
 * dbinfo.ch - what dbInfo(), dbRecordInfo(), dbFieldInfo() and rddInfo() tell (docs/rdd.md#information-functions),
 * with Clipper's numbers (the reference's for its additions). Only #define lines and C comments: the runtime (C)
 * includes this same file.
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
#define DBI_LOCKSCHEME     128 /* the reference's: the lock scheme the table follows (DB_DBFLOCK_*) */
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
/* rddInfo(), the reference's (docs/rdd.md#information-functions) */
#define RDDI_ISDBF          1  /* the driver's tables are DBF files */
#define RDDI_CANPUTREC      2  /* records can be written */
#define RDDI_DELIMITER      3  /* a text driver's field delimiter */
#define RDDI_SEPARATOR      4  /* and its field separator */
#define RDDI_TABLEEXT       5  /* its tables' extension */
#define RDDI_MEMOEXT        6  /* its memo files' extension */
#define RDDI_ORDBAGEXT      7  /* its order files' extension */
#define RDDI_ORDEREXT       8
#define RDDI_ORDSTRUCTEXT   9  /* its production order files' extension ("" for none) */
#define RDDI_LOCAL         10  /* its tables are local files */
#define RDDI_REMOTE        11
#define RDDI_TABLETYPE     13  /* DB_DBF_STD */
#define RDDI_MEMOTYPE      14  /* DB_MEMO_* */
#define RDDI_LARGEFILE     15  /* tables of 4 GiB or more */
#define RDDI_LOCKSCHEME    16  /* DB_DBFLOCK_*: the scheme of its tables */
#define RDDI_STRUCTORD     21  /* production order files */
#define RDDI_STRICTREAD    22  /* Set( _SET_STRICTREAD ) */
#define RDDI_OPTIMIZE      24  /* Set( _SET_OPTIMIZE ) */
#define RDDI_AUTOOPEN      26  /* Set( _SET_AUTOPEN ) */
#define RDDI_AUTOORDER     27  /* Set( _SET_AUTORDER ) */
#define RDDI_AUTOSHARE     28  /* Set( _SET_AUTOSHARE ) */
#define RDDI_MULTITAG      29  /* several orders in an order file */
#define RDDI_SORTRECNO     30  /* equal keys kept in record order */
#define RDDI_MULTIKEY      31  /* custom orders */
#define RDDI_MEMOBLOCKSIZE 32  /* the block size of its new memo files */
#define RDDI_MEMOVERSION   33  /* DB_MEMOVER_* */
#define RDDI_MEMOREUSE     36  /* freed memo blocks used again */
#define RDDI_BLOB_SUPPORT  37  /* BLOB files of their own (DBFBLOB) */

#define DB_DBF_STD          1
#define DB_MEMO_NONE        0
#define DB_MEMO_DBT         1
#define DB_MEMO_FPT         2
#define DB_MEMO_SMT         3
#define DB_MEMOVER_STD      1
#define DB_MEMOVER_SIX      2
#define DB_MEMOVER_FLEX     3
/* Lock schemes (SET DBFLOCKSCHEME, RDDI_LOCKSCHEME, DBI_LOCKSCHEME; docs/rdd.md#the-file-protocol): the reference's
 * numbers (4 and 5, its schemes past 32-bit records and of 64-bit files, are taken by number), and xbase's 7, dBASE
 * IV's. */
#define DB_DBFLOCK_DEFAULT  0
#define DB_DBFLOCK_CLIPPER  1
#define DB_DBFLOCK_COMIX    2
#define DB_DBFLOCK_VFP      3
#define DB_DBFLOCK_CLIPPER2 6
#define DB_DBFLOCK_DBASE4   7

#define ERDD_OPEN_FILE     1101
#define ERDD_CREATE_FILE   1102

#define _DBINFO_CH
#endif
