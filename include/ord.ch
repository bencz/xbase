/*
 * ord.ch - what dbOrderInfo() tells and changes (docs/rdd.md#information-functions), with Clipper's numbers, and
 * ordScope()'s bounds. INDEX ON ... CUSTOM, SET SCOPE and SET DESCENDING are std.ch's. Only #define lines and C
 * comments: the runtime (C) includes this same file.
 */

#ifndef XB_ORD_CH
#define XB_ORD_CH

#define TOPSCOPE              0
#define BOTTOMSCOPE           1

#define DBOI_CONDITION        1  /* ordFor() */
#define DBOI_EXPRESSION       2  /* ordKey() */
#define DBOI_POSITION         3  /* ordKeyNo() */
#define DBOI_KEYGOTO          DBOI_POSITION
#define DBOI_RECNO            4  /* RecNo() */
#define DBOI_NAME             5  /* ordName() */
#define DBOI_NUMBER           6  /* ordNumber() */
#define DBOI_BAGNAME          7  /* ordBagName() */
#define DBOI_INDEXNAME        DBOI_BAGNAME
#define DBOI_BAGEXT           8  /* ordBagExt() */
#define DBOI_INDEXEXT         DBOI_BAGEXT
#define DBOI_ORDERCOUNT       9  /* ordCount( cBag ): the orders open, those of the file when given */
#define DBOI_FILEHANDLE       10 /* the order file's handle */
#define DBOI_ISCOND           11 /* whether it has a FOR condition */
#define DBOI_ISDESC           12 /* ordDescend(), which a new value changes */
#define DBOI_UNIQUE           13 /* ordIsUnique() */
#define DBOI_FULLPATH         20 /* the order file's path, as opened */
#define DBOI_KEYTYPE          24 /* the key's type letter */
#define DBOI_KEYSIZE          25 /* the key's length */
#define DBOI_KEYCOUNT         26 /* ordKeyCount() */
#define DBOI_SETCODEBLOCK     27 /* the key's codeblock */
#define DBOI_KEYDEC           28 /* the key's decimals */
#define DBOI_HPLOCKING        29
#define DBOI_LOCKOFFSET       35
#define DBOI_KEYADD           36 /* ordKeyAdd() with the new value */
#define DBOI_KEYDELETE        37 /* ordKeyDel() with the new value */
#define DBOI_KEYVAL           38 /* the current record's key */
#define DBOI_SCOPETOP         39 /* ordScope( TOPSCOPE ), which a new value sets */
#define DBOI_SCOPEBOTTOM      40 /* ordScope( BOTTOMSCOPE ) */
#define DBOI_SCOPETOPCLEAR    41 /* clears the top bound */
#define DBOI_SCOPEBOTTOMCLEAR 42 /* clears the bottom bound */
#define DBOI_CUSTOM           45 /* whether its entries are the program's, which a new value changes */
#define DBOI_SKIPUNIQUE       46 /* ordSkipUnique() in the direction of the new value */
#define DBOI_KEYSINCLUDED     50 /* the keys an order being made has taken so far */
#define DBOI_KEYNORAW         51 /* ordKeyNo() */
#define DBOI_KEYCOUNTRAW      52 /* ordKeyCount() */
#define DBOI_OPTLEVEL         53
#define DBOI_STRICTREAD       60 /* Set( _SET_STRICTREAD ), which a new value sets */
#define DBOI_OPTIMIZE         61 /* Set( _SET_OPTIMIZE ) */
#define DBOI_AUTOOPEN         62 /* Set( _SET_AUTOPEN ) */
#define DBOI_AUTOORDER        63 /* Set( _SET_AUTORDER ) */
#define DBOI_AUTOSHARE        64 /* Set( _SET_AUTOSHARE ) */

/* sx_IndexType()'s kinds of order files, the reference's numbers: none, a file of one order (NTX, NDX), FoxPro's
 * compact one (none here), a file of several orders (CDX, MDX) */
#define DBOI_TYPE_UNDEF       -1
#define DBOI_TYPE_NONE        0
#define DBOI_TYPE_NONCOMPACT  1
#define DBOI_TYPE_COMPACT     2
#define DBOI_TYPE_COMPOUND    3

/* dbFieldInfo()'s, as Clipper's ord.ch has them: the same as dbstruct.ch's, so that either or both may be included */
#define DBS_NAME 1
#define DBS_TYPE 2
#define DBS_LEN  3
#define DBS_DEC  4

#endif
