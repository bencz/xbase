// A small text-mode user interface and a customer register, laid out from MaxRow() and MaxCol(): no coordinate assumes
// 80x25. When the terminal or the window changes size while the program waits for a key, Inkey() returns K_RESIZE and
// the screen is drawn again for the new size. Below 80x24 a notice is shown until the screen is made larger. The
// program creates CUSTOMERS.DBF and CUSTOMERS.NTX in the current folder.

#include "inkey.ch"

#define C_NORMAL    "W+/B"
#define C_TITLE     "GR+/B"
#define C_GETS      "W+/B,N/W"
#define C_HILITE    "W+/R"
#define C_STATUS    "N/W"
#define C_ALERT     "W+/R"

#define MIN_ROWS    24
#define MIN_COLS    80

#define DBF_FILE    "CUSTOMERS.DBF"
#define NTX_FILE    "CUSTOMERS.NTX"

PROCEDURE Main()
   LOCAL nChoice

   SET DATE BRITISH
   SET CENTURY ON
   SET DELETED ON
   SET TALK OFF
   SET SCOREBOARD OFF
   SET CONFIRM ON
   SET BELL OFF
   SET WRAP ON
   SET EPOCH TO 1950

   SET WINDOW RESIZABLE ON
   SET WINDOW TITLE TO "DOSUI - Customer register"

   SetColor( C_NORMAL )

   IF ! OpenTable()
      Notice( "Could not open or create " + DBF_FILE )
      RETURN
   ENDIF

   DO WHILE .T.
      MainScreen()
      nChoice := MainMenu()
      DO CASE
      CASE nChoice == 1
         CustomerForm( .F. )
      CASE nChoice == 2
         CustomerList()
      CASE nChoice == 3
         FindCustomer()
      CASE nChoice == 4
         EXIT
      ENDCASE
   ENDDO

   CloseTable()
   SetColor( "W/N" )
   CLS
RETURN

// Whether the screen has the smallest size the program draws on.
FUNCTION SizeOk()
RETURN MaxRow() + 1 >= MIN_ROWS .AND. MaxCol() + 1 >= MIN_COLS

// The notice shown instead of the screen while it is too small.
PROCEDURE SizeNotice()
   LOCAL cText := "Terminal " + LTrim( Str( MaxCol() + 1 ) ) + "x" + LTrim( Str( MaxRow() + 1 ) ) + ;
                  " - at least " + LTrim( Str( MIN_COLS ) ) + "x" + LTrim( Str( MIN_ROWS ) )

   SetColor( C_ALERT )
   CLS
   @ Int( MaxRow() / 2 ), Max( 0, Int( ( MaxCol() + 1 - Len( cText ) ) / 2 ) ) SAY cText
   SetColor( C_NORMAL )
RETURN

// Waits for a key. When the screen changes size meanwhile, bRedraw draws it again and the wait goes on; without a
// block, K_RESIZE is returned for the caller to decide.
FUNCTION WaitKey( bRedraw )
   LOCAL nKey

   DO WHILE ( nKey := Inkey( 0 ) ) == K_RESIZE
      IF bRedraw == NIL
         RETURN K_RESIZE
      ENDIF
      Eval( bRedraw )
   ENDDO
RETURN nKey

// The top row and the left column that center a box of nHeight rows or nWidth columns.
FUNCTION CenterRow( nHeight )
RETURN Max( 0, Int( ( MaxRow() + 1 - nHeight ) / 2 ) )

FUNCTION CenterCol( nWidth )
RETURN Max( 0, Int( ( MaxCol() + 1 - nWidth ) / 2 ) )

FUNCTION OpenTable()
   FIELD Code
   LOCAL aStruct := {}
   LOCAL lCreated := .F.

   AAdd( aStruct, { "CODE",  "N",  6, 0 } )
   AAdd( aStruct, { "NAME",  "C", 40, 0 } )
   AAdd( aStruct, { "CITY",  "C", 25, 0 } )
   AAdd( aStruct, { "PHONE", "C", 15, 0 } )
   AAdd( aStruct, { "ACTIVE", "C", 1, 0 } )

   IF ! File( DBF_FILE )
      dbCreate( DBF_FILE, aStruct )
      IF ! File( DBF_FILE )
         RETURN .F.
      ENDIF
      lCreated := .T.
   ENDIF

   IF lCreated .OR. ! File( NTX_FILE )
      USE ( DBF_FILE ) NEW EXCLUSIVE ALIAS CUSTOMERS
      IF NetErr()
         RETURN .F.
      ENDIF
      INDEX ON Code TO ( NTX_FILE )
      USE
   ENDIF

   USE ( DBF_FILE ) NEW SHARED ALIAS CUSTOMERS INDEX ( NTX_FILE )
   IF NetErr()
      RETURN .F.
   ENDIF

   SET ORDER TO 1
   dbGoTop()
RETURN .T.

PROCEDURE CloseTable()
   IF Select( "CUSTOMERS" ) > 0
      CUSTOMERS->( dbCloseArea() )
   ENDIF
RETURN

PROCEDURE MainScreen()
   LOCAL nB := MaxRow()
   LOCAL nR := MaxCol()
   LOCAL cText, cSize

   IF ! SizeOk()
      SizeNotice()
      RETURN
   ENDIF

   SetColor( C_NORMAL )
   CLS

   @ 0, 0 TO nB, nR DOUBLE
   @ 1, 2 SAY "DOSUI - REGISTER"
   cText := "CLIPPER COMPATIBLE"
   @ 1, nR - 1 - Len( cText ) SAY cText

   @ 3, 2 TO nB - 3, nR - 2
   @ 4, 5 SAY "MAIN PANEL"

   @ 6, 5 SAY "This program shows a text interface with windows,"
   @ 7, 5 SAY "menus, fields and DBF/NTX tables, laid out for the"
   @ 8, 5 SAY "terminal's current size."

   @ 10, 8 SAY "[1] Customer register"
   @ 12, 8 SAY "[2] List and maintenance"
   @ 14, 8 SAY "[3] Find by code"
   @ 16, 8 SAY "[4] Quit"

   @ 18, 5 SAY "Use the arrows or the numbers to choose."

   @ nB - 2, 1 TO nB - 2, nR - 1

   SetColor( C_STATUS )
   cSize := "Screen " + LTrim( Str( nR + 1 ) ) + "x" + LTrim( Str( nB + 1 ) ) + " "
   @ nB - 1, 1 SAY PadR( " F1 Help   ENTER Select   ESC Quit", nR - 1 - Len( cSize ) ) + cSize

   SetColor( C_NORMAL )
RETURN

FUNCTION MainMenu()
   LOCAL nChoice := 1
   LOCAL nKey
   LOCAL aItems := { "Customer register", "List and maintenance", "Find by code", "Quit" }

   DO WHILE .T.
      DrawMenu( aItems, nChoice )
      nKey := WaitKey( {|| MainScreen(), DrawMenu( aItems, nChoice ) } )

      DO CASE
      CASE nKey == K_UP
         nChoice--
         IF nChoice < 1
            nChoice := Len( aItems )
         ENDIF
      CASE nKey == K_DOWN
         nChoice++
         IF nChoice > Len( aItems )
            nChoice := 1
         ENDIF
      CASE nKey == K_ENTER
         RETURN nChoice
      CASE nKey >= Asc( "1" ) .AND. nKey <= Asc( "4" )
         RETURN nKey - Asc( "0" )
      CASE nKey == K_ESC
         RETURN 4
      CASE nKey == K_F1
         Help()
         MainScreen()
      ENDCASE
   ENDDO
RETURN 4

// The menu, anchored at the right of the panel whatever its width.
PROCEDURE DrawMenu( aItems, nCurrent )
   LOCAL n
   LOCAL nWidth := 29
   LOCAL nLeft := MaxCol() - 2 - nWidth
   LOCAL nRight := nLeft + nWidth - 1
   LOCAL nTop := 9
   LOCAL nBottom := nTop + Len( aItems ) + 1
   LOCAL nText := nWidth - 4

   IF ! SizeOk()
      RETURN
   ENDIF

   SetColor( C_NORMAL )
   @ nTop, nLeft TO nBottom, nRight DOUBLE

   FOR n := 1 TO Len( aItems )
      SetColor( IIf( n == nCurrent, C_HILITE, C_NORMAL ) )
      @ nTop + n, nLeft + 1 SAY " " + PadR( aItems[ n ], nText ) + " "
   NEXT

   SetColor( C_NORMAL )
RETURN

// The form: a box of 22 rows by 76 columns in the middle of the screen.
PROCEDURE CustomerForm( lEdit )
   LOCAL nCode := 0
   LOCAL cName := Space( 40 )
   LOCAL cCity := Space( 25 )
   LOCAL cPhone := Space( 15 )
   LOCAL cActive := "Y"
   LOCAL lNew := .T.
   LOCAL nRecord := RecNo()
   LOCAL nT := CenterRow( 22 )
   LOCAL nL := CenterCol( 76 )
   LOCAL GetList := {}

   IF lEdit
      IF Eof() .OR. LastRec() == 0
         Notice( "No record is selected." )
         RETURN
      ENDIF
      nCode := CUSTOMERS->CODE
      cName := CUSTOMERS->NAME
      cCity := CUSTOMERS->CITY
      cPhone := CUSTOMERS->PHONE
      cActive := CUSTOMERS->ACTIVE
      lNew := .F.
   ELSE
      nCode := NextCode()
   ENDIF

   SetColor( C_NORMAL )
   CLS
   DrawWindow( nT, nL, nT + 21, nL + 75, "CUSTOMER REGISTER" )

   SetColor( C_TITLE )
   @ nT + 2, nL + 5 SAY IIf( lNew, "NEW CUSTOMER", "CHANGE CUSTOMER" )

   SetColor( C_NORMAL )
   @ nT + 5, nL + 5 SAY "Code:"
   @ nT + 7, nL + 5 SAY "Name:"
   @ nT + 9, nL + 5 SAY "City:"
   @ nT + 11, nL + 5 SAY "Phone:"
   @ nT + 13, nL + 5 SAY "Active (Y/N):"

   @ nT + 16, nL + 5 SAY "[ F2 / PgDn ] Save"
   @ nT + 16, nL + 31 SAY "[ ESC ] Cancel"
   @ nT + 18, nL + 5 SAY "ENTER goes to the next field."

   SetColor( C_GETS )
   @ nT + 5, nL + 20 GET nCode PICTURE "999999" WHEN lNew
   @ nT + 7, nL + 20 GET cName PICTURE "@!"
   @ nT + 9, nL + 20 GET cCity PICTURE "@!"
   @ nT + 11, nL + 20 GET cPhone
   @ nT + 13, nL + 20 GET cActive PICTURE "!" VALID cActive $ "YN"

   SET KEY K_F2 TO SaveOnF2
   READ
   SET KEY K_F2 TO

   SetColor( C_NORMAL )

   IF LastKey() == K_ESC
      RETURN
   ENDIF

   IF Empty( cName )
      Notice( "Type the customer's name." )
      RETURN
   ENDIF

   IF lNew
      IF dbSeek( nCode )
         Notice( "A customer with this code exists." )
         RETURN
      ENDIF
      dbAppend()
      IF NetErr()
         Notice( "The record could not be added." )
         RETURN
      ENDIF
   ELSE
      dbGoto( nRecord )
      IF ! RLock()
         Notice( "Another user is changing the record." )
         RETURN
      ENDIF
   ENDIF

   CUSTOMERS->CODE := nCode
   CUSTOMERS->NAME := cName
   CUSTOMERS->CITY := cCity
   CUSTOMERS->PHONE := cPhone
   CUSTOMERS->ACTIVE := cActive
   dbCommit()
   dbUnlock()

   Notice( "The record was saved." )
RETURN

// F2 in the form: the form ends as Ctrl+W ends it, its values kept.
PROCEDURE SaveOnF2( cProc, nLine, cVar )
   KEYBOARD Chr( K_CTRL_W )
RETURN

FUNCTION NextCode()
   LOCAL nCode := 1
   LOCAL nRecord := RecNo()

   dbGoBottom()
   IF ! Eof()
      nCode := CUSTOMERS->CODE + 1
   ENDIF
   dbGoto( nRecord )
RETURN nCode

// The rows of data the list shows: the list takes the whole screen.
FUNCTION ListRows()
RETURN Max( 1, MaxRow() - 8 )

PROCEDURE CustomerList()
   LOCAL nKey
   LOCAL lDone := .F.
   LOCAL nTop

   dbGoTop()
   nTop := RecNo()

   DO WHILE ! lDone
      nTop := DrawList( nTop )
      nKey := WaitKey( {|| nTop := DrawList( nTop ) } )

      DO CASE
      CASE nKey == K_ESC
         lDone := .T.
      CASE nKey == K_DOWN
         dbSkip( 1 )
         IF Eof()
            dbGoBottom()
         ENDIF
      CASE nKey == K_UP
         dbSkip( -1 )
      CASE nKey == K_PGDN
         dbSkip( ListRows() )
         IF Eof()
            dbGoBottom()
         ENDIF
      CASE nKey == K_PGUP
         dbSkip( -ListRows() )
         nTop := RecNo()
      CASE nKey == K_HOME
         dbGoTop()
         nTop := RecNo()
      CASE nKey == K_END
         dbGoBottom()
      CASE nKey == K_F2
         CustomerForm( .F. )
      CASE nKey == K_ENTER .OR. nKey == K_F4
         CustomerForm( .T. )
      CASE nKey == K_DEL
         DeleteCustomer()
      ENDCASE
   ENDDO
RETURN

// The list, its rows and the widths of its columns from the screen's size; returns the record at its top.
FUNCTION DrawList( nTop )
   LOCAL nCurrent := RecNo()
   LOCAL lShown := .F.
   LOCAL nB := MaxRow()
   LOCAL nR := MaxCol()
   LOCAL nRows := ListRows()
   LOCAL nLineWidth := nR - 5
   LOCAL nName, nCity, nColName, nColCity, nColActive
   LOCAL nLine, n, cLine

   IF ! SizeOk()
      SizeNotice()
      RETURN nTop
   ENDIF

   // a line: " " + code (6) + "    " + name + "   " + city + "   " + active (1)
   nName := Min( 40, nLineWidth - 11 - 3 - 14 - 3 - 1 )
   nCity := Min( 25, nLineWidth - 11 - nName - 3 - 3 - 1 )
   nColName := 3 + 11
   nColCity := nColName + nName + 3
   nColActive := nColCity + nCity + 3

   SetColor( C_NORMAL )
   CLS
   DrawWindow( 1, 1, nB - 1, nR - 1, "CUSTOMERS - LIST AND MAINTENANCE" )

   SetColor( C_TITLE )
   @ 3, 4 SAY "CODE"
   @ 3, nColName SAY "NAME"
   @ 3, nColCity SAY "CITY"
   @ 3, nColActive - 2 SAY "ACTIVE"

   SetColor( C_NORMAL )
   @ 4, 3 TO 4, nR - 3

   SetColor( C_STATUS )
   @ nB - 3, 2 SAY PadR( " F2 New  ENTER/F4 Change  DEL Delete  ESC Back", nR - 3 )
   @ nB - 2, 2 SAY PadR( " Arrows, PgUp/PgDn, HOME/END to move.", nR - 3 )
   SetColor( C_NORMAL )

   IF Eof()
      @ Int( nB / 2 ), CenterCol( 38 ) SAY "No customers yet. Press F2 to add one."
      RETURN nTop
   ENDIF

   dbGoto( nTop )
   IF Eof() .OR. Deleted()
      dbSkip( 1 )
      IF Eof()
         dbGoTop()
      ENDIF
      nTop := RecNo()
   ENDIF

   dbGoto( nTop )
   n := 0
   DO WHILE ! Eof() .AND. n < nRows
      n++
      IF RecNo() == nCurrent
         lShown := .T.
         EXIT
      ENDIF
      dbSkip( 1 )
   ENDDO

   IF ! lShown
      dbGoto( nCurrent )
      dbSkip( 1 )
      IF RecNo() == nTop
         nTop := nCurrent
      ELSE
         dbGoto( nCurrent )
         dbSkip( -( nRows - 1 ) )
         nTop := RecNo()
      ENDIF
   ENDIF

   dbGoto( nTop )
   nLine := 0
   DO WHILE ! Eof() .AND. nLine < nRows
      nLine++
      SetColor( IIf( RecNo() == nCurrent, C_HILITE, C_NORMAL ) )
      cLine := " " + Str( CUSTOMERS->CODE, 6 ) + "    " + ;
               PadR( CUSTOMERS->NAME, nName ) + "   " + ;
               PadR( CUSTOMERS->CITY, nCity ) + "   " + ;
               CUSTOMERS->ACTIVE
      @ 4 + nLine, 3 SAY PadR( cLine, nLineWidth )
      dbSkip( 1 )
   ENDDO

   SetColor( C_NORMAL )
   dbGoto( nCurrent )
RETURN nTop

PROCEDURE FindCustomer()
   LOCAL nCode := 0
   LOCAL nT := CenterRow( 13 )
   LOCAL nL := CenterCol( 60 )
   LOCAL GetList := {}

   SetColor( C_NORMAL )
   CLS
   DrawWindow( nT, nL, nT + 12, nL + 59, "FIND A CUSTOMER" )

   @ nT + 4, nL + 5 SAY "Type the code:"
   @ nT + 9, nL + 5 SAY "ENTER finds / ESC goes back"

   SetColor( C_GETS )
   @ nT + 4, nL + 24 GET nCode PICTURE "999999"
   READ
   SetColor( C_NORMAL )

   IF LastKey() == K_ESC
      RETURN
   ENDIF

   IF dbSeek( nCode )
      ShowCustomer()
   ELSE
      Notice( "No customer has that code." )
   ENDIF
RETURN

PROCEDURE ShowCustomer()
   LOCAL nT, nL

   DO WHILE .T.
      nT := CenterRow( 18 )
      nL := CenterCol( 65 )

      SetColor( C_NORMAL )
      CLS
      DrawWindow( nT, nL, nT + 17, nL + 64, "CUSTOMER" )

      SetColor( C_TITLE )
      @ nT + 2, nL + 4 SAY "RECORD FOUND"

      SetColor( C_NORMAL )
      @ nT + 5, nL + 4 SAY "Code:     " + Str( CUSTOMERS->CODE, 6 )
      @ nT + 7, nL + 4 SAY "Name:     " + CUSTOMERS->NAME
      @ nT + 9, nL + 4 SAY "City:     " + CUSTOMERS->CITY
      @ nT + 11, nL + 4 SAY "Phone:    " + CUSTOMERS->PHONE
      @ nT + 13, nL + 4 SAY "Active:   " + CUSTOMERS->ACTIVE

      @ nT + 15, nL + 4 SAY "Press any key."

      // drawn again when the screen changes size; any key leaves
      IF WaitKey() != K_RESIZE
         EXIT
      ENDIF
   ENDDO
RETURN

PROCEDURE DeleteCustomer()
   IF Eof()
      Notice( "No record is selected." )
      RETURN
   ENDIF

   IF Confirm( "Delete the customer " + AllTrim( Left( CUSTOMERS->NAME, 30 ) ) + "?" )
      IF RLock()
         dbDelete()
         dbCommit()
         dbUnlock()
         dbSkip( 1 )
         IF Eof()
            dbGoBottom()
         ENDIF
         Notice( "The record is marked as deleted." )
      ELSE
         Notice( "Another user is changing the record." )
      ENDIF
   ENDIF
RETURN

FUNCTION Confirm( cMessage )
   LOCAL nKey
   LOCAL lYes := .F.
   LOCAL nT := Max( 0, MaxRow() - 7 )
   LOCAL nL := CenterCol( 70 )
   LOCAL cScreen := SaveScreen( nT, nL, nT + 3, nL + 69 )
   LOCAL cColor := SetColor( C_ALERT )

   @ nT, nL CLEAR TO nT + 3, nL + 69
   @ nT, nL TO nT + 3, nL + 69 DOUBLE
   @ nT + 1, nL + 2 SAY PadR( cMessage, 66 )
   @ nT + 2, nL + 2 SAY "[Y] Yes     [N] No"

   DO WHILE .T.
      nKey := Inkey( 0 )
      IF nKey == Asc( "Y" ) .OR. nKey == Asc( "y" )
         lYes := .T.
         EXIT
      ELSEIF nKey == Asc( "N" ) .OR. nKey == Asc( "n" ) .OR. nKey == K_ESC
         EXIT
      ENDIF
   ENDDO

   RestScreen( nT, nL, nT + 3, nL + 69, cScreen )
   SetColor( cColor )
RETURN lYes

// A box with a message in the middle of the screen, until a key is pressed.
PROCEDURE Notice( cMessage )
   LOCAL nT := CenterRow( 5 )
   LOCAL nL := CenterCol( 64 )
   LOCAL cScreen := SaveScreen( nT, nL, nT + 4, nL + 63 )
   LOCAL cColor := SetColor( C_ALERT )
   LOCAL cPress := "Press any key..."

   cMessage := Left( cMessage, 62 )

   @ nT, nL CLEAR TO nT + 4, nL + 63
   @ nT, nL TO nT + 4, nL + 63 DOUBLE
   @ nT + 2, nL + Int( ( 64 - Len( cMessage ) ) / 2 ) SAY cMessage
   @ nT + 3, nL + Int( ( 64 - Len( cPress ) ) / 2 ) SAY cPress
   Inkey( 0 )

   RestScreen( nT, nL, nT + 4, nL + 63, cScreen )
   SetColor( cColor )
RETURN

PROCEDURE DrawWindow( nTop, nLeft, nBottom, nRight, cTitle )
   LOCAL nCol

   cTitle := " " + cTitle + " "

   SetColor( C_NORMAL )
   @ nTop, nLeft TO nBottom, nRight DOUBLE

   nCol := nLeft + Int( ( nRight - nLeft - Len( cTitle ) ) / 2 )

   SetColor( C_TITLE )
   @ nTop, nCol SAY cTitle

   SetColor( C_NORMAL )
RETURN

PROCEDURE Help()
   LOCAL nT, nL

   DO WHILE .T.
      nT := CenterRow( 18 )
      nL := CenterCol( 71 )

      SetColor( C_NORMAL )
      CLS
      DrawWindow( nT, nL, nT + 17, nL + 70, "HELP" )

      @ nT + 2, nL + 4 SAY "KEYS"
      @ nT + 4, nL + 4 SAY "ENTER      - Select / confirm / next field"
      @ nT + 5, nL + 4 SAY "ESC        - Cancel / go back"
      @ nT + 6, nL + 4 SAY "F2         - New customer (or save, in the form)"
      @ nT + 7, nL + 4 SAY "F4         - Change the customer"
      @ nT + 8, nL + 4 SAY "DEL        - Delete the customer"
      @ nT + 9, nL + 4 SAY "HOME / END - First / last record"
      @ nT + 10, nL + 4 SAY "PgUp/PgDn  - Page up / page down"
      @ nT + 11, nL + 4 SAY "Arrows     - Move in the list and the menu"
      @ nT + 12, nL + 4 SAY "The screen follows the terminal's size."

      @ nT + 15, nL + 4 SAY "Press any key."

      IF WaitKey() != K_RESIZE
         EXIT
      ENDIF
   ENDDO
RETURN
