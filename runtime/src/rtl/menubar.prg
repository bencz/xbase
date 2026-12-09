// Clipper 5.3's menus in text mode (docs/terminal.md#menus): MenuItem, PopUpMenu (PopUp()) and TopBarMenu (TopBar())
// with Clipper's public API, MenuModal() over them and IsShortcut(), checked against CA-Clipper 5.3 screen by screen.
#include "box.ch"
#include "button.ch"
#include "inkey.ch"
#include "setcurs.ch"

// What a menu's colorSpec pairs are for.
#define MENU_ITEM      1 /* an item */
#define MENU_CURRENT   2 /* the selected item */
#define MENU_KEY       3 /* an item's accelerator */
#define MENU_KEY_SEL   4 /* the selected item's accelerator */
#define MENU_DISABLED  5 /* an item that cannot be selected */
#define MENU_BORDER    6 /* a pop-up menu's border and separators */
#define MENU_PAIRS     6

// MenuItem( cCaption, xData, [nShortcut], [cMessage], [nId] ): an item of a menu: its caption (MENU_SEPARATOR makes it
// a separator, which has no data and cannot be selected), the block it runs or the PopUpMenu it opens; NIL without a
// caption, or without data for an item that is no separator.
FUNCTION MenuItem( cCaption, xData, nShortcut, cMessage, nId )
   IF ValType( cCaption ) != "C" .OR. ( ! cCaption == MENU_SEPARATOR .AND. !( ValType( xData ) $ "BO" ) )
      RETURN NIL
   ENDIF
RETURN MenuItemControl():New( cCaption, xData, nShortcut, cMessage, nId )

CLASS MenuItemControl
   EXPORTED:
   VAR cargo
   VAR checked INIT .F.
   VAR data
   VAR enabled INIT .T.
   VAR id INIT 0
   VAR message INIT ""
   VAR shortcut INIT 0
   VAR style INIT "√►"
   ACCESS caption INLINE ::cCaption
   ASSIGN caption( c ) INLINE ::cCaption := IIf( ValType( c ) == "C", c, ( __ControlError( "MENUITEM" ), ::cCaption ) )
   METHOD New( cCaption, xData, nShortcut, cMessage, nId )
   METHOD ClassName() INLINE "MENUITEM"
   METHOD isPopUp() INLINE ValType( ::data ) == "O"
   METHOD IsSeparator() INLINE ::cCaption == MENU_SEPARATOR
   METHOD Selectable() INLINE ::enabled .AND. ! ::cCaption == MENU_SEPARATOR
   HIDDEN:
   VAR cCaption
ENDCLASS

METHOD New( cCaption, xData, nShortcut, cMessage, nId ) CLASS MenuItemControl
   ::cCaption := cCaption
   IF cCaption == MENU_SEPARATOR
      ::enabled := .F.
   ELSE
      ::data := xData
   ENDIF
   IF ValType( nShortcut ) == "N"
      ::shortcut := nShortcut
   ENDIF
   IF ValType( cMessage ) == "C"
      ::message := cMessage
   ENDIF
   IF ValType( nId ) == "N"
      ::id := nId
   ENDIF
RETURN Self

// What a top bar menu and a pop-up menu share: their items, the selected one, their colors.
STATIC CLASS Menu
   EXPORTED:
   VAR cargo
   VAR current INIT 0
   ACCESS colorSpec INLINE ::cColorSpec
   ASSIGN colorSpec( c ) INLINE ::cColorSpec := ::Colors( c )
   ACCESS itemCount INLINE Len( ::aItems )
   METHOD addItem( oItem )
   METHOD delItem( nPos )
   METHOD getAccel( nKey )
   METHOD getFirst()
   METHOD getItem( nPos )
   METHOD getLast()
   METHOD getNext()
   METHOD getPrev()
   METHOD getShortct( nKey )
   METHOD insItem( nPos, oItem )
   METHOD select( nPos )
   METHOD setItem( nPos, oItem )
   PROTECTED:
   VAR aItems INIT {}
   VAR cColorSpec
   VAR lAltKeys INIT .F.
   METHOD Colors( cColors )
   METHOD Color( nPair ) INLINE GetClrPair( ::cColorSpec, nPair )
   METHOD ShowItem( nRow, nCol, oItem, cText, lCurrent )
   METHOD Seek( nFrom, nStep )
ENDCLASS

// A colorSpec of the menu's six pairs, else the argument error and the colors kept.
METHOD Colors( cColors ) CLASS Menu
   IF __PairsOf( cColors, MENU_PAIRS )
      RETURN cColors
   ENDIF
   __ControlError( ::ClassName() )
RETURN ::cColorSpec

METHOD addItem( oItem ) CLASS Menu
   IF ValType( oItem ) == "O"
      AAdd( ::aItems, oItem )
   ENDIF
RETURN Self

METHOD insItem( nPos, oItem ) CLASS Menu
   IF ValType( oItem ) == "O" .AND. ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems ) + 1
      AAdd( ::aItems, NIL )
      AIns( ::aItems, Int( nPos ) )
      ::aItems[ Int( nPos ) ] := oItem
   ENDIF
RETURN Self

METHOD delItem( nPos ) CLASS Menu
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems )
      ADel( ::aItems, Int( nPos ) )
      ASize( ::aItems, Len( ::aItems ) - 1 )
      IF ::current > Len( ::aItems )
         ::current := Len( ::aItems )
      ENDIF
   ENDIF
RETURN Self

METHOD setItem( nPos, oItem ) CLASS Menu
   IF ValType( oItem ) == "O" .AND. ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems )
      ::aItems[ Int( nPos ) ] := oItem
   ENDIF
RETURN Self

// getItem( nPos ): the item at nPos; NIL for none.
METHOD getItem( nPos ) CLASS Menu
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems )
      RETURN ::aItems[ Int( nPos ) ]
   ENDIF
RETURN NIL

// select( nPos ): the selected item (0: none); the menu is not shown again.
METHOD select( nPos ) CLASS Menu
   IF ValType( nPos ) == "N" .AND. nPos >= 0 .AND. nPos <= Len( ::aItems )
      ::current := Int( nPos )
   ENDIF
RETURN Self

// getAccel( nKey ): the first item whose caption's accelerator the key types (a pop-up menu's: the character; a top
// bar menu's: Alt with it); 0 for none.
METHOD getAccel( nKey ) CLASS Menu
   LOCAL cKey := IIf( ::lAltKeys, __AltKeyChar( nKey ), __KeyChar( nKey ) )
   IF cKey == ""
      RETURN 0
   ENDIF
RETURN AScan( ::aItems, {| o | __CaptionKey( o:caption ) == cKey } )

// getShortct( nKey ): the first item whose shortcut is the key; 0 for none.
METHOD getShortct( nKey ) CLASS Menu
RETURN IIf( ValType( nKey ) == "N" .AND. nKey != 0, AScan( ::aItems, {| o | o:shortcut == nKey } ), 0 )

// getFirst(), getLast(), getNext(), getPrev(): the first, the last, the next after the selected one and the one
// before it of the items that can be selected (enabled, no separator); 0 for none.
METHOD getFirst() CLASS Menu
RETURN ::Seek( 1, 1 )

METHOD getLast() CLASS Menu
RETURN ::Seek( Len( ::aItems ), -1 )

METHOD getNext() CLASS Menu
RETURN ::Seek( ::current + 1, 1 )

METHOD getPrev() CLASS Menu
RETURN IIf( ::current <= 1, 0, ::Seek( ::current - 1, -1 ) )

METHOD Seek( nFrom, nStep ) CLASS Menu
   LOCAL i
   FOR i := nFrom TO IIf( nStep > 0, Len( ::aItems ), 1 ) STEP nStep
      IF ::aItems[ i ]:Selectable()
         RETURN i
      ENDIF
   NEXT
RETURN 0

// An item's text at nRow, nCol, in the menu's colors: disabled, selected or not, its accelerator in its own.
METHOD ShowItem( nRow, nCol, oItem, cText, lCurrent ) CLASS Menu
   IF ! oItem:enabled
      DispOutAt( nRow, nCol, cText, ::Color( MENU_DISABLED ) )
   ELSE
      DispOutAt( nRow, nCol, cText, ::Color( IIf( lCurrent, MENU_CURRENT, MENU_ITEM ) ) )
      __CaptionKeyShow( nRow, nCol + 1, oItem:caption, ::Color( IIf( lCurrent, MENU_KEY_SEL, MENU_KEY ) ) )
   ENDIF
RETURN NIL

// PopUp( [nTop], [nLeft], [nBottom], [nRight] ): a pop-up menu: its items in a box, each with a column for its check
// mark before it and one for the submenu's mark after it. Where it opens: a parent menu sets it; else a missing corner
// comes from the other one, or the menu is centered, when it is first shown.
FUNCTION PopUp( nTop, nLeft, nBottom, nRight )
RETURN PopUpMenu():New( nTop, nLeft, nBottom, nRight )

CLASS PopUpMenu INHERIT Menu
   EXPORTED:
   VAR border INIT B_SINGLE + SEPARATOR_SINGLE
   VAR bottom
   VAR left
   VAR right
   VAR top
   ACCESS width INLINE ::ItemsWidth()
   METHOD New( nTop, nLeft, nBottom, nRight )
   METHOD ClassName() INLINE "POPUPMENU"
   METHOD close( lCloseChild )
   METHOD display()
   METHOD hitTest( nRow, nCol )
   METHOD isOpen() INLINE ::cSaved != NIL
   METHOD open()
   PROTECTED:
   VAR cSaved
   METHOD ItemsWidth()
   METHOD Place()
ENDCLASS

METHOD New( nTop, nLeft, nBottom, nRight ) CLASS PopUpMenu
   ::top := IIf( ValType( nTop ) == "N", nTop, NIL )
   ::left := IIf( ValType( nLeft ) == "N", nLeft, NIL )
   ::bottom := IIf( ValType( nBottom ) == "N", nBottom, NIL )
   ::right := IIf( ValType( nRight ) == "N", nRight, NIL )
   ::cColorSpec := MenuDefCol( Replicate( ",", MENU_PAIRS - 1 ) )
RETURN Self

// The width the items take: the widest caption's text (a blank more for an item with a submenu, before its mark), and
// the two marks' columns.
METHOD ItemsWidth() CLASS PopUpMenu
   LOCAL nWidth := 0
   AEval( ::aItems, {| o | nWidth := Max( nWidth, IIf( o:IsSeparator(), 0, ;
      __ScreenCells( __CaptionText( o:caption ) ) + IIf( o:isPopUp(), 1, 0 ) ) ) } )
RETURN nWidth + 2

// The corners where the menu shows: a missing top or left from the bottom or the right, else centered; the bottom and
// the right as far as the items take.
METHOD Place() CLASS PopUpMenu
   LOCAL nHeight := Len( ::aItems ) + 2, nWide := ::ItemsWidth() + 2
   IF ::top == NIL
      ::top := IIf( ::bottom == NIL, Int( ( MaxRow() + 1 - nHeight ) / 2 ), ::bottom - nHeight + 1 )
   ENDIF
   IF ::left == NIL
      ::left := IIf( ::right == NIL, Int( ( MaxCol() + 1 - nWide ) / 2 ), ::right - nWide + 1 )
   ENDIF
   ::bottom := ::top + nHeight - 1
   ::right := ::left + nWide - 1
RETURN NIL

// display(): the box in the border's first eight characters, each item on its row (a separator in the border's last
// three), the selected one highlighted; a submenu's corner set beside its item. The cursor stays.
METHOD display() CLASS PopUpMenu
   LOCAL nRow := Row(), nCol := Col(), cBorder := ::border, oItem, cText, nWidth, i
   ::Place()
   nWidth := ::right - ::left - 1
   DispBegin()
   DispBox( ::top, ::left, ::bottom, ::right, CharLeft( cBorder, 8 ), ::Color( MENU_BORDER ) )
   FOR i := 1 TO Len( ::aItems )
      oItem := ::aItems[ i ]
      IF oItem:IsSeparator()
         DispOutAt( ::top + i, ::left, CharSubStr( cBorder, 9, 1 ) + Replicate( CharSubStr( cBorder, 10, 1 ), ;
                    nWidth ) + CharSubStr( cBorder, 11, 1 ), ::Color( MENU_BORDER ) )
      ELSE
         cText := IIf( oItem:checked, CharSubStr( oItem:style, 1, 1 ), " " ) + ;
                  __ScreenPad( __CaptionText( oItem:caption ), nWidth - 2 ) + ;
                  IIf( oItem:isPopUp(), CharSubStr( oItem:style, 2, 1 ), " " )
         ::ShowItem( ::top + i, ::left + 1, oItem, cText, i == ::current )
         IF oItem:isPopUp()
            oItem:data:top := ::top + i
            oItem:data:left := ::right + 1
         ENDIF
      ENDIF
   NEXT
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

// open(): the screen under the menu kept, the menu shown.
METHOD open() CLASS PopUpMenu
   IF ::cSaved == NIL
      ::Place()
      ::cSaved := SaveScreen( ::top, ::left, ::bottom, ::right )
      ::display()
   ENDIF
RETURN Self

// close( [lCloseChild] ): the selected item's submenu closed first (unless lCloseChild is .F.), the screen under the
// menu put back, no item selected.
METHOD close( lCloseChild ) CLASS PopUpMenu
   LOCAL oItem := ::getItem( ::current )
   IF ::cSaved != NIL
      IF lCloseChild != .F. .AND. oItem != NIL .AND. oItem:isPopUp()
         oItem:data:close()
      ENDIF
      RestScreen( ::top, ::left, ::bottom, ::right, ::cSaved )
      ::cSaved := NIL
      ::current := 0
   ENDIF
RETURN Self

// hitTest( nRow, nCol ): the box's sides and corners; inside it, the item of that row (HTSEPARATOR on a separator);
// else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS PopUpMenu
   LOCAL nHit
   IF ::top == NIL .OR. ::left == NIL
      RETURN HTNOWHERE
   ENDIF
   ::Place()
   nHit := __BoxHit( nRow, nCol, ::top, ::left, ::bottom, ::right )
   IF nHit == HTCLIENT
      nHit := nRow - ::top
      IF ::aItems[ nHit ]:IsSeparator()
         RETURN HTSEPARATOR
      ENDIF
   ENDIF
RETURN nHit

// TopBar( nRow, nLeft, nRight ): a top bar menu: the row from nLeft to nRight, each item's caption between blanks one
// after the other from its left; NIL without the three numbers.
FUNCTION TopBar( nRow, nLeft, nRight )
   IF ValType( nRow ) != "N" .OR. ValType( nLeft ) != "N" .OR. ValType( nRight ) != "N"
      RETURN NIL
   ENDIF
RETURN TopBarMenu():New( nRow, nLeft, nRight )

CLASS TopBarMenu INHERIT Menu
   EXPORTED:
   VAR left
   VAR right
   VAR row
   METHOD New( nRow, nLeft, nRight )
   METHOD ClassName() INLINE "TOPBARMENU"
   METHOD display()
   METHOD hitTest( nRow, nCol )
   PROTECTED:
   METHOD ItemCol( nPos )
ENDCLASS

METHOD New( nRow, nLeft, nRight ) CLASS TopBarMenu
   ::row := nRow
   ::left := nLeft
   ::right := nRight
   ::lAltKeys := .T.
   ::cColorSpec := MenuDefCol( Replicate( ",", MENU_PAIRS - 1 ) )
RETURN Self

// The column where item nPos starts: the captions before it, each with a blank on either side.
METHOD ItemCol( nPos ) CLASS TopBarMenu
   LOCAL nCol := ::left, i
   FOR i := 1 TO nPos - 1
      nCol += __ScreenCells( __CaptionText( ::aItems[ i ]:caption ) ) + 2
   NEXT
RETURN nCol

// display(): the bar in the items' color, each item, the selected one highlighted; each submenu opens under its item.
// The cursor stays.
METHOD display() CLASS TopBarMenu
   LOCAL nRow := Row(), nCol := Col(), nAt, oItem, i
   DispBegin()
   DispOutAt( ::row, ::left, Space( ::right - ::left + 1 ), ::Color( MENU_ITEM ) )
   FOR i := 1 TO Len( ::aItems )
      oItem := ::aItems[ i ]
      nAt := ::ItemCol( i )
      ::ShowItem( ::row, nAt, oItem, " " + __CaptionText( oItem:caption ) + " ", i == ::current )
      IF oItem:isPopUp()
         oItem:data:top := ::row + 1
         oItem:data:left := nAt
      ENDIF
   NEXT
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

// hitTest( nRow, nCol ): the item there; HTNOWHERE elsewhere, the bar past the items too.
METHOD hitTest( nRow, nCol ) CLASS TopBarMenu
   LOCAL i
   IF nRow == ::row
      FOR i := 1 TO Len( ::aItems )
         IF nCol >= ::ItemCol( i ) .AND. nCol < ::ItemCol( i + 1 )
            RETURN i
         ENDIF
      NEXT
   ENDIF
RETURN HTNOWHERE

// IsShortcut( oMenu, nKey, [@nId] ): whether an item of the menu, or of a submenu within it, has the key as its
// shortcut and was run: the menu's first such item (else a submenu's), when it opens no submenu and is enabled, is
// selected and its block run (given the item), and nId takes its id.
FUNCTION IsShortcut( oMenu, nKey, nId )
RETURN RunShortcut( oMenu, nKey, @nId, .F. )

// IsQuick( oMenu, nKey, [@nId] ) (the reference's): IsShortcut() with only the enabled submenus searched.
FUNCTION IsQuick( oMenu, nKey, nId )
RETURN RunShortcut( oMenu, nKey, @nId, .T. )

STATIC FUNCTION RunShortcut( oMenu, nKey, nId, lEnabledOnly )
   LOCAL nPos := oMenu:getShortct( nKey ), oItem, i
   IF nPos == 0
      FOR i := 1 TO oMenu:itemCount
         oItem := oMenu:getItem( i )
         IF oItem:isPopUp() .AND. ( oItem:enabled .OR. ! lEnabledOnly ) .AND. ;
            RunShortcut( oItem:data, nKey, @nId, lEnabledOnly )
            RETURN .T.
         ENDIF
      NEXT
      RETURN .F.
   ENDIF
   oItem := oMenu:getItem( nPos )
   IF oItem:isPopUp() .OR. ! oItem:enabled
      RETURN .F.
   ENDIF
   oMenu:select( nPos )
   Eval( oItem:data, oItem )
   nId := oItem:id
RETURN .T.

// MenuModal( oTopBar, nSelection, [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): the menu run until an item is
// chosen: its block run, its id returned. It starts with item nSelection of the top bar (its submenu open with the
// first item selected); with 0, the keys wait for an item's accelerator, a shortcut or a click on the bar. The selected
// item's message shows centered on the message row, between the columns, in cMsgColor. Up and Down move in a submenu
// (round), Left and Right to the item before or after in the top bar (round, its submenu opened) or close a submenu
// of a submenu, Enter opens the submenu or chooses the item, Esc closes the last submenu opened, an accelerator
// selects the item (and chooses it, or opens its submenu), a shortcut chooses its item, the mouse selects and chooses
// as it is pressed, dragged and released. SET KEY blocks run. The cursor is hidden meanwhile and stays where it was.
FUNCTION MenuModal( oTopBar, nSelection, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL oWalk, nKey, nId := 0, nRow := Row(), nCol := Col(), nCursor := SetCursor( SC_NONE ), bKey, aHit
   LOCAL lDown, lDone := .F., nFirst

   IF ValType( nSelection ) != "N"
      nSelection := 0
   ENDIF
   DO WHILE nSelection == 0
      nKey := Inkey( 0 )
      IF nKey == K_LBUTTONDOWN
         nSelection := oTopBar:hitTest( MRow(), MCol() )
      ELSEIF ( nSelection := oTopBar:getAccel( nKey ) ) == 0 .AND. IsShortcut( oTopBar, nKey, @nId )
         SetCursor( nCursor )
         RETURN nId
      ENDIF
   ENDDO
   IF oTopBar:getItem( nSelection ) == NIL .OR. ! oTopBar:getItem( nSelection ):enabled
      SetCursor( nCursor )
      RETURN 0
   ENDIF
   oWalk := MenuWalk():New( oTopBar, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   lDown := MLeftDown()
   oWalk:Choose( 1, nSelection, .T. )
   DO WHILE ! lDone
      nKey := Inkey( 0 )
      IF ( bKey := SetKey( nKey ) ) != NIL
         Eval( bKey, ProcName( 1 ), ProcLine( 1 ), "" )
         LOOP
      ENDIF
      DO CASE
      CASE nKey == K_MOUSEMOVE
         IF lDown .AND. ( aHit := oWalk:Hit() ) != NIL .AND. aHit[ 2 ] != aHit[ 1 ]:current .AND. ;
            aHit[ 1 ]:getItem( aHit[ 2 ] ):enabled
            oWalk:Choose( aHit[ 3 ], aHit[ 2 ], .F. )
         ENDIF
      CASE nKey == K_DOWN .OR. nKey == K_UP
         IF oWalk:Depth() > 1
            oWalk:Step( IIf( nKey == K_DOWN, 1, -1 ) )
         ENDIF
      CASE nKey == K_LEFT
         IF oWalk:Depth() > 1
            oWalk:Back()
         ENDIF
         IF oWalk:Depth() == 1
            oWalk:Step( -1 )
            oWalk:Open( .T. )
         ENDIF
         oWalk:Message( .T. )
      CASE nKey == K_RIGHT
         IF ! oWalk:Open( .T. )
            oWalk:Collapse()
            oWalk:Step( 1 )
            oWalk:Open( .T. )
         ENDIF
         oWalk:Message( .T. )
      CASE nKey == K_ENTER
         IF oWalk:Open( .T. )
            oWalk:Message( .T. )
         ELSE
            lDone := oWalk:Run( @nId )
         ENDIF
      CASE nKey == K_ESC
         oWalk:Back()
         oWalk:Last():display()
         oWalk:Message( .T. )
      CASE nKey == K_LBUTTONDOWN
         IF ( aHit := oWalk:Hit() ) != NIL .AND. aHit[ 1 ]:getItem( aHit[ 2 ] ):enabled
            oWalk:Choose( aHit[ 3 ], aHit[ 2 ], .F. )
         ENDIF
         lDown := .T.
      CASE nKey == K_LBUTTONUP
         lDown := .F.
         IF ( aHit := oWalk:Hit() ) != NIL
            IF aHit[ 3 ] == oWalk:Depth()
               lDone := oWalk:Run( @nId ) .AND. nId != 0
            ELSEIF ( nFirst := oWalk:Last():getFirst() ) != 0
               oWalk:Last():select( nFirst )
               oWalk:Last():display()
               oWalk:Message( .T. )
            ENDIF
         ENDIF
      CASE oWalk:Last():getAccel( nKey ) != 0
         IF oWalk:Last():getItem( oWalk:Last():getAccel( nKey ) ):enabled
            oWalk:Last():select( oWalk:Last():getAccel( nKey ) )
            oWalk:Last():display()
            IF oWalk:Open( .T. )
               oWalk:Message( .T. )
            ELSE
               lDone := oWalk:Run( @nId )
            ENDIF
         ENDIF
      CASE IsShortcut( oTopBar, nKey, @nId )
         lDone := .T.
      CASE oTopBar:getAccel( nKey ) != 0
         IF oTopBar:getItem( oTopBar:getAccel( nKey ) ):enabled
            oWalk:Collapse()
            oWalk:Choose( 1, oTopBar:getAccel( nKey ), .T. )
            IF ! oTopBar:getItem( oTopBar:current ):isPopUp()
               lDone := oWalk:Run( @nId )
            ENDIF
         ENDIF
      ENDCASE
   ENDDO
   oWalk:Finish()
   SetPos( nRow, nCol )
   SetCursor( nCursor )
RETURN nId

// The menus MenuModal() has open, from the top bar down to the last submenu opened, and the message row.
STATIC CLASS MenuWalk
   EXPORTED:
   METHOD New( oTopBar, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   METHOD Back()
   METHOD Choose( nDepth, nPos, lFirst )
   METHOD Collapse()
   METHOD Depth() INLINE Len( ::aMenus )
   METHOD Finish()
   METHOD Hit()
   METHOD Last() INLINE ATail( ::aMenus )
   METHOD Message( lShow )
   METHOD Open( lFirst )
   METHOD Run( nId )
   METHOD Step( nStep )
   HIDDEN:
   VAR aMenus
   VAR nMsgRow
   VAR nMsgLeft
   VAR nMsgRight
   VAR cMsgColor
   VAR cMsgSaved
ENDCLASS

// The message row is used when its row and both columns are numbers: the screen there kept.
METHOD New( oTopBar, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) CLASS MenuWalk
   ::aMenus := { oTopBar }
   IF ValType( nMsgRow ) == "N" .AND. ValType( nMsgLeft ) == "N" .AND. ValType( nMsgRight ) == "N"
      ::nMsgRow := nMsgRow
      ::nMsgLeft := nMsgLeft
      ::nMsgRight := nMsgRight
      ::cMsgColor := IIf( ValType( cMsgColor ) == "C", cMsgColor, NIL )
      ::cMsgSaved := SaveScreen( nMsgRow, nMsgLeft, nMsgRow, nMsgRight )
   ENDIF
RETURN Self

// The last menu's selected item's submenu opened (with its first item selected when lFirst); whether it had one.
METHOD Open( lFirst ) CLASS MenuWalk
   LOCAL oMenu := ::Last(), oItem := oMenu:getItem( oMenu:current )
   IF oItem == NIL .OR. ! oItem:isPopUp()
      RETURN .F.
   ENDIF
   oItem:data:select( IIf( lFirst, oItem:data:getFirst(), 0 ) )
   oItem:data:open()
   AAdd( ::aMenus, oItem:data )
RETURN .T.

// The last submenu closed; whether there was one.
METHOD Back() CLASS MenuWalk
   IF Len( ::aMenus ) > 1
      ATail( ::aMenus ):close()
      ASize( ::aMenus, Len( ::aMenus ) - 1 )
      RETURN .T.
   ENDIF
RETURN .F.

// Every submenu closed.
METHOD Collapse() CLASS MenuWalk
   IF Len( ::aMenus ) > 1
      ::aMenus[ 2 ]:close()
      ASize( ::aMenus, 1 )
   ENDIF
RETURN NIL

// Item nPos of the menu at nDepth selected and shown, the submenus below it closed and its own opened (its first item
// selected when lFirst), the message shown.
METHOD Choose( nDepth, nPos, lFirst ) CLASS MenuWalk
   LOCAL oMenu := ::aMenus[ nDepth ], oItem := oMenu:getItem( oMenu:current )
   IF Len( ::aMenus ) > nDepth
      ::aMenus[ nDepth + 1 ]:close()
      ASize( ::aMenus, nDepth )
   ELSEIF oItem != NIL .AND. oItem:isPopUp()
      oItem:data:close()
   ENDIF
   oMenu:select( nPos )
   oMenu:display()
   ::Open( lFirst )
   ::Message( .T. )
RETURN NIL

// The last menu's next (nStep 1) or previous (-1) item that can be selected, round, selected and shown.
METHOD Step( nStep ) CLASS MenuWalk
   LOCAL oMenu := ::Last(), nPos := IIf( nStep > 0, oMenu:getNext(), oMenu:getPrev() )
   IF nPos == 0
      nPos := IIf( nStep > 0, oMenu:getFirst(), oMenu:getLast() )
   ENDIF
   oMenu:select( nPos )
   oMenu:display()
   ::Message( .T. )
RETURN NIL

// Where the mouse is among the menus open, the last one first: { oMenu, nItem, nDepth } on an item; NIL elsewhere.
METHOD Hit() CLASS MenuWalk
   LOCAL nHit, i
   FOR i := Len( ::aMenus ) TO 1 STEP -1
      nHit := ::aMenus[ i ]:hitTest( MRow(), MCol() )
      IF nHit < 0
         RETURN NIL
      ELSEIF nHit > 0
         RETURN { ::aMenus[ i ], nHit, i }
      ENDIF
   NEXT
RETURN NIL

// The last menu's selected item chosen: the menus closed (the top bar shown with the item, or its menu, selected), its
// block run (given the item) and nId its id; whether one was (not for none, a disabled one or one with a submenu).
METHOD Run( nId ) CLASS MenuWalk
   LOCAL oMenu := ::Last(), oItem := oMenu:getItem( oMenu:current ), oTopBar := ::aMenus[ 1 ], nCurrent
   IF oItem == NIL .OR. oItem:isPopUp() .OR. ! oItem:enabled
      RETURN .F.
   ENDIF
   ::Message( .F. )
   ::Collapse()
   nCurrent := oTopBar:current
   oTopBar:display()
   Eval( oItem:data, oItem )
   oTopBar:select( nCurrent )
   nId := oItem:id
RETURN .T.

// The last menu's selected item's message centered on the message row (lShow), or the row blanked; the cursor stays.
METHOD Message( lShow ) CLASS MenuWalk
   LOCAL oMenu := ::Last(), oItem := oMenu:getItem( oMenu:current ), nWidth, nRow := Row(), nCol := Col()
   IF ::nMsgRow != NIL
      nWidth := ::nMsgRight - ::nMsgLeft + 1
      DispOutAt( ::nMsgRow, ::nMsgLeft, IIf( lShow .AND. oItem != NIL, PadC( oItem:message, nWidth ), ;
                 Space( nWidth ) ), ::cMsgColor )
      SetPos( nRow, nCol )
   ENDIF
RETURN NIL

// The end: the message row put back, every submenu closed, the top bar shown with no item selected.
METHOD Finish() CLASS MenuWalk
   LOCAL oTopBar := ::aMenus[ 1 ]
   IF ::nMsgRow != NIL
      RestScreen( ::nMsgRow, ::nMsgLeft, ::nMsgRow, ::nMsgRight, ::cMsgSaved )
   ENDIF
   ::Collapse()
   oTopBar:select( 0 )
   oTopBar:display()
RETURN NIL
