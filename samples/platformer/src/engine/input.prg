// The player's input as actions (the game names them: left, jump, ...), each bound to keys by their names
// (SdlKeyboard:Scancode): whether one is held, and whether it was pressed since the last step. A script (--script)
// holds actions at given frames, as if their keys were held: a run without a keyboard (or a window) plays through.

CLASS Input
   VAR oKeyboard, hBindings, hHeld, hPressed
   VAR aScript INIT {}
   METHOD Init( oKeyboard, hKeys, cScript )
   METHOD Update( aKeys, nFrame )
   METHOD Consume()
   METHOD Held( cAction )        INLINE ::hHeld[ cAction ]
   METHOD Pressed( cAction )     INLINE ::hPressed[ cAction ]
   METHOD Axis()                 INLINE IIf( ::Held( "right" ), 1, 0 ) - IIf( ::Held( "left" ), 1, 0 )
   METHOD ReadScript( cFile )
ENDCLASS

// `hKeys`: { action => { key name, ... } }; a name the keyboard has not is an error.
METHOD Init( oKeyboard, hKeys, cScript ) CLASS Input
   LOCAL cAction, cKey, nScancode
   ::oKeyboard := oKeyboard
   ::hBindings := { => }
   ::hHeld := { => }
   ::hPressed := { => }
   FOR EACH cAction IN HKeys( hKeys )
      ::hBindings[ cAction ] := {}
      FOR EACH cKey IN hKeys[ cAction ]
         nScancode := oKeyboard:Scancode( cKey )
         IF nScancode < 0
            Failure():Raise( "INPUT", "no key " + cKey + " for " + cAction )
         ENDIF
         AAdd( ::hBindings[ cAction ], nScancode )
      NEXT
      ::hHeld[ cAction ] := .F.
      ::hPressed[ cAction ] := .F.
   NEXT
   IF ! Empty( cScript )
      ::ReadScript( cScript )
   ENDIF
RETURN Self

// The actions held now (a key of theirs held, or the script holding them at this frame), and pressed: held now and not
// at the last update, or one of their keys among those SDL saw go down meanwhile (a tap shorter than a frame).
METHOD Update( aKeys, nFrame ) CLASS Input
   LOCAL cAction, aKeys2, lHeld, nKey, aStep
   FOR EACH cAction IN HKeys( ::hBindings )
      aKeys2 := ::hBindings[ cAction ]
      lHeld := .F.
      FOR EACH nKey IN aKeys2
         IF ::oKeyboard:Held( nKey )
            lHeld := .T.
            EXIT
         ENDIF
      NEXT
      FOR EACH aStep IN ::aScript
         IF aStep[ 2 ] == cAction .AND. nFrame >= aStep[ 1 ] .AND. nFrame < aStep[ 1 ] + aStep[ 3 ]
            lHeld := .T.
            EXIT
         ENDIF
      NEXT
      IF ( lHeld .AND. ! ::hHeld[ cAction ] ) .OR. AScan( aKeys, {| n | AScan( aKeys2, n ) > 0 } ) > 0
         ::hPressed[ cAction ] := .T.
      ENDIF
      ::hHeld[ cAction ] := lHeld
   NEXT
RETURN NIL

// A press counts for one step: the steps a frame runs after the first do not see it again.
METHOD Consume() CLASS Input
   LOCAL cAction
   FOR EACH cAction IN HKeys( ::hPressed )
      ::hPressed[ cAction ] := .F.
   NEXT
RETURN NIL

// A script's lines: `<frame> <action> <frames>`, the action held from that frame for that many frames; `#` starts a
// comment. A file that cannot be read, a line of another shape or an action the game has not is an error.
METHOD ReadScript( cFile ) CLASS Input
   LOCAL cLine, cText, aWords
   IF ! File( cFile )
      Failure():Raise( "INPUT", "no script " + cFile )
   ENDIF
   FOR EACH cLine IN TextLines():New( MemoRead( cFile ) ):aLines
      cText := AllTrim( StrTran( cLine, Chr( 9 ), " " ) )
      IF Empty( cText ) .OR. Left( cText, 1 ) == "#"
         LOOP
      ENDIF
      aWords := TextLines():Words( cText )
      IF Len( aWords ) != 3 .OR. ! Lower( aWords[ 2 ] ) $ ::hBindings
         Failure():Raise( "INPUT", cFile + ": not <frame> <action> <frames>: " + cText )
      ENDIF
      AAdd( ::aScript, { Val( aWords[ 1 ] ), Lower( aWords[ 2 ] ), Val( aWords[ 3 ] ) } )
   NEXT
RETURN NIL
