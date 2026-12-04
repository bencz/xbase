// STATIC reads merged (merge-reads): a read after a read or a store with nothing between gives that value; a call, a
// block's run or an error whose handler stores into the STATIC between them is a barrier, so the later read sees what
// they stored; a STATIC passed by reference (in a cell) is never merged. -O2 prints as -O0.
STATIC s_nSeed := 7, s_nOther := 0, s_nRef := 1

PROCEDURE Main()
   LOCAL n, a := {}, bSet := {|| s_nSeed := 1000 }, bOld
   FOR n := 1 TO 5
      AAdd( a, Random() )
   NEXT
   OutStd( a[ 1 ], a[ 2 ], a[ 3 ], a[ 4 ], a[ 5 ], Chr( 10 ) )
   s_nSeed := 3
   Modify()
   OutStd( "after a call", s_nSeed, Chr( 10 ) )
   s_nSeed := 4
   Eval( bSet )
   OutStd( "after a block", s_nSeed, Chr( 10 ) )
   s_nSeed := 5
   bOld := ErrorBlock( {| e | s_nSeed := 77, 1 } )
   n := "x" + 1 // the handler substitutes 1 and stores 77
   ErrorBlock( bOld )
   OutStd( "after an error", s_nSeed, n, Chr( 10 ) )
   Twice( @s_nRef )
   OutStd( "by reference", s_nRef, Chr( 10 ) )
   s_nOther := s_nSeed * 2
   OutStd( "sum", s_nOther + s_nOther + s_nSeed, Chr( 10 ) )
RETURN

STATIC FUNCTION Random()
   s_nSeed := ( s_nSeed * 1103515245 + 12345 ) % 2147483648.0 // a double, as the reference computes it
RETURN s_nSeed % 100 + s_nSeed % 7

STATIC PROCEDURE Modify()
   s_nSeed := s_nSeed * 10
RETURN

STATIC PROCEDURE Twice( n )
   n := n * 2
   s_nRef := s_nRef + 1 // the same variable, through its cell
   n := n * 2
RETURN
