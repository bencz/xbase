// A program that uses the test library CNATIVE, whose class calls its C functions, and calls a C function of its own
// (twice.c, NATIVE: the runtime's convention and prefix). A requested C function (the program's Twice(), the
// library's CText()) is found by name: a macro, Do() (which passes it the value of `@n`, as it does to the runtime's
// functions); one not requested (the library's CScale()) is not.
EXTERN FUNCTION Twice( n ) NATIVE
REQUEST Twice

PROCEDURE Main()
   LOCAL o := Scaler():New(), n := 5, b := ErrorBlock( {| e | Break( e ) } )

   ? o:Scale( 4 ), o:Text( "abc" ), Twice( 21 )
   ? &( "Twice( 3 )" ), Do( "Twice", @n ), n, &( "CText( 'x' )" ), Do( "ctext", "y" )
   BEGIN SEQUENCE
      ? Do( "CScale", 1 )
   RECOVER USING e
      ? e:subSystem, e:subCode, e:description, e:operation
   END SEQUENCE
   ErrorBlock( b )
RETURN
