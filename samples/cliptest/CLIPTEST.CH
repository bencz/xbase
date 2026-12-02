/*
 * CLIPTEST.CH
 * Definitions, pseudo-functions and user commands of the test battery.
 * Exercises: #define, #define with parameters, #xtranslate, #xcommand,
 *            list markers, optional clauses, stringify and blockify.
 */

#ifndef _CTEST_CH
#define _CTEST_CH

#define TEST_VER        "1.0"
#define TEST_MODE

#define CRLF            ( CHR( 13 ) + CHR( 10 ) )

// Size of the generated data set
#define N_CLIENTS       50
#define N_PRODUCTS      30
#define N_GROUPS        6
#define N_SELLERS       5
#define N_ORDERS        200
#define CLI_W_ORD       40          // only the first 40 clients get orders
#define MAX_ITEMS       5           // items per order: 1..MAX_ITEMS

#define SEED            19790417    // seed of the pseudo-random generator
#define TOLERANCE       0.005       // comparison of money values

// Report page length
#define PAGE_LINES      58

/* ---------------------------------------------------------------------
 * Commands of the test "framework"
 * --------------------------------------------------------------------- */

// ASSERT <condition> MSG <message>
// The #<cond> (dumb stringify) records the text of the expression for the log.
#xcommand ASSERT <cond> MSG <msg> => Verify( <cond>, <msg>, #<cond> )

#xcommand SECTION <title> => StartSect( <title> )

// Numeric comparison with a tolerance
#xtranslate APPROX( <a>, <b> ) => ( TOLERANCE > ABS( ( <a> ) - ( <b> ) ) )

// Pseudo-function via #xtranslate (the parentheses keep the precedence)
#xtranslate TWICE( <x> ) => ( ( <x> ) * 2 )

// Opening a table with an optional list of indexes
#xcommand ATTACH <dbf> [ALIAS <a>] [INDEXES <i,...>] => ;
          USE <dbf> NEW [ALIAS <a>] [INDEX <i>]

// Command with an optional clause
#xcommand ACCUMULATE <v> INTO <var> [TIMES <n>] => <var> += <v> [ * <n>]

// List marker passed on as parameters
#xcommand ADDLIST <var> WITH <x,...> => <var> := SumArgs( <x> )

// Repeating clause (like STORE of STD.CH)
#xcommand ZEROIZE <v1> [, <vn>] => <v1> := 0 [; <vn> := 0]

// Blockify: turns the expression into a code block
#xcommand MAKEBLOCK <x> INTO <v> => <v> := <{x}>

// Restricted marker + normal stringify
#xcommand SPEED <m: FAST, SLOW> INTO <v> => <v> := <"m">

// Logify: .T. if the optional word was given
#xcommand FLAG <v> [<l: LOGICAL>] => <v> := <.l.>

// "Wild" marker: takes the rest of the line
#xcommand JOTDOWN <v> <*txt*> => <v> := #<txt>

#endif
