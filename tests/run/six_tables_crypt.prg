// SIx's encrypted tables (docs/rdd.md#six-tables): the bytes as the reference writes them, its files read
#include "six.ch"

REQUEST DBFCDX

PROCEDURE Main()
   LOCAL i, x, aRows

   FErase( "six_crypt.dbf" )
   dbCreate( "six_crypt", { { "NAME", "C", 10, 0 }, { "NUM", "N", 5, 1 }, { "D", "D", 8, 0 }, { "L", "L", 1, 0 } } )
   USE six_crypt EXCLUSIVE
   ? "plain", sx_TableType(), sx_IDType(), sx_TableName()
   FOR i := 1 TO 4
      APPEND BLANK
      REPLACE NAME WITH "rec" + Str( i, 1 ), NUM WITH i * 1.5, D WITH SToD( "20240102" ) + i, L WITH i % 2 == 0
   NEXT
   GO 2
   DELETE
   ? "setpass", sx_SetPass( "pw12" ), sx_TableType(), sx_IDType()
   ? "encrypt", sx_DbfEncrypt( "secret" ), sx_TableType(), sx_IDType()
   GO TOP
   ? FIELD->NAME, FIELD->NUM, FIELD->D, FIELD->L, Deleted()
   GO 2
   ? FIELD->NAME, FIELD->NUM, FIELD->D, FIELD->L, Deleted(), sx_IDType()
   ? "again", sx_DbfEncrypt( "other" ), sx_TableType()
   ? "key", Hex( sx_SetPass( 1, "" ) ), Hex( sx_Encrypt( "abc" ) ), sx_Decrypt( sx_Encrypt( "abc" ) )
   CLOSE
   ? "file", Bytes( "six_crypt.dbf" )

   USE six_crypt EXCLUSIVE
   ? "no key", sx_TableType(), sx_IDType(), Hex( FIELD->NAME ), Deleted(), sx_SetPass( 1, "" )
   ? sx_SetPass( "secret" ), FIELD->NAME, FIELD->NUM, Deleted()
   GO 2
   ? FIELD->NAME, Deleted(), sx_IDType()
   ? "wrong key", sx_SetPass( "secreT" ), Hex( FIELD->NAME ), sx_SetPass( "secret" ), FIELD->NAME
   ? "decrypt", sx_DbfDecrypt( "secret" ), sx_TableType(), sx_IDType()
   GO TOP
   ? FIELD->NAME, FIELD->NUM
   // Encrypting with no key at all is refused (the reference marks the table encrypted, its records plain)
   ? "decrypt again", sx_DbfDecrypt(), sx_DbfEncrypt(), sx_TableType()
   CLOSE
   ? "file", Bytes( "six_crypt.dbf" )

   // The reference's file of the encryption above, read with the password, and decrypted
   x := FCreate( "six_crypt_ref.dbf" )
   FWrite( x, FromHex( ;
      "067C0C1604000000A200190000000000000000000000000000000000000000004E414D450000000000000043000000000A0000" + ;
      "000000000000000000000000004E554D00000000000000004E00000000050100000000000000000000000000004400000000" + ;
      "0000000000004400000000080000000000000000000000000000004C000000000000000000004C0000000001000000000000" + ;
      "0000000000000000000D0045388AA23FBEE03A56DA0610E646E527DA661E1737F70FE7B344388AA24FBEE03A56DA0610E6C6" + ;
      "E5E6DA661E1737F70FF73745388AA25FBEE03A56DA0610E607E527DA661E1737F70F07B345388AA26FBEE03A56DA0610E687" + ;
      "E5E6DA661E1737F70F17371A" ) )
   FClose( x )
   USE six_crypt_ref EXCLUSIVE
   ? "reference", sx_TableType(), sx_IDType(), sx_SetPass( "secret" )
   aRows := {}
   dbEval( {|| AAdd( aRows, FIELD->NAME + Str( FIELD->NUM, 5, 1 ) + DToS( FIELD->D ) + IIf( FIELD->L, "T", "F" ) + ;
                            IIf( Deleted(), "*", " " ) ) } )
   AEval( aRows, {| c | QOut( c ) } )
   ? sx_DbfDecrypt(), sx_TableType()
   CLOSE
   ? "file", Bytes( "six_crypt_ref.dbf" )
   FErase( "six_crypt_ref.dbf" )

   // A password for the next table opened: its records are written encrypted, the table not marked
   ? "pending", sx_SetPass( "pw", 1 )
   USE six_crypt EXCLUSIVE
   ? sx_TableType(), FIELD->NAME
   REPLACE NAME WITH "changed"
   GO 2
   ? sx_IDType()
   GO 1
   ? sx_IDType(), FIELD->NAME
   CLOSE
   ? "file", Bytes( "six_crypt.dbf" )
   USE six_crypt EXCLUSIVE
   ? "next", sx_TableType(), Hex( FIELD->NAME )
   CLOSE

   // A password for the next table made: marked encrypted
   FErase( "six_crypt2.dbf" )
   ? "pending create", sx_SetPass( "pw", 1 )
   dbCreate( "six_crypt2", { { "NAME", "C", 10, 0 } } )
   ? "made", Left( Bytes( "six_crypt2.dbf" ), 2 )
   USE six_crypt2 EXCLUSIVE
   ? sx_TableType(), sx_SetPass( "pw" )
   APPEND BLANK
   REPLACE NAME WITH "x"
   APPEND BLANK
   ? sx_IDType()
   CLOSE
   ? "file", Bytes( "six_crypt2.dbf" )
   USE six_crypt2 EXCLUSIVE
   ? "read", sx_SetPass( "pw" ), FIELD->NAME, LastRec()
   CLOSE

   // An index of an encrypted table keeps the plain keys; PACK drops the deleted records; shared appends
   USE six_crypt EXCLUSIVE
   sx_SetPass( "pw" )
   ? "pw", sx_DbfEncrypt(), sx_TableType()
   INDEX ON FIELD->NAME TO six_crypt
   aRows := {}
   dbEval( {|| AAdd( aRows, RecNo() ) } )
   ? "order", ValToText( aRows )
   SEEK "rec3"
   ? Found(), RecNo(), FIELD->NAME
   GO 4
   DELETE
   PACK
   ? "packed", LastRec(), FIELD->NAME, sx_IDType()
   CLOSE
   ? "file", Bytes( "six_crypt.dbf" )
   USE six_crypt SHARED
   // shared, decrypting is refused (the reference writes each record, Lock required)
   ? "shared", sx_SetPass( "pw" ), sx_DbfEncrypt( "x" ), sx_DbfDecrypt( "pw" ), sx_TableType()
   APPEND BLANK
   REPLACE NAME WITH "shared"
   UNLOCK
   ? RecNo(), FIELD->NAME, sx_IDType()
   CLOSE
   ? "file", Bytes( "six_crypt.dbf" )
   USE six_crypt READONLY EXCLUSIVE
   ? "readonly", sx_SetPass( "pw" ), sx_DbfDecrypt(), sx_TableType()
   GO BOTTOM
   ? FIELD->NAME
   CLOSE

   // A table of memo fields takes no key: sx_SetPass() .F. (the reference .T., the key not taken)
   FErase( "six_crypt3.dbf" )
   FErase( "six_crypt3.dbt" )
   dbCreate( "six_crypt3", { { "NAME", "C", 10, 0 }, { "M", "M", 10, 0 } } )
   USE six_crypt3 EXCLUSIVE
   APPEND BLANK
   REPLACE NAME WITH "memo", M WITH "text"
   ? "memo", sx_SetPass( "pw" ), sx_DbfEncrypt( "pw" ), sx_TableType(), sx_SetPass( 1, "" )
   CLOSE
   ? Left( Bytes( "six_crypt3.dbf" ), 2 )

   // A table dbCreate() makes and opens with a pending password: the opening takes the key
   FErase( "six_crypt4.dbf" )
   sx_SetPass( "pw4", 1 )
   dbCreate( "six_crypt4", { { "NAME", "C", 10, 0 } }, , .T. )
   ? "created open", sx_TableType(), ValType( sx_SetPass( 1, "" ) )
   APPEND BLANK
   REPLACE FIELD->NAME WITH "plainhere"
   ? sx_IDType()
   CLOSE
   ? "in clear", "plainhere" $ FileText( "six_crypt4.dbf" ), Left( Bytes( "six_crypt4.dbf" ), 2 )
   // the opening refused (a trigger's PREUSE): the pending password goes with it
   FErase( "six_crypt4.dbf" )
   sx_SetPass( "pw5", 1 )
   sx_SetTrigger( TRIGGER_PENDING, "NoOpening" )
   dbCreate( "six_crypt4", { { "NAME", "C", 10, 0 } }, , .T. )
   ? "refused", Used(), Left( Bytes( "six_crypt4.dbf" ), 2 )
   USE six_crypt4 EXCLUSIVE
   ? "next opening", sx_TableType(), ValType( sx_SetPass( 1, "" ) )
   CLOSE

   // A copy from an encrypted table, which the copy opens without a key: a read error, nothing copied (the
   // reference copies the ciphered bytes as values)
   FErase( "six_crypt5.dbf" )
   dbCreate( "six_crypt5", { { "NAME", "C", 10, 0 } } )
   USE six_crypt5 EXCLUSIVE
   APPEND BLANK
   REPLACE FIELD->NAME WITH "secretrow"
   ? "source", sx_DbfEncrypt( "pw" )
   CLOSE
   dbCreate( "six_crypt4", { { "NAME", "C", 10, 0 } } )
   USE six_crypt4 EXCLUSIVE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      APPEND FROM six_crypt5
   RECOVER USING x
      ? "append from", x:subsystem, x:subCode, x:osCode
   END SEQUENCE
   ? LastRec(), "secretrow" $ FileText( "six_crypt4.dbf" )
   CLOSE
   FErase( "six_crypt4.dbf" )
   FErase( "six_crypt5.dbf" )

   // No area, wrong arguments
   ? "none", sx_SetPass( "pw" ), sx_DbfEncrypt( "pw" ), sx_DbfDecrypt( "pw" ), sx_TableType(), sx_IDType(), ;
     sx_SetPass( 1, "" ), sx_TableName()
   ? "args", sx_SetPass(), sx_SetPass( 1 ), sx_SetPass( "a", "b" ), sx_SetPass( "a", 1, "NODRIVER" ), ;
     sx_SetPass( "a", 1, "DBFCDX" ), sx_SetPass( "", 1, "DBFCDX" ), sx_SetPass( "a", 1, "DBFNTX", 0 ), ;
     sx_SetPass( "", 1 )
   USE six_crypt EXCLUSIVE
   ? "cleared", sx_TableType(), Hex( FIELD->NAME )
   CLOSE
   FErase( "six_crypt.dbf" )
   FErase( "six_crypt.ntx" )
   FErase( "six_crypt2.dbf" )
   FErase( "six_crypt3.dbf" )
   FErase( "six_crypt3.dbt" )
RETURN

STATIC FUNCTION ValToText( a )
   LOCAL c := "", x

   FOR EACH x IN a
      c += Str( x, 3 )
   NEXT
RETURN c

// The file's bytes in hexadecimal but the header's date of the last update (bytes 2 to 4).
STATIC FUNCTION Bytes( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 4096 ), n

   n := FRead( h, @c, Len( c ) )
   FClose( h )
   c := Left( c, n )
RETURN Hex( Left( c, 1 ) ) + "...." + Hex( SubStr( c, 5 ) )

FUNCTION NoOpening()
RETURN .F.

STATIC FUNCTION FileText( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 4096 ), n

   n := FRead( h, @c, Len( c ) )
   FClose( h )
RETURN Left( c, n )

STATIC FUNCTION FromHex( c )
   LOCAL r := "", i

   FOR i := 1 TO Len( c ) STEP 2
      r += Chr( ( At( SubStr( c, i, 1 ), "0123456789ABCDEF" ) - 1 ) * 16 + ;
                At( SubStr( c, i + 1, 1 ), "0123456789ABCDEF" ) - 1 )
   NEXT
RETURN r

STATIC FUNCTION Hex( c )
   LOCAL r := "", i

   IF ValType( c ) != "C"
      RETURN ValType( c )
   ENDIF
   FOR i := 1 TO Len( c )
      r += SubStr( "0123456789ABCDEF", Int( Asc( SubStr( c, i, 1 ) ) / 16 ) + 1, 1 ) + ;
           SubStr( "0123456789ABCDEF", Asc( SubStr( c, i, 1 ) ) % 16 + 1, 1 )
   NEXT
RETURN r
