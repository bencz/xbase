/*
 * rddsys.ch - the kinds of drivers rddList() lists, with Clipper's numbers. Only #define lines and C comments: the
 * runtime (C) includes this same file.
 */

#ifndef _RDDSYS_CH
#define _RDDSYS_CH

#define RDT_FULL     1   /* drivers that open tables */
#define RDT_TRANSFER 2   /* the text files' drivers of COPY TO and APPEND FROM: SDF, DELIM */
#define RDT_HIDDEN   255

#endif
