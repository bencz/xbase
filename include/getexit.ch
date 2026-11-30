/* getexit.ch - how a Get object was left (Get:exitState), which READ reads to move to another GET
 * (docs/terminal.md#get-and-read). */
#ifndef XB_GETEXIT_CH
#define XB_GETEXIT_CH

#define GE_NOEXIT    0 /* not left: being edited */
#define GE_UP        1 /* to the GET before */
#define GE_DOWN      2 /* to the GET after */
#define GE_TOP       3 /* to the first GET */
#define GE_BOTTOM    4 /* to the last GET */
#define GE_ENTER     5 /* Enter: to the GET after, the end of the READ after the last */
#define GE_WRITE     6 /* the end of the READ, the GET kept */
#define GE_ESCAPE    7 /* the end of the READ, the GET's value given back */
#define GE_WHEN      8 /* its WHEN condition did not let it be edited */
#define GE_SHORTCUT  9 /* an accelerator key chose another GET (planned with the mouse) */
#define GE_MOUSEHIT 10 /* the mouse chose another GET (planned with the mouse) */

#endif
