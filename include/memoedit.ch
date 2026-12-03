/* memoedit.ch - MemoEdit()'s user function: the modes it is called in, and what it gives back
 * (docs/terminal.md#memoedit). */
#ifndef XB_MEMOEDIT_CH
#define XB_MEMOEDIT_CH

#define ME_IDLE           0 /* no key waiting: every key was taken */
#define ME_UNKEY          1 /* a key MemoEdit() leaves to the function, the text not changed */
#define ME_UNKEYX         2 /* such a key, the text changed */
#define ME_INIT           3 /* before the editing: the modes to set */

#define ME_DEFAULT        0 /* the key's own action */
#define ME_IGNORE        32 /* the key passed over */
#define ME_DATA          33 /* the key taken as text */
#define ME_TOGGLEWRAP    34 /* word wrap on or off */
#define ME_TOGGLESCROLL  35 /* scroll mode on or off */
#define ME_WORDRIGHT    100 /* to the next word */
#define ME_BOTTOMRIGHT  101 /* to the end of the window's last row */

#endif
