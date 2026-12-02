// A game being played: the lives, score and coins that go from level to level, the list of levels
// (assets/levels/levels.txt: a file name a line), and what comes after a level: the next one, the same one again after
// a death, the game over, or the end.

#define START_LIVES       3
#define COINS_FOR_A_LIFE  100

CLASS Game
   VAR aLevels, oSprites
   VAR nLives INIT START_LIVES
   VAR nScore INIT 0
   VAR nCoins INIT 0
   METHOD Keys()
   METHOD FirstScene( nLevel )
   METHOD Start( nLevel )
   METHOD Prepare( oAssets )
   METHOD LevelFile( nLevel )            INLINE ::aLevels[ nLevel ]
   METHOD AddScore( nPoints )            INLINE ::nScore += nPoints, NIL
   METHOD AddCoin()
   METHOD LevelDone( oEngine, nLevel )
   METHOD LifeLost( oEngine, nLevel )
ENDCLASS

// The game's actions and their keys (SdlKeyboard's names), which the engine's input reads.
METHOD Keys() CLASS Game
RETURN { "left" => { "LEFT", "A" }, "right" => { "RIGHT", "D" }, "up" => { "UP", "W" }, "down" => { "DOWN", "S" }, ;
         "jump" => { "SPACE", "Z", "K", "UP", "W" }, "attack" => { "X", "J" }, ;
         "confirm" => { "RETURN", "SPACE", "Z" }, "pause" => { "ESCAPE", "P" } }

// The title, or a level straight away (--level).
METHOD FirstScene( nLevel ) CLASS Game
RETURN IIf( nLevel > 0, ::Start( nLevel ), TitleScene():New( Self ) )

// A new game from level `nLevel` (the first past the last; the last past it, once the list is read).
METHOD Start( nLevel ) CLASS Game
   ::nLives := START_LIVES
   ::nScore := 0
   ::nCoins := 0
RETURN PlayScene():New( Self, Max( 1, nLevel ) )

// The pictures and the list of levels, read once: what a level needs before it starts. A list without levels is an
// error.
METHOD Prepare( oAssets ) CLASS Game
   LOCAL cLine, cFile
   IF ::oSprites == NIL
      ::oSprites := Sprites():New( oAssets )
      ::aLevels := {}
      cFile := oAssets:Path( "levels/levels.txt" )
      FOR EACH cLine IN TextLines():New( MemoRead( cFile ) ):aLines
         IF ! Empty( cLine ) .AND. ! Left( LTrim( cLine ), 2 ) == "//"
            AAdd( ::aLevels, AllTrim( cLine ) )
         ENDIF
      NEXT
      IF Empty( ::aLevels )
         Failure():Raise( "LEVEL", cFile + ": no levels" )
      ENDIF
   ENDIF
RETURN Self

METHOD AddCoin() CLASS Game
   ::nCoins++
   ::nScore += 10
   IF ::nCoins % COINS_FOR_A_LIFE == 0
      ::nLives++
   ENDIF
RETURN NIL

// The level's chest opened: the next level, or the end after the last.
METHOD LevelDone( oEngine, nLevel ) CLASS Game
   LOCAL oSelf := Self, cTally := "score " + LTrim( Str( ::nScore ) ) + "   coins " + LTrim( Str( ::nCoins ) )
   IF nLevel < Len( ::aLevels )
      oEngine:Switch( MessageScene():New( "LEVEL " + LTrim( Str( nLevel ) ) + " DONE", { cTally }, ;
                                          {|| oEngine:Switch( PlayScene():New( oSelf, nLevel + 1 ) ) } ) )
   ELSE
      oEngine:Switch( MessageScene():New( "THE END", ;
                                          { "The forest is safe again.", "", ;
                                            "final score " + LTrim( Str( ::nScore ) ) }, ;
                                          {|| oEngine:Switch( TitleScene():New( oSelf ) ) } ) )
   ENDIF
RETURN NIL

// The hero died: the level again while lives are left, else the game over.
METHOD LifeLost( oEngine, nLevel ) CLASS Game
   LOCAL oSelf := Self
   ::nLives--
   IF ::nLives > 0
      oEngine:Switch( PlayScene():New( Self, nLevel ) )
   ELSE
      oEngine:Switch( MessageScene():New( "GAME OVER", { "score " + LTrim( Str( ::nScore ) ) }, ;
                                          {|| oEngine:Switch( TitleScene():New( oSelf ) ) } ) )
   ENDIF
RETURN NIL
