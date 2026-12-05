// LIST and DISPLAY, as Clipper's (checked against CA-Clipper 5.3, but for the fields a LIST without expressions shows,
// where Clipper shows none): a line a record, its number (OFF: none) and its deletion mark, then each value as ? shows
// it, each followed by a blank; LIST's scope ALL, DISPLAY's the current record (past the last one too) unless a scope
// or a condition is given; TO FILE (.txt added); with SET CONSOLE OFF to the alternate file only. TYPE: a new line,
// then the file up to a Ctrl-Z; TO FILE copies the file (COPY FILE); a file that cannot be opened (Open error
// 2011). TEXT TO FILE (.prn added). LIST without a table (Workarea not in use). The files shown with each new line as
// <eol>.
#define NL Chr( 10 )

FIELD name, n, d, l, m

PROCEDURE Main()
   LOCAL b, h
   PRIVATE x := "XV"
   CLS
   dbCreate( "t1", { { "NAME", "C", 6, 0 }, { "N", "N", 5, 1 }, { "D", "D", 8, 0 }, { "L", "L", 1, 0 }, ;
      { "M", "M", 10, 0 } } )
   USE t1
   APPEND BLANK
   REPLACE name WITH "ab", n WITH 1.5, d WITH SToD( "20030102" ), l WITH .T., m WITH "memo"
   APPEND BLANK
   REPLACE name WITH "cd", n WITH -2
   APPEND BLANK
   REPLACE name WITH "ef"
   DELETE
   GO 2
   SET ALTERNATE TO l1
   SET ALTERNATE ON
   SET CONSOLE OFF
   LIST name, n * 2
   LIST name OFF
   DISPLAY
   DISPLAY name, d, l, m ALL
   DISPLAY name FOR n > 0
   LIST name, n TO FILE l2
   LIST NEXT 1
   LIST name WHILE n >= 0
   GO TOP
   DISPLAY name WHILE n > 0
   SET ALTERNATE TO
   SET CONSOLE ON
   OutStd( "recno", RecNo(), Eof(), NL )
   Show( "l1.txt" )
   Show( "l2.txt" )
   h := FCreate( "z.txt" )
   FWrite( h, "one" + Chr( 13 ) + Chr( 10 ) + "two" + Chr( 26 ) + "three" )
   FClose( h )
   SET ALTERNATE TO a1
   SET ALTERNATE ON
   SET CONSOLE OFF
   TYPE z.txt
   ?? "|after"
   TYPE z.txt TO FILE z2
   TEXT
line one
  two &x
   ENDTEXT
   SET CONSOLE ON
   SET ALTERNATE TO
   TEXT TO FILE t3
text file
   ENDTEXT
   Show( "a1.txt" )
   Show( "z2" )
   Show( "t3.prn" )
   OutStd( "alt after text", Set( _SET_ALTERNATE ), "[" + Set( _SET_ALTFILE ) + "]", Set( _SET_CONSOLE ), NL )
   b := ErrorBlock( {| e | OutStd( "error", e:genCode, e:subCode, e:description, e:filename, e:canRetry, ;
      e:canDefault, NL ), Break( e ) } )
   BEGIN SEQUENCE
      TYPE nofile.txt
   END SEQUENCE
   CLOSE
   BEGIN SEQUENCE
      LIST
   END SEQUENCE
   ErrorBlock( b )
RETURN

PROCEDURE Show( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 1000 ), n, i, cShown := ""
   n := FRead( h, @c, Len( c ) )
   FClose( h )
   c := StrTran( StrTran( Left( c, n ), Chr( 13 ) + Chr( 10 ), Chr( 1 ) ), Chr( 10 ), Chr( 1 ) )
   FOR i := 1 TO Len( c )
      cShown += IIf( Asc( SubStr( c, i, 1 ) ) == 1, "<eol>", ;
         IIf( Asc( SubStr( c, i, 1 ) ) < 32, "<" + LTrim( Str( Asc( SubStr( c, i, 1 ) ) ) ) + ">", SubStr( c, i, 1 ) ) )
   NEXT
   OutStd( cFile, cShown, NL )
RETURN
