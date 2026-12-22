// The program's module: a STATIC CLASS Point (x, y) and a class whose member's type names it; twins/two.prg has a
// STATIC CLASS Point of its own (a label). ObjClassNumber() tells the two apart where ClassName() cannot, one options
// object keeps a contract for each (the JSON shows each class's own members, in either order of first use), and each
// module's member type makes its own module's Point.

STATIC CLASS Point
   EXPORTED:
   VAR x INIT 1
   VAR y INIT 2
ENDCLASS

CLASS Shape
   EXPORTED:
   VAR Origin AS CLASS Point
ENDCLASS

PROCEDURE Main()
   LOCAL oS := JsonSerializer(), oOpt := JsonSerializerOptions(), oMine := Point(), oTheirs := OtherPoint(), o
   ? oMine:ClassName(), oTheirs:ClassName(), ObjClassNumber( oMine ) != ObjClassNumber( oTheirs ), ;
     ObjClassNumber( oMine ) == ObjClassNumber( Point() ), ObjClassNumber( oTheirs ) == ObjClassNumber( OtherPoint() )
   ? oS:Serialize( oMine, oOpt ), oS:Serialize( oTheirs, oOpt ), oS:Serialize( { oMine, oTheirs }, oOpt )
   oOpt := JsonSerializerOptions()
   ? oS:Serialize( oTheirs, oOpt ), oS:Serialize( oMine, oOpt )
   ? oS:Serialize( oTheirs ), oS:Serialize( oMine ), oS:Serialize( oTheirs )
   o := oS:Deserialize( '{"Origin":{"x":5,"y":6}}', "Shape", oOpt )
   ? ObjClassNumber( o:Origin ) == ObjClassNumber( oMine ), o:Origin:x, o:Origin:y
   o := oS:Deserialize( '{"Origin":{"Label":"far"}}', "Frame", oOpt )
   ? ObjClassNumber( o:Origin ) == ObjClassNumber( oTheirs ), o:Origin:Label
   ? ObjFromClass( "Point", Shape(), "Origin" ):x, ObjFromClass( "Point", Frame(), "Origin" ):Label, ;
     ObjFromClass( "Point" )
RETURN
