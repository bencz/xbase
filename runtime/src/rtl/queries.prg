// Queries (docs/data.md#queries): a Queryable's operators only add a node to the tree of its query (a QueryExpr over
// its source's), which its provider runs when the query is gone through (FOR EACH, ToArray()), asked for a value
// (Count(), First(), ...) or awaited (AWAIT FOR EACH, ToArrayAsync(), CountAsync(), ...). The blocks stay as given:
// a provider that runs a query elsewhere (DBF, SQL) reads their trees (b:Expression()) when it runs it, so that the
// variables they capture are read then; the memory provider runs them as blocks, through Enumerable.

// A query: its provider and the tree of what it asks.
INTERFACE IQueryable INHERIT IEnumerable
   METHOD Provider()
   METHOD Expression()
ENDINTERFACE

// What runs queries: a query of a tree (CreateQuery), a tree's value or elements (Execute), a task of them
// (ExecuteAsync), an asynchronous enumerator of the elements (EnumerateAsync: AWAIT FOR EACH).
INTERFACE IQueryProvider
   METHOD CreateQuery( oExpr )
   METHOD Execute( oExpr )
   METHOD ExecuteAsync( oExpr )
   METHOD EnumerateAsync( oExpr )
ENDINTERFACE

// A group of GroupBy: its key and its elements.
INTERFACE IGrouping INHERIT IEnumerable
   METHOD Key()
ENDINTERFACE

// The source of a query: a collection (an array, a hash, an Enumerable, another query).
CLASS SourceExpr INHERIT Expression
   EXPORTED:
   VAR Value
   METHOD New( xValue ) INLINE ::Value := xValue, Self
   METHOD Kind() INLINE "SOURCE"
   METHOD Variables() INLINE 1
   METHOD IsValue() INLINE .T.
   METHOD Evaluate() INLINE ::Value
   METHOD ToString() INLINE SourceText( ::Value )
ENDCLASS

// An operator of a query applied to its source's query: its name ("WHERE", "JOIN", "COUNT", ...), its arguments as
// given (blocks, collections, values), and how many arguments the blocks of the operators after it receive (one per
// range variable: a Join without a result block adds its inner element to its outer element's; one otherwise).
CLASS QueryExpr INHERIT Expression
   EXPORTED:
   VAR Operator INIT ""
   VAR Source
   VAR Arguments INIT {}
   VAR nVariables INIT 1
   METHOD New( cOperator, oSource, aArguments, nVariables ) INLINE ::Operator := cOperator, ::Source := oSource, ;
      ::Arguments := aArguments, ::nVariables := nVariables, Self
   METHOD Kind() INLINE "QUERY"
   METHOD Variables() INLINE ::nVariables
   METHOD Children() INLINE { ::Source }
   METHOD ToString()
ENDCLASS



// The operators of the query oExpr from its source's to oExpr's, and the collection queried: { aChain, xSource }.
FUNCTION __QueryChain( oExpr )
   LOCAL aChain := {}, oNode := oExpr
   DO WHILE oNode:Kind() == "QUERY"
      AAdd( aChain, oNode )
      oNode := oNode:Source
   ENDDO
RETURN { aChain:Reverse():ToArray(), oNode:Value }

// Shown as its source, then the operator as a call of its arguments (a block by its tree).
METHOD ToString() CLASS QueryExpr
   LOCAL aNodes := Array( Len( ::Arguments ) ), k
   FOR k := 1 TO Len( ::Arguments )
      aNodes[ k ] := ArgumentNode( ::Arguments[ k ] )
   NEXT
RETURN ::Source:ToString() + ":" + CallExpr():New( ::Operator, .F., aNodes ):ToString()

// A query: its operators make another query of its provider with one more node; its values, its elements and their
// awaitable forms are its provider's to give. Queryable():From( xCollection ) queries a collection in memory, as
// xCollection:AsQueryable() does.
CLASS Queryable INHERIT Enumerable IMPLEMENTS IQueryable
   EXPORTED:
   VAR oProvider
   VAR oExpression
   METHOD New( oProvider, oExpression ) INLINE ::oProvider := oProvider, ::oExpression := oExpression, Self
   METHOD From( xCollection ) INLINE ::New( MemoryQueryProvider():New(), SourceExpr():New( xCollection ) )
   METHOD Provider() INLINE ::oProvider
   METHOD Expression() INLINE ::oExpression
   METHOD AsQueryable() INLINE Self
   METHOD ToString() INLINE ::oExpression:ToString()
   METHOD GetEnumerator()
   METHOD GetAsyncEnumerator() INLINE ::oProvider:EnumerateAsync( ::oExpression )

   METHOD Where( bTest ) INLINE ::Then( "WHERE", { bTest }, ::oExpression:Variables() )
   METHOD Select( bMap ) INLINE ::Then( "SELECT", { bMap }, 1 )
   METHOD SelectMany( bMap ) INLINE ::Then( "SELECTMANY", { bMap }, 1 )
   METHOD OrderBy( bKey, lDescending ) INLINE ;
      ::Then( "ORDERBY", { bKey, lDescending == .T. }, ::oExpression:Variables() )
   METHOD OrderByDescending( bKey ) INLINE ::OrderBy( bKey, .T. )
   METHOD Join( xInner, bOuterKey, bInnerKey, bResult, lLeft ) INLINE ::Then( IIF( lLeft == .T., "LEFTJOIN", "JOIN" ), ;
      { xInner, bOuterKey, bInnerKey, bResult }, IIF( bResult == NIL, ::oExpression:Variables() + 1, 1 ) )
   METHOD LeftJoin( xInner, bOuterKey, bInnerKey, bResult ) INLINE ::Join( xInner, bOuterKey, bInnerKey, bResult, .T. )
   METHOD GroupJoin( xInner, bOuterKey, bInnerKey, bResult ) INLINE ::Then( "GROUPJOIN", ;
      { xInner, bOuterKey, bInnerKey, bResult }, IIF( bResult == NIL, ::oExpression:Variables() + 1, 1 ) )
   METHOD GroupBy( bKey, bElement ) INLINE ::Then( "GROUPBY", { bKey, bElement }, 1 )
   METHOD Distinct( bKey ) INLINE ::Then( "DISTINCT", { bKey }, ::oExpression:Variables() )
   METHOD Skip( nCount ) INLINE ::Then( "SKIP", { nCount }, ::oExpression:Variables() )
   METHOD Take( nCount ) INLINE ::Then( "TAKE", { nCount }, ::oExpression:Variables() )
   METHOD DefaultIfEmpty( xDefault ) INLINE ::Then( "DEFAULTIFEMPTY", { xDefault }, ::oExpression:Variables() )

   METHOD Count( bTest ) INLINE ::Value( "COUNT", { bTest } )
   METHOD Any( bTest ) INLINE ::Value( "ANY", { bTest } )
   METHOD All( bTest ) INLINE ::Value( "ALL", { bTest } )
   METHOD First( bTest ) INLINE ::Value( "FIRST", { bTest } )
   METHOD Last( bTest ) INLINE ::Value( "LAST", { bTest } )
   METHOD Sum( bValue ) INLINE ::Value( "SUM", { bValue } )
   METHOD Min( bValue ) INLINE ::Value( "MIN", { bValue } )
   METHOD Max( bValue ) INLINE ::Value( "MAX", { bValue } )
   METHOD Average( bValue ) INLINE ::Value( "AVERAGE", { bValue } )
   METHOD Contains( xValue ) INLINE ::Value( "CONTAINS", { xValue } )
   METHOD ToArray() INLINE ::Value( "TOARRAY", {} )
   METHOD ToHash( bKey, bValue ) INLINE ::Value( "TOHASH", { bKey, bValue } )
   METHOD Update( xChanges ) INLINE ::Value( "UPDATE", { xChanges } )
   METHOD Delete() INLINE ::Value( "DELETE", { NIL } )

   METHOD CountAsync( bTest ) INLINE ::ValueAsync( "COUNT", { bTest } )
   METHOD AnyAsync( bTest ) INLINE ::ValueAsync( "ANY", { bTest } )
   METHOD AllAsync( bTest ) INLINE ::ValueAsync( "ALL", { bTest } )
   METHOD FirstAsync( bTest ) INLINE ::ValueAsync( "FIRST", { bTest } )
   METHOD LastAsync( bTest ) INLINE ::ValueAsync( "LAST", { bTest } )
   METHOD SumAsync( bValue ) INLINE ::ValueAsync( "SUM", { bValue } )
   METHOD MinAsync( bValue ) INLINE ::ValueAsync( "MIN", { bValue } )
   METHOD MaxAsync( bValue ) INLINE ::ValueAsync( "MAX", { bValue } )
   METHOD AverageAsync( bValue ) INLINE ::ValueAsync( "AVERAGE", { bValue } )
   METHOD ContainsAsync( xValue ) INLINE ::ValueAsync( "CONTAINS", { xValue } )
   METHOD ToArrayAsync() INLINE ::ValueAsync( "TOARRAY", {} )
   METHOD ToHashAsync( bKey, bValue ) INLINE ::ValueAsync( "TOHASH", { bKey, bValue } )
   METHOD UpdateAsync( xChanges ) INLINE ::ValueAsync( "UPDATE", { xChanges } )
   METHOD DeleteAsync() INLINE ::ValueAsync( "DELETE", { NIL } )

   PROTECTED:
   METHOD Then( cOperator, aArguments, nVariables ) INLINE ;
      ::oProvider:CreateQuery( QueryExpr():New( cOperator, ::oExpression, aArguments, nVariables ) )
   METHOD Value( cOperator, aArguments ) INLINE ;
      ::oProvider:Execute( QueryExpr():New( cOperator, ::oExpression, aArguments, 1 ) )
   METHOD ValueAsync( cOperator, aArguments ) INLINE ;
      ::oProvider:ExecuteAsync( QueryExpr():New( cOperator, ::oExpression, aArguments, 1 ) )
ENDCLASS

// The elements, as the provider gives them.
METHOD GetEnumerator() CLASS Queryable
   LOCAL x
   FOR EACH x IN ::oProvider:Execute( ::oExpression )
      YIELD x
   NEXT
RETURN

// An ordered query (OrderBy): ThenBy orders the elements its keys found equal by one more key.
CLASS OrderedQueryable INHERIT Queryable IMPLEMENTS IOrderedEnumerable
   EXPORTED:
   METHOD ThenBy( bKey, lDescending ) INLINE ;
      ::oProvider:CreateQuery( QueryExpr():New( "THENBY", ::oExpression, { bKey, lDescending == .T. }, ;
                                                ::oExpression:Variables() ) )
   METHOD ThenByDescending( bKey ) INLINE ::ThenBy( bKey, .T. )
ENDCLASS

// What every provider shares: the query of a tree (an ordered one after OrderBy and ThenBy), the awaitable forms of
// Execute (a task: the provider's own when it has one, else Execute's value in a task ended already, an error failing
// it), and an asynchronous enumerator of the elements (over ExecuteAsync's).
ABSTRACT CLASS QueryProvider IMPLEMENTS IQueryProvider
   EXPORTED:
   METHOD CreateQuery( oExpr )
   METHOD Execute( oExpr ) ABSTRACT
   ASYNC METHOD ExecuteAsync( oExpr )
   ASYNC METHOD EnumerateAsync( oExpr )
ENDCLASS

METHOD CreateQuery( oExpr ) CLASS QueryProvider
   IF oExpr:Operator == "ORDERBY" .OR. oExpr:Operator == "THENBY"
      RETURN OrderedQueryable():New( Self, oExpr )
   ENDIF
RETURN Queryable():New( Self, oExpr )

ASYNC METHOD ExecuteAsync( oExpr ) CLASS QueryProvider
RETURN ::Execute( oExpr )

ASYNC METHOD EnumerateAsync( oExpr ) CLASS QueryProvider
   LOCAL x
   FOR EACH x IN AWAIT ::ExecuteAsync( oExpr )
      YIELD x
   NEXT
RETURN

// The provider of collections in memory: each operator is Enumerable's (OrderBy's, Join's, ...) on what its source
// gives, the blocks after a Join without a result block given its range variables one by one.
CLASS MemoryQueryProvider INHERIT QueryProvider
   EXPORTED:
   METHOD Execute( oExpr ) INLINE Run( oExpr )
ENDCLASS

// A group: its key and its elements (in the order they came).
CLASS Grouping INHERIT Enumerable IMPLEMENTS IGrouping
   EXPORTED:
   VAR xKey
   VAR aElements INIT {}
   METHOD New( xKey ) INLINE ::xKey := xKey, ::aElements := {}, Self
   METHOD Key() INLINE ::xKey
   METHOD GetEnumerator()
   METHOD Len() INLINE Len( ::aElements )
   METHOD Count( bTest ) INLINE IIF( bTest == NIL, Len( ::aElements ), ::Super:Count( bTest ) )
   METHOD ToArray() INLINE AClone( ::aElements )
ENDCLASS

METHOD GetEnumerator() CLASS Grouping
   LOCAL x
   FOR EACH x IN ::aElements
      YIELD x
   NEXT
RETURN

// What the memory provider gives for a tree: the elements of a query's node (an Enumerable, a collection), or the
// value of a value's.
STATIC FUNCTION Run( oExpr )
   LOCAL oSource, a, n
   IF oExpr:Kind() == "SOURCE"
      RETURN Sequence( oExpr:Value )
   ENDIF
   oSource := Run( oExpr:Source )
   a := oExpr:Arguments
   n := oExpr:Source:Variables()
   SWITCH oExpr:Operator
   CASE "WHERE"
      RETURN oSource:Where( Spread( a[ 1 ], n ) )
   CASE "SELECT"
      RETURN oSource:Select( Selection( a[ 1 ], n ) )
   CASE "SELECTMANY"
      RETURN oSource:SelectMany( Spread( a[ 1 ], n ) )
   CASE "ORDERBY"
      RETURN oSource:OrderBy( Spread( a[ 1 ], n ), a[ 2 ] )
   CASE "THENBY"
      RETURN oSource:ThenBy( Spread( a[ 1 ], n ), a[ 2 ] )
   CASE "JOIN"
   CASE "LEFTJOIN"
      RETURN oSource:Join( Sequence( a[ 1 ] ), Spread( a[ 2 ], n ), a[ 3 ], Joined( a[ 4 ], n ), ;
                           oExpr:Operator == "LEFTJOIN" )
   CASE "GROUPJOIN"
      RETURN oSource:GroupJoin( Sequence( a[ 1 ] ), Spread( a[ 2 ], n ), a[ 3 ], Joined( a[ 4 ], n ) )
   CASE "GROUPBY"
      RETURN Groups( oSource, Spread( a[ 1 ], n ), Spread( a[ 2 ], n ) )
   CASE "DISTINCT"
      RETURN oSource:Distinct( Spread( a[ 1 ], n ) )
   CASE "SKIP"
      RETURN oSource:Skip( a[ 1 ] )
   CASE "TAKE"
      RETURN oSource:Take( a[ 1 ] )
   CASE "DEFAULTIFEMPTY"
      RETURN oSource:DefaultIfEmpty( a[ 1 ] )
   CASE "COUNT"
      RETURN oSource:Count( Spread( a[ 1 ], n ) )
   CASE "ANY"
      RETURN oSource:Any( Spread( a[ 1 ], n ) )
   CASE "ALL"
      RETURN oSource:All( Spread( a[ 1 ], n ) )
   CASE "FIRST"
      RETURN oSource:First( Spread( a[ 1 ], n ) )
   CASE "LAST"
      RETURN oSource:Last( Spread( a[ 1 ], n ) )
   CASE "SUM"
      RETURN oSource:Sum( Spread( a[ 1 ], n ) )
   CASE "MIN"
      RETURN oSource:Min( Spread( a[ 1 ], n ) )
   CASE "MAX"
      RETURN oSource:Max( Spread( a[ 1 ], n ) )
   CASE "AVERAGE"
      RETURN oSource:Average( Spread( a[ 1 ], n ) )
   CASE "CONTAINS"
      RETURN oSource:Contains( a[ 1 ] )
   CASE "TOARRAY"
      RETURN oSource:ToArray()
   CASE "TOHASH"
      RETURN oSource:ToHash( Spread( a[ 1 ], n ), Spread( a[ 2 ], n ) )
   CASE "UPDATE"
   CASE "DELETE" // a collection in memory is no table to change
      RETURN __DataUnsupported( "MEMORY", oExpr:Operator )
   ENDSWITCH
RETURN NIL

// A collection as Enumerable's methods take it: a collection that inherits Enumerable (arrays, strings and hashes
// do) itself, another query or any other collection as its elements one by one (a query's run by its provider).
STATIC FUNCTION Sequence( xCollection )
   IF ValType( xCollection ) == "O" .AND. ( ObjImplements( xCollection, "IQUERYABLE" ) .OR. ;
                                            ! ObjIsKindOf( xCollection, "ENUMERABLE" ) )
      RETURN { xCollection }:SelectMany( {| x | x } ) // its elements, through FOR EACH
   ENDIF
RETURN xCollection

// A block of the range variables (n of them, a Join's element holding them) for an element that holds them.
STATIC FUNCTION Spread( bBlock, n )
   IF bBlock == NIL .OR. n < 2
      RETURN bBlock
   ENDIF
RETURN {| aVariables | __CallWith( bBlock, aVariables ) }

// A Join's result: bResult( range variables..., inner element ), or without bResult the range variables with the inner
// element after them (Enumerable's Join pairs them when there is one before).
STATIC FUNCTION Joined( bResult, n )
   IF bResult == NIL
      RETURN IIF( n < 2, NIL, {| aVariables, xInner | ArrayWith( aVariables, xInner ) } )
   ENDIF
RETURN IIF( n < 2, bResult, {| aVariables, xInner | __CallWith( bResult, ArrayWith( aVariables, xInner ) ) } )

STATIC FUNCTION ArrayWith( a, x )
   LOCAL aNew := AClone( a )
   AAdd( aNew, x )
RETURN aNew

// A Select's block, which gives a Row (its columns the keys) when its tree is a hash literal of names.
STATIC FUNCTION Selection( bMap, n )
   LOCAL aNames := RowNames( bMap ), oTemplate, bSpread := Spread( bMap, n )
   IF aNames == NIL
      RETURN bSpread
   ENDIF
   oTemplate := __RowTemplate( aNames )
RETURN {| x, nPos | __RowNew( oTemplate, HValues( Eval( bSpread, x, nPos ) ) ) }

// The column names of a block whose tree is a hash literal whose keys are strings that differ in more than letter
// case, else NIL.
STATIC FUNCTION RowNames( bMap )
   LOCAL oTree := bMap:Expression(), aNames := {}, oKey, hSeen := { => }
   IF oTree == NIL .OR. oTree:Body:Kind() != "HASH" .OR. Len( oTree:Body:Keys ) == 0
      RETURN NIL
   ENDIF
   FOR EACH oKey IN oTree:Body:Keys
      IF oKey:Kind() != "CONSTANT" .OR. !( ValType( oKey:Value ) $ "CM" ) .OR. Empty( oKey:Value ) .OR. ;
         Upper( oKey:Value ) $ hSeen
         RETURN NIL
      ENDIF
      hSeen[ Upper( oKey:Value ) ] := .T.
      AAdd( aNames, oKey:Value )
   NEXT
RETURN aNames

// The groups of bKey( element ) (bElement( element ) the elements kept, with it), in the order their keys first came,
// equal keys as ValueLookup finds them making one group.
STATIC FUNCTION Groups( oSource, bKey, bElement )
   LOCAL x, xKey, oKeys := ValueLookup():New(), aGroups := {}, nAt, oGroup
   FOR EACH x IN oSource
      xKey := Eval( bKey, x )
      nAt := oKeys:Add( xKey )
      IF nAt > Len( aGroups )
         AAdd( aGroups, Grouping():New( xKey ) )
      ENDIF
      AAdd( aGroups[ nAt ]:aElements, IIF( bElement == NIL, x, Eval( bElement, x ) ) )
   NEXT
   FOR EACH oGroup IN aGroups
      YIELD oGroup
   NEXT
RETURN

// A query's argument as a node of a tree, for its text: a block's tree (OtherExpr without one), a collection as a
// source, a date as SToD()'s call, another value as a constant.
STATIC FUNCTION ArgumentNode( x )
   LOCAL oTree
   SWITCH ValType( x )
   CASE "B"
      oTree := x:Expression()
      RETURN IIF( oTree == NIL, OtherExpr():New(), oTree )
   CASE "O"
   CASE "A"
   CASE "H"
      RETURN SourceExpr():New( x )
   CASE "D"
      RETURN CallExpr():New( "STOD", .F., { ConstantExpr():New( DToS( x ) ) } )
   ENDSWITCH
RETURN ConstantExpr():New( x )

// A source's text: a table's class and name, a query's tree in parentheses, a collection's class.
STATIC FUNCTION SourceText( x )
   IF ValType( x ) == "O" .AND. ObjIsKindOf( x, "TABLE" )
      RETURN x:ClassName() + "(" + x:Name() + ")"
   ELSEIF ValType( x ) == "O" .AND. ObjImplements( x, "IQUERYABLE" )
      RETURN "( " + x:Expression():ToString() + " )"
   ENDIF
RETURN x:ClassName()

// __QueryTests( aChain ): the blocks of the Where operators of one parameter that aChain (__QueryChain()'s) begins
// with: those a table's Rows() keeps its rows with (a block of another's position argument counts the elements of the
// source, which a table's own scan would not see).
FUNCTION __QueryTests( aChain )
   LOCAL aTests := {}, o, oTree
   FOR EACH o IN aChain
      oTree := IIF( o:Operator == "WHERE", o:Arguments[ 1 ]:Expression(), NIL )
      IF ! o:Operator == "WHERE" .OR. ( oTree != NIL .AND. Len( oTree:Parameters ) > 1 )
         EXIT
      ENDIF
      AAdd( aTests, o:Arguments[ 1 ] )
   NEXT
RETURN aTests

// __QueryKept( aPairs, aTests ): the pairs ({ key, row } each) for whose row every block of aTests is .T. (run where
// the call runs: the current area and its record as they are).
FUNCTION __QueryKept( aPairs, aTests )
   LOCAL aKept := {}, a, bTest, lAll
   FOR EACH a IN aPairs
      lAll := .T.
      FOR EACH bTest IN aTests
         IF ! Eval( bTest, a[ 2 ] ) == .T.
            lAll := .F.
            EXIT
         ENDIF
      NEXT
      IF lAll
         AAdd( aKept, a )
      ENDIF
   NEXT
RETURN aKept

// __QueryComparisons( aTests ): the comparisons of a value with something of the row alone in the .AND. terms of the
// blocks' trees: { node of the row, operator with the row's side on the left (==, =, >=, >, <=, <), value }, each value
// evaluated now, where the query runs (a value that fails to evaluate gives none: the block raises its error when it
// runs). A table's engine narrows what it reads with them; the blocks still decide.
FUNCTION __QueryComparisons( aTests )
   LOCAL aComparisons := {}, bTest, oTerm, oTree, xValue, cOp
   FOR EACH bTest IN aTests
      oTree := bTest:Expression()
      IF oTree == NIL
         LOOP
      ENDIF
      FOR EACH oTerm IN Terms( oTree:Body, {} )
         IF oTerm:Kind() != "BINARY" .OR. AScan( { "==", "=", ">=", ">", "<=", "<" }, oTerm:Operator ) == 0
            LOOP
         ENDIF
         cOp := oTerm:Operator
         IF ! oTerm:Left:IsValue() .AND. oTerm:Right:IsValue() .AND. Evaluated( oTerm:Right, @xValue )
            AAdd( aComparisons, { oTerm:Left, cOp, xValue } )
         ELSEIF ! oTerm:Right:IsValue() .AND. oTerm:Left:IsValue() .AND. Evaluated( oTerm:Left, @xValue )
            AAdd( aComparisons, { oTerm:Right, Flipped( cOp ), xValue } ) // v < key is key > v
         ENDIF
      NEXT
   NEXT
RETURN aComparisons

// The .AND. terms of a tree.
STATIC FUNCTION Terms( oNode, aTerms )
   IF oNode:Kind() == "BINARY" .AND. oNode:Operator == ".AND."
      Terms( oNode:Left, aTerms )
      Terms( oNode:Right, aTerms )
   ELSE
      AAdd( aTerms, oNode )
   ENDIF
RETURN aTerms

STATIC FUNCTION Flipped( cOp )
   SWITCH cOp
   CASE ">="
      RETURN "<="
   CASE ">"
      RETURN "<"
   CASE "<="
      RETURN ">="
   CASE "<"
      RETURN ">"
   ENDSWITCH
RETURN cOp

// Whether a value's node evaluates without an error (its value into xValue).
STATIC FUNCTION Evaluated( oNode, xValue )
   LOCAL lDone := .F.
   BEGIN SEQUENCE WITH {| e | Break( e ) } // an error here is the block's to raise when it runs
      xValue := oNode:Evaluate()
      lDone := .T.
   END SEQUENCE
RETURN lDone
