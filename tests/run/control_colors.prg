// The default colors of Clipper 5.3's controls and menus, as Clipper's (checked against CA-Clipper 5.3): ButtnDefCo()
// and the others over strings of pairs (a pair with a "/" taking the side it lacks, another pair the default; too few
// pairs), with SetColor() the default and not; ApplyDefau() with pairs of SetColor() and strings; the colorSpec each
// class starts with.
#define NL Chr( 10 )
#include "button.ch"
#include "box.ch"
#include "inkey.ch"
PROCEDURE Main()
   ErrorBlock( {| e | Break( e ) } )
   TestApplydefau()
   TestDefaults()
RETURN

STATIC PROCEDURE TestApplydefau()
   LOCAL a := { "/G,B/,X,GR+/B,R/W,G/W,B/W,N/W", "R/G,B/W,N/BG,GR+/B,W/R,W/G,R/B,G/R", ",,,,,,,", "/,/,/,/,/,/,/,/", ;
                "R/G,B/W,N/BG,GR+/B", "R/G,B/W,N/BG,GR+/B,W/R,W/G", "R/G,B/W,N/BG,GR+/B,W/R,W/G,R/B" }
   LOCAL i, c, k
   FOR k := 1 TO 2
      IF k == 2
         SetColor( "R/G,B/W,N/BG,GR+/B,W/R" )
      ENDIF
      OutStd( "IsDefColor=" + Show( IsDefColor() ) + " " + SetColor() + NL )
      FOR i := 1 TO Len( a )
         c := a[i]
         OutStd( "[" + c + "]" + NL )
         T( " Btn", {|| ButtnDefCo( c ) } )
         T( " Chk", {|| CheckDefCo( c ) } )
         T( " Cmb", {|| ComboDefCo( c ) } )
         T( " Lst", {|| ListBDefCo( c ) } )
         T( " Mnu", {|| MenuDefCol( c ) } )
         T( " RGr", {|| RadGrDefCo( c ) } )
         T( " RIt", {|| RadItDefCo( c ) } )
         T( " AD1", {|| ApplyDefau( c, 5, 2, 1, 4 ) } )
         T( " AD2", {|| ApplyDefau( c, "W/N", "GR+/BG", "x", "" ) } )
         T( " AD3", {|| ApplyDefau( c, 3, 1, 4 ) } )
      NEXT
   NEXT
   T( "AD7", {|| ApplyDefau() } )
   T( "AD8", {|| ApplyDefau( 5 ) } )
   SetColor( "" )
RETURN

STATIC PROCEDURE TestDefaults()
   LOCAL a := { "", "W/N", "R/G,B/W,N/BG,GR+/B,W/R", "R/G,B/W", "1/2,3/4,5/6,7/8,9/10,11/12,13/14,15/0,0/1,2/3", "BAD" }
   LOCAL i, c
   FOR i := 1 TO Len( a )
      c := a[i]
      OutStd( "[" + IIf( c == NIL, "NIL", c ) + "]" + NL )
      T( " Btn=", {|| ButtnDefCo( c ) } )
      T( " Chk=", {|| CheckDefCo( c ) } )
      T( " Cmb=", {|| ComboDefCo( c ) } )
      T( " Lst=", {|| ListBDefCo( c ) } )
      T( " Mnu=", {|| MenuDefCol( c ) } )
      T( " RGr=", {|| RadGrDefCo( c ) } )
      T( " RIt=", {|| RadItDefCo( c ) } )
      T( " AD1=", {|| ApplyDefau( c, 1, 2, 3 ) } )
      T( " AD2=", {|| ApplyDefau( c, "W/N", "GR+/BG", 5 ) } )
      T( " AD6=", {|| ApplyDefau( c, "x" ) } )
      T( " AD7=", {|| ApplyDefau( c ) } )
   NEXT
   SetColor( "R/G,B/W,N/BG,GR+/B,W/R" )
   T( "AD4=", {|| ApplyDefau( "", 1, 2, 3, 4, 5 ) } )
   T( "AD5=", {|| ApplyDefau( "GR/B", 1, 2, 3, 4, 5 ) } )
   T( "Btn1=", {|| ButtnDefCo( "" ) } )
   T( "cb=", {|| CheckBox( 1, 2, "&Cap" ):colorSpec } )
   T( "pb=", {|| PushButton( 1, 2, "&Cap" ):colorSpec } )
   T( "lb=", {|| ListBox( 1, 2, 5, 10 ):colorSpec } )
   T( "lbd=", {|| ListBox( 1, 2, 5, 10, .T. ):colorSpec } )
   T( "rg=", {|| RadioGroup( 1, 2, 5, 10 ):colorSpec } )
   T( "rb=", {|| RadioButto( 1, 2, "&x" ):colorSpec } )
   T( "tb=", {|| TopBar( 0, 0, 79 ):colorSpec } )
   T( "pu=", {|| Popup( 1, 2, 5, 10 ):colorSpec } )
   T( "sb=", {|| ScrollBar( 1, 5, 2, NIL, 1 ):colorSpec } )
   T( "mi=", {|| ValType( MenuItem( "&x", {|| NIL } ) ) } )
   SetColor( "" )
RETURN

// The value of a block, or the error it raises.
STATIC PROCEDURE T( cLabel, b )
   LOCAL x, e
   BEGIN SEQUENCE
      x := Eval( b )
      OutStd( cLabel + "=" + Show( x ) + NL )
   RECOVER USING e
      OutStd( cLabel + " ERR " + e:subsystem + "/" + LTrim( Str( e:subCode ) ) + " " + e:description + " " + ;
              e:operation + NL )
   END SEQUENCE
RETURN

// An object's variables, by name.
STATIC PROCEDURE V( o, aVars )
   LOCAL i, x, e, c := ""
   FOR i := 1 TO Len( aVars )
      BEGIN SEQUENCE
         x := Eval( &( "{| o | o:" + aVars[ i ] + " }" ), o )
         c += " " + aVars[ i ] + "=" + Show( x )
      RECOVER USING e
         c += " " + aVars[ i ] + "=ERR"
      END SEQUENCE
   NEXT
   OutStd( c + NL )
RETURN

STATIC FUNCTION Show( x )
   LOCAL c := ValType( x ), i, r
   DO CASE
   CASE c == "C"
      r := '"'
      FOR i := 1 TO Len( x )
         IF Asc( SubStr( x, i, 1 ) ) > 126 .OR. Asc( SubStr( x, i, 1 ) ) < 32
            r += "<" + LTrim( Str( Asc( SubStr( x, i, 1 ) ) ) ) + ">"
         ELSE
            r += SubStr( x, i, 1 )
         ENDIF
      NEXT
      RETURN r + '"'
   CASE c == "N"
      RETURN LTrim( Str( x ) )
   CASE c == "L"
      RETURN IIf( x, ".T.", ".F." )
   CASE c == "U"
      RETURN "NIL"
   CASE c == "A"
      r := "{"
      FOR i := 1 TO Len( x )
         r += IIf( i > 1, ",", "" ) + Show( x[ i ] )
      NEXT
      RETURN r + "}"
   CASE c == "O"
      RETURN "<O " + x:ClassName() + ">"
   ENDCASE
RETURN "<" + c + ">"

STATIC PROCEDURE Snap()
   __ScreenDump()
RETURN
