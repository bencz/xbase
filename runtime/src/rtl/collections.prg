// Collections: the Enumerable class, which every collection inherits, and the classes of the built-in types (SCALAR
// CLASS), so that arrays, strings, hashes and the other values answer messages ({ 1, 2, 3 }:Select( {| x | x * 2 } ),
// "abc":Upper()) while Len( a ), AAdd( a, x ) and the rest stay as they are. Enumerable works with FOR EACH over
// Self: arrays, strings and hashes keep their own paths, an object goes through its enumerator (GetEnumerator(), or
// MoveNext() and Current), and a generator's enumerator answers Enumerable's messages too. The methods that make a
// sequence (Select, Where, Take, Skip, TakeWhile, SkipWhile, SelectMany, Concat, Zip, Distinct, Reverse) are
// generators: they run as the result is gone through.

// The interfaces of the enumeration model, as .NET's: what FOR EACH asks of a collection (GetEnumerator) and of an
// object that is its own enumerator (MoveNext, Current and Reset, which FOR EACH sends first), and what USING asks of
// the value it disposes of. A class says it answers them with IMPLEMENTS (checked as any interface); FOR EACH and
// USING send the messages to whatever answers them.
INTERFACE IEnumerable
   METHOD GetEnumerator()
ENDINTERFACE

INTERFACE IEnumerator
   METHOD MoveNext()
   ACCESS Current
   METHOD Reset()
ENDINTERFACE

INTERFACE IDisposable
   METHOD Dispose()
ENDINTERFACE

// An ordered sequence (OrderBy, OrderByDescending): ThenBy orders the elements its keys found equal by one more.
INTERFACE IOrderedEnumerable INHERIT IEnumerable
   METHOD ThenBy( bKey, lDescending )
   METHOD ThenByDescending( bKey )
ENDINTERFACE

// The methods of every collection. A class that inherits it only needs GetEnumerator() (a method with YIELD is
// the simplest one; IMPLEMENTS IEnumerable has that checked).
CLASS Enumerable
   METHOD Select( bMap )
   METHOD Where( bTest )
   METHOD Take( nCount )
   METHOD Skip( nCount )
   METHOD TakeWhile( bTest )
   METHOD SkipWhile( bTest )
   METHOD SelectMany( bMap )
   METHOD Concat( xOther )
   METHOD Zip( xOther, bCombine )
   METHOD Distinct( bKey )
   METHOD Reverse()
   METHOD OrderBy( bKey, lDescending )
   METHOD OrderByDescending( bKey )
   METHOD Join( xInner, bOuterKey, bInnerKey, bResult, lLeft )
   METHOD LeftJoin( xInner, bOuterKey, bInnerKey, bResult ) INLINE ::Join( xInner, bOuterKey, bInnerKey, bResult, .T. )
   METHOD GroupJoin( xInner, bOuterKey, bInnerKey, bResult )
   METHOD DefaultIfEmpty( xDefault )
   METHOD AsQueryable() INLINE Queryable():From( Self )
   METHOD GroupBy( bKey )
   METHOD ToHash( bKey, bValue )
   METHOD ToArray()
   METHOD Count( bTest )
   METHOD Any( bTest )
   METHOD All( bTest )
   METHOD First( bTest )
   METHOD Last( bTest )
   METHOD Contains( xValue )
   METHOD Aggregate( bFunc, xSeed )
   METHOD Sum( bValue )
   METHOD Min( bValue )
   METHOD Max( bValue )
   METHOD Average( bValue )
   METHOD ForEach( bBlock )
ENDCLASS

// The elements of a built-in collection, one by one, as FOR EACH gives them: its GetEnumerator().
STATIC FUNCTION Elements( xCollection )
   LOCAL x
   FOR EACH x IN xCollection
      YIELD x
   NEXT
RETURN

// Each element through bMap( element, position ).
METHOD Select( bMap ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      YIELD Eval( bMap, x, ++n )
   NEXT
RETURN

// The elements for which bTest( element, position ) is .T.
METHOD Where( bTest ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      IF Eval( bTest, x, ++n )
         YIELD x
      ENDIF
   NEXT
RETURN

// The first nCount elements.
METHOD Take( nCount ) CLASS Enumerable
   LOCAL x, n := 0
   IF nCount > 0
      FOR EACH x IN Self
         YIELD x
         IF ++n >= nCount
            EXIT
         ENDIF
      NEXT
   ENDIF
RETURN

// The elements after the first nCount.
METHOD Skip( nCount ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      IF ++n > nCount
         YIELD x
      ENDIF
   NEXT
RETURN

// The elements up to the first for which bTest( element, position ) is not .T.
METHOD TakeWhile( bTest ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      IF ! Eval( bTest, x, ++n )
         EXIT
      ENDIF
      YIELD x
   NEXT
RETURN

// The elements from the first for which bTest( element, position ) is not .T.
METHOD SkipWhile( bTest ) CLASS Enumerable
   LOCAL x, n := 0, lTaking := .F.
   FOR EACH x IN Self
      IF lTaking .OR. ! Eval( bTest, x, ++n )
         lTaking := .T.
         YIELD x
      ENDIF
   NEXT
RETURN

// The elements of each collection bMap( element, position ) gives, one after the other.
METHOD SelectMany( bMap ) CLASS Enumerable
   LOCAL x, y, n := 0
   FOR EACH x IN Self
      FOR EACH y IN Eval( bMap, x, ++n )
         YIELD y
      NEXT
   NEXT
RETURN

// The elements, then those of the collection xOther.
METHOD Concat( xOther ) CLASS Enumerable
   LOCAL x
   FOR EACH x IN Self
      YIELD x
   NEXT
   FOR EACH x IN xOther
      YIELD x
   NEXT
RETURN

// bCombine( element, other ) for the elements of Self and of the collection xOther taken in pairs (without bCombine,
// { element, other }), as long as both have one.
METHOD Zip( xOther, bCombine ) CLASS Enumerable
   LOCAL x, oOther := Elements( xOther )
   FOR EACH x IN Self
      IF ! oOther:MoveNext()
         EXIT
      ENDIF
      YIELD IIF( bCombine == NIL, { x, oOther:Current }, Eval( bCombine, x, oOther:Current ) )
   NEXT
RETURN

// The elements whose value (bKey( element ), with bKey) was not met before, equal as ValueLookup finds them.
METHOD Distinct( bKey ) CLASS Enumerable
   LOCAL x, oSeen := ValueLookup():New(), nSeen
   FOR EACH x IN Self
      nSeen := oSeen:Count()
      IF oSeen:Add( IIF( bKey == NIL, x, Eval( bKey, x ) ) ) > nSeen
         YIELD x
      ENDIF
   NEXT
RETURN

// The elements from the last to the first (gathered when the first one is asked for).
METHOD Reverse() CLASS Enumerable
   LOCAL a := ::ToArray(), i
   FOR i := Len( a ) TO 1 STEP -1
      YIELD a[ i ]
   NEXT
RETURN

// The elements ordered by bKey( element ) (by themselves without bKey), as ASort orders values, from the greatest key
// with lDescending; elements with equal keys keep their order. An ordered sequence (OrderedEnumerable): ordered when it
// is gone through, ThenBy adds keys.
METHOD OrderBy( bKey, lDescending ) CLASS Enumerable
RETURN OrderedEnumerable():New( Self, { { bKey, lDescending == .T. } } )

// The same, from the greatest key to the smallest.
METHOD OrderByDescending( bKey ) CLASS Enumerable
RETURN OrderedEnumerable():New( Self, { { bKey, .T. } } )

// bResult( element, inner ) for each element and each element of the collection xInner whose key is the same
// (bOuterKey( element ) equal to bInnerKey( inner ) as ValueLookup finds them), in the order of the elements, then of
// xInner's;
// without bResult, { element, inner }. With lLeft (LeftJoin), an element that no inner one matches comes once, with NIL
// for the inner one. xInner is gone through once, when the first element is asked for.
METHOD Join( xInner, bOuterKey, bInnerKey, bResult, lLeft ) CLASS Enumerable
   LOCAL x, y, aMatches, aLookup := KeyLookup( xInner, bInnerKey )
   FOR EACH x IN Self
      aMatches := Matches( aLookup, Eval( bOuterKey, x ) )
      IF Len( aMatches ) == 0 .AND. lLeft == .T.
         YIELD IIF( bResult == NIL, { x, NIL }, Eval( bResult, x, NIL ) )
      ENDIF
      FOR EACH y IN aMatches
         YIELD IIF( bResult == NIL, { x, y }, Eval( bResult, x, y ) )
      NEXT
   NEXT
RETURN

// bResult( element, aInner ) for each element, aInner the elements of xInner whose key is the same (as Join finds them;
// an empty array for none); without bResult, { element, aInner }.
METHOD GroupJoin( xInner, bOuterKey, bInnerKey, bResult ) CLASS Enumerable
   LOCAL x, aMatches, aLookup := KeyLookup( xInner, bInnerKey )
   FOR EACH x IN Self
      aMatches := AClone( Matches( aLookup, Eval( bOuterKey, x ) ) )
      YIELD IIF( bResult == NIL, { x, aMatches }, Eval( bResult, x, aMatches ) )
   NEXT
RETURN

// The elements, or xDefault alone when there is none.
METHOD DefaultIfEmpty( xDefault ) CLASS Enumerable
   LOCAL x, lAny := .F.
   FOR EACH x IN Self
      lAny := .T.
      YIELD x
   NEXT
   IF ! lAny
      YIELD xDefault
   ENDIF
RETURN

// A hash of bKey( element ) to the array of the elements with that key, in the order they come.
METHOD GroupBy( bKey ) CLASS Enumerable
   LOCAL x, xKey, h := { => }
   FOR EACH x IN Self
      xKey := Eval( bKey, x )
      IF xKey $ h
         AAdd( h[ xKey ], x )
      ELSE
         h[ xKey ] := { x }
      ENDIF
   NEXT
RETURN h

// A hash of bKey( element ) to bValue( element ) (the element without bValue); a key met again takes the new value.
METHOD ToHash( bKey, bValue ) CLASS Enumerable
   LOCAL x, h := { => }
   FOR EACH x IN Self
      h[ Eval( bKey, x ) ] := IIF( bValue == NIL, x, Eval( bValue, x ) )
   NEXT
RETURN h

METHOD ToArray() CLASS Enumerable
   LOCAL x, a := {}
   FOR EACH x IN Self
      AAdd( a, x )
   NEXT
RETURN a

// How many elements there are (for which bTest( element ) is .T., with bTest).
METHOD Count( bTest ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      IF bTest == NIL .OR. Eval( bTest, x )
         n++
      ENDIF
   NEXT
RETURN n

// Whether there is an element (for which bTest( element ) is .T., with bTest).
METHOD Any( bTest ) CLASS Enumerable
   LOCAL x
   FOR EACH x IN Self
      IF bTest == NIL .OR. Eval( bTest, x )
         RETURN .T.
      ENDIF
   NEXT
RETURN .F.

// Whether bTest( element ) is .T. for every element (.T. when there is none).
METHOD All( bTest ) CLASS Enumerable
   LOCAL x
   FOR EACH x IN Self
      IF ! Eval( bTest, x )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// The first element (for which bTest( element ) is .T., with bTest); NIL when there is none.
METHOD First( bTest ) CLASS Enumerable
   LOCAL x
   FOR EACH x IN Self
      IF bTest == NIL .OR. Eval( bTest, x )
         RETURN x
      ENDIF
   NEXT
RETURN NIL

// The last element (for which bTest( element ) is .T., with bTest); NIL when there is none.
METHOD Last( bTest ) CLASS Enumerable
   LOCAL x, xLast
   FOR EACH x IN Self
      IF bTest == NIL .OR. Eval( bTest, x )
         xLast := x
      ENDIF
   NEXT
RETURN xLast

// Whether an element is exactly equal (==) to xValue.
METHOD Contains( xValue ) CLASS Enumerable
   LOCAL x
   FOR EACH x IN Self
      IF ValType( x ) == ValType( xValue ) .AND. x == xValue
         RETURN .T.
      ENDIF
   NEXT
RETURN .F.

// bFunc( accumulated, element ) over the elements, from xSeed (without it, from the first element).
METHOD Aggregate( bFunc, xSeed ) CLASS Enumerable
   LOCAL x, lFirst := PCount() < 2
   FOR EACH x IN Self
      IF lFirst
         xSeed := x
         lFirst := .F.
      ELSE
         xSeed := Eval( bFunc, xSeed, x )
      ENDIF
   NEXT
RETURN xSeed

// The sum of the elements (of bValue( element ), with bValue); 0 when there is none.
METHOD Sum( bValue ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      n += IIF( bValue == NIL, x, Eval( bValue, x ) )
   NEXT
RETURN n

// The smallest element (of bValue( element ), with bValue), by <; NIL when there is none.
METHOD Min( bValue ) CLASS Enumerable
RETURN Extreme( Self, bValue, .F. )

// The greatest element (of bValue( element ), with bValue), by >; NIL when there is none.
METHOD Max( bValue ) CLASS Enumerable
RETURN Extreme( Self, bValue, .T. )

// The mean of the elements (of bValue( element ), with bValue); NIL when there is none.
METHOD Average( bValue ) CLASS Enumerable
   LOCAL x, nSum := 0, n := 0
   FOR EACH x IN Self
      nSum += IIF( bValue == NIL, x, Eval( bValue, x ) )
      n++
   NEXT
RETURN IIF( n == 0, NIL, nSum / n )

// bBlock( element, position ) for each element; Self.
METHOD ForEach( bBlock ) CLASS Enumerable
   LOCAL x, n := 0
   FOR EACH x IN Self
      Eval( bBlock, x, ++n )
   NEXT
RETURN Self

// The elements of the collection xInner by their keys bKey( element ), for Join: { the keys' ValueLookup, the array of
// the elements of each key, by the key's position }.
STATIC FUNCTION KeyLookup( xInner, bKey )
   LOCAL x, oKeys := ValueLookup():New(), aElements := {}, nAt
   FOR EACH x IN xInner
      nAt := oKeys:Add( Eval( bKey, x ) )
      IF nAt > Len( aElements )
         AAdd( aElements, {} )
      ENDIF
      AAdd( aElements[ nAt ], x )
   NEXT
RETURN { oKeys, aElements }

// The elements KeyLookup found with the key xKey (an empty array for none).
STATIC FUNCTION Matches( aLookup, xKey )
   LOCAL nAt := aLookup[ 1 ]:Find( xKey )
RETURN IIF( nAt == 0, {}, aLookup[ 2 ][ nAt ] )

// Keys found again by value (Distinct, Join, a query's GroupBy): each key Add() meets is given a position, from 1, which
// an equal key finds again (Find(), 0 for none). Equal: strings by their bytes (a memo is a string), numbers and dates
// as hash keys compare them, logicals and NIL by value, arrays, hashes (whatever the order of their pairs) and rows by
// what they hold; any other object, a block, a pointer is only itself (rtl/values.c: __ValueKey, __ValueEqual).
CLASS ValueLookup
   EXPORTED:
   METHOD New() INLINE ::hKeys := { => }, ::hComposites := { => }, ::aOthers := {}, ::nCount := 0, Self
   METHOD Find( xKey ) INLINE ::Position( xKey, .F. )
   METHOD Add( xKey ) INLINE ::Position( xKey, .T. )
   METHOD Count() INLINE ::nCount
   HIDDEN:
   VAR hKeys       // strings, numbers and dates, the hash's own keys
   VAR hComposites // the other values __ValueKey() encodes, by their encoding
   VAR aOthers     // { key, position } of those that hold something compared by identity
   VAR nCount
   METHOD Position( xKey, lAdd )
ENDCLASS

METHOD Position( xKey, lAdd ) CLASS ValueLookup
   LOCAL cKey, h, a
   IF ValType( xKey ) $ "CNDM"
      h := ::hKeys
      cKey := xKey
   ELSEIF ( cKey := __ValueKey( xKey ) ) != NIL
      h := ::hComposites
   ELSE
      FOR EACH a IN ::aOthers
         IF __ValueEqual( a[ 1 ], xKey )
            RETURN a[ 2 ]
         ENDIF
      NEXT
      IF ! lAdd
         RETURN 0
      ENDIF
      AAdd( ::aOthers, { xKey, ++::nCount } )
      RETURN ::nCount
   ENDIF
   IF cKey $ h
      RETURN h[ cKey ]
   ENDIF
   IF ! lAdd
      RETURN 0
   ENDIF
   h[ cKey ] := ++::nCount
RETURN ::nCount

// The smallest value of the elements of oCollection (of bValue( element ), with bValue), or with lGreatest the
// greatest; NIL when there is none.
STATIC FUNCTION Extreme( oCollection, bValue, lGreatest )
   LOCAL x, xValue, xBest, lFirst := .T.
   FOR EACH x IN oCollection // x stays unassigned: it is the element itself
      xValue := IIF( bValue == NIL, x, Eval( bValue, x ) )
      IF lFirst .OR. IIF( lGreatest, xValue > xBest, xValue < xBest )
         xBest := xValue
         lFirst := .F.
      ENDIF
   NEXT
RETURN xBest

// An ordered sequence: the elements of its source ordered by its keys ({ bKey, lDescending }, the first one first, each
// next one between elements the ones before found equal; a NIL bKey: the element itself) as ASort orders values;
// elements whose keys are all equal keep their order (ASort is stable). Ordered each time it is gone through, as its
// source is then; ThenBy and ThenByDescending make another with one more key. [] reads the element at a position
// (ordering the elements, as ToArray()).
CLASS OrderedEnumerable INHERIT Enumerable IMPLEMENTS IOrderedEnumerable
   VAR oSource
   VAR aKeys
   METHOD New( oSource, aKeys ) INLINE ::oSource := oSource, ::aKeys := aKeys, Self
   METHOD ThenBy( bKey, lDescending ) INLINE ;
      OrderedEnumerable():New( ::oSource, KeysWith( ::aKeys, bKey, lDescending == .T. ) )
   METHOD ThenByDescending( bKey ) INLINE OrderedEnumerable():New( ::oSource, KeysWith( ::aKeys, bKey, .T. ) )
   METHOD GetEnumerator()
   METHOD ToArray()
   METHOD Element( nPos ) OPERATOR "[]"
ENDCLASS

METHOD GetEnumerator() CLASS OrderedEnumerable
   LOCAL x
   FOR EACH x IN ::ToArray()
      YIELD x
   NEXT
RETURN

// The elements in their order, in a new array: each with its keys, sorted, the keys dropped.
METHOD ToArray() CLASS OrderedEnumerable
   LOCAL aRows := {}, x, i, aKeys := ::aKeys, nKeys := Len( ::aKeys ), aRow, k
   FOR EACH x IN ::oSource
      aRow := Array( nKeys + 1 )
      FOR k := 1 TO nKeys
         aRow[ k ] := IIF( aKeys[ k ][ 1 ] == NIL, x, Eval( aKeys[ k ][ 1 ], x ) )
      NEXT
      aRow[ nKeys + 1 ] := x
      AAdd( aRows, aRow )
   NEXT
   ASort( aRows, , , {| a, b | KeysBefore( a, b, aKeys ) } )
   FOR i := 1 TO Len( aRows )
      aRows[ i ] := aRows[ i ][ nKeys + 1 ]
   NEXT
RETURN aRows

METHOD Element( nPos ) CLASS OrderedEnumerable
RETURN ::ToArray()[ nPos ]

// A copy of the keys aKeys with one more after them.
STATIC FUNCTION KeysWith( aKeys, bKey, lDescending )
   LOCAL a := AClone( aKeys )
   AAdd( a, { bKey, lDescending } )
RETURN a

// Whether the row of keys a comes before b: the first key that tells them apart decides, each in its direction.
STATIC FUNCTION KeysBefore( a, b, aKeys )
   LOCAL k
   FOR k := 1 TO Len( aKeys )
      IF __ValueLess( a[ k ], b[ k ] )
         RETURN ! aKeys[ k ][ 2 ]
      ELSEIF __ValueLess( b[ k ], a[ k ] )
         RETURN aKeys[ k ][ 2 ]
      ENDIF
   NEXT
RETURN .F.

// Arrays: the array functions as messages; Self changes in place and comes back where that reads naturally.
SCALAR CLASS ARRAY INHERIT Enumerable
   METHOD GetEnumerator() INLINE Elements( Self )
   METHOD Len() INLINE Len( Self )
   METHOD Count( bTest ) INLINE IIF( bTest == NIL, Len( Self ), ::Super:Count( bTest ) )
   METHOD Add( xValue ) INLINE AAdd( Self, xValue ), Self
   METHOD Insert( nPos, xValue ) INLINE ASize( Self, Len( Self ) + 1 ), AIns( Self, nPos ), Self[ nPos ] := xValue, ;
      Self
   METHOD Delete( nPos ) INLINE ADel( Self, nPos ), ASize( Self, Len( Self ) - 1 ), Self
   METHOD Resize( nLen ) INLINE ASize( Self, nLen )
   METHOD Fill( xValue, nStart, nCount ) INLINE AFill( Self, xValue, nStart, nCount )
   METHOD Sort( bOrder ) INLINE ASort( Self, , , bOrder )
   METHOD Scan( xSearch, nStart, nCount ) INLINE AScan( Self, xSearch, nStart, nCount )
   METHOD Eval( bBlock, nStart, nCount ) INLINE AEval( Self, bBlock, nStart, nCount )
   METHOD Clone() INLINE AClone( Self )
   METHOD Tail() INLINE ATail( Self )
   METHOD ToArray() INLINE AClone( Self )
ENDCLASS

// Strings: their characters are the elements.
SCALAR CLASS CHARACTER INHERIT Enumerable
   METHOD GetEnumerator() INLINE Elements( Self )
   METHOD Len() INLINE Len( Self )
   METHOD Count( bTest ) INLINE IIF( bTest == NIL, Len( Self ), ::Super:Count( bTest ) )
   METHOD Upper() INLINE Upper( Self )
   METHOD Lower() INLINE Lower( Self )
   METHOD Trim() INLINE Trim( Self )
   METHOD LTrim() INLINE LTrim( Self )
   METHOD RTrim() INLINE RTrim( Self )
   METHOD AllTrim() INLINE AllTrim( Self )
   METHOD Left( nLen ) INLINE Left( Self, nLen )
   METHOD Right( nLen ) INLINE Right( Self, nLen )
   METHOD SubStr( nStart, nLen ) INLINE IIF( nLen == NIL, SubStr( Self, nStart ), SubStr( Self, nStart, nLen ) )
   METHOD At( cSearch ) INLINE At( cSearch, Self )
   METHOD Contains( cSearch ) INLINE cSearch $ Self
   METHOD StartsWith( cStart ) INLINE __Affix( Self, cStart, .F. )
   METHOD EndsWith( cEnd ) INLINE __Affix( Self, cEnd, .T. )
   METHOD Replicate( nCount ) INLINE Replicate( Self, nCount )
   METHOD Split( cSeparator )
ENDCLASS

// The pieces between the separators (a space without one); with an empty separator, the characters.
METHOD Split( cSeparator ) CLASS CHARACTER
   IF cSeparator == NIL
      cSeparator := " "
   ENDIF
   IF ValType( cSeparator ) == "C" .AND. Len( cSeparator ) == 0
      RETURN ::ToArray()
   ENDIF
RETURN __Split( Self, cSeparator ) // one pass, in C: a long text costs what it is; another type is its error

// Hashes: their values are the elements.
SCALAR CLASS HASH INHERIT Enumerable
   METHOD GetEnumerator() INLINE Elements( Self )
   METHOD Len() INLINE Len( Self )
   METHOD Count( bTest ) INLINE IIF( bTest == NIL, Len( Self ), ::Super:Count( bTest ) )
   METHOD Keys() INLINE HKeys( Self )
   METHOD Values() INLINE HValues( Self )
   METHOD HasKey( xKey ) INLINE HHasKey( Self, xKey )
   METHOD Get( xKey, xDefault ) INLINE HGetDef( Self, xKey, xDefault )
   METHOD Set( xKey, xValue ) INLINE HSet( Self, xKey, xValue ), Self
   METHOD Delete( xKey ) INLINE HDel( Self, xKey ), Self
ENDCLASS

SCALAR CLASS NUMERIC
   METHOD Str( nLen, nDec ) INLINE IIF( nLen == NIL, LTrim( Str( Self ) ), Str( Self, nLen, nDec ) )
   METHOD Round( nDec ) INLINE Round( Self, nDec )
   METHOD Int() INLINE Int( Self )
   METHOD Abs() INLINE Abs( Self )
ENDCLASS

SCALAR CLASS DATE
   METHOD Year() INLINE Year( Self )
   METHOD Month() INLINE Month( Self )
   METHOD Day() INLINE Day( Self )
   METHOD DoW() INLINE DoW( Self )
   METHOD DToS() INLINE DToS( Self )
ENDCLASS

// Blocks: Expression() is the block's tree (rtl/expressions.prg), NIL for one that has none.
SCALAR CLASS BLOCK
   METHOD Eval( ... ) INLINE Eval( Self, ... )
   METHOD Expression() INLINE LambdaExpr():FromBlock( Self )
ENDCLASS
