// One table and its NDX order open shared in two areas: one walks the order while the other changes the key of the
// record the walk is on, of the record after it, appends records with keys among them, and changes many records of
// one key (the walk among equal keys goes on where it is). The output is Clipper 5.3's running this same program.
// The files start with "rns", deleted at the end.
REQUEST DBFNDX

FIELD K

PROCEDURE Main()
   LOCAL i, c
   rddSetDefault( "DBFNDX" )
   dbCreate( "rnst", { { "K", "C", 6, 0 } } )
   USE rnst EXCLUSIVE
   FOR i := 1 TO 40
      APPEND BLANK
      REPLACE K WITH iif( i % 4 == 0, "SAME", Str( i * 7 % 41, 4 ) )
   NEXT
   INDEX ON K TO rnsk
   CLOSE ALL
   USE rnst INDEX rnsk SHARED ALIAS ONE NEW
   USE rnst INDEX rnsk SHARED ALIAS TWO NEW
   SELECT ONE
   GO TOP
   c := ""
   FOR i := 1 TO 12
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   NEXT
   Say( "walked: " + c + "on " + LTrim( Str( RecNo() ) ) + " " + K )
   Change( RecNo(), " 999" )
   SKIP
   Say( "its key changed, next: " + LTrim( Str( RecNo() ) ) + " " + K )
   SKIP -1
   Say( "back: " + LTrim( Str( RecNo() ) ) + " " + K )
   SELECT TWO
   GO ONE->( RecNo() )
   SKIP
   i := RecNo()
   SELECT ONE
   Change( i, "  00" )
   SKIP
   Say( "the next one's key changed, next: " + LTrim( Str( RecNo() ) ) + " " + K )
   SELECT TWO
   FOR i := 1 TO 5
      APPEND BLANK
      REPLACE K WITH Str( 18 + i, 4 )
      dbUnlock()
   NEXT
   SELECT ONE
   c := ""
   DO WHILE !Eof()
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   ENDDO
   Say( "after appends: " + c )
   SEEK "SAME"
   c := ""
   FOR i := 1 TO 4
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   NEXT
   Say( "equal keys: " + c + "on " + LTrim( Str( RecNo() ) ) )
   SELECT TWO
   FOR i := 4 TO 40 STEP 8
      GO i
      RLock()
      REPLACE K WITH "SAMF"
      dbUnlock()
   NEXT
   SELECT ONE
   c := ""
   DO WHILE !Eof() .AND. K = "SAM"
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   ENDDO
   Say( "on among equal keys: " + c )
   CLOSE ALL
   FErase( "rnst.dbf" )
   FErase( "rnsk.ndx" )
RETURN

// The other area changes record n's key.
STATIC PROCEDURE Change( n, cKey )
   SELECT TWO
   GO n
   RLock()
   REPLACE K WITH cKey
   dbUnlock()
   SELECT ONE
RETURN

STATIC PROCEDURE Say( c )
   OutStd( c + Chr( 10 ) )
RETURN
