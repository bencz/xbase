/* button.ch - the controls' and the menus' constants (docs/terminal.md#controls): the scroll bars' orientations, the
 * menus' separators (UTF-8, as box.ch's frames), and where a screen position is on an object, as its hitTest() method
 * tells. */
#ifndef XB_BUTTON_CH
#define XB_BUTTON_CH

#define SCROLL_VERTICAL    1
#define SCROLL_HORIZONTAL  2

#define MENU_SEPARATOR          "─"   /* a MenuItem's caption that makes it a separator */
#define SEPARATOR_SINGLE        "├─┤" /* a pop-up menu's separators (its border's last three characters) */
#define SEPARATOR_DOUBLE        "╠═╣"
#define SEPARATOR_DOUBLE_SINGLE "╟─╢"

#define HTNOWHERE              0 /* not on the object */
#define HTTOPLEFT             -1 /* the border's top-left corner */
#define HTTOP                 -2 /* the border's top */
#define HTTOPRIGHT            -3 /* the border's top-right corner */
#define HTRIGHT               -4 /* the border's right side */
#define HTBOTTOMRIGHT         -5 /* the border's bottom-right corner */
#define HTBOTTOM              -6 /* the border's bottom */
#define HTBOTTOMLEFT          -7 /* the border's bottom-left corner */
#define HTLEFT                -8 /* the border's left side */
#define HTBORDERFIRST         -8
#define HTBORDERLAST          -1
#define HTCAPTION          -1025 /* a caption */
#define HTCLIENT           -2049 /* the object itself */
#define HTSCROLLTHUMBDRAG  -3073 /* a scroll bar's thumb */
#define HTSCROLLUNITDEC    -3074 /* a scroll bar's arrow back */
#define HTSCROLLUNITINC    -3075 /* a scroll bar's arrow forward */
#define HTSCROLLBLOCKDEC   -3076 /* a scroll bar's area before the thumb */
#define HTSCROLLBLOCKINC   -3077 /* a scroll bar's area after the thumb */
#define HTSCROLLFIRST      -3077
#define HTSCROLLLAST       -3073
#define HTDROPBUTTON       -4097 /* a drop-down list box's button */
#define HTSEPARATOR        -4098 /* a pop-up menu's separator */
#define HTCELL             -5121 /* a browse's cell */
#define HTHEADING          -5122 /* a browse's heading */
#define HTFOOTING          -5123 /* a browse's footing */
#define HTHEADSEP          -5124 /* a browse's heading separator */
#define HTFOOTSEP          -5125 /* a browse's footing separator */
#define HTCOLSEP           -5126 /* a browse's column separator */
#define HTMENU             -6145
#define HTSIZE             -6146
#define HTMINBUTTON        -6147
#define HTMAXBUTTON        -6148
#define HTGROWBOX          HTSIZE
#define HTREDUCE           HTMINBUTTON
#define HTZOOM             HTMAXBUTTON

#endif
