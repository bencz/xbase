// vt.ch - what the VT driver's classes share (docs/terminal.md#the-vt-driver).

#ifndef XB_GT_VT_CH
#define XB_GT_VT_CH

// The Control Sequence Introducer (ECMA-48), which starts the terminal's commands.
#define VT_CSI ( Chr( 27 ) + "[" )

// What the driver is in: the line output (the console's text as a stream), or the whole terminal.
#define VT_LINES 0
#define VT_FULL  1

// A setting of the terminal's (an attribute, the cursor's shape, its visibility) not known.
#define VT_UNKNOWN -1

#endif
