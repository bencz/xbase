/*
 * sixorders.ch - how changes keep an order, SIx's numbers (sx_Thermometer(), __sxOrderMode()), for rdd/sixorders.c
 * and rdd/sixorders.prg. Only #define lines and C comments: the runtime's C includes this same file.
 */

#ifndef XB_SIXORDERS_CH
#define XB_SIXORDERS_CH

#define SIX_MODE_NONE    -1 /* no order */
#define SIX_MODE_FULL    1  /* every record's entry kept */
#define SIX_MODE_PARTIAL 2  /* the same, in an order that lacks records */
#define SIX_MODE_CHANGES 3  /* sx_Chill(): only the entries the records have */
#define SIX_MODE_FROZEN  4  /* sx_Freeze(): none, the order being custom */

#endif
