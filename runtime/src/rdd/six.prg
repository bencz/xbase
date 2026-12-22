// SIx's functions of tables built on others (docs/rdd.md#six-tables); the rest are rdd/sixtables.c.

#include "dbinfo.ch"
#include "dbstruct.ch"
#include "six.ch"

// sx_Compress( xValue ), sx_Decompress(): a string (or memo) compressed or expanded (_sx_StrCompress(),
// _sx_StrDecompress()), an array's elements each so (a new array), any other value as it is.
FUNCTION sx_Compress( xValue )
RETURN Codec( xValue, .T. )

FUNCTION sx_Decompress( xValue )
RETURN Codec( xValue, .F. )

STATIC FUNCTION Codec( xValue, lCompress )
   LOCAL aResult, i

   IF ValType( xValue ) $ "CM"
      RETURN IIf( lCompress, _sx_StrCompress( xValue ), _sx_StrDecompress( xValue ) )
   ELSEIF ValType( xValue ) == "A"
      aResult := Array( Len( xValue ) )
      FOR i := 1 TO Len( xValue )
         aResult[ i ] := Codec( xValue[ i ], lCompress )
      NEXT
      RETURN aResult
   ENDIF
RETURN xValue

// sx_DefTrigger( nEvent, nArea, nField, [xValue] ): the trigger SIx's programs name for "none": at PREUSE it removes
// itself; every event goes on (.T.). A program may define its own.
FUNCTION sx_DefTrigger( nEvent, nArea, nField, xValue )
   IF nEvent == EVENT_PREUSE
      sx_SetTrigger( TRIGGER_REMOVE )
   ENDIF
RETURN .T.

// sx_IsDBT( [cDriver] ): whether the driver's memo files are DBT files (the default driver's without cDriver).
FUNCTION sx_IsDBT( cDriver )
RETURN rddInfo( RDDI_MEMOTYPE, , cDriver ) == DB_MEMO_DBT

// sx_MemoExt( [cExtension], [cDriver] ): the extension of the driver's memo files before the call; a FlexFile
// driver's files take cExtension (SET MFILEEXT, which every such driver follows); a DBT file's is always ".dbt".
FUNCTION sx_MemoExt( cExtension, cDriver )
   LOCAL cBefore := rddInfo( RDDI_MEMOEXT, , cDriver )

   IF ValType( cExtension ) == "C" .AND. ! Empty( cExtension ) .AND. rddInfo( RDDI_MEMOTYPE, , cDriver ) == DB_MEMO_FPT
      Set( _SET_MFILEEXT, cExtension )
   ENDIF
RETURN cBefore

// sx_MemoBlk( [nSize], [cDriver] ), sx_SetMemoBlock(): the block size of the driver's new memo files before the call;
// a FlexFile driver's take nSize (SET MBLOCKSIZE); a DBT file's blocks are always 512 bytes.
FUNCTION sx_MemoBlk( nSize, cDriver )
RETURN rddInfo( RDDI_MEMOBLOCKSIZE, nSize, cDriver )

FUNCTION sx_SetMemoBlock( nSize, cDriver )
RETURN rddInfo( RDDI_MEMOBLOCKSIZE, nSize, cDriver )

// sx_LockRetry( [nRetries], [cDriver] ): the record and file locks answer at once (docs/rdd.md): nothing is tried
// again, and the number given comes back (the reference's).
FUNCTION sx_LockRetry( nRetries, cDriver )
RETURN nRetries

// sx_Blob2File( cFile, xField ): the field's value (named or by number) into the file, made anew (dbFileGet()).
FUNCTION sx_Blob2File( cFile, xField )
RETURN dbFileGet( FieldOf( xField ), cFile, FILEGET_OVERWRITE )

// sx_File2Blob( cFile, xField, [nAction] ): the file's bytes into the field (dbFilePut()); BLOB_FILECOMPRESS and
// BLOB_FILEENCRYPT store them as they are, as the reference does.
FUNCTION sx_File2Blob( cFile, xField, nAction )
RETURN dbFilePut( FieldOf( xField ), cFile )

STATIC FUNCTION FieldOf( xField )
RETURN IIf( ValType( xField ) == "C", FieldPos( xField ), xField )

// sx_dbCreate( cFile, aStruct, [cDriver] ): dbCreate() of the structure with SIx's variable fields as the "V" fields
// they are (a "V" field 6 bytes longer, a "D" field of 3 bytes and an "I" field of 4 bytes a "V" field); whether the
// table is there after. A driver here keeps no "V" field: dbCreate() refuses one (DBCMD/1014).
FUNCTION sx_dbCreate( cFile, aStruct, cDriver )
   LOCAL aFields := IIf( ValType( aStruct ) == "A", AClone( aStruct ), aStruct ), aField

   IF ValType( aFields ) == "A"
      FOR EACH aField IN aFields
         IF ValType( aField ) == "A" .AND. Len( aField ) >= DBS_LEN .AND. ValType( aField[ DBS_TYPE ] ) == "C" .AND. ;
            ValType( aField[ DBS_LEN ] ) == "N"
            DO CASE
            CASE aField[ DBS_TYPE ] == "V"
               aField[ DBS_LEN ] += 6
            CASE ( aField[ DBS_TYPE ] == "D" .AND. aField[ DBS_LEN ] == 3 ) .OR. ;
                 ( aField[ DBS_TYPE ] == "I" .AND. aField[ DBS_LEN ] == 4 )
               aField[ DBS_TYPE ] := "V"
            ENDCASE
         ENDIF
      NEXT
   ENDIF
   dbCreate( cFile, aFields, cDriver )
RETURN ValType( cFile ) == "C" .AND. dbExists( cFile, , cDriver )

// sx_VSigLen( xField ): the bytes of the field's value (named or by number) in the current area: its length, a "V"
// field's less the 6 of its pointer; 0 for none.
FUNCTION sx_VSigLen( xField )
   LOCAL nField := IIf( ValType( xField ) == "C", FieldPos( xField ), IIf( ValType( xField ) == "N", xField, 0 ) )
   LOCAL nLen := 0

   IF Used() .AND. nField >= 1 .AND. nField <= FCount()
      nLen := FieldLen( nField )
      IF FieldType( nField ) == "V" .AND. nLen >= 6
         nLen -= 6
      ENDIF
   ENDIF
RETURN nLen

// sx_VFGet( cExpression, nLength ): the expression's value in the current area padded or cut to nLength; NIL without
// a table or both arguments.
FUNCTION sx_VFGet( cExpression, nLength )
   IF Used() .AND. PCount() == 2
      RETURN PadR( &cExpression, nLength )
   ENDIF
RETURN NIL
