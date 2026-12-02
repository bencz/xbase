// Version(), OS() and Memory() (docs/runtime.md): xbase's name and version, the system's name and version, the memory
// free in kilobytes for every argument. Their values change with the machine: the test checks their form.
PROCEDURE Main()
   LOCAL cOs := OS()
   ? Left( Version(), 6 ), SubStr( Version(), 7 ) == __XbaseVersion()
   ? ValType( cOs ), Len( cOs ) > 0, ! Empty( Left( cOs, 1 ) )
   ? ValType( Memory() ), Memory( 0 ) >= 0, Memory( 1 ) >= 0, Memory( 2 ) >= 0, Int( Memory( 0 ) ) == Memory( 0 )
RETURN

// The compiler's version (__XBASE__: major * 10000 + minor * 100 + patch) as Version() writes it.
STATIC FUNCTION __XbaseVersion()
RETURN LTrim( Str( Int( __XBASE__ / 10000 ) ) ) + "." + LTrim( Str( Int( Int( __XBASE__ / 100 ) % 100 ) ) ) + ;
       "." + LTrim( Str( Int( __XBASE__ % 100 ) ) )
