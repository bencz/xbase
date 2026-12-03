// An indexed hash store's slots carry their entry's number below the index mask and the key hash's other bits above
// it, a tag a probe compares before it reads an entry's key. The rules run at sizes across many index widths, so with
// tags of many widths (a store of 2^19 entries leaves 12 bits, where keys of equal tags and other homes are common):
// every key found, every absent one not; deletions (whose backward shifts move slots with their tags) and the keys
// after them; re-adding; letter case ignored (the index rebuilt, keys that become one merged into the first, with the
// last value: docs/runtime.md, hashes; the reference keeps both); a store left with an eighth of its entries moving
// into a smaller one; positions in insertion order through all of it.
PROCEDURE Main()
   LOCAL n
   FOR EACH n IN { 9, 17, 100, 1000, 40000, 300000 }
      ? n, Numbers( n ), Strings( n )
   NEXT
   ? "case:", CaseRule()
   ? "shrink:", Shrink( 200000 )
RETURN

// Keys i * 7919 for i = 1 .. n; every third deleted, looked up, re-added at the end.
STATIC FUNCTION Numbers( n )
   LOCAL h := { => }, i, nFound := 0, nAbsent := 0, nSum := 0
   FOR i := 1 TO n
      h[ i * 7919 ] := i
   NEXT
   FOR i := 3 TO n STEP 3
      HDel( h, i * 7919 )
   NEXT
   FOR i := 1 TO n
      IF i * 7919 $ h
         nFound++
         nSum += h[ i * 7919 ]
      ENDIF
      IF i * 7919 + 1 $ h
         nAbsent++
      ENDIF
   NEXT
   FOR i := 3 TO n STEP 3
      h[ i * 7919 ] := -i
   NEXT
   FOR i := 1 TO n
      IF ! i * 7919 $ h .OR. h[ i * 7919 ] != IIf( i % 3 == 0, -i, i )
         RETURN "lost key " + LTrim( Str( i ) )
      ENDIF
   NEXT
   IF Len( h ) != n .OR. HKeyAt( h, 1 ) != 7919 .OR. HKeyAt( h, Len( h ) ) != ( n - n % 3 ) * 7919
      RETURN "order"
   ENDIF
RETURN LTrim( Str( nFound ) ) + " " + LTrim( Str( nAbsent ) ) + " " + LTrim( Str( nSum ) )

// Keys "k1" .. "kn" made at run time; every other one deleted.
STATIC FUNCTION Strings( n )
   LOCAL h := { => }, i, nFound := 0
   FOR i := 1 TO n
      h[ "k" + LTrim( Str( i ) ) ] := i
   NEXT
   FOR i := 2 TO n STEP 2
      HDel( h, "k" + LTrim( Str( i ) ) )
   NEXT
   FOR i := 1 TO n
      IF "k" + LTrim( Str( i ) ) $ h
         nFound += IIf( h[ "k" + LTrim( Str( i ) ) ] == i, 1, 1000000 )
      ENDIF
      IF "K" + LTrim( Str( i ) ) $ h
         RETURN "case"
      ENDIF
   NEXT
RETURN LTrim( Str( nFound ) )

// 5000 keys in two letter cases; letter case turned off merges each pair, the last value winning.
STATIC FUNCTION CaseRule()
   LOCAL h := { => }, i, nGood := 0
   FOR i := 1 TO 5000
      h[ "Key" + LTrim( Str( i ) ) ] := i
      h[ "KEY" + LTrim( Str( i ) ) ] := -i
   NEXT
   HCaseMatch( h, .F. )
   FOR i := 1 TO 5000
      IF "key" + LTrim( Str( i ) ) $ h .AND. h[ "kEy" + LTrim( Str( i ) ) ] == -i
         nGood++
      ENDIF
   NEXT
RETURN LTrim( Str( Len( h ) ) ) + " " + LTrim( Str( nGood ) )

// n keys, all but n / 10 deleted from the front: the rest found, in order.
STATIC FUNCTION Shrink( n )
   LOCAL h := { => }, i, nGood := 0
   FOR i := 1 TO n
      h[ i ] := i * 2
   NEXT
   FOR i := 1 TO n - n / 10
      HDel( h, i )
   NEXT
   FOR i := 1 TO n
      IF i $ h
         nGood += IIf( h[ i ] == i * 2, 1, 1000000 )
      ENDIF
   NEXT
   h[ 0 ] := 0
RETURN LTrim( Str( nGood ) ) + " " + LTrim( Str( Len( h ) ) ) + " " + LTrim( Str( HKeyAt( h, 1 ) ) ) + " " + ;
   LTrim( Str( HKeyAt( h, Len( h ) ) ) )
