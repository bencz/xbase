// AChoice() (docs/terminal.md#achoice): a menu of an array's strings in a window of the screen, one of which is
// chosen, as Clipper's, checked against CA-Clipper 5.3.
#include "achoice.ch"
#include "color.ch"
#include "inkey.ch"
#include "setcurs.ch"

// A menu's state: its items, what tells which can be chosen, how many items there are, the first and the last that
// can be chosen, the current one, the item on the window's first row, the window (its first row, left column, rows
// and width), and the user function's block (NIL: none).
#define M_ITEMS  1
#define M_SELECT 2
#define M_COUNT  3
#define M_FIRST  4
#define M_LAST   5
#define M_CUR    6
#define M_AT     7
#define M_TOP    8
#define M_LEFT   9
#define M_ROWS   10
#define M_WIDTH  11
#define M_UDF    12
#define M_SIZE   12

// AChoice( nTop, nLeft, nBottom, nRight, acItems, [alSelectable | lSelectable], [cUserFunction], [nInitial],
// [nWindowRow] ): the items (acItems' strings up to the first that is empty or no string) in the window, one a row,
// cut or blanked to its width: those that can be chosen in the standard color, the current one in the enhanced color,
// the others in the unselected color; xSelectable tells which can be chosen (an element .F., or a string whose macro
// gives .F., cannot; a logical, all or none). The keys move among those that can be chosen; Enter gives the current
// one's position, Esc 0. With a user function (a function's name), the keys AChoice() does not move with go to it,
// and it is called when no key waits after a move; it gives back what to do (achoice.ch). A wait state: SET KEY blocks
// run. 0 when no item can be chosen.
FUNCTION AChoice( nTop, nLeft, nBottom, nRight, acItems, xSelect, cUserFunction, nInitial, nWindowRow )
   LOCAL m := Array( M_SIZE ), nCursor, nChoice, nRequest, nKey, cText, lIdle := .F.

   nTop := Int( IIf( ValType( nTop ) == "N", nTop, 0 ) )
   nLeft := Int( IIf( ValType( nLeft ) == "N", nLeft, 0 ) )
   nBottom := Int( IIf( ValType( nBottom ) == "N", nBottom, 0 ) )
   nRight := Int( IIf( ValType( nRight ) == "N", nRight, 0 ) )
   m[ M_ITEMS ] := IIf( ValType( acItems ) == "A", acItems, {} )
   m[ M_SELECT ] := xSelect
   m[ M_COUNT ] := Counted( m[ M_ITEMS ] )
   m[ M_TOP ] := nTop
   m[ M_LEFT ] := nLeft
   m[ M_ROWS ] := Max( 1, nBottom - nTop + 1 )
   m[ M_WIDTH ] := Max( 0, nRight - nLeft + 1 )
   m[ M_UDF ] := __UserFunction( cUserFunction, 3 )
   IF m[ M_COUNT ] == 0
      DispOutAt( nTop, nLeft, Space( m[ M_WIDTH ] ), __ColorPair( CLR_STANDARD ) )
      RETURN 0
   ENDIF
   nCursor := SetCursor( SC_NONE )
   m[ M_FIRST ] := Following( m, 1, 1 )
   m[ M_LAST ] := Following( m, m[ M_COUNT ], -1 )
   IF m[ M_FIRST ] == 0
      m[ M_CUR ] := 1
      m[ M_AT ] := 1
      ShowAll( m, .F. )
      NoItem( m )
      SetCursor( nCursor )
      RETURN 0
   ENDIF
   Start( m, IIf( ValType( nInitial ) == "N", Int( nInitial ), 1 ), ;
          IIf( ValType( nWindowRow ) == "N", Int( nWindowRow ), 0 ) )
   ShowAll( m, .T. )

   DO WHILE nChoice == NIL
      IF lIdle .AND. NextKey() == 0
         lIdle := .F.
         nChoice := Requested( m, UserCall( m, AC_IDLE ), "" )
         LOOP
      ENDIF
      nKey := __WaitStateKey( 1 )
      cText := __KeyText( nKey )
      IF m[ M_UDF ] == NIL
         nChoice := Key( m, nKey, cText )
      ELSE
         nRequest := Moved( m, nKey )
         IF nRequest == NIL
            nRequest := UserCall( m, AC_EXCEPT )
            lIdle := ( nRequest == AC_GOTO )
            nChoice := Requested( m, nRequest, cText )
         ELSEIF nRequest == AC_IDLE
            lIdle := .T.
         ELSE
            nChoice := Requested( m, UserCall( m, nRequest ), "" )
         ENDIF
      ENDIF
   ENDDO
   IF m[ M_UDF ] == NIL
      ShowItem( m, m[ M_CUR ], .F. )
   ENDIF
   SetCursor( nCursor )
RETURN nChoice

// The items a menu shows: those before the first that is empty or no string.
STATIC FUNCTION Counted( acItems )
   LOCAL i
   FOR i := 1 TO Len( acItems )
      IF ValType( acItems[ i ] ) != "C" .OR. acItems[ i ] == ""
         RETURN i - 1
      ENDIF
   NEXT
RETURN Len( acItems )

// Whether item i can be chosen: an element of the array (one past its end can; a string is a macro, which gives
// .F. or another value), or the logical given for all.
STATIC FUNCTION Selectable( m, i )
   LOCAL xSelect := m[ M_SELECT ]
   IF ValType( xSelect ) == "L"
      RETURN xSelect
   ENDIF
   IF ValType( xSelect ) != "A" .OR. i > Len( xSelect )
      RETURN .T.
   ENDIF
   xSelect := xSelect[ i ]
   IF ValType( xSelect ) $ "CM" .AND. !Empty( xSelect )
      xSelect := &( xSelect )
   ENDIF
RETURN !( ValType( xSelect ) == "L" .AND. !xSelect )

// The first item from i on (nStep 1) or back (nStep -1) that can be chosen; 0 when there is none.
STATIC FUNCTION Following( m, i, nStep )
   DO WHILE i >= 1 .AND. i <= m[ M_COUNT ]
      IF Selectable( m, i )
         RETURN i
      ENDIF
      i += nStep
   ENDDO
RETURN 0

// The highest first row of the window: the one that shows the last item on its last row.
STATIC FUNCTION LastAt( m )
RETURN Max( 1, m[ M_COUNT ] - m[ M_ROWS ] + 1 )

// The current item and the window's first row at the start: nInitial when it can be chosen, on the window's row
// nWindowRow (the first when it is not one of them), as near it as no blank row is left at the bottom; past the last
// item that can be chosen, that one, as near the window's first row as that allows; else the first that can be chosen,
// as near the bottom row as the first item on the first row allows.
STATIC PROCEDURE Start( m, nInitial, nWindowRow )
   IF nInitial > m[ M_LAST ]
      m[ M_CUR ] := m[ M_LAST ]
      m[ M_AT ] := Min( LastAt( m ), m[ M_CUR ] )
   ELSEIF nInitial < 1 .OR. !Selectable( m, nInitial )
      m[ M_CUR ] := m[ M_FIRST ]
      m[ M_AT ] := Max( 1, m[ M_CUR ] - m[ M_ROWS ] + 1 )
   ELSE
      m[ M_CUR ] := nInitial
      IF nWindowRow < 0 .OR. nWindowRow >= m[ M_ROWS ]
         nWindowRow := 0
      ENDIF
      m[ M_AT ] := Max( 1, Min( LastAt( m ), nInitial - nWindowRow ) )
   ENDIF
RETURN

// The keys of a menu without a user function: the moves, Enter (the current item), Esc, Left and Right (0), a key that
// types the first character of an item that can be chosen (the next such one, round). The choice; NIL to go on.
STATIC FUNCTION Key( m, nKey, cText )
   DO CASE
   CASE nKey == K_ENTER
      RETURN m[ M_CUR ]
   CASE nKey == K_ESC .OR. nKey == K_LEFT .OR. nKey == K_RIGHT
      RETURN 0
   CASE nKey == K_HOME
      MoveTo( m, m[ M_FIRST ] )
   CASE nKey == K_END
      MoveTo( m, m[ M_LAST ] )
   OTHERWISE
      IF Moved( m, nKey ) == NIL .AND. !( cText == "" )
         Lettered( m, cText )
      ENDIF
   ENDCASE
RETURN NIL

// The moves of every menu: Up, Down, PgUp, PgDn, Ctrl+Home and Ctrl+End (in the window), Ctrl+PgUp and Ctrl+PgDn (to
// the first and the last item that can be chosen). AC_IDLE after a move, AC_HITTOP or AC_HITBOTTOM when it went past
// the first or the last item that can be chosen; NIL for another key.
STATIC FUNCTION Moved( m, nKey )
   LOCAL i
   DO CASE
   CASE nKey == K_UP .OR. nKey == K_DOWN
      i := IIf( nKey == K_UP, -1, 1 )
      i := Following( m, m[ M_CUR ] + i, i )
      IF i == 0
         AtEnd( m )
         RETURN IIf( nKey == K_UP, AC_HITTOP, AC_HITBOTTOM )
      ENDIF
      MoveTo( m, i )
   CASE nKey == K_PGUP .OR. nKey == K_PGDN
      IF !Paged( m, IIf( nKey == K_PGUP, -1, 1 ) )
         RETURN IIf( nKey == K_PGUP, AC_HITTOP, AC_HITBOTTOM )
      ENDIF
   CASE nKey == K_CTRL_HOME
      i := Following( m, m[ M_AT ], 1 )
      MoveTo( m, IIf( i == 0, m[ M_CUR ], i ) )
   CASE nKey == K_CTRL_END
      i := Following( m, Min( m[ M_AT ] + m[ M_ROWS ] - 1, m[ M_COUNT ] ), -1 )
      MoveTo( m, IIf( i == 0, m[ M_CUR ], i ) )
   CASE nKey == K_CTRL_PGUP
      MoveTo( m, m[ M_FIRST ] )
   CASE nKey == K_CTRL_PGDN
      MoveTo( m, m[ M_LAST ] )
   OTHERWISE
      RETURN NIL
   ENDCASE
RETURN AC_IDLE

// A move past the last (first) item that can be chosen: the window shows the items after (before) it, as many as
// there are, the current item then on its first (last) row; when it was there already and the item is also the first
// (last) that can be chosen, the other way.
STATIC PROCEDURE AtEnd( m )
   LOCAL nRow := m[ M_CUR ] - m[ M_AT ]
   IF m[ M_CUR ] == m[ M_LAST ] .AND. nRow != 0
      Place( m, m[ M_CUR ], Min( LastAt( m ), m[ M_CUR ] ) )
   ELSEIF m[ M_CUR ] == m[ M_FIRST ] .AND. nRow != m[ M_ROWS ] - 1
      Place( m, m[ M_CUR ], Max( 1, m[ M_CUR ] - m[ M_ROWS ] + 1 ) )
   ENDIF
RETURN

// PgDn (nStep 1) and PgUp (-1): the window moves a page (its rows less one) as far as the items allow, the current
// item with it. An item that cannot be chosen gives the next one that can in the same direction, the window moving
// with it, else the one before, the window as it is; when the window cannot move, the item on its last (first) row
// that can be chosen. .F. when nothing moved.
STATIC FUNCTION Paged( m, nStep )
   LOCAL nAt := Max( 1, Min( LastAt( m ), m[ M_AT ] + nStep * ( m[ M_ROWS ] - 1 ) ) ), nRow := m[ M_CUR ] - m[ M_AT ]
   LOCAL i, k
   IF nAt == m[ M_AT ]
      i := IIf( nStep > 0, Min( m[ M_AT ] + m[ M_ROWS ] - 1, m[ M_COUNT ] ), m[ M_AT ] )
      k := Following( m, i, -nStep )
      IF k == 0
         k := Following( m, i, nStep )
      ENDIF
      IF k == m[ M_CUR ]
         RETURN .F.
      ENDIF
      MoveTo( m, k )
      RETURN .T.
   ENDIF
   i := m[ M_CUR ] + nAt - m[ M_AT ]
   k := Following( m, i, nStep )
   IF k != 0
      Place( m, k, Max( 1, Min( LastAt( m ), k - nRow ) ) )
   ELSE
      k := Following( m, i, -nStep )
      Place( m, k, Showing( m, k, nAt ) )
   ENDIF
RETURN .T.

// The next item after the current one, round, that can be chosen and whose first character is cText, in any case.
STATIC PROCEDURE Lettered( m, cText )
   LOCAL i := m[ M_CUR ], k
   cText := Upper( cText )
   FOR k := 1 TO m[ M_COUNT ]
      i := IIf( i == m[ M_COUNT ], 1, i + 1 )
      IF Upper( CharLeft( m[ M_ITEMS ][ i ], 1 ) ) == cText .AND. Selectable( m, i )
         MoveTo( m, i )
         EXIT
      ENDIF
   NEXT
RETURN

// The user function called in nMode with the current item and its row in the window, the item shown not highlighted
// and the cursor at its row's start meanwhile; what it gives back (a number; anything else is AC_ABORT).
STATIC FUNCTION UserCall( m, nMode )
   LOCAL xRequest
   ShowItem( m, m[ M_CUR ], .F. )
   SetPos( m[ M_TOP ] + m[ M_CUR ] - m[ M_AT ], m[ M_LEFT ] )
   xRequest := Eval( m[ M_UDF ], nMode, m[ M_CUR ], m[ M_CUR ] - m[ M_AT ] )
RETURN IIf( ValType( xRequest ) == "N", Int( xRequest ), AC_ABORT )

// The user function told that no item can be chosen, with the current item and its row in the window, the cursor
// where the items shown left it.
STATIC PROCEDURE NoItem( m )
   IF m[ M_UDF ] != NIL
      Eval( m[ M_UDF ], AC_NOITEM, m[ M_CUR ], m[ M_CUR ] - m[ M_AT ] )
   ENDIF
RETURN

// What the user function asked: AC_ABORT (0), AC_SELECT (the current item), AC_GOTO (the next item cText starts),
// AC_REDRAW (the items counted again from the array, which the function may have changed, and the window shown again;
// when none can be chosen then, the function told so and 0), another number goes on, the current item highlighted
// again. The choice; NIL to go on.
STATIC FUNCTION Requested( m, nRequest, cText )
   LOCAL lAny
   DO CASE
   CASE nRequest == AC_ABORT
      RETURN 0
   CASE nRequest == AC_SELECT
      RETURN m[ M_CUR ]
   CASE nRequest == AC_GOTO .AND. !( cText == "" )
      Lettered( m, cText )
   CASE nRequest == AC_REDRAW
      lAny := Recounted( m )
      Scroll( m[ M_TOP ], m[ M_LEFT ], m[ M_TOP ] + m[ M_ROWS ] - 1, m[ M_LEFT ] + m[ M_WIDTH ] - 1 )
      ShowAll( m, .F. )
      IF !lAny
         NoItem( m )
         RETURN 0
      ENDIF
   ENDCASE
   ShowItem( m, m[ M_CUR ], .T. )
RETURN NIL

// The items counted again, the current one and the window's first row brought within them (the current one, when it
// cannot be chosen now, the next one that can, else the one before), the window moving as little as it shows the
// current one; .F. when none can be chosen (the current one and the window then only brought within the items).
STATIC FUNCTION Recounted( m )
   LOCAL i
   m[ M_COUNT ] := Counted( m[ M_ITEMS ] )
   m[ M_FIRST ] := Following( m, 1, 1 )
   m[ M_LAST ] := Following( m, m[ M_COUNT ], -1 )
   i := Max( 1, Min( m[ M_CUR ], m[ M_COUNT ] ) )
   IF m[ M_FIRST ] != 0 .AND. !Selectable( m, i )
      i := Following( m, i, IIf( i > m[ M_LAST ], -1, 1 ) )
   ENDIF
   m[ M_CUR ] := i
   m[ M_AT ] := Showing( m, i, Max( 1, Min( m[ M_AT ], LastAt( m ) ) ) )
RETURN m[ M_FIRST ] != 0

// The current item becomes i, the window moving as little as it shows it.
STATIC PROCEDURE MoveTo( m, i )
   Place( m, i, Showing( m, i, m[ M_AT ] ) )
RETURN

// The item on the window's first row nearest nAt that shows item i.
STATIC FUNCTION Showing( m, i, nAt )
RETURN IIf( i < nAt, i, IIf( i > nAt + m[ M_ROWS ] - 1, i - m[ M_ROWS ] + 1, nAt ) )

// Item i the current one, item nAt on the window's first row: the window shown again when it moved, else the
// highlight moved.
STATIC PROCEDURE Place( m, i, nAt )
   IF nAt != m[ M_AT ]
      m[ M_CUR ] := i
      m[ M_AT ] := nAt
      ShowAll( m, .T. )
   ELSEIF i != m[ M_CUR ]
      ShowItem( m, m[ M_CUR ], .F. )
      m[ M_CUR ] := i
      ShowItem( m, i, .T. )
   ENDIF
RETURN

// The window's rows that show items (the rows past the last item keep what they show); with lCurrent, the current
// item highlighted, shown last (the cursor after it).
STATIC PROCEDURE ShowAll( m, lCurrent )
   LOCAL i
   DispBegin()
   FOR i := m[ M_AT ] TO Min( m[ M_AT ] + m[ M_ROWS ] - 1, m[ M_COUNT ] )
      IF !( lCurrent .AND. i == m[ M_CUR ] )
         ShowItem( m, i, .F. )
      ENDIF
   NEXT
   IF lCurrent
      ShowItem( m, m[ M_CUR ], .T. )
   ENDIF
   DispEnd()
RETURN

// Item i on its row, in the enhanced color when lCurrent (the cursor then at the row's start), else in the standard or
// the unselected color.
STATIC PROCEDURE ShowItem( m, i, lCurrent )
   DispOutAt( m[ M_TOP ] + i - m[ M_AT ], m[ M_LEFT ], __ScreenPad( m[ M_ITEMS ][ i ], m[ M_WIDTH ] ), ;
              __ColorPair( IIf( lCurrent, CLR_ENHANCED, IIf( Selectable( m, i ), CLR_STANDARD, CLR_UNSELECTED ) ) ) )
   IF lCurrent
      SetPos( m[ M_TOP ] + i - m[ M_AT ], m[ M_LEFT ] )
   ENDIF
RETURN
