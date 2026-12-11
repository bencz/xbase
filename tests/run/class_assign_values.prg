// An assignment message (_NAME) of an instance or a class variable: with no value it changes nothing and gives the
// variable's value (as Clipper); of several values it assigns the first. Sent to an object whose class the compiler
// knows and to one it does not (a macro), through ObjSend(), and again and again in a loop (the send's cache).
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL o := TVal():New(), p := &( "TVal():New()" ), i, x
   o:nV := 5
   x := o:_nV()
   OutStd( "none", ValType( x ), x, o:nV, NL )
   x := o:_nV( 6, 7 )
   OutStd( "several", x, o:nV, NL )
   p:nV := "s"
   OutStd( "unknown", p:_nV(), p:nV, p:_nV( 8, 9 ), p:nV, NL )
   OutStd( "objsend", ObjSend( p, "_NV" ), ObjSend( p, "_NV", 10, 11 ), p:nV, NL )
   x := 0
   FOR i := 1 TO 3
      x += p:_nV() + p:_nV( i, 0 )
   NEXT
   OutStd( "loop", x, p:nV, NL )
   o:nK := 2
   OutStd( "class var", o:_nK(), o:nK, o:_nK( 3, 4 ), p:nK, NL )
   RETURN

CLASS TVal
   VAR nV INIT 1
   CLASS VAR nK INIT 0
ENDCLASS
