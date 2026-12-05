/*
 * blob.ch - Clipper's functions of a memo file's binary large objects as the information functions they are
 * (docs/rdd.md#information-functions). BLOBGet(), BLOBExport() and BLOBImport() work on any memo field; the others
 * reach the memo file's objects by pointer and its root, which no driver here keeps: they give NIL.
 */

#ifndef XB_BLOB_CH
#define XB_BLOB_CH

#include "dbinfo.ch"

#xtranslate BLOBDirectExport( <nPointer>, <cTargetFile> [, <nMode>] ) => ;
            dbInfo( DBI_BLOB_DIRECT_EXPORT, { <nPointer>, <cTargetFile>, ;
                    iif( <.nMode.>, <nMode>, BLOB_EXPORT_OVERWRITE ) } )
#xtranslate BLOBDirectGet( <nPointer> [, <nStart> [, <nCount>]] ) => ;
            dbInfo( DBI_BLOB_DIRECT_GET, { <nPointer>, <nStart>, <nCount> } )
#xtranslate BLOBDirectImport( <nOldPointer>, <cSourceFile> ) => ;
            dbInfo( DBI_BLOB_DIRECT_IMPORT, { <nOldPointer>, <cSourceFile> } )
#xtranslate BLOBDirectPut( [<nOldPointer>], <xBlob> ) => ;
            dbInfo( DBI_BLOB_DIRECT_PUT, { <nOldPointer>, <xBlob> } )
#xtranslate BLOBGet( <nField> [, <nStart> [, <nCount>]] ) => ;
            dbFieldInfo( DBS_BLOB_GET, <nField>, { <nStart>, <nCount> } )
#xtranslate BLOBRootGet() => dbInfo( DBI_BLOB_ROOT_GET )
#xtranslate BLOBRootLock() => dbInfo( DBI_BLOB_ROOT_LOCK )
#xtranslate BLOBRootPut( <xBlob> ) => dbInfo( DBI_BLOB_ROOT_PUT, <xBlob> )
#xtranslate BLOBRootUnlock() => dbInfo( DBI_BLOB_ROOT_UNLOCK )
#xtranslate BLOBExport( <nField>, <cTargetFile> [, <nMode>] ) => dbFileGet( <nField>, <cTargetFile>, <nMode> )
#xtranslate BLOBImport( <nField>, <cSourceFile> ) => dbFilePut( <nField>, <cSourceFile> )
#xtranslate BLOBRootDelete() => BLOBRootPut( "" )

#endif
