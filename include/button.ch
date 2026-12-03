/* button.ch - where a screen position is on an object, as its hitTest() method tells (TBrowse:hitTest(),
 * docs/terminal.md#tbrowse). */
#ifndef XB_BUTTON_CH
#define XB_BUTTON_CH

#define HTNOWHERE         0 /* not on the object */
#define HTTOPLEFT        -1 /* the border's top-left corner */
#define HTTOP            -2 /* the border's top */
#define HTTOPRIGHT       -3 /* the border's top-right corner */
#define HTRIGHT          -4 /* the border's right side */
#define HTBOTTOMRIGHT    -5 /* the border's bottom-right corner */
#define HTBOTTOM         -6 /* the border's bottom */
#define HTBOTTOMLEFT     -7 /* the border's bottom-left corner */
#define HTLEFT           -8 /* the border's left side */
#define HTBORDERFIRST    -8
#define HTBORDERLAST     -1
#define HTCELL        -5121 /* a cell */
#define HTHEADING     -5122 /* a heading */
#define HTFOOTING     -5123 /* a footing */
#define HTHEADSEP     -5124 /* the heading separator */
#define HTFOOTSEP     -5125 /* the footing separator */
#define HTCOLSEP      -5126 /* a column separator */

#endif
