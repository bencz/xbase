/* achoice.ch - AChoice()'s user function: the modes it is called in, and what it gives back
 * (docs/terminal.md#achoice). */
#ifndef _ACHOICE_CH
#define _ACHOICE_CH

#define AC_IDLE      0 /* no key waiting: every key was taken */
#define AC_HITTOP    1 /* a move past the first item */
#define AC_HITBOTTOM 2 /* a move past the last item */
#define AC_EXCEPT    3 /* a key AChoice() leaves to the function */
#define AC_NOITEM    4 /* no item can be chosen */

#define AC_ABORT     0 /* AChoice() ends, giving 0 */
#define AC_SELECT    1 /* AChoice() ends, giving the current item */
#define AC_CONT      2 /* AChoice() goes on */
#define AC_GOTO      3 /* to the next item whose first character the last key typed */
#define AC_REDRAW    4 /* the items shown again */

#endif
