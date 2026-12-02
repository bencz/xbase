// A database driver written in C against xbrt.h (rdd_c_driver.c), registered by name from a library's INIT procedure
// (rdd_c_driver.rt): USE ... VIA its name, navigation, fields, COUNT and SUM, a copy of its records to DBF (their
// bytes), LINQ over its work area, a write it refuses. The files start with "rdd_c_driver", deleted at the end.
PROCEDURE Main()
   LOCAL nSum, n
   USE 5 VIA "SQUARES" ALIAS sq NEW
   ? RddName(), LastRec(), FCount(), FieldName( 2 ), dbStruct()[ 2 ][ 3 ]
   GO TOP
   DO WHILE ! Eof()
      ?? " " + LTrim( Str( FIELD->SQUARE ) )
      SKIP
   ENDDO
   COUNT FOR FIELD->SQUARE > 5 TO n
   SUM FIELD->SQUARE TO nSum
   ? n, nSum
   ? sq:Where( {| r | r:N % 2 == 1 } ):Sum( {| r | r:SQUARE } )
   COPY TO rdd_c_driver_a
   USE rdd_c_driver_a NEW
   GO 4
   ? LastRec(), FIELD->N, FIELD->SQUARE
   CLOSE
   SELECT sq
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      APPEND BLANK
   RECOVER USING n
      ? n:subSystem, n:subCode, n:osCode
   END SEQUENCE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      USE 0 VIA "SQUARES" NEW
   RECOVER USING n
      ? n:subSystem, n:subCode, n:description
   END SEQUENCE
   CLOSE ALL
   FErase( "rdd_c_driver_a.dbf" )
RETURN
