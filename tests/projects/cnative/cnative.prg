// The class of the test library CNATIVE, over its C functions (native.c); it requests CText(), which macros and Do()
// then find by name, not CScale(), which only its calls reach.
EXTERN FUNCTION CScale( n ) NATIVE LIBRARY CNative
EXTERN FUNCTION CText( c ) NATIVE LIBRARY CNative
REQUEST CText

CLASS Scaler
   EXPORTED:
   METHOD Scale( n )
   METHOD Text( c )
ENDCLASS

METHOD Scale( n ) CLASS Scaler
RETURN CScale( n )

METHOD Text( c ) CLASS Scaler
RETURN CText( c )
