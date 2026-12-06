/*
 * language.ch - the parts of a language's texts, the array that
 * __LanguageTexts() (rtl/languages.prg) returns.
 *
 * Only #define lines and C comments: the runtime's C includes this same file,
 * so the positions are defined once for xBase code and for the runtime.
 */

#ifndef XB_LANGUAGE_CH
#define XB_LANGUAGE_CH

#define LANG_ID      1 /* its name, as SET LANGUAGE TO takes it */
#define LANG_DAYS    2 /* the names of the days, from Sunday */
#define LANG_MONTHS  3 /* the names of the months */
#define LANG_ERRORS  4 /* a hash: the description of each generic error code (error.ch) */
#define LANG_SUBCODES 5 /* a hash: for a generic code, a hash of the descriptions of some of its subcodes */
#define LANG_WAIT    6 /* WAIT's prompt when it is given none */
#define LANG_INSERT  7 /* READ's scoreboard: the insert mode (three characters) */
#define LANG_BAD_DATE 8 /* READ's scoreboard: a date GET's text is no date */
#define LANG_RANGE   9 /* READ's scoreboard: before a RANGE's bounds */
#define LANG_MEMO_INSERT 10 /* MemoEdit()'s scoreboard: the insert mode */
#define LANG_MEMO_ABORT  11 /* MemoEdit()'s scoreboard: the question before Esc drops what was edited */
#define LANG_YES     12 /* the key that answers yes to such a question (either case) */
#define LANG_ERROR_CHOICES 13 /* the default error handler's options: quit, retry, default (Alert()'s) */
#define LANG_DIR_HEADER 14 /* DIR's header over the tables, in its columns */
#define LANG_SAMPLES 15 /* LABEL FORM ... SAMPLE's question */
#define LANG_PAGE_NO 16 /* REPORT FORM: before a page's number */
#define LANG_SUBTOTAL 17 /* REPORT FORM: over a group's totals */
#define LANG_SUBSUBTOTAL 18 /* REPORT FORM: over a subgroup's totals */
#define LANG_TOTAL 19 /* REPORT FORM: over the report's totals */
#define LANG_RANGE_TO 20 /* READ's scoreboard: between a RANGE's bounds */
#define LANG_YES_NO 21 /* the answers to a yes or no question, as a question shows them */
#define LANG_NO 22 /* the key that answers no (either case) */
#define LANG_BAD_EXPR 23 /* an expression that is not valid */

#endif
