// dbInfo(), dbRecordInfo(), dbFieldInfo(), AFields(), dbFileGet(), dbFilePut(), BLOBGet(), the drivers' functions
// (rddList(), dbSetDriver(), RddSetDefault(), Dbf()) and the database settings (Set( _SET_MBLOCKSIZE ) to
// Set( _SET_AUTOSHARE ) and their commands): what the reference gives, but where docs/rdd.md says otherwise (handles,
// paths and versions are the runtime's own; extensions are in lower case). Clipper-compatible, so that its run can be
// compared line by line.
#include "set.ch"
#include "dbinfo.ch"
#include "blob.ch"
#include "ord.ch"
#include "rddsys.ch"

#xcommand TRY <x> => BEGIN SEQUENCE ; <x> ; END SEQUENCE

FIELD NAME, AGE, NOTE, N

REQUEST DBFCDX

PROCEDURE Main()
   ErrorBlock( {| e | ShowErr( e ) } )
   Settings()
   Drivers()
   TableInfo()
   RecordInfo()
   FieldInfo()
   Fields()
   Files()
   MemoFiles()
   Production()
   Clean()
RETURN

STATIC PROCEDURE Settings()
   LOCAL i
   ? "defaults"
   FOR i := _SET_MBLOCKSIZE TO _SET_AUTOSHARE
      ?? "", Set( i )
   NEXT
   SET MBLOCKSIZE TO 128
   ? "mblocksize", Set( _SET_MBLOCKSIZE )
   SET MEMOBLOCK TO 32
   ? "memoblock", Set( _SET_MBLOCKSIZE ), Set( _SET_MBLOCKSIZE, "x" ), Set( _SET_MBLOCKSIZE, 64 ), ;
     Set( _SET_MBLOCKSIZE )
   SET MFILEEXT TO ".MMO"
   ? "mfileext", Set( _SET_MFILEEXT ), Set( _SET_MFILEEXT, 5 ), Set( _SET_MFILEEXT, "" ), Len( Set( _SET_MFILEEXT ) )
   SET STRICTREAD ON
   SET OPTIMIZE OFF
   SET AUTOPEN ( .F. )
   ? "logicals", Set( _SET_STRICTREAD ), Set( _SET_OPTIMIZE ), Set( _SET_AUTOPEN ), Set( _SET_AUTOPEN, 1 )
   SET STRICTREAD OFF
   SET OPTIMIZE ON
   SET AUTOPEN ON
   ? "logicals", Set( _SET_STRICTREAD, "ON" ), Set( _SET_STRICTREAD, .F. ), Set( _SET_OPTIMIZE ), Set( _SET_AUTOPEN )
   SET AUTORDER TO 2
   SET AUTOSHARE TO 7
   ? "numbers", Set( _SET_AUTORDER ), Set( _SET_AUTORDER, "x" ), Set( _SET_AUTOSHARE, 0 ), Set( _SET_AUTOSHARE )
   TRY Set( _SET_AUTORDER, -1 )
   ? "autorder", Set( _SET_AUTORDER, 0 ), Set( _SET_AUTORDER )
RETURN

STATIC PROCEDURE Drivers()
   LOCAL a
   ? "default", dbSetDriver(), RddSetDefault()
   ? "set", dbSetDriver( "dbfcdx" ), dbSetDriver(), RddSetDefault( "DBFNTX" ), dbSetDriver( 5 ), dbSetDriver()
   TRY dbSetDriver( "NOPE" )
   TRY dbSetDriver( "" )
   TRY RddSetDefault( "NOPE" )
   ? "kept", dbSetDriver()
   a := rddList()
   ? "full", AScan( a, "DBFNTX" ) > 0, AScan( a, "DBFCDX" ) > 0
   a := rddList( RDT_FULL )
   ? "full only", AScan( a, "DBFNTX" ) > 0, AScan( a, "SDF" ) == 0
   a := rddList( RDT_TRANSFER )
   ? "transfer only", AScan( a, "DBFNTX" ) == 0
   ? "of none", Len( rddList( 3 ) )
   ? "dbf", Dbf() == ""
RETURN

STATIC PROCEDURE TableInfo()
   LOCAL i, x
   TRY dbInfo( DBI_ALIAS )
   dbCreate( "rddi1", { { "NAME", "C", 10, 0 }, { "AGE", "N", 5, 1 }, { "NOTE", "M", 10, 0 } } )
   USE rddi1 ALIAS info
   APPEND BLANK
   REPLACE NAME WITH "Bob", AGE WITH 12.5, NOTE WITH "a memo"
   APPEND BLANK
   GO 1
   ? "dbf", Dbf()
   FOR i := 1 TO 40
      x := dbInfo( i )
      IF i == DBI_LASTUPDATE
         x := ValType( x )
      ELSEIF i == DBI_FILEHANDLE .OR. i == DBI_MEMOHANDLE
         x := ( x >= 0 )
      ELSEIF i == DBI_FULLPATH .OR. i == DBI_TABLEEXT .OR. i == DBI_MEMOEXT
         x := Upper( Right( x, 4 ) )
      ELSEIF i == DBI_GETLOCKARRAY
         x := Len( x )
      ENDIF
      IF x != NIL
         ? "dbinfo", i, x
      ENDIF
   NEXT
   ? "versions", ValType( dbInfo( DBI_DB_VERSION ) ), ValType( dbInfo( DBI_RDD_VERSION, 1 ) )
   x := NOTE
   ? "valid buffer", dbInfo( DBI_VALIDBUFFER )
   SKIP
   ? "moved", dbInfo( DBI_VALIDBUFFER ), dbInfo( DBI_EOF ), dbInfo( DBI_BOF )
   SKIP
   ? "end", dbInfo( DBI_EOF )
   SET FILTER TO AGE > 1
   ? "filter", dbInfo( DBI_DBFILTER )
   SET FILTER TO
   TRY dbInfo()
   TRY dbInfo( "x" )
   ? "of none", dbInfo( 0 ), dbInfo( 999 )
   ? "blobs", dbInfo( DBI_BLOB_ROOT_GET ), BLOBRootPut( "x" ), BLOBDirectGet( 1 )
   CLOSE
RETURN

STATIC PROCEDURE RecordInfo()
   USE rddi1 SHARED
   GO 2
   ? "record", dbRecordInfo( DBRI_DELETED ), dbRecordInfo( DBRI_LOCKED ), dbRecordInfo( DBRI_RECSIZE ), ;
     dbRecordInfo( DBRI_RECNO ), dbRecordInfo( DBRI_UPDATED )
   RLock()
   ? "locked", dbRecordInfo( DBRI_LOCKED ), dbRecordInfo( DBRI_LOCKED, 1 ), dbInfo( DBI_LOCKCOUNT ), ;
     Len( dbInfo( DBI_GETLOCKARRAY ) ), dbInfo( DBI_SHARED )
   REPLACE AGE WITH 3
   ? "updated", dbRecordInfo( DBRI_UPDATED ), dbRecordInfo( DBRI_UPDATED, 1 )
   DELETE
   ? "deleted", dbRecordInfo( DBRI_DELETED ), dbRecordInfo( DBRI_DELETED, 1 ), dbRecordInfo( DBRI_DELETED, 2 ), RecNo()
   FLock()
   ? "file lock", dbInfo( DBI_ISFLOCK ), dbInfo( DBI_LOCKCOUNT ), dbRecordInfo( DBRI_LOCKED, 1 )
   ? "records", dbRecordInfo( DBRI_RECNO, 7 ), dbRecordInfo( DBRI_DELETED, 7 ), dbRecordInfo( DBRI_DELETED, 0 ), ;
     dbRecordInfo( 0 ), dbRecordInfo( 6 )
   TRY dbRecordInfo()
   TRY dbRecordInfo( DBRI_RECNO, "x" )
   RECALL
   CLOSE
RETURN

STATIC PROCEDURE FieldInfo()
   LOCAL i
   USE rddi1
   FOR i := 0 TO 4
      ? "field", i, dbFieldInfo( DBS_NAME, i ), dbFieldInfo( DBS_TYPE, i ), dbFieldInfo( DBS_LEN, i ), ;
        dbFieldInfo( DBS_DEC, i )
   NEXT
   TRY dbFieldInfo()
   TRY dbFieldInfo( DBS_NAME, "NAME" )
   TRY dbFieldInfo( 99, 1 )
   // A DBT table's driver has none of the BLOB codes (FlexFile memos: rdd_flex_more.prg).
   TRY QOut( "blob len", dbFieldInfo( DBS_BLOB_LEN, 3 ) )
   TRY QOut( "blob type", dbFieldInfo( DBS_BLOB_TYPE, 3 ) )
   TRY QOut( "blob get", BLOBGet( 3 ) )
   TRY QOut( "blob from", BLOBGet( 3, 3 ) )
   TRY QOut( "blob part", BLOBGet( 3, 3, 2 ) )
   TRY QOut( "blob past", BLOBGet( 3, 9 ) )
   TRY QOut( "blob pointer", dbFieldInfo( DBS_BLOB_POINTER, 3 ) )
   TRY QOut( "blob offset", dbFieldInfo( DBS_BLOB_OFFSET, 3 ) )
   TRY QOut( "blob of a name", dbFieldInfo( DBS_BLOB_LEN, 1 ) )
   CLOSE
RETURN

STATIC PROCEDURE Fields()
   LOCAL a := Array( 3 ), b := Array( 2 ), c := Array( 4 ), d := { 1, 2, 3, 4 }
   ? "no table", AFields( a ), AFields()
   USE rddi1
   ? "afields", AFields( a, NIL, c, d ), a[ 1 ], a[ 2 ], a[ 3 ], c[ 1 ], c[ 2 ], c[ 3 ], c[ 4 ], d[ 2 ], d[ 4 ]
   ? "shortest", AFields( a, b ), b[ 1 ], b[ 2 ]
   ? "none", AFields(), AFields( 5 ), AFields( {} )
   CLOSE
RETURN

STATIC PROCEDURE Files()
   LOCAL h := FCreate( "rddi_src.txt" )
   FWrite( h, "Hello" + Chr( 0 ) + "World" + Chr( 10 ) + "!" )
   FClose( h )
   FErase( "rddi_out.txt" )
   dbCreate( "rddi2", { { "NAME", "C", 8, 0 }, { "NOTE", "M", 10, 0 }, { "N", "N", 3, 0 } }, "DBFCDX" )
   USE rddi2 VIA "DBFCDX"
   APPEND BLANK
   ? "empty", dbFileGet( 2, "rddi_out.txt", FILEGET_OVERWRITE ), File( "rddi_out.txt" )
   ? "put", dbFilePut( 2, "rddi_src.txt" ), Len( NOTE ), At( Chr( 0 ), NOTE )
   ? "get", dbFileGet( 2, "rddi_out.txt", FILEGET_OVERWRITE ), Len( MemoRead( "rddi_out.txt" ) )
   ? "append", dbFileGet( 2, "rddi_out.txt", FILEGET_APPEND ), Len( MemoRead( "rddi_out.txt" ) )
   TRY BLOBExport( 2, "rddi_out.txt" )
   ? "export", BLOBExport( 2, "rddi_out.txt", FILEGET_OVERWRITE ), Len( MemoRead( "rddi_out.txt" ) )
   ? "import", BLOBImport( 1, "rddi_src.txt" ), Len( NAME ), Left( NAME, 5 )
   TRY dbFileGet( 9, "rddi_out.txt", 0 )
   TRY dbFileGet( 3, "rddi_out.txt", 0 )
   TRY dbFileGet( 2, "rddi_out.txt" )
   TRY dbFileGet( "NOTE", "rddi_out.txt", 0 )
   TRY dbFilePut( 2 )
   TRY dbFilePut( 2, "rddi_none.txt" )
   TRY dbFilePut( 3, "rddi_src.txt" )
   GO BOTTOM
   SKIP
   ? "at the end", dbFilePut( 2, "rddi_src.txt" ), dbFileGet( 2, "rddi_end.txt", 0 ), File( "rddi_end.txt" )
   CLOSE
   FErase( "rddi_src.txt" )
   FErase( "rddi_out.txt" )
RETURN

// SET MBLOCKSIZE is the block size of new FPT files, SET MFILEEXT their extension; DBT files keep theirs.
STATIC PROCEDURE MemoFiles()
   LOCAL h, c := Space( 8 )
   SET MBLOCKSIZE TO 32
   dbCreate( "rddi3", { { "NOTE", "M", 10, 0 } }, "DBFCDX" )
   USE rddi3 VIA "DBFCDX"
   APPEND BLANK
   REPLACE NOTE WITH "abc"
   APPEND BLANK
   REPLACE NOTE WITH "defgh"
   ? "fpt", dbInfo( DBI_MEMOBLOCKSIZE ), NOTE
   CLOSE
   h := FOpen( "rddi3.fpt" )
   FRead( h, @c, 8 )
   ? "header", Asc( SubStr( c, 7, 1 ) ), Asc( SubStr( c, 8, 1 ) ), FSeek( h, 0, 2 )
   FClose( h )
   SET MBLOCKSIZE TO 1024
   dbCreate( "rddi4", { { "NOTE", "M", 10, 0 } } )
   USE rddi4
   ? "dbt", dbInfo( DBI_MEMOBLOCKSIZE )
   CLOSE
   SET MBLOCKSIZE TO 64
   SET MFILEEXT TO ".MMO"
   dbCreate( "rddi5", { { "NOTE", "M", 10, 0 } }, "DBFCDX" )
   dbCreate( "rddi6", { { "NOTE", "M", 10, 0 } } )
   ? "made", File( "rddi5.mmo" ), File( "rddi5.fpt" ), File( "rddi6.dbt" )
   USE rddi5 VIA "DBFCDX"
   APPEND BLANK
   REPLACE NOTE WITH "in mmo"
   ? "mmo", dbInfo( DBI_MEMOEXT ), NOTE
   CLOSE
   SET MFILEEXT TO ""
   BEGIN SEQUENCE
      USE rddi5 VIA "DBFCDX"
   END SEQUENCE
   ? "without", Used()
RETURN

// SET AUTOPEN: USE opens the production file; SET AUTORDER: which of its orders controls.
STATIC PROCEDURE Production()
   LOCAL i
   dbCreate( "rddi7", { { "NAME", "C", 8, 0 }, { "N", "N", 3, 0 } }, "DBFCDX" )
   USE rddi7 VIA "DBFCDX"
   FOR i := 1 TO 3
      APPEND BLANK
      REPLACE NAME WITH Chr( 68 - i ), N WITH i
   NEXT
   INDEX ON NAME TAG nm
   INDEX ON N TAG nn
   CLOSE
   USE rddi7 VIA "DBFCDX"
   ? "autopen", dbOrderInfo( DBOI_ORDERCOUNT ), IndexOrd(), RecNo()
   CLOSE
   SET AUTOPEN OFF
   USE rddi7 VIA "DBFCDX"
   ? "off", dbOrderInfo( DBOI_ORDERCOUNT ), IndexOrd()
   CLOSE
   SET AUTOPEN ON
   SET AUTORDER TO 1
   USE rddi7 VIA "DBFCDX"
   ? "autorder", dbOrderInfo( DBOI_ORDERCOUNT ), IndexOrd(), RecNo(), ordName( 1 )
   CLOSE
   SET AUTORDER TO 5
   USE rddi7 VIA "DBFCDX"
   ? "past", IndexOrd(), RecNo()
   CLOSE
   SET AUTORDER TO 0
RETURN

STATIC PROCEDURE Clean()
   LOCAL i
   FOR i := 1 TO 7
      FErase( "rddi" + Str( i, 1 ) + ".dbf" )
      FErase( "rddi" + Str( i, 1 ) + ".dbt" )
      FErase( "rddi" + Str( i, 1 ) + ".fpt" )
      FErase( "rddi" + Str( i, 1 ) + ".cdx" )
   NEXT
   FErase( "rddi5.mmo" )
RETURN

STATIC FUNCTION ShowErr( e )
   ? "error", e:subsystem, e:subcode, e:genCode, e:description, Upper( e:operation ), e:filename, e:osCode
   BREAK
RETURN NIL
