/* dbedit.ch - dbEdit()'s user function: the modes it is called in, and what it gives back (docs/terminal.md#dbedit). */
#ifndef _DBEDIT_CH
#define _DBEDIT_CH

#define DE_IDLE      0 /* no key waiting: every key was taken */
#define DE_HITTOP    1 /* a move past the first record */
#define DE_HITBOTTOM 2 /* a move past the last record */
#define DE_EMPTY     3 /* the work area has no record */
#define DE_EXCEPT    4 /* a key dbEdit() leaves to the function */

#define DE_ABORT     0 /* dbEdit() ends */
#define DE_CONT      1 /* dbEdit() goes on */
#define DE_REFRESH   2 /* the rows read and shown again */

#endif
