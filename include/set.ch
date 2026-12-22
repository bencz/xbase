/*
 * set.ch - setting numbers for Set( nSetting [, xNewValue] ).
 *
 * Only #define lines and C comments: the runtime (C) includes this same file,
 * so the numbers are defined once for xBase code and for the runtime.
 * The numbers are the Clipper ones, and xbase's own settings from 200; only
 * settings the runtime implements are listed.
 */

#ifndef XB_SET_CH
#define XB_SET_CH

#define _SET_EXACT      1
#define _SET_FIXED      2
#define _SET_DECIMALS   3
#define _SET_DATEFORMAT 4
#define _SET_EPOCH      5
#define _SET_PATH       6 /* the directories, apart by "," or ";", where a file that is not in SET DEFAULT's is found */
#define _SET_DEFAULT    7 /* the directory where files are made, and looked for first */
#define _SET_EXCLUSIVE  8
#define _SET_SOFTSEEK   9
#define _SET_UNIQUE     10
#define _SET_DELETED    11
#define _SET_CANCEL     12
#define _SET_TYPEAHEAD  14
#define _SET_CONSOLE    17
#define _SET_ALTERNATE  18
#define _SET_ALTFILE    19
#define _SET_DEVICE     20 /* "SCREEN" or "PRINTER": where @ SAY goes */
#define _SET_PRINTER    23
#define _SET_PRINTFILE  24
#define _SET_MARGIN     25
#define _SET_BELL       26 /* the settings of GET, READ and the menus, from _SET_BELL to _SET_MCENTER */
#define _SET_CONFIRM    27
#define _SET_ESCAPE     28
#define _SET_INSERT     29
#define _SET_EXIT       30
#define _SET_INTENSITY  31
#define _SET_SCOREBOARD 32
#define _SET_DELIMITERS 33
#define _SET_DELIMCHARS 34
#define _SET_WRAP       35
#define _SET_MESSAGE    36
#define _SET_MCENTER    37
#define _SET_EVENTMASK  39
#define _SET_VIDEOMODE  40 /* SET VIDEOMODE's mode, kept for Set() alone: the screen has no other modes */
#define _SET_MBLOCKSIZE 41 /* the database settings, from _SET_MBLOCKSIZE to _SET_AUTOSHARE (docs/rdd.md#settings) */
#define _SET_MFILEEXT   42
#define _SET_STRICTREAD 43
#define _SET_OPTIMIZE   44
#define _SET_AUTOPEN    45
#define _SET_AUTORDER   46
#define _SET_AUTOSHARE  47
#define _SET_FILECASE      102 /* the reference's: the case of files' names: "MIXED" (as given), "LOWER", "UPPER" */
#define _SET_DIRCASE       103 /* the reference's: the case of their directories, as _SET_FILECASE */
#define _SET_DIRSEPARATOR  104 /* the reference's: the separator standing for the system's in them (docs/runtime.md) */
#define _SET_HARDCOMMIT    106 /* the reference's: COMMIT has the system write the files to the disk (docs/rdd.md) */
#define _SET_DBFLOCKSCHEME 108 /* the reference's: the lock scheme of tables opened next (DB_DBFLOCK_*, dbinfo.ch) */
#define _SET_TIMEFORMAT    116 /* the reference's: the picture of a time ("hh:mm:ss.fff"), kept for Set() alone */

#define _SET_LANGUAGE   200 /* the language of the runtime's texts: "EN" (the default), "PT", "ES" */
#define _SET_CODEPAGE   201 /* how the text functions read strings: "UTF8" (the default), "CP437", "CP850", "CP1252",
                               "ISO8859-1" */
#define _SET_EOL        202 /* the line end COPY TO ... SDF and DELIMITED write: the system's by default */
#define _SET_DATABASE   203 /* the Database the commands' tables are in (SET DATABASE TO): NIL, the files' own places */

#endif /* XB_SET_CH */
