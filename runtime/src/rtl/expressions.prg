// Expression trees (docs/data.md#expression-trees): what a codeblock of one expression says, as objects, for the
// providers of queries. b:Expression() gives a block's tree, a LambdaExpr (NIL for a block that has none), built from
// the bytes the compiler wrote for the block (__BlockTree()): the variables the block captures and the STATICs it
// reads hold their values of the moment it is built; memory variables and fields are read when evaluated.
#include "error.ch"

// The base class: what every node answers. A node that depends on none of the block's parameters is a value
// (IsValue()), which Evaluate() computes as the block would.
ABSTRACT CLASS Expression
   EXPORTED:
   METHOD Kind() ABSTRACT
   METHOD IsValue() INLINE .F.
   METHOD Evaluate()
   METHOD ToString() ABSTRACT
   METHOD Children() INLINE {}
ENDCLASS

METHOD Evaluate() CLASS Expression
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := EG_ARG
   oError:subSystem := "BASE"
   oError:description := "Expression depends on the block's parameters"
   oError:operation := ::ToString()
RETURN Eval( ErrorBlock(), oError )

// A block's tree: its parameters' names, its body, and the block itself (which runs it).
CLASS LambdaExpr INHERIT Expression
   EXPORTED:
   VAR Parameters INIT {}
   VAR Body
   VAR Block
   METHOD FromBlock( bBlock )
   METHOD Kind() INLINE "LAMBDA"
   METHOD Children() INLINE { ::Body }
   METHOD ToString()
ENDCLASS

// The tree of bBlock, NIL when it has none.
METHOD FromBlock( bBlock ) CLASS LambdaExpr
   LOCAL aTree := __BlockTree( bBlock )
   IF aTree == NIL
      RETURN NIL
   ENDIF
   ::Parameters := aTree[ 2 ]
   ::Body := ExprNode( aTree[ 3 ], aTree[ 2 ] )
   ::Block := bBlock
RETURN Self

METHOD ToString() CLASS LambdaExpr
   LOCAL cParams := "", k
   FOR k := 1 TO Len( ::Parameters )
      cParams += IIF( k > 1, ", ", " " ) + ::Parameters[ k ] + IIF( k == Len( ::Parameters ), " ", "" )
   NEXT
RETURN "{|" + cParams + "| " + ::Body:ToString() + " }"

// A parameter of the block: its position (from 1) and name.
CLASS ParameterExpr INHERIT Expression
   EXPORTED:
   VAR Position INIT 0
   VAR Name INIT ""
   METHOD New( nPosition, cName ) INLINE ::Position := nPosition, ::Name := cName, Self
   METHOD Kind() INLINE "PARAMETER"
   METHOD ToString() INLINE ::Name
ENDCLASS

// A literal; an unsigned integer (written 1U) says so.
CLASS ConstantExpr INHERIT Expression
   EXPORTED:
   VAR Value
   VAR Unsigned INIT .F.
   METHOD New( xValue, lUnsigned ) INLINE ::Value := xValue, ::Unsigned := lUnsigned == .T., Self
   METHOD Kind() INLINE "CONSTANT"
   METHOD IsValue() INLINE .T.
   METHOD Evaluate() INLINE ::Value
   METHOD ToString() INLINE ValueText( ::Value ) + IIF( ::Unsigned, "U", "" )
ENDCLASS

// A variable: one the block captures ("LOCAL") or a STATIC, with its value of when the tree was built; a memory
// variable ("MEMVAR"), or a name nothing declares ("NAME": a field of the current work area, else a memory
// variable), read when evaluated.
CLASS VariableExpr INHERIT Expression
   EXPORTED:
   VAR Name INIT ""
   VAR Scope INIT ""
   VAR Value
   METHOD New( cName, cScope, xValue ) INLINE ::Name := cName, ::Scope := cScope, ::Value := xValue, Self
   METHOD Kind() INLINE "VARIABLE"
   METHOD IsValue() INLINE .T.
   METHOD Evaluate()
   METHOD ToString() INLINE IIF( ::Scope == "MEMVAR", "M->", "" ) + ::Name
ENDCLASS

METHOD Evaluate() CLASS VariableExpr
   SWITCH ::Scope
   CASE "MEMVAR"
      RETURN &( "M->" + ::Name )
   CASE "NAME"
      RETURN &( ::Name )
   ENDSWITCH
RETURN ::Value

// A field of a work area: alias->name, or FIELD->name ("" alias: the current work area).
CLASS FieldExpr INHERIT Expression
   EXPORTED:
   VAR Alias INIT ""
   VAR Name INIT ""
   METHOD New( cAlias, cName ) INLINE ::Alias := cAlias, ::Name := cName, Self
   METHOD Kind() INLINE "FIELD"
   METHOD IsValue() INLINE .T.
   METHOD Evaluate() INLINE &( ::ToString() )
   METHOD ToString() INLINE IIF( Empty( ::Alias ), "FIELD", ::Alias ) + "->" + ::Name
ENDCLASS

// An operator with one operand: its message (XB_OPERATOR_*: "u-", "!", "~").
CLASS UnaryExpr INHERIT Expression
   EXPORTED:
   VAR Operator INIT ""
   VAR Operand
   METHOD New( cOperator, oOperand ) INLINE ::Operator := cOperator, ::Operand := oOperand, Self
   METHOD Kind() INLINE "UNARY"
   METHOD IsValue() INLINE ::Operand:IsValue()
   METHOD Children() INLINE { ::Operand }
   METHOD Evaluate()
   METHOD ToString()
ENDCLASS

METHOD Evaluate() CLASS UnaryExpr
   LOCAL x
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
   x := ::Operand:Evaluate()
   SWITCH ::Operator
   CASE "u-"
      RETURN -x
   CASE "!"
      RETURN ! x
   CASE "~"
      RETURN ~x
   ENDSWITCH
RETURN ::Super:Evaluate()

METHOD ToString() CLASS UnaryExpr
   LOCAL cOperand := Operand( ::Operand )
   SWITCH ::Operator
   CASE "u-"
      RETURN "-" + cOperand
   CASE "!"
      RETURN ".NOT. " + cOperand
   ENDSWITCH
RETURN ::Operator + cOperand

// An operator with two operands: its message (XB_OPERATOR_*: "+", "==", "$", ".AND.", ...).
CLASS BinaryExpr INHERIT Expression
   EXPORTED:
   VAR Operator INIT ""
   VAR Left
   VAR Right
   METHOD New( cOperator, oLeft, oRight ) INLINE ::Operator := cOperator, ::Left := oLeft, ::Right := oRight, Self
   METHOD Kind() INLINE "BINARY"
   METHOD IsValue() INLINE ::Left:IsValue() .AND. ::Right:IsValue()
   METHOD Children() INLINE { ::Left, ::Right }
   METHOD Evaluate()
   METHOD ToString() INLINE Operand( ::Left ) + " " + ::Operator + " " + Operand( ::Right )
ENDCLASS

METHOD Evaluate() CLASS BinaryExpr
   LOCAL x, y
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
   x := ::Left:Evaluate()
   SWITCH ::Operator // .AND. and .OR. evaluate their right side only when the left one does not decide
   CASE ".AND."
      RETURN x .AND. ::Right:Evaluate()
   CASE ".OR."
      RETURN x .OR. ::Right:Evaluate()
   ENDSWITCH
   y := ::Right:Evaluate()
   SWITCH ::Operator
   CASE "+"
      RETURN x + y
   CASE "-"
      RETURN x - y
   CASE "*"
      RETURN x * y
   CASE "/"
      RETURN x / y
   CASE "%"
      RETURN x % y
   CASE "^"
      RETURN x ^ y
   CASE "="
      RETURN x = y
   CASE "=="
      RETURN x == y
   CASE "!="
      RETURN x != y
   CASE "<"
      RETURN x < y
   CASE "<="
      RETURN x <= y
   CASE ">"
      RETURN x > y
   CASE ">="
      RETURN x >= y
   CASE "$"
      RETURN x $ y
   CASE "&"
      RETURN x & y
   CASE "|"
      RETURN x | y
   CASE "^^"
      RETURN x ^^ y
   CASE "<<"
      RETURN x << y
   CASE ">>"
      RETURN x >> y
   ENDSWITCH
RETURN ::Super:Evaluate()

// IIF( condition, value, otherwise ).
CLASS IIfExpr INHERIT Expression
   EXPORTED:
   VAR Condition
   VAR IfTrue
   VAR IfFalse
   METHOD New( oCondition, oTrue, oFalse ) INLINE ::Condition := oCondition, ::IfTrue := oTrue, ::IfFalse := oFalse, ;
      Self
   METHOD Kind() INLINE "IIF"
   METHOD IsValue() INLINE ::Condition:IsValue() .AND. ::IfTrue:IsValue() .AND. ::IfFalse:IsValue()
   METHOD Children() INLINE { ::Condition, ::IfTrue, ::IfFalse }
   METHOD Evaluate()
   METHOD ToString() INLINE "IIF( " + ::Condition:ToString() + ", " + ::IfTrue:ToString() + ", " + ;
      ::IfFalse:ToString() + " )"
ENDCLASS

METHOD Evaluate() CLASS IIfExpr
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
RETURN IIF( ::Condition:Evaluate(), ::IfTrue:Evaluate(), ::IfFalse:Evaluate() )

// A function call: its name (upper case), its arguments, and whether only the block makes it as written (Bound: a
// STATIC function or a C function, which no name reaches at run time, or one that reads or changes its caller's
// activation, PCount() and the like): such a call is no value evaluated elsewhere.
CLASS CallExpr INHERIT Expression
   EXPORTED:
   VAR Name INIT ""
   VAR Bound INIT .F.
   VAR Arguments INIT {}
   METHOD New( cName, lBound, aArguments ) INLINE ::Name := cName, ::Bound := lBound, ::Arguments := aArguments, Self
   METHOD Kind() INLINE "CALL"
   METHOD IsValue() INLINE ! ::Bound .AND. AllValues( ::Arguments )
   METHOD Children() INLINE ::Arguments
   METHOD Evaluate()
   METHOD ToString() INLINE ::Name + "(" + ListText( ::Arguments ) + ")"
ENDCLASS

METHOD Evaluate() CLASS CallExpr
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
RETURN __CallWith( ::Name, Evaluated( ::Arguments ) )

// A message with arguments, object:message( args ).
CLASS SendExpr INHERIT Expression
   EXPORTED:
   VAR Object
   VAR Message INIT ""
   VAR Arguments INIT {}
   METHOD New( oObject, cMessage, aArguments ) INLINE ::Object := oObject, ::Message := cMessage, ;
      ::Arguments := aArguments, Self
   METHOD Kind() INLINE "SEND"
   METHOD IsValue() INLINE ::Object:IsValue() .AND. AllValues( ::Arguments )
   METHOD Children()
   METHOD Evaluate()
   METHOD ToString() INLINE Operand( ::Object ) + ":" + ::Message + "(" + ListText( ::Arguments ) + ")"
ENDCLASS

METHOD Children() CLASS SendExpr
   LOCAL a := { ::Object }
   AEval( ::Arguments, {| o | AAdd( a, o ) } )
RETURN a

METHOD Evaluate() CLASS SendExpr
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
RETURN __SendWith( ::Object:Evaluate(), ::Message, Evaluated( ::Arguments ) )

// A message without arguments, object:message: a row's field, an instance variable.
CLASS MemberExpr INHERIT Expression
   EXPORTED:
   VAR Object
   VAR Message INIT ""
   METHOD New( oObject, cMessage ) INLINE ::Object := oObject, ::Message := cMessage, Self
   METHOD Kind() INLINE "MEMBER"
   METHOD IsValue() INLINE ::Object:IsValue()
   METHOD Children() INLINE { ::Object }
   METHOD Evaluate()
   METHOD ToString() INLINE Operand( ::Object ) + ":" + ::Message
ENDCLASS

METHOD Evaluate() CLASS MemberExpr
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
RETURN __SendWith( ::Object:Evaluate(), ::Message )

// An element, base[ index ].
CLASS IndexExpr INHERIT Expression
   EXPORTED:
   VAR Object
   VAR Index
   METHOD New( oObject, oIndex ) INLINE ::Object := oObject, ::Index := oIndex, Self
   METHOD Kind() INLINE "INDEX"
   METHOD IsValue() INLINE ::Object:IsValue() .AND. ::Index:IsValue()
   METHOD Children() INLINE { ::Object, ::Index }
   METHOD Evaluate()
   METHOD ToString() INLINE Operand( ::Object ) + "[ " + ::Index:ToString() + " ]"
ENDCLASS

METHOD Evaluate() CLASS IndexExpr
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
RETURN ::Object:Evaluate()[ ::Index:Evaluate() ]

// An array literal.
CLASS ArrayExpr INHERIT Expression
   EXPORTED:
   VAR Elements INIT {}
   METHOD New( aElements ) INLINE ::Elements := aElements, Self
   METHOD Kind() INLINE "ARRAY"
   METHOD IsValue() INLINE AllValues( ::Elements )
   METHOD Children() INLINE ::Elements
   METHOD Evaluate()
   METHOD ToString() INLINE "{" + ListText( ::Elements ) + "}"
ENDCLASS

METHOD Evaluate() CLASS ArrayExpr
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
RETURN Evaluated( ::Elements )

// A hash literal: its keys and values, in order.
CLASS HashExpr INHERIT Expression
   EXPORTED:
   VAR Keys INIT {}
   VAR Values INIT {}
   METHOD New( aKeys, aValues ) INLINE ::Keys := aKeys, ::Values := aValues, Self
   METHOD Kind() INLINE "HASH"
   METHOD IsValue() INLINE AllValues( ::Keys ) .AND. AllValues( ::Values )
   METHOD Children()
   METHOD Evaluate()
   METHOD ToString()
ENDCLASS

METHOD Children() CLASS HashExpr
   LOCAL a := {}, k
   FOR k := 1 TO Len( ::Keys )
      AAdd( a, ::Keys[ k ] )
      AAdd( a, ::Values[ k ] )
   NEXT
RETURN a

METHOD Evaluate() CLASS HashExpr
   LOCAL h := { => }, k
   IF ! ::IsValue()
      RETURN ::Super:Evaluate()
   ENDIF
   FOR k := 1 TO Len( ::Keys )
      h[ ::Keys[ k ]:Evaluate() ] := ::Values[ k ]:Evaluate()
   NEXT
RETURN h

METHOD ToString() CLASS HashExpr
   LOCAL c := "", k
   IF Len( ::Keys ) == 0
      RETURN "{=>}"
   ENDIF
   FOR k := 1 TO Len( ::Keys )
      c += IIF( k > 1, ", ", " " ) + ::Keys[ k ]:ToString() + " => " + ::Values[ k ]:ToString()
   NEXT
RETURN "{" + c + " }"

// What a tree does not show: an assignment, a macro, a codeblock, an alias given by an expression, ... The block
// runs it; a provider runs the block.
CLASS OtherExpr INHERIT Expression
   EXPORTED:
   METHOD Kind() INLINE "OTHER"
   METHOD ToString() INLINE "..."
ENDCLASS

// The node of an array __BlockTree() gives (its first element the kind), the block's parameters named `aParams`.
STATIC FUNCTION ExprNode( aNode, aParams )
   SWITCH aNode[ 1 ]
   CASE "PARAMETER"
      RETURN ParameterExpr():New( aNode[ 2 ], aParams[ aNode[ 2 ] ] )
   CASE "CONSTANT"
      RETURN ConstantExpr():New( aNode[ 2 ], Len( aNode ) > 2 )
   CASE "VARIABLE"
      RETURN VariableExpr():New( aNode[ 2 ], aNode[ 3 ], aNode[ 4 ] )
   CASE "FIELD"
      RETURN FieldExpr():New( aNode[ 2 ], aNode[ 3 ] )
   CASE "UNARY"
      RETURN UnaryExpr():New( aNode[ 2 ], ExprNode( aNode[ 3 ], aParams ) )
   CASE "BINARY"
      RETURN BinaryExpr():New( aNode[ 2 ], ExprNode( aNode[ 3 ], aParams ), ExprNode( aNode[ 4 ], aParams ) )
   CASE "IIF"
      RETURN IIfExpr():New( ExprNode( aNode[ 2 ], aParams ), ExprNode( aNode[ 3 ], aParams ), ;
                            ExprNode( aNode[ 4 ], aParams ) )
   CASE "CALL"
      RETURN CallExpr():New( aNode[ 2 ], aNode[ 3 ], ExprNodes( aNode[ 4 ], aParams ) )
   CASE "SEND"
      RETURN SendExpr():New( ExprNode( aNode[ 3 ], aParams ), aNode[ 2 ], ExprNodes( aNode[ 4 ], aParams ) )
   CASE "MEMBER"
      RETURN MemberExpr():New( ExprNode( aNode[ 3 ], aParams ), aNode[ 2 ] )
   CASE "INDEX"
      RETURN IndexExpr():New( ExprNode( aNode[ 2 ], aParams ), ExprNode( aNode[ 3 ], aParams ) )
   CASE "ARRAY"
      RETURN ArrayExpr():New( ExprNodes( aNode[ 2 ], aParams ) )
   CASE "HASH"
      RETURN HashNode( ExprNodes( aNode[ 2 ], aParams ) )
   ENDSWITCH
RETURN OtherExpr():New()

STATIC FUNCTION ExprNodes( aNodes, aParams )
   LOCAL a := Array( Len( aNodes ) ), k
   FOR k := 1 TO Len( aNodes )
      a[ k ] := ExprNode( aNodes[ k ], aParams )
   NEXT
RETURN a

// A hash literal's node from its keys and values alternating.
STATIC FUNCTION HashNode( aPairs )
   LOCAL aKeys := {}, aValues := {}, k
   FOR k := 1 TO Len( aPairs ) STEP 2
      AAdd( aKeys, aPairs[ k ] )
      AAdd( aValues, aPairs[ k + 1 ] )
   NEXT
RETURN HashExpr():New( aKeys, aValues )

STATIC FUNCTION AllValues( aNodes )
   LOCAL o
   FOR EACH o IN aNodes
      IF ! o:IsValue()
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

STATIC FUNCTION Evaluated( aNodes )
   LOCAL a := Array( Len( aNodes ) ), k
   FOR k := 1 TO Len( aNodes )
      a[ k ] := aNodes[ k ]:Evaluate()
   NEXT
RETURN a

STATIC FUNCTION ListText( aNodes )
   LOCAL c := "", k
   FOR k := 1 TO Len( aNodes )
      c += IIF( k > 1, ", ", " " ) + aNodes[ k ]:ToString() + IIF( k == Len( aNodes ), " ", "" )
   NEXT
RETURN c

// An operand's text, in parentheses when it is an operation of its own.
STATIC FUNCTION Operand( oNode )
   LOCAL c := oNode:ToString()
RETURN IIF( oNode:Kind() == "BINARY" .OR. oNode:Kind() == "UNARY", "( " + c + " )", c )

// A literal's text, as it would be written.
STATIC FUNCTION ValueText( xValue )
   SWITCH ValType( xValue )
   CASE "C"
      IF ! '"' $ xValue
         RETURN '"' + xValue + '"'
      ENDIF
      RETURN IIF( "'" $ xValue, "[" + xValue + "]", "'" + xValue + "'" )
   CASE "L"
      RETURN IIF( xValue, ".T.", ".F." )
   CASE "U"
      RETURN "NIL"
   ENDSWITCH
RETURN LTrim( Str( xValue ) ) // a number
