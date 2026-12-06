/* browsys.ch - the elements of the arrays Clipper 5.3's functions over a browse take (TBCreate(), TBAddCol(), ...):
 * a column's description and a browse's information (docs/terminal.md#tbrowse). */
#ifndef _BROWSYS_CH
#define _BROWSYS_CH

#define TBC_OWNERCOL    1  /* the field's name (a table), or anything (an array) */
#define TBC_COLORBLOCK  2
#define TBC_COLSEP      3
#define TBC_DEFCOLOR    4
#define TBC_FOOTING     5
#define TBC_FOOTSEP     6
#define TBC_HEADING     7
#define TBC_HEADSEP     8
#define TBC_WIDTH       9
#define TBC_PICTURE     10
#define TBC_PREBLOCK    11
#define TBC_POSTBLOCK   12
#define TBC_CANWRITE    13 /* whether the user may change the column's cells */
#define TBC_ELEMENTS    13

#define TBR_BROWSE      1  /* the TBrowse */
#define TBR_SAVESCREEN  2  /* the screen under it when it was made */
#define TBR_REFERENCE   3  /* what it browses: an alias, or an array */
#define TBR_POSITION    4  /* the row of the array, or the record */
#define TBR_FILTERBLOCK 5
#define TBR_SEEKBLOCK   6
#define TBR_BBLOCK      7  /* the block that goes to the last row */
#define TBR_COLINFO     8  /* the columns' TBC_OWNERCOL */
#define TBR_ELEMENTS    8

#endif
