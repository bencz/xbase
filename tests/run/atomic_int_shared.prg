// An AtomicInt shared by threads (ThreadStart shares what its block holds): Add() is one atomic add, so no increment
// of 8 threads is lost, and it returns the new value; Add() wraps as two's complement does at the integers' ends, also
// with a negative step; Value reads the whole word while others add; CompareExchange() and Value := keep working beside
// them. -O2 prints as -O0.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL o := AtomicInt(), aT := {}, k, nMax := 0
   FOR k := 1 TO 8
      AAdd( aT, ThreadStart( {|| Work( o ) } ) )
   NEXT
   AEval( aT, {| t | nMax := Max( nMax, t:Join() ) } )
   OutStd( "sum", o:Value, nMax <= o:Value, NL )
   o:Value := 9223372036854775807
   OutStd( "wrap up", o:Add( 1 ), o:Value, NL )
   OutStd( "wrap down", o:Add( -1 ), o:Add( -9223372036854775807 ), o:Value, NL )
   OutStd( "exchange", o:CompareExchange( 0, 5 ), o:Value, o:CompareExchange( 0, 7 ), o:Value, NL )
   o:Value := 10
   OutStd( "add returns", o:Add( 5 ), o:Add( -20 ), o:Value, NL )
   RETURN

// 20,000 steps of 1, 2 and -2, read in between: the largest value read.
STATIC FUNCTION Work( o )
   LOCAL i, nMax := 0
   FOR i := 1 TO 20000
      o:Add( 1 )
      o:Add( 2 )
      o:Add( -2 )
      nMax := Max( nMax, o:Value )
   NEXT
   RETURN nMax
