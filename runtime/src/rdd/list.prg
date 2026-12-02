// LIST and DISPLAY (docs/rdd.md#list-and-display): the records of a scope as lines of the console.

// __dbList( lOff, abList, lAll, [bFor], [bWhile], [nNext], [nRecord], [lRest], [lToPrint], [cToFile] ): for each record
// of the scope a line to the console: the record's number in seven columns and a blank (unless lOff), "*" when it is
// deleted (else a blank), then the value of each of abList's blocks as ? shows it, each followed by a blank; with no
// blocks, the value of each field (where Clipper shows none). The scope is dbEval()'s when lAll, a condition, nNext,
// nRecord or lRest is given; with none of them it is the current record alone (DISPLAY's), even past the last.
// cToFile: the lines also to that file (__TextSave()); lToPrint: also to the printer (TO PRINTER).
FUNCTION __dbList( lOff, abList, lAll, bFor, bWhile, nNext, nRecord, lRest, lToPrint, cToFile )
   LOCAL bLine, lFile := .F., lPrint := .F.

   IF ! __dbUsed( "__DBLIST" )
      RETURN NIL
   ENDIF
   IF Empty( abList )
      abList := Fields()
   ENDIF
   bLine := {|| Line( lOff, abList ) }
   IF cToFile != NIL .AND. ! ( lFile := __TextSave( cToFile ) )
      RETURN NIL
   ENDIF
   IF lToPrint == .T.
      lPrint := __TextSave( , .T. )
   ENDIF
   BEGIN SEQUENCE
      IF lAll == .T. .OR. bFor != NIL .OR. bWhile != NIL .OR. nNext != NIL .OR. nRecord != NIL .OR. lRest == .T.
         dbEval( bLine, bFor, bWhile, nNext, nRecord, lRest )
      ELSE
         Eval( bLine )
      ENDIF
   ALWAYS
      IF lPrint
         __TextRestore()
      ENDIF
      IF lFile
         __TextRestore()
      ENDIF
   END SEQUENCE
RETURN NIL

STATIC PROCEDURE Line( lOff, abList )
   LOCAL bValue

   QOut( IIf( lOff == .T., "", Str( RecNo(), 7 ) + " " ) + IIf( Deleted(), "*", " " ) )
   FOR EACH bValue IN abList
      QQOut( Eval( bValue ), "" )
   NEXT
RETURN

// A block of each field, which gives its value.
STATIC FUNCTION Fields()
   LOCAL aBlocks := Array( FCount() ), i

   FOR i := 1 TO Len( aBlocks )
      aBlocks[ i ] := FieldValue( i )
   NEXT
RETURN aBlocks

STATIC FUNCTION FieldValue( n )
RETURN {|| FieldGet( n ) }
