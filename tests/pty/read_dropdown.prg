// A READ of a drop-down list box, a radio group with a WHEN and a check box with a VALID, as Clipper's (checked
// against CA-Clipper 5.3, screen by screen, the keys typed one at a time): Space opening the list, Down, a first
// letter, Enter closing it and moving on, a button's accelerator and Up in the group, the VALID keeping the GET until
// it passes, Shift+Tab, clicks on the list's top row and its button, on an item of the list opened, PgDn; the values.
#include "inkey.ch"
#include "button.ch"
MEMVAR GetList
PROCEDURE Main()
   LOCAL cDrop := "Two", nColor := 1, lM := .F., nValid := 0, cName := "abc"
   SET EVENTMASK TO INKEY_ALL
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   @ 2, 10, 7, 25 GET cDrop LISTBOX { "One", "Two", "Three", "Four", "Five" } CAPTION "&Drop" DROPDOWN ;
      MESSAGE "Drop it"
   @ 9, 10, 13, 30 GET nColor RADIOGROUP { RadioButto( 10, 12, "&Red" ), RadioButto( 11, 12, "&Green" ), ;
      RadioButto( 12, 12, "&Blue" ) } CAPTION "&Color" WHEN cDrop != "One"
   @ 15, 10 GET lM CHECKBOX CAPTION "&Married" VALID ( ++nValid, lM )
   @ 17, 10 GET cName
   READ MSG AT 23, 0, 79
   @ 19, 0 SAY "drop=" + cDrop + " color=" + Str( nColor, 2 ) + " m=" + IIf( lM, "T", "F" ) + " valid=" + ;
      Str( nValid, 2 ) + " upd=" + IIf( Updated(), "T", "F" )
   Inkey( 0 )
RETURN
