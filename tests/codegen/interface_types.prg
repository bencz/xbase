// An interface's VAR keeps its AS type for reflection, as its METHODs keep theirs: the class tables hold the form of
// each (codegen.interface_var_type, codegen.interface_method_type in tests/CMakeLists.txt).

INTERFACE IShaded
   VAR Shade AS CLASS ShadeDepthMarker
   METHOD Tone() AS CLASS ToneDepthMarker
ENDINTERFACE

PROCEDURE Main()
RETURN
