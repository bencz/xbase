// SIx's functions of memos and of tables' structures (docs/rdd.md#six-tables)
#include "six.ch"
#include "fileio.ch"

REQUEST DBFCDX

PROCEDURE Main()
   LOCAL i, nBefore, aEvals := {}, oErr

   ? "isdbt", sx_IsDBT(), sx_IsDBT( "DBFCDX" ), sx_IsDBT( "DBFNTX" ), sx_IsDBT( "DBFMDX" ), sx_IsDBT( "SDF" )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_IsDBT( "NODRIVER" )
   RECOVER USING oErr
      ? "no driver", oErr:subsystem, oErr:subCode
   END SEQUENCE
   // The extension and block size of new memo files: a FlexFile driver's take them (SET MFILEEXT, SET MBLOCKSIZE);
   // a DBT file's are ".dbt" and 512 (the reference reports 64)
   ? "memoext", sx_MemoExt(), sx_MemoExt( NIL, "DBFCDX" ), sx_MemoExt( ".xyz", "DBFCDX" ), ;
     sx_MemoExt( NIL, "DBFCDX" ), ;
     Set( _SET_MFILEEXT ), sx_MemoExt( ".abc" ), sx_MemoExt( NIL, "DBFCDX" )
   ? sx_MemoExt( "", "DBFCDX" ), sx_MemoExt( 5, "DBFCDX" ), sx_MemoExt( NIL, "DBFCDX" )
   Set( _SET_MFILEEXT, "" )
   ? "memoblk", sx_MemoBlk(), sx_MemoBlk( NIL, "DBFCDX" ), sx_MemoBlk( 128, "DBFCDX" ), sx_MemoBlk( NIL, "DBFCDX" ), ;
     sx_SetMemoBlock( 32, "DBFCDX" ), sx_MemoBlk( NIL, "DBFCDX" ), Set( _SET_MBLOCKSIZE ), sx_MemoBlk( 1024 )
   Set( _SET_MBLOCKSIZE, 64 )
   ? "lockretry", sx_LockRetry(), sx_LockRetry( 5 ), sx_LockRetry()

   // A field's value into a file and back, the field named or by number; the actions store the bytes as they are
   FErase( "six_memo.dbf" ); FErase( "six_memo.fpt" ); FErase( "six_memo_out.txt" ); FErase( "six_memo_in.txt" )
   dbCreate( "six_memo", { { "NAME", "C", 10, 0 }, { "M", "M", 10, 0 } }, "DBFCDX" )
   USE six_memo VIA "DBFCDX"
   APPEND BLANK
   REPLACE M WITH "memo text", NAME WITH "name"
   ? "blob2file", sx_Blob2File( "six_memo_out.txt", "M" ), MemoRead( "six_memo_out.txt" ), ;
     sx_Blob2File( "six_memo_out.txt", 1 ), MemoRead( "six_memo_out.txt" )
   MemoWrit( "six_memo_in.txt", "from file" )
   ? "file2blob", sx_File2Blob( "six_memo_in.txt", "M", BLOB_FILECOMPRESS ), FIELD->M, ;
     sx_File2Blob( "six_memo_in.txt", 2, BLOB_FILEENCRYPT ), FIELD->M, sx_File2Blob( "six_memo_in.txt", "m" ), FIELD->M
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_Blob2File( "six_memo_out.txt", "NOPE" )
   RECOVER USING oErr
      ? "no field", oErr:subsystem, oErr:subCode, oErr:description
   END SEQUENCE
   // a FlexFile file keeps its memos where they are
   ? "memopack fpt", sx_MemoPack(), FIELD->M
   CLOSE
   ? "no area", sx_MemoPack(), sx_VSigLen( 1 ), sx_VFGet( "1", 3 )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_Blob2File( "six_memo_out.txt", "M" )
   RECOVER USING oErr
      ? "no table", oErr:subsystem, oErr:subCode
   END SEQUENCE

   // sx_MemoPack(): a DBT file written again with every record's memo (deleted ones too), from its first block
   FErase( "six_memo.dbt" )
   dbCreate( "six_memo", { { "NAME", "C", 10, 0 }, { "M", "M", 10, 0 } } )
   USE six_memo SHARED
   FOR i := 1 TO 6
      APPEND BLANK
      REPLACE NAME WITH Str( i, 1 ), M WITH Replicate( Chr( 64 + i ), 300 * i )
   NEXT
   FOR i := 1 TO 6
      GO i
      RLock()
      REPLACE M WITH Replicate( Chr( 96 + i ), 200 * i )
   NEXT
   GO 3
   RLock()
   DELETE
   GO 5
   RLock()
   REPLACE M WITH ""
   UNLOCK
   nBefore := FileSize( "six_memo.dbt" )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_MemoPack()
   RECOVER USING oErr
      ? "shared", oErr:subsystem, oErr:subCode, oErr:description
   END SEQUENCE
   CLOSE
   USE six_memo READONLY
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_MemoPack()
   RECOVER USING oErr
      ? "readonly", oErr:subsystem, oErr:subCode, oErr:description
   END SEQUENCE
   CLOSE
   USE six_memo EXCLUSIVE
   GO 2
   ? "memopack", sx_MemoPack( 1024, {|| AAdd( aEvals, RecNo() ) }, 1 ), Len( aEvals ), RecNo(), LastRec()
   ? nBefore, FileSize( "six_memo.dbt" ), FileSize( "six_memo.dbt" ) < nBefore
   FOR i := 1 TO 6
      GO i
      ? i, Deleted(), Len( FIELD->M ), FIELD->M == Replicate( Chr( 96 + i ), IIf( i == 5, 0, 200 * i ) )
   NEXT
   // at the end: the blank record stays blank
   GO BOTTOM
   SKIP
   ? "at the end", sx_MemoPack(), Eof(), FIELD->NAME + "|", Len( FIELD->M )
   CLOSE

   // sx_dbCreate(): dbCreate() of SIx's variable fields (no driver here keeps one); whether the table is there
   FErase( "six_memo2.dbf" )
   ? "dbcreate", sx_dbCreate( "six_memo2", { { "A", "C", 10, 0 }, { "B", "N", 5, 0 } } )
   USE six_memo2
   ? List( dbStruct() )
   ? "vsiglen", sx_VSigLen( 1 ), sx_VSigLen( "B" ), sx_VSigLen( "NONE" ), sx_VSigLen( 0 ), sx_VSigLen( 3 ), ;
     sx_VSigLen(), sx_VSigLen( .T. )
   APPEND BLANK
   REPLACE A WITH "abc"
   ? "vfget", sx_VFGet( "A", 2 ) + "|", sx_VFGet( "A" ), sx_VFGet( "A+'x'", 15 ) + "|", sx_VFGet( "B", 3 )
   CLOSE
   FErase( "six_memo2.dbf" )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_dbCreate( "six_memo2", { { "A", "V", 10, 0 } } )
   RECOVER USING oErr
      ? "v field", oErr:subsystem, oErr:subCode, File( "six_memo2.dbf" )
   END SEQUENCE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_dbCreate( "six_memo2", { { "A", "D", 3, 0 } } )
   RECOVER USING oErr
      ? "3-byte date", oErr:subsystem, oErr:subCode, File( "six_memo2.dbf" )
   END SEQUENCE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_dbCreate( "six_memo2", 5 )
   RECOVER USING oErr
      ? "no structure", oErr:subsystem, oErr:subCode, File( "six_memo2.dbf" )
   END SEQUENCE

   FErase( "six_memo.dbf" ); FErase( "six_memo.fpt" ); FErase( "six_memo.dbt" )
   FErase( "six_memo_out.txt" ); FErase( "six_memo_in.txt" ); FErase( "six_memo2.dbf" )
RETURN

STATIC FUNCTION FileSize( cFile )
   LOCAL h := FOpen( cFile ), n := FSeek( h, 0, FS_END )

   FClose( h )
RETURN n

STATIC FUNCTION List( a )
   LOCAL c := "", x

   FOR EACH x IN a
      c += IIf( ValType( x ) == "A", "{" + List( x ) + "}", IIf( ValType( x ) == "N", LTrim( Str( x ) ), x ) ) + " "
   NEXT
RETURN c
