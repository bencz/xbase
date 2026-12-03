/* tbrowse.ch - what TBrowse:applyKey() gives back, and the styles of TBrowse:setStyle() and TBColumn:setStyle()
 * (docs/terminal.md#tbrowse). */
#ifndef XB_TBROWSE_CH
#define XB_TBROWSE_CH

#define TBR_EXIT       -1 /* the browse is to lose the input focus */
#define TBR_CONTINUE    0 /* the key's block ran */
#define TBR_EXCEPTION   1 /* no block for the key: not handled */

#define TBR_APPEND      1 /* the user may add rows */
#define TBR_APPENDING   2 /* rows are being added */
#define TBR_MODIFY      3 /* the user may change the cells */
#define TBR_MOVE        4 /* the user may move columns */
#define TBR_SIZE        5 /* the user may change the columns' widths */
#define TBR_CUSTOM      6 /* the first style of the program's own */

#define TBC_READWRITE   1 /* the user may change the column's cells */
#define TBC_MOVE        2 /* the user may move the column */
#define TBC_SIZE        3 /* the user may change the column's width */
#define TBC_CUSTOM      4 /* the first style of the program's own */

#endif
