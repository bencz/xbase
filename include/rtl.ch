// Declarations of the runtime's xBase-callable functions, included by std.ch (a program compiled with -u or a custom
// std file includes it itself). A call to a function that is neither defined in the program nor declared here (or in
// another EXTERN FUNCTION) goes to another module's function, found when the program is linked.
//
//   EXTERN FUNCTION Name( param, [optionalParam], ... ) [attributes]
//
// `@` before a parameter (`@param`, `[@param]`, `@...`) of a NATIVE function: an argument written `@var` there
// reaches it as a reference (an XB_T_CELL or XB_T_REF item); elsewhere a native function receives the value.
//
// Attributes:
//   NATIVE    written in C to the xBase calling convention (symbol xbf_NAME); without it, the function is an xBase
//             function of another module of the program (symbol xbp_NAME)
//   RESERVED  the program cannot define a function of this name (Clipper's predefined functions)
//   CHECKED   the number of arguments is checked at compile time (from the required and optional parameters,
//             unlimited with `...`)
//   ABBREV n  calls may abbreviate the name to its first n or more letters
//   LIBRARY name  a public function of the xbase library `name` (symbol xbx_NAME$FUNCTION; docs/projects.md)
//   FOLD      calls with constant arguments are evaluated at compile time
//   ARGS      reads the arguments the function calling it received: that function keeps them in its frame
//   PARAMS    ARGS, and reads and writes that function's parameters: it keeps them in its frame slots
//   PRIVATES  creates PRIVATEs of the function calling it, which ends them when it returns, or acts on those its
//             activation created (RELEASE ALL): that function is an activation of its own (never inlined)
//   RESULT t  the type of what a call that raises no error returns: NIL, LOGICAL, INTEGER (RANGE lo TO hi: within
//             those), DOUBLE, NUMERIC (an integer or a double), UNSIGNED, STRING, DATE, ARRAY, HASH, BLOCK, OBJECT,
//             SYMBOL, joined by | (each named once), or ANY alone (any value); a parameter's `AS t` is the type of what
//             it takes (no RANGE)
//   TOTAL     a call whose arguments are of their parameters' types raises no error (with a RESULT)
//   CHOOSES   a call that raises no error returns one of its arguments as it received it: of their types
//
// Every function here exists in the runtime, and every xBase-callable runtime function is declared here (the
// runtime.declarations test checks both).

// Arrays
EXTERN FUNCTION AAdd( aTarget, xValue ) NATIVE RESERVED CHECKED
EXTERN FUNCTION AClone( aSource ) NATIVE RESULT ARRAY|NIL TOTAL
EXTERN FUNCTION ACopy( aSource, aTarget, [nStart], [nCount], [nTargetPos] ) NATIVE
EXTERN FUNCTION ADel( aTarget, [nPosition] ) NATIVE
EXTERN FUNCTION AEval( aArray, bBlock, [nStart], [nCount] ) NATIVE
EXTERN FUNCTION AFill( aTarget, [xValue], [nStart], [nCount] ) NATIVE
EXTERN FUNCTION AIns( aTarget, [nPosition] ) NATIVE
EXTERN FUNCTION Array( nElements, ... ) NATIVE RESULT ARRAY|NIL
EXTERN FUNCTION AScan( aTarget, xSearch, [nStart], [nCount] ) NATIVE
EXTERN FUNCTION ASize( aTarget, nLength ) NATIVE
EXTERN FUNCTION ASort( aTarget, [nStart], [nCount], [bOrder] ) NATIVE
EXTERN FUNCTION ATail( aArray ) NATIVE
EXTERN FUNCTION Len( xValue AS STRING|ARRAY|HASH ) NATIVE RESERVED CHECKED FOLD ;
   RESULT INTEGER RANGE 0 TO 9223372036854775807 TOTAL

// Hashes (xbase names)
EXTERN FUNCTION HAllocate( hHash, nCount ) NATIVE
EXTERN FUNCTION HCaseMatch( hHash, [lMatch] ) NATIVE
EXTERN FUNCTION HClear( hHash ) NATIVE
EXTERN FUNCTION HClone( hHash ) NATIVE
EXTERN FUNCTION HCopy( hSource, hDest, [nStart], [nCount] ) NATIVE
EXTERN FUNCTION HDel( hHash, xKey ) NATIVE
EXTERN FUNCTION HDelAt( hHash, nPos ) NATIVE
EXTERN FUNCTION HEval( hHash, bBlock, [nStart], [nCount] ) NATIVE
EXTERN FUNCTION HFill( hHash, xValue ) NATIVE
EXTERN FUNCTION HGet( hHash, xKey ) NATIVE
EXTERN FUNCTION HGetDef( hHash, xKey, [xDefault] ) NATIVE
EXTERN FUNCTION HHasKey( hHash, xKey ) NATIVE
EXTERN FUNCTION HKeyAt( hHash, nPos ) NATIVE
EXTERN FUNCTION HKeys( hHash ) NATIVE
EXTERN FUNCTION HMerge( hDest, hSource, [bFilter] ) NATIVE
EXTERN FUNCTION HPairAt( hHash, nPos ) NATIVE
EXTERN FUNCTION HPos( hHash, xKey ) NATIVE
EXTERN FUNCTION HScan( hHash, xSearch, [nStart], [nCount] ) NATIVE
EXTERN FUNCTION HSet( hHash, xKey, xValue ) NATIVE
EXTERN FUNCTION HSort( hHash, [bOrder] ) NATIVE
EXTERN FUNCTION HValueAt( hHash, nPos, [xNew] ) NATIVE
EXTERN FUNCTION HValues( hHash ) NATIVE
EXTERN FUNCTION Hash( ... ) NATIVE

// JSON (xbase names: docs/json.md)
EXTERN FUNCTION JsonDecode( cJson, [oObject] ) NATIVE
EXTERN FUNCTION JsonEncode( xValue, [lPretty] ) NATIVE RESULT STRING
EXTERN FUNCTION __JsonDate( cText ) NATIVE
EXTERN FUNCTION __JsonEncodePlain( xValue, [nMaxDepth] ) NATIVE
EXTERN FUNCTION __JsonNumber( nJson, cType ) NATIVE
EXTERN FUNCTION __JsonRead( cJson ) NATIVE
// The serializer (rtl/jsonserializer.prg, constants in json.ch)
EXTERN FUNCTION JsonSerializer() NATIVE
EXTERN FUNCTION JsonSerializerOptions() NATIVE

// Objects: reflection and scalar classes (xbase names); Enumerable() is the class every collection inherits,
// OrderedEnumerable() the class of OrderBy's sequences
EXTERN FUNCTION Enumerable() NATIVE
EXTERN FUNCTION OrderedEnumerable() NATIVE
// Expression trees (rtl/expressions.prg): the classes of a codeblock's tree, b:Expression()
EXTERN FUNCTION LambdaExpr() NATIVE
EXTERN FUNCTION ParameterExpr() NATIVE
EXTERN FUNCTION ConstantExpr() NATIVE
EXTERN FUNCTION VariableExpr() NATIVE
EXTERN FUNCTION FieldExpr() NATIVE
EXTERN FUNCTION UnaryExpr() NATIVE
EXTERN FUNCTION BinaryExpr() NATIVE
EXTERN FUNCTION IIfExpr() NATIVE
EXTERN FUNCTION CallExpr() NATIVE
EXTERN FUNCTION SendExpr() NATIVE
EXTERN FUNCTION MemberExpr() NATIVE
EXTERN FUNCTION IndexExpr() NATIVE
EXTERN FUNCTION ArrayExpr() NATIVE
EXTERN FUNCTION HashExpr() NATIVE
EXTERN FUNCTION OtherExpr() NATIVE
// Queries (rtl/queries.prg, rtl/rows.c): Queryable():From( xCollection ) and its classes; the rows of a Select
EXTERN FUNCTION Queryable() NATIVE
EXTERN FUNCTION OrderedQueryable() NATIVE
EXTERN FUNCTION MemoryQueryProvider() NATIVE
EXTERN FUNCTION Grouping() NATIVE
EXTERN FUNCTION SourceExpr() NATIVE
EXTERN FUNCTION QueryExpr() NATIVE
EXTERN FUNCTION __RowTemplate( aNames ) NATIVE
EXTERN FUNCTION __RowNew( oTemplate, aValues ) NATIVE
EXTERN FUNCTION __RowIs( xValue ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION __QueryChain( oExpr ) NATIVE
EXTERN FUNCTION __AreaRecords( nArea, aChain, lControlling ) NATIVE
EXTERN FUNCTION __DataNotTable( cWhy ) NATIVE
EXTERN FUNCTION __DataReadonly( cName ) NATIVE
EXTERN FUNCTION __DataClosed( cWhere ) NATIVE
EXTERN FUNCTION __QueryTests( aChain ) NATIVE
EXTERN FUNCTION __QueryKept( aPairs, aTests ) NATIVE
EXTERN FUNCTION __QueryComparisons( aTests ) NATIVE
EXTERN FUNCTION __dbUseQuery( oQuery, [cAlias], [lNew] ) NATIVE
EXTERN FUNCTION __dbUseDatabase( oDb, cName, [cAlias], [lNew], [lShared], [lReadonly], [aIndexes] ) NATIVE
EXTERN FUNCTION AsField( xValue, cType, [nLength], [nDecimals] ) NATIVE
EXTERN FUNCTION ValueLookup() NATIVE
EXTERN FUNCTION __ValueKey( xValue ) NATIVE
EXTERN FUNCTION __ValueEqual( xValue, xOther ) NATIVE
EXTERN FUNCTION __ValueKeys() NATIVE
EXTERN FUNCTION __ValuePosition( aKeys, xKey, [lAdd] ) NATIVE
// What a query of std.ch's syntax left without SELECT reads as: calls these refuse at compile time (no argument)
EXTERN FUNCTION __QueryWithoutSelect() NATIVE CHECKED
EXTERN FUNCTION __OrderedQueryWithoutSelect() NATIVE CHECKED
// The common layer of data (rtl/database.prg, rdd/tables.prg, rdd/query.c, docs/data.md)
EXTERN FUNCTION Database() NATIVE
EXTERN FUNCTION Table() NATIVE
EXTERN FUNCTION DbfDatabase() NATIVE
EXTERN FUNCTION DbfTable() NATIVE
EXTERN FUNCTION WorkArea() NATIVE
EXTERN FUNCTION TableQueryProvider() NATIVE
EXTERN FUNCTION dbArea( [xArea] ) NATIVE
EXTERN FUNCTION __DataUnsupported( cWhat, cOperation ) NATIVE
EXTERN FUNCTION __DataNotOpen( cTable ) NATIVE
EXTERN FUNCTION __AreaCheck( nArea, nGeneration ) NATIVE
EXTERN FUNCTION __dbFieldsFit( hValues ) NATIVE
EXTERN FUNCTION __AreaObject( [xArea] ) NATIVE
EXTERN FUNCTION __AreaGeneration( nArea ) NATIVE
EXTERN FUNCTION __AreaPacks( nArea ) NATIVE
EXTERN FUNCTION __AreaWritable( nArea ) NATIVE
EXTERN FUNCTION __AreaKeeps( cOperator ) NATIVE
EXTERN FUNCTION __dbStructFits( aStruct, [cDriver] ) NATIVE
EXTERN FUNCTION __dbFieldHeld( xValue, cType, nLength, nDecimals, [cDriver] ) NATIVE
EXTERN FUNCTION __dbOpenOwn( cFile, cDriver, lReadonly, lExclusive ) NATIVE
EXTERN FUNCTION __dbRow( oTemplate ) NATIVE
// Drivers written in xBase (rdd/drivers.prg, rdd/objdriver.c)
EXTERN FUNCTION DatabaseDriver() NATIVE
EXTERN FUNCTION __RddRegister( oDriver, cName, lDefault, lKeep ) NATIVE
EXTERN FUNCTION ClassAssociate( oObject, cType ) NATIVE
EXTERN FUNCTION ObjAttributes( oObject, [cMember], [lInherited] ) NATIVE
EXTERN FUNCTION ObjClassNumber( oObject ) NATIVE
EXTERN FUNCTION ObjFromClass( cClass, [oObject], [xMember] ) NATIVE
EXTERN FUNCTION ObjHasMethod( oObject, cName ) NATIVE
EXTERN FUNCTION ObjHasVar( oObject, cName ) NATIVE
EXTERN FUNCTION ObjImplements( oObject, cInterface ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION ObjIsKindOf( oObject, cClass ) NATIVE
EXTERN FUNCTION ObjMethods( oObject, [lDetails], [lAll] ) NATIVE
EXTERN FUNCTION ObjSend( xValue, cMessage, ... ) NATIVE
EXTERN FUNCTION ObjVars( oObject, [lDetails], [lAll] ) NATIVE
EXTERN FUNCTION __ObjGetSlot( oObject, nSlot ) NATIVE
EXTERN FUNCTION __ObjSetSlot( oObject, nSlot, xValue ) NATIVE
EXTERN FUNCTION __TypeLetters( cName ) NATIVE

// Strings
EXTERN FUNCTION AllTrim( cString AS STRING ) NATIVE FOLD RESULT STRING TOTAL
EXTERN FUNCTION Asc( cExp AS STRING ) NATIVE RESERVED CHECKED FOLD RESULT INTEGER RANGE 0 TO 255 TOTAL
EXTERN FUNCTION At( cSearch AS STRING, cTarget AS STRING ) NATIVE RESERVED CHECKED FOLD ;
   RESULT INTEGER RANGE 0 TO 9223372036854775807 TOTAL
EXTERN FUNCTION CharAsc( cString ) NATIVE
EXTERN FUNCTION CharAt( cSearch, cString ) NATIVE
EXTERN FUNCTION CharChr( nCode ) NATIVE
EXTERN FUNCTION CharLeft( cString, nCount ) NATIVE
EXTERN FUNCTION CharLen( cString ) NATIVE
EXTERN FUNCTION CharRight( cString, nCount ) NATIVE
EXTERN FUNCTION CharSubStr( cString, nStart, [nCount] ) NATIVE
EXTERN FUNCTION Chr( nCode AS NUMERIC ) NATIVE RESERVED CHECKED FOLD RESULT STRING TOTAL
EXTERN FUNCTION CPConvert( cText, cFrom, cTo ) NATIVE
EXTERN FUNCTION HardCR( cString ) NATIVE
EXTERN FUNCTION IsAlpha( cString ) NATIVE
EXTERN FUNCTION IsDigit( cString ) NATIVE
EXTERN FUNCTION IsLower( cString ) NATIVE
EXTERN FUNCTION IsUpper( cString ) NATIVE
EXTERN FUNCTION Left( cString AS STRING, nCount AS NUMERIC ) NATIVE RESERVED CHECKED FOLD RESULT STRING TOTAL
EXTERN FUNCTION Lower( cString AS STRING ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT STRING TOTAL
EXTERN FUNCTION LTrim( cString AS STRING ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT STRING TOTAL
EXTERN FUNCTION MemoLine( cString, [nLineLength], [nLineNumber], [nTabSize], [lWrap] ) NATIVE
EXTERN FUNCTION MemoTran( cString, [cHardCR], [cSoftCR] ) NATIVE
EXTERN FUNCTION MLCount( cString, [nLineLength], [nTabSize], [lWrap] ) NATIVE
EXTERN FUNCTION MLCToPos( cString, nLineLength, nLine, nCol, [nTabSize], [lWrap] ) NATIVE
EXTERN FUNCTION MLPos( cString, nLineLength, nLine, [nTabSize], [lWrap] ) NATIVE
EXTERN FUNCTION MPosToLC( cString, nLineLength, nPos, [nTabSize], [lWrap] ) NATIVE
EXTERN FUNCTION Pad( xValue, nLength, [cFill] ) NATIVE
EXTERN FUNCTION PadC( xValue, nLength, [cFill] ) NATIVE RESULT STRING
EXTERN FUNCTION PadL( xValue, nLength, [cFill] ) NATIVE RESULT STRING
EXTERN FUNCTION PadR( xValue, nLength, [cFill] ) NATIVE RESULT STRING
EXTERN FUNCTION RAt( cSearch, cTarget ) NATIVE FOLD RESULT INTEGER RANGE 0 TO 9223372036854775807 TOTAL
EXTERN FUNCTION Replicate( cString, nCount ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT STRING
EXTERN FUNCTION Right( cString, nCount ) NATIVE FOLD RESULT STRING TOTAL
EXTERN FUNCTION RTrim( cString AS STRING ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT STRING TOTAL
EXTERN FUNCTION SoundEx( cString ) NATIVE
EXTERN FUNCTION Space( nCount ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT STRING
EXTERN FUNCTION StrTran( cString, cSearch, [cReplace], [nStart], [nCount] ) NATIVE
EXTERN FUNCTION Stuff( cString, nStart, nDelete, cInsert ) NATIVE
EXTERN FUNCTION SubStr( cString AS STRING, nStart AS NUMERIC, [nCount] AS NUMERIC ) NATIVE RESERVED CHECKED ;
   ABBREV 4 FOLD RESULT STRING TOTAL
EXTERN FUNCTION Transform( xValue, [cPicture] ) NATIVE RESERVED CHECKED
EXTERN FUNCTION Trim( cString AS STRING ) NATIVE RESERVED CHECKED FOLD RESULT STRING TOTAL
EXTERN FUNCTION Upper( cString AS STRING ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT STRING TOTAL

// Numbers
EXTERN FUNCTION Abs( nValue AS NUMERIC|UNSIGNED ) NATIVE RESERVED CHECKED RESULT NUMERIC|UNSIGNED TOTAL
EXTERN FUNCTION Bin2I( cBinary ) NATIVE
EXTERN FUNCTION Bin2L( cBinary ) NATIVE
EXTERN FUNCTION Bin2W( cBinary ) NATIVE
EXTERN FUNCTION Descend( xValue ) NATIVE
EXTERN FUNCTION Exp( nExponent AS NUMERIC|UNSIGNED ) NATIVE RESERVED CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION I2Bin( nInteger ) NATIVE
EXTERN FUNCTION Int( nValue AS NUMERIC|UNSIGNED ) NATIVE RESERVED CHECKED RESULT NUMERIC|UNSIGNED TOTAL
EXTERN FUNCTION L2Bin( nLong ) NATIVE
EXTERN FUNCTION LenNum( nNumber ) NATIVE
EXTERN FUNCTION Log( nValue AS NUMERIC|UNSIGNED ) NATIVE RESERVED CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Max( xValue1, xValue2 ) NATIVE RESERVED CHECKED RESULT NUMERIC|UNSIGNED|DATE CHOOSES
EXTERN FUNCTION Min( xValue1, xValue2 ) NATIVE RESERVED CHECKED RESULT NUMERIC|UNSIGNED|DATE CHOOSES
EXTERN FUNCTION Mod( nNumber, nBase ) NATIVE RESULT NUMERIC
EXTERN FUNCTION UInt64( nValue ) NATIVE CHECKED RESULT UNSIGNED
EXTERN FUNCTION Int64( nValue ) NATIVE CHECKED RESULT INTEGER
EXTERN FUNCTION Round( nValue AS NUMERIC|UNSIGNED, nDecimals AS NUMERIC|UNSIGNED ) NATIVE RESERVED CHECKED ABBREV 4 ;
   RESULT NUMERIC|UNSIGNED TOTAL
EXTERN FUNCTION Sqrt( nValue AS NUMERIC|UNSIGNED ) NATIVE RESERVED CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Str( nNumber, [nLength], [nDecimals] ) NATIVE RESERVED CHECKED RESULT STRING
EXTERN FUNCTION StrZero( nNumber, [nLength], [nDecimals] ) NATIVE RESULT STRING
EXTERN FUNCTION Val( cNumber ) NATIVE RESERVED CHECKED RESULT NUMERIC

// Math (CA-Tools): not RESERVED, so a program's own function of one of these names comes first
EXTERN FUNCTION ACos( nCosine AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION ASin( nSine AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION ATan( nTangent AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Atn2( nY AS NUMERIC|UNSIGNED, nX AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Ceiling( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT NUMERIC|UNSIGNED TOTAL
EXTERN FUNCTION Cos( nRadians AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Cosh( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Cot( nRadians AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION DToR( nDegrees AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Fact( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Floor( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT NUMERIC|UNSIGNED TOTAL
EXTERN FUNCTION Log10( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Pi() NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION RToD( nRadians AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Sign( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT INTEGER RANGE -1 TO 1 TOTAL
EXTERN FUNCTION Sin( nRadians AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Sinh( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Tan( nRadians AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL
EXTERN FUNCTION Tanh( nValue AS NUMERIC|UNSIGNED ) NATIVE CHECKED RESULT DOUBLE TOTAL

// Bits (xbase functions)
EXTERN FUNCTION BitAnd( n1 AS NUMERIC, n2 AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL
EXTERN FUNCTION BitNor( n1 AS NUMERIC, n2 AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL
EXTERN FUNCTION BitNot( n AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL
EXTERN FUNCTION BitOr( n1 AS NUMERIC, n2 AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL
EXTERN FUNCTION BitShl( n AS NUMERIC, nBits AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL
EXTERN FUNCTION BitShr( n AS NUMERIC, nBits AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL
EXTERN FUNCTION BitXor( n1 AS NUMERIC, n2 AS NUMERIC ) NATIVE CHECKED FOLD RESULT INTEGER|UNSIGNED TOTAL

// Dates
EXTERN FUNCTION CDoW( dDate ) NATIVE RESERVED CHECKED
EXTERN FUNCTION CMonth( dDate ) NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION CToD( cDate AS STRING ) NATIVE RESERVED CHECKED RESULT DATE TOTAL
EXTERN FUNCTION Date() NATIVE RESERVED CHECKED RESULT DATE TOTAL
EXTERN FUNCTION Day( dDate AS DATE ) NATIVE RESERVED CHECKED RESULT INTEGER RANGE 0 TO 31 TOTAL
EXTERN FUNCTION DoW( dDate AS DATE ) NATIVE RESERVED CHECKED RESULT INTEGER RANGE 0 TO 7 TOTAL
EXTERN FUNCTION DToC( dDate ) NATIVE RESERVED CHECKED RESULT STRING
EXTERN FUNCTION DToS( dDate ) NATIVE RESERVED CHECKED RESULT STRING
EXTERN FUNCTION ElapsedMs() NATIVE CHECKED RESULT INTEGER RANGE 0 TO 9223372036854775807 TOTAL
EXTERN FUNCTION Month( dDate AS DATE ) NATIVE RESERVED CHECKED ABBREV 4 RESULT INTEGER RANGE 0 TO 12 TOTAL
EXTERN FUNCTION Seconds() NATIVE RESERVED CHECKED ABBREV 4 RESULT NUMERIC
EXTERN FUNCTION SToD( cDate ) NATIVE RESULT DATE TOTAL
EXTERN FUNCTION Time() NATIVE RESERVED CHECKED RESULT STRING
EXTERN FUNCTION UnixTime() NATIVE CHECKED RESULT INTEGER TOTAL
EXTERN FUNCTION Year( dDate AS DATE ) NATIVE RESERVED CHECKED RESULT INTEGER TOTAL

// Errors
EXTERN FUNCTION Break( [xValue] ) NATIVE RESERVED
EXTERN FUNCTION DosError( [nNewOsCode] ) NATIVE
EXTERN FUNCTION ErrorBlock( [bNew] ) NATIVE
EXTERN FUNCTION ErrorLevel( [nNew] ) NATIVE
EXTERN FUNCTION Version() NATIVE
EXTERN FUNCTION OS() NATIVE
EXTERN FUNCTION Memory( [nExp] ) NATIVE
EXTERN FUNCTION ErrorNew() NATIVE
EXTERN FUNCTION ErrorSys() NATIVE
EXTERN FUNCTION ErrorInHandler() NATIVE
EXTERN FUNCTION Throw( [xValue] ) NATIVE

// Language, settings and runtime
EXTERN FUNCTION AltD( [nAction] ) NATIVE
EXTERN FUNCTION AMPM( cTime ) NATIVE
EXTERN FUNCTION CLIPPER520() NATIVE
EXTERN FUNCTION CLIPPER530() NATIVE
EXTERN FUNCTION DbgShadow() NATIVE
EXTERN FUNCTION IsAffirm( cAnswer ) NATIVE RESULT LOGICAL
EXTERN FUNCTION IsNegative( cAnswer ) NATIVE RESULT LOGICAL
EXTERN FUNCTION NationMsg( [nMessage] ) NATIVE RESULT STRING
EXTERN FUNCTION SysInit() NATIVE
EXTERN FUNCTION Word( nNumber ) NATIVE CHECKED
EXTERN FUNCTION _eInstVar( oObject, cVar, xValue, cType, [nSubCode] ) NATIVE
EXTERN FUNCTION _NatMsgVer() NATIVE RESULT STRING
EXTERN FUNCTION _NatSortVer() NATIVE RESULT STRING
EXTERN FUNCTION _SetVideoMode( nMode ) NATIVE
EXTERN FUNCTION Days( nSeconds ) NATIVE
EXTERN FUNCTION Do( xFunction, @... ) NATIVE
EXTERN FUNCTION ElapTime( cStart, cEnd ) NATIVE
EXTERN FUNCTION Empty( xValue ) NATIVE RESERVED CHECKED ABBREV 4 FOLD RESULT LOGICAL TOTAL
EXTERN FUNCTION Eval( bBlock, @... ) NATIVE RESERVED CHECKED
EXTERN FUNCTION MemVarBlock( cName ) NATIVE
EXTERN FUNCTION PCount() NATIVE RESERVED CHECKED ARGS ABBREV 4
EXTERN FUNCTION ProcFile( [nLevel] ) NATIVE
EXTERN FUNCTION ProcLine( [nLevel] ) NATIVE
EXTERN FUNCTION ProcName( [nLevel] ) NATIVE
EXTERN FUNCTION PValue( nArg, [xNew] ) NATIVE PARAMS
EXTERN FUNCTION Secs( cTime ) NATIVE
EXTERN FUNCTION Set( nSetting, ... ) NATIVE
EXTERN FUNCTION TString( nSeconds ) NATIVE
EXTERN FUNCTION Type( cExpression ) NATIVE RESERVED CHECKED PRIVATES
EXTERN FUNCTION ValType( xValue ) NATIVE RESERVED CHECKED ABBREV 4

// Threads and tasks (xbase functions): the objects they make answer messages (docs/concurrency.md)
EXTERN FUNCTION AtomicInt( [nValue] ) NATIVE CHECKED
EXTERN FUNCTION CancellationTokenSource( ... ) NATIVE CHECKED
EXTERN FUNCTION Channel( [nCapacity] ) NATIVE CHECKED
EXTERN FUNCTION Condition() NATIVE CHECKED
EXTERN FUNCTION Mutex() NATIVE CHECKED
EXTERN FUNCTION Semaphore( nInitial, [nMaximum] ) NATIVE CHECKED
EXTERN FUNCTION TaskCompletionSource() NATIVE CHECKED
EXTERN FUNCTION TaskDelay( nMs, [oToken] ) NATIVE CHECKED
EXTERN FUNCTION TaskFromResult( [xValue] ) NATIVE CHECKED
EXTERN FUNCTION TaskRun( bWork, ... ) NATIVE CHECKED
EXTERN FUNCTION TaskTimeout( oTask, nMs ) NATIVE CHECKED
EXTERN FUNCTION TaskUnobservedBlock( [bNew] ) NATIVE
EXTERN FUNCTION TaskWhenAll( aTasks ) NATIVE CHECKED
EXTERN FUNCTION TaskWhenAny( aTasks ) NATIVE CHECKED
EXTERN FUNCTION TaskWorkers() NATIVE CHECKED
EXTERN FUNCTION TaskYield() NATIVE CHECKED
EXTERN FUNCTION ThreadStart( bWork, ... ) NATIVE CHECKED

// Sockets (docs/concurrency.md#sockets): the Socket class (rtl/socket.prg) over the primitives of rtl/sockets.c, whose
// codes are socket.ch's
EXTERN FUNCTION Socket() NATIVE
EXTERN FUNCTION SocketErrorText( nError ) NATIVE
EXTERN FUNCTION __SocketAccept( hSocket, [nTimeout] ) NATIVE
EXTERN FUNCTION __SocketAcceptAsync( hSocket, [oToken] ) NATIVE
EXTERN FUNCTION __SocketAddress( hSocket, [lPeer] ) NATIVE
EXTERN FUNCTION __SocketBind( hSocket, [cAddress], [nPort] ) NATIVE
EXTERN FUNCTION __SocketClose( hSocket ) NATIVE
EXTERN FUNCTION __SocketConnect( hSocket, cAddress, nPort, [nTimeout] ) NATIVE
EXTERN FUNCTION __SocketConnectAsync( hSocket, cAddress, nPort, [oToken] ) NATIVE
EXTERN FUNCTION __SocketError( hSocket ) NATIVE
EXTERN FUNCTION __SocketIsOpen( hSocket ) NATIVE
EXTERN FUNCTION __SocketListen( hSocket, [nBacklog] ) NATIVE
EXTERN FUNCTION __SocketOpen( [nFamily], [nKind] ) NATIVE
EXTERN FUNCTION __SocketOption( hSocket, nOption, xValue ) NATIVE
EXTERN FUNCTION __SocketReceive( hSocket, nMax, [nTimeout], [@cAddress], [@nPort] ) NATIVE
EXTERN FUNCTION __SocketReceiveAsync( hSocket, nMax, [oToken], [lFrom] ) NATIVE
EXTERN FUNCTION __SocketResolve( cHost, [nFamily], [nKind], [@aError] ) NATIVE
EXTERN FUNCTION __SocketSend( hSocket, cData, [nTimeout], [cAddress], [nPort] ) NATIVE
EXTERN FUNCTION __SocketSendAsync( hSocket, cData, [oToken], [cAddress], [nPort] ) NATIVE
EXTERN FUNCTION __SocketShutdown( hSocket, [nHow] ) NATIVE

// Databases (work areas)
EXTERN FUNCTION AFields( [aNames], [aTypes], [aLengths], [aDecimals] ) NATIVE
EXTERN FUNCTION Alias( [nArea] ) NATIVE
EXTERN FUNCTION Bof() NATIVE RESERVED CHECKED
EXTERN FUNCTION dbAppend( [lReleaseLocks] ) NATIVE
EXTERN FUNCTION FieldBlock( cField ) NATIVE
EXTERN FUNCTION FieldWBlock( cField, nArea ) NATIVE
EXTERN FUNCTION dbClearFilter() NATIVE
EXTERN FUNCTION dbClearFil() NATIVE
EXTERN FUNCTION dbCloseAll() NATIVE
EXTERN FUNCTION dbCloseArea() NATIVE
EXTERN FUNCTION dbCommit() NATIVE
EXTERN FUNCTION dbCommitAll() NATIVE
EXTERN FUNCTION dbClearIndex() NATIVE
EXTERN FUNCTION dbClearInd() NATIVE
EXTERN FUNCTION dbClearRelation() NATIVE
EXTERN FUNCTION dbClearRel() NATIVE
EXTERN FUNCTION dbCreate( cFile, aStruct, [cDriver], [lNewArea], [cAlias] ) NATIVE
EXTERN FUNCTION dbCreateIndex( cFile, cKey, [bKey], [lUnique] ) NATIVE
EXTERN FUNCTION dbCreateInd( cFile, cKey, [bKey], [lUnique] ) NATIVE
EXTERN FUNCTION dbDelete() NATIVE
EXTERN FUNCTION dbDrop( cTable, [cIndex], [cDriver] ) NATIVE
EXTERN FUNCTION dbExists( cTable, [cIndex], [cDriver] ) NATIVE
EXTERN FUNCTION dbEval( bBlock, [bFor], [bWhile], [nNext], [nRecord], [lRest] ) NATIVE
EXTERN FUNCTION Dbf() NATIVE
EXTERN FUNCTION DBFBLOB() NATIVE
EXTERN FUNCTION DBFCDX() NATIVE
EXTERN FUNCTION DBFDBT() NATIVE
EXTERN FUNCTION dbFieldInfo( nInfo, nField, [xNew] ) NATIVE
EXTERN FUNCTION dbFileGet( nField, cFile, nMode ) NATIVE
EXTERN FUNCTION dbFilePut( nField, cFile ) NATIVE
EXTERN FUNCTION DBFFPT() NATIVE
EXTERN FUNCTION DBFMDX() NATIVE
EXTERN FUNCTION DBFMEMO() NATIVE
EXTERN FUNCTION DBFNDX() NATIVE
EXTERN FUNCTION DBFNSX() NATIVE
EXTERN FUNCTION DBFNTX() NATIVE
EXTERN FUNCTION DBFSMT() NATIVE
EXTERN FUNCTION dbFilter() NATIVE
EXTERN FUNCTION dbGoBottom() NATIVE
EXTERN FUNCTION dbGoTo( nRecord ) NATIVE
EXTERN FUNCTION dbGoTop() NATIVE
EXTERN FUNCTION dbInfo( nInfo, [xNew] ) NATIVE
EXTERN FUNCTION dbOrderInfo( nInfo, [cBag], [xOrder], [xNew] ) NATIVE
EXTERN FUNCTION dbRecall() NATIVE
EXTERN FUNCTION dbRecordInfo( nInfo, [nRecord], [xNew] ) NATIVE
EXTERN FUNCTION dbReindex() NATIVE
EXTERN FUNCTION dbRelation( [nRelation] ) NATIVE
EXTERN FUNCTION dbRename( cTable, [cIndex], [cNewName], [cDriver] ) NATIVE
EXTERN FUNCTION dbRLock( [nRecord] ) NATIVE
EXTERN FUNCTION dbRLockList() NATIVE
EXTERN FUNCTION dbRSelect( [nRelation] ) NATIVE
EXTERN FUNCTION dbRUnlock( [nRecord] ) NATIVE
EXTERN FUNCTION dbSeek( xKey, [lSoftSeek], [lLast] ) NATIVE
EXTERN FUNCTION dbSelectArea( xArea ) NATIVE
EXTERN FUNCTION dbSelectAr( xArea ) NATIVE
EXTERN FUNCTION dbSetDriver( [cDriver] ) NATIVE
EXTERN FUNCTION dbSetFilter( bCondition, [cCondition] ) NATIVE
EXTERN FUNCTION dbSetIndex( cFile ) NATIVE
EXTERN FUNCTION dbSetOrder( nOrder ) NATIVE
EXTERN FUNCTION dbSetRelation( xArea, bExpr, [cExpr], [lScoped] ) NATIVE
EXTERN FUNCTION dbSetRelat( xArea, bExpr, [cExpr], [lScoped] ) NATIVE
EXTERN FUNCTION dbSkip( [nRecords] ) NATIVE
EXTERN FUNCTION dbStruct() NATIVE
EXTERN FUNCTION dbTableExt( [cDriver] ) NATIVE
EXTERN FUNCTION dbUnlock() NATIVE
EXTERN FUNCTION dbUnlockAll() NATIVE
EXTERN FUNCTION dbUseArea( [lNewArea], [cDriver], [cName], [xAlias], [lShared], [lReadOnly] ) NATIVE
EXTERN FUNCTION Deleted() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION Delim() NATIVE
EXTERN FUNCTION Eof() NATIVE RESERVED CHECKED
EXTERN FUNCTION FCount() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION FieldGet( nField ) NATIVE
EXTERN FUNCTION FieldName( nField ) NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION FieldPos( cField ) NATIVE
EXTERN FUNCTION FieldLen( xField ) NATIVE
EXTERN FUNCTION FieldDec( xField ) NATIVE
EXTERN FUNCTION FieldType( xField ) NATIVE
EXTERN FUNCTION FieldPut( nField, xValue ) NATIVE
EXTERN FUNCTION FLock() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION Found() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION Header() NATIVE
EXTERN FUNCTION IndexExt() NATIVE
EXTERN FUNCTION IndexKey( [nOrder] ) NATIVE
EXTERN FUNCTION IndexOrd() NATIVE
EXTERN FUNCTION LastRec() NATIVE RESERVED CHECKED ABBREV 5
EXTERN FUNCTION Lock() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION LUpdate() NATIVE
EXTERN FUNCTION MemoSetSuper( [cDriver] ) NATIVE
EXTERN FUNCTION NetErr( [lNewError] ) NATIVE
EXTERN FUNCTION ordBagClear( xBag ) NATIVE
EXTERN FUNCTION ordBagExt() NATIVE
EXTERN FUNCTION ordBagName( [xOrder] ) NATIVE
EXTERN FUNCTION ordCondSet( [cFor], [bFor], [lAll], [bWhile], [bEval], [nInterval], [nStart], [nNext], [nRecord], ;
   [lRest], [lDescend], [lCompound], [lAdditive], [lCurrent], [lCustom], [lNoOptimize] ) NATIVE
EXTERN FUNCTION ordCount( [cBag] ) NATIVE
EXTERN FUNCTION ordCreate( [cBag], [cOrder], [cKey], [bKey], [lUnique] ) NATIVE
EXTERN FUNCTION ordCustom( [xOrder], [cBag], [lNew] ) NATIVE
EXTERN FUNCTION ordDescend( [xOrder], [cBag], [lDescend] ) NATIVE
EXTERN FUNCTION ordDestroy( xOrder, [cBag] ) NATIVE
EXTERN FUNCTION ordFindRec( nRecord, [lContinue] ) NATIVE
EXTERN FUNCTION ordFor( [xOrder] ) NATIVE
EXTERN FUNCTION ordIsUnique( [xOrder] ) NATIVE
EXTERN FUNCTION ordKey( [xOrder] ) NATIVE
EXTERN FUNCTION ordKeyAdd( [xOrder], [cBag], [xKey] ) NATIVE
EXTERN FUNCTION ordKeyCount( [xOrder] ) NATIVE
EXTERN FUNCTION ordKeyDel( [xOrder], [cBag], [xKey] ) NATIVE
EXTERN FUNCTION ordKeyGoto( nKeyNo ) NATIVE
EXTERN FUNCTION ordKeyNo( [xOrder] ) NATIVE
EXTERN FUNCTION ordKeyRelPos( [nNewPos] ) NATIVE
EXTERN FUNCTION ordKeyVal() NATIVE
EXTERN FUNCTION ordListAdd( cBag ) NATIVE
EXTERN FUNCTION ordListClear() NATIVE
EXTERN FUNCTION ordListRebuild() NATIVE
EXTERN FUNCTION ordName( [nOrder] ) NATIVE
EXTERN FUNCTION ordNumber( cOrder ) NATIVE
EXTERN FUNCTION ordScope( nScope, [xValue] ) NATIVE
EXTERN FUNCTION ordSetRelation( xArea, bKey, [cKey] ) NATIVE
EXTERN FUNCTION ordSetFocus( [xOrder] ) NATIVE
EXTERN FUNCTION ordSkipRaw( [nRecords] ) NATIVE
EXTERN FUNCTION ordSkipUnique( [nDirection] ) NATIVE
EXTERN FUNCTION ordWildSeek( cPattern, [lContinue], [lBackward] ) NATIVE
EXTERN FUNCTION rddInfo( nInfo, [xNew], [cDriver] ) NATIVE
EXTERN FUNCTION rddList( [nType] ) NATIVE
EXTERN FUNCTION rddRegister( cDriver, [nType] ) NATIVE
EXTERN FUNCTION RddName() NATIVE
EXTERN FUNCTION RddSetDefault( [cDriver] ) NATIVE
EXTERN FUNCTION RDDSYS() NATIVE
EXTERN FUNCTION RecCount() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION RecNo() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION RecSize() NATIVE
EXTERN FUNCTION RLock() NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION SDF() NATIVE
EXTERN FUNCTION Select( [xAlias] ) NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION SIXCDX() NATIVE
EXTERN FUNCTION Used() NATIVE
// SIx's functions of tables, memos, locks, encryption, compression and triggers (rdd/sixtables.c, rdd/six.prg)
EXTERN FUNCTION _sx_StrCompress( xValue ) NATIVE
EXTERN FUNCTION _sx_StrDecompress( xValue ) NATIVE
EXTERN FUNCTION sx_Blob2File( cFile, xField ) NATIVE
EXTERN FUNCTION sx_Compress( xValue ) NATIVE
EXTERN FUNCTION sx_dbCreate( cFile, aStruct, [cDriver] ) NATIVE
EXTERN FUNCTION sx_DbfDecrypt( [cPassword] ) NATIVE
EXTERN FUNCTION sx_DbfEncrypt( [cPassword] ) NATIVE
EXTERN FUNCTION sx_Decompress( xValue ) NATIVE
EXTERN FUNCTION sx_Decrypt( xValue, [cPassword] ) NATIVE
EXTERN FUNCTION sx_DefTrigger( nEvent, nArea, nField, [xValue] ) NATIVE
EXTERN FUNCTION sx_Encrypt( xValue, [cPassword] ) NATIVE
EXTERN FUNCTION sx_FCompress( cSource, cTarget ) NATIVE
EXTERN FUNCTION sx_FDecompress( cSource, cTarget ) NATIVE
EXTERN FUNCTION sx_File2Blob( cFile, xField, [nAction] ) NATIVE
EXTERN FUNCTION sx_GetLocks() NATIVE
EXTERN FUNCTION sx_IDType() NATIVE
EXTERN FUNCTION sx_IsDBT( [cDriver] ) NATIVE
EXTERN FUNCTION sx_IsFLocked() NATIVE
EXTERN FUNCTION sx_IsLocked( [nRecord] ) NATIVE
EXTERN FUNCTION sx_IsMyROX( [xOrder], [cBag] ) NATIVE
EXTERN FUNCTION sx_IsReadonly() NATIVE
EXTERN FUNCTION sx_IsROXLock( [xOrder], [cBag] ) NATIVE
EXTERN FUNCTION sx_IsSem( [xName] ) NATIVE
EXTERN FUNCTION sx_IsShared() NATIVE
EXTERN FUNCTION sx_KillSem( [xName] ) NATIVE
EXTERN FUNCTION sx_LockRetry( [nRetries], [cDriver] ) NATIVE
EXTERN FUNCTION sx_MakeSem( [xName] ) NATIVE
EXTERN FUNCTION sx_MemoBlk( [nSize], [cDriver] ) NATIVE
EXTERN FUNCTION sx_MemoExt( [cExtension], [cDriver] ) NATIVE
EXTERN FUNCTION sx_MemoPack( [nBlockSize], [bEval], [nEvery] ) NATIVE
EXTERN FUNCTION sx_Rlock( [xRecords] ) NATIVE
EXTERN FUNCTION sx_Rollback( [nArea] ) NATIVE
EXTERN FUNCTION sx_ROXLock( [xOrder], [cBag] ) NATIVE
EXTERN FUNCTION sx_ROXUnlock( [xOrder], [cBag] ) NATIVE
EXTERN FUNCTION sx_SetMemoBlock( [nSize], [cDriver] ) NATIVE
EXTERN FUNCTION sx_SetPass( [xPassword], [xMode], [cDriver], [nConnection] ) NATIVE
EXTERN FUNCTION sx_SetTrigger( [nAction], [cTrigger], [cDriver] ) NATIVE
EXTERN FUNCTION sx_TableName() NATIVE
EXTERN FUNCTION sx_TableType() NATIVE
EXTERN FUNCTION sx_Unlock( [xRecords] ) NATIVE
EXTERN FUNCTION sx_VFGet( [cExpression], [nLength] ) NATIVE
EXTERN FUNCTION sx_VSigLen( [xField] ) NATIVE
EXTERN FUNCTION __AbstractMethod( cMember ) NATIVE
EXTERN FUNCTION __AreaEval( xArea, bBlock ) NATIVE
EXTERN FUNCTION _DBF() NATIVE
EXTERN FUNCTION _DBFCDX() NATIVE
EXTERN FUNCTION _dtxCondSet( [cFor], [bFor] ) NATIVE
EXTERN FUNCTION __dbApp( cFile, [aFields], [bFor], [bWhile], [nNext], [nRecord], [lRest], [cDriver], [nConnection], ;
   [cCodePage], [xDelimiter] ) NATIVE
EXTERN FUNCTION __dbContinue() NATIVE
EXTERN FUNCTION __dbCopy( cFile, [aFields], [bFor], [bWhile], [nNext], [nRecord], [lRest], [cDriver], [nConnection], ;
   [cCodePage], [xDelimiter] ) NATIVE
EXTERN FUNCTION __dbCopyStruct( cFile, [aFields] ) NATIVE
EXTERN FUNCTION __dbCopyXStruct( cFile ) NATIVE
EXTERN FUNCTION __dbCreate( cFile, [cFrom], [cDriver], [lNew], [cAlias] ) NATIVE
EXTERN FUNCTION __dbDelim( lExport, cFile, [xDelimiter], [aFields], [bFor], [bWhile], [nNext], [nRecord], [lRest], ;
   [cCodePage] ) NATIVE
EXTERN FUNCTION __dbJoin( cAlias, cFile, [aFields], [bFor], [cDriver] ) NATIVE
EXTERN FUNCTION __dbLocate( [bFor], [bWhile], [nNext], [nRecord], [lRest] ) NATIVE
EXTERN FUNCTION __dbPack() NATIVE
EXTERN FUNCTION __dbPageCache( [nBudget] ) NATIVE
EXTERN FUNCTION __dbSDF( lExport, cFile, [aFields], [bFor], [bWhile], [nNext], [nRecord], [lRest], [cCodePage] ) NATIVE
EXTERN FUNCTION __dbShown() NATIVE
EXTERN FUNCTION __dbSkipRows( nRows, [bShown], [lPastEnd], [bLast] ) NATIVE
EXTERN FUNCTION __dbSort( cFile, [aKeys], [bFor], [bWhile], [nNext], [nRecord], [lRest], [cDriver] ) NATIVE
EXTERN FUNCTION __dbSortTo( cFile, [cDriver], [aKeys], [bFor], [bWhile], [nNext], [nRecord], [lRest] ) NATIVE
EXTERN FUNCTION __dbTotal( cFile, [xKey], [aFields], [bFor], [bWhile], [nNext], [nRecord], [lRest], [cDriver] ) NATIVE
EXTERN FUNCTION __dbTotalTo( cFile, [cDriver], [bKey], [aSums], [bFor], [bWhile], [nNext], [nRecord], [lRest] ) NATIVE
EXTERN FUNCTION __dbTrans( nTarget, aFields, [bFor], [bWhile], [nNext], [nRecord], [lRest] ) NATIVE
EXTERN FUNCTION __dbTransOpen( cFile, [cDriver], [lCreate], [aStruct], [xDelimiter] ) NATIVE
EXTERN FUNCTION __dbUpdate( cAlias, bKey, [lRandom], [bReplace] ) NATIVE
EXTERN FUNCTION __dbUsed( cOperation ) NATIVE
EXTERN FUNCTION __LabelForm( cForm, [lPrinter], [cToFile], [lNoConsole], [bFor], [bWhile], [nNext], [nRecord], ;
   [lRest], [lSample] ) NATIVE
EXTERN FUNCTION __ReportForm( cForm, [lPrinter], [cToFile], [lNoConsole], [bFor], [bWhile], [nNext], [nRecord], ;
   [lRest], [lPlain], [cHeading], [lNoEject], [lSummary] ) NATIVE
EXTERN FUNCTION __dbList( [lOff], [abList], [lAll], [bFor], [bWhile], [nNext], [nRecord], [lRest], [lToPrint], ;
   [cToFile] ) NATIVE
EXTERN FUNCTION __dbZap() NATIVE

// HiPer-SEEK full-text indexes (rdd/hsx.c, docs/rdd.md#hiper-seek-indexes), and their CA-Clipper names (cfts*)
EXTERN FUNCTION hs_Add( nHandle, [xExpr], [lDeleted] ) NATIVE
EXTERN FUNCTION hs_Close( nHandle ) NATIVE
EXTERN FUNCTION hs_Create( cFile, [nBufSize], [nKeySize], [lCase], [nFilter], [xExpr] ) NATIVE
EXTERN FUNCTION hs_Delete( nHandle, nRecord ) NATIVE
EXTERN FUNCTION hs_Filter( xIndex, [cValue], [xVerify], [nBufSize], [nOpenMode] ) NATIVE
EXTERN FUNCTION hs_IfDel( nHandle, nRecord ) NATIVE
EXTERN FUNCTION hs_Index( cFile, xExpr, [nKeySize], [nOpenMode], [nBufSize], [lCase], [nFilter] ) NATIVE
EXTERN FUNCTION hs_KeyCount( nHandle ) NATIVE
EXTERN FUNCTION hs_Next( nHandle ) NATIVE
EXTERN FUNCTION hs_Open( cFile, [nBufSize], [nOpenMode] ) NATIVE
EXTERN FUNCTION hs_Replace( nHandle, xExpr, nRecord, [lDeleted] ) NATIVE
EXTERN FUNCTION hs_Set( nHandle, cValue ) NATIVE
EXTERN FUNCTION hs_Undelete( nHandle, nRecord ) NATIVE
EXTERN FUNCTION hs_Verify( xHandle, [xSource], [xValue], [xType] ) NATIVE
EXTERN FUNCTION hs_Version() NATIVE
EXTERN FUNCTION cftsAdd( nHandle, [xExpr], [lDeleted] ) NATIVE
EXTERN FUNCTION cftsClose( nHandle ) NATIVE
EXTERN FUNCTION cftsCrea( cFile, [nBufSize], [nKeySize], [lCase], [nFilter], [xExpr] ) NATIVE
EXTERN FUNCTION cftsDelete( nHandle, nRecord ) NATIVE
EXTERN FUNCTION cftsIfDel( nHandle, nRecord ) NATIVE
EXTERN FUNCTION cftsNext( nHandle ) NATIVE
EXTERN FUNCTION cftsOpen( cFile, [nBufSize], [nOpenMode] ) NATIVE
EXTERN FUNCTION cftsRecN( nHandle ) NATIVE
EXTERN FUNCTION cftsReplac( nHandle, xExpr, nRecord, [lDeleted] ) NATIVE
EXTERN FUNCTION cftsSet( nHandle, cValue ) NATIVE
EXTERN FUNCTION cftsUndel( nHandle, nRecord ) NATIVE
EXTERN FUNCTION cftsVeri( xHandle, [xSource], [xValue], [xType] ) NATIVE
EXTERN FUNCTION cftsVers() NATIVE
// Databases: SIx 3's functions of orders, keys and drivers (rdd/sixorders.prg, rdd/sixorders.c; docs/rdd.md)
EXTERN FUNCTION rdd_Count() NATIVE
EXTERN FUNCTION rdd_Info( [xDriver] ) NATIVE
EXTERN FUNCTION rdd_Name( nDriver ) NATIVE
EXTERN FUNCTION sxChar( [nLength], [@xValue] ) NATIVE
EXTERN FUNCTION sxDate( [@xValue] ) NATIVE
EXTERN FUNCTION sxLog( [@xValue] ) NATIVE
EXTERN FUNCTION sxNum( [@xValue] ) NATIVE
EXTERN FUNCTION sx_AutoOpen( [lOpen], [cDriver] ) NATIVE
EXTERN FUNCTION sx_AutoShare( [lShare], [cDriver] ) NATIVE
EXTERN FUNCTION sx_Chill( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_ClearOrder( xBag ) NATIVE
EXTERN FUNCTION sx_ClrScope( [nScope] ) NATIVE
EXTERN FUNCTION sx_Descend( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_DToP( dDate ) NATIVE
EXTERN FUNCTION sx_Error() NATIVE
EXTERN FUNCTION sx_FileOrder() NATIVE
EXTERN FUNCTION sx_FindRec( nRecord, [lContinue] ) NATIVE
EXTERN FUNCTION sx_FNameParser( cFile, [lPath], [lExtension] ) NATIVE
EXTERN FUNCTION sx_Freeze( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_I_IndexName() NATIVE
EXTERN FUNCTION sx_I_TagName() NATIVE
EXTERN FUNCTION sx_IndexCount() NATIVE
EXTERN FUNCTION sx_IndexName( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_IndexType( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_IniHeader( cSection, [nArea] ) NATIVE
EXTERN FUNCTION sx_IsReindex() NATIVE
EXTERN FUNCTION sx_KeyAdd( [xTag], [xBag], [xKey] ) NATIVE
EXTERN FUNCTION sx_KeyCount( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_KeyData( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_KeyDrop( [xTag], [xBag], [xKey] ) NATIVE
EXTERN FUNCTION sx_KeyGoto( [xTag], [xBag], [nKeyNo] ) NATIVE
EXTERN FUNCTION sx_KeyNo( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_KeysIncluded() NATIVE
EXTERN FUNCTION sx_KeySkip( [nRecords] ) NATIVE
EXTERN FUNCTION sx_KillTag( xTag, [xBag] ) NATIVE
EXTERN FUNCTION sx_PToD( cPacked ) NATIVE
EXTERN FUNCTION sx_SeekLast( xKey, [lSoftSeek] ) NATIVE
EXTERN FUNCTION sx_SetFileOrd( [nBag] ) NATIVE
EXTERN FUNCTION sx_SetScope( nScope, [xValue] ) NATIVE
EXTERN FUNCTION sx_SetTag( xTag, [xBag] ) NATIVE
EXTERN FUNCTION sx_SetTurbo( [lOn], [cDriver] ) NATIVE
EXTERN FUNCTION sx_SkipUnique( [nDirection] ) NATIVE
EXTERN FUNCTION sx_SlimFast( cExpression ) NATIVE
EXTERN FUNCTION sx_SortOption( [lUseCurrent] ) NATIVE
EXTERN FUNCTION sx_Step() NATIVE
EXTERN FUNCTION sx_StrXCheck( [lStrict], [cDriver] ) NATIVE
EXTERN FUNCTION sx_TagCount( [xBag] ) NATIVE
EXTERN FUNCTION sx_TagInfo( [cBag] ) NATIVE
EXTERN FUNCTION sx_TagNo( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_TagOrder( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_Tags( [xBag] ) NATIVE
EXTERN FUNCTION sx_TagUnique( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_Thermometer( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_TurboArea( [lOn] ) NATIVE
EXTERN FUNCTION sx_Version( [nType] ) NATIVE
EXTERN FUNCTION sx_Warm( [xTag], [xBag] ) NATIVE
EXTERN FUNCTION sx_WildMatch( cPattern, cValue ) NATIVE
EXTERN FUNCTION sx_WildSeek( cPattern, [lContinue] ) NATIVE
EXTERN FUNCTION _sx_IniInit( [nArea] ) NATIVE
EXTERN FUNCTION _sxOpenInit( nArea, [lShared], [lReadOnly], [cAlias] ) NATIVE
EXTERN FUNCTION __sxBagDrop( cPath ) NATIVE
EXTERN FUNCTION __sxBagOrders( cBag ) NATIVE
EXTERN FUNCTION __sxBags() NATIVE
EXTERN FUNCTION __sxIni( nArea, [hSections] ) NATIVE
EXTERN FUNCTION __sxOrderMode( nOrder, [nMode] ) NATIVE

// Files, directories and environment
EXTERN FUNCTION ADir( cSpec, [aNames], [aSizes], [aDates], [aTimes], [aAttributes] ) NATIVE
EXTERN FUNCTION CurDir( [cDrive] ) NATIVE
EXTERN FUNCTION DefPath() NATIVE
EXTERN FUNCTION DirChange( cDirectory ) NATIVE
EXTERN FUNCTION Directory( [cSpec], [cAttributes] ) NATIVE
EXTERN FUNCTION DirRemove( cDirectory ) NATIVE
EXTERN FUNCTION DiskChange( cDrive ) NATIVE
EXTERN FUNCTION DiskName() NATIVE
EXTERN FUNCTION DiskSpace( [nDrive] ) NATIVE
EXTERN FUNCTION FClose( nHandle ) NATIVE
EXTERN FUNCTION FCreate( cFile, [nAttribute] ) NATIVE
EXTERN FUNCTION FErase( cFile ) NATIVE
EXTERN FUNCTION FError() NATIVE
EXTERN FUNCTION File( cSpec ) NATIVE
EXTERN FUNCTION FOpen( cFile, [nMode] ) NATIVE
EXTERN FUNCTION FOpenRegular( cFile, [cRoot], [lLinked] ) NATIVE
EXTERN FUNCTION FRead( nHandle, @cBuffer, nBytes ) NATIVE
EXTERN FUNCTION FReadStr( nHandle, nBytes ) NATIVE
EXTERN FUNCTION FRename( cOld, cNew ) NATIVE
EXTERN FUNCTION FSeek( nHandle, nOffset, [nOrigin] ) NATIVE
EXTERN FUNCTION FSetDevMod( nHandle, nMode ) NATIVE
EXTERN FUNCTION FWrite( nHandle, cBuffer, [nBytes] ) NATIVE
EXTERN FUNCTION GetEnv( [cName] ) NATIVE
EXTERN FUNCTION GetE( [cName] ) NATIVE
EXTERN FUNCTION IsDisk( cDrive ) NATIVE
EXTERN FUNCTION MakeDir( cDirectory ) NATIVE
EXTERN FUNCTION MemoRead( cFile ) NATIVE
EXTERN FUNCTION MemoWrit( cFile, cText ) NATIVE
EXTERN FUNCTION NetName() NATIVE
EXTERN FUNCTION __CopyFile( cSource, cTarget ) NATIVE
EXTERN FUNCTION __Dir( [cSpec] ) NATIVE
EXTERN FUNCTION __Run( [cCommand] ) NATIVE

// The screen (docs/terminal.md)
EXTERN FUNCTION Col() NATIVE RESERVED CHECKED RESULT INTEGER TOTAL
EXTERN FUNCTION ColorSelect( nPair ) NATIVE
EXTERN FUNCTION DevOut( xValue, [cColor] ) NATIVE
EXTERN FUNCTION DevOutPict( xValue, cPicture, [cColor] ) NATIVE
EXTERN FUNCTION DevPos( nRow, nCol ) NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION DispBegin() NATIVE
EXTERN FUNCTION DispBox( nTop, nLeft, nBottom, nRight, [cnFrame], [cColor] ) NATIVE
EXTERN FUNCTION DispCount() NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION DispEnd() NATIVE
EXTERN FUNCTION DispOut( xValue, [cColor] ) NATIVE
EXTERN FUNCTION DispOutAt( nRow, nCol, xValue, [cColor] ) NATIVE
EXTERN FUNCTION GetClrBack( cColor ) NATIVE
EXTERN FUNCTION GetClrFore( cColor ) NATIVE
EXTERN FUNCTION GetClrPair( cColor, nPair ) NATIVE
EXTERN FUNCTION GetPairLen( cColor, nPair ) NATIVE
EXTERN FUNCTION GetPairPos( cColor, nPair ) NATIVE
EXTERN FUNCTION IsColor() NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION IsDefColor() NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION MaxCol() NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION MaxRow() NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION NoSnow( [lOn] ) NATIVE
EXTERN FUNCTION RestScreen( [nTop], [nLeft], [nBottom], [nRight], [cScreen] ) NATIVE
EXTERN FUNCTION Row() NATIVE RESERVED CHECKED RESULT INTEGER TOTAL
EXTERN FUNCTION SaveScreen( [nTop], [nLeft], [nBottom], [nRight] ) NATIVE
EXTERN FUNCTION Scroll( [nTop], [nLeft], [nBottom], [nRight], [nVertical], [nHorizontal] ) NATIVE
EXTERN FUNCTION SetBlink( [lBlink] ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION SetClrPair( cColor, nPair, cPair ) NATIVE
EXTERN FUNCTION SetColor( [cColors] ) NATIVE RESULT STRING TOTAL
EXTERN FUNCTION SetCursor( [nShape] ) NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION SetMode( [nRows], [nCols] ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION SetPos( nRow, nCol ) NATIVE RESERVED CHECKED ABBREV 4
EXTERN FUNCTION SetPosBS() NATIVE
EXTERN FUNCTION WindowResizable( [lOn] ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION WindowTitle( [cTitle] ) NATIVE RESULT STRING TOTAL
EXTERN FUNCTION _GetNumCol( cColor ) NATIVE
EXTERN FUNCTION _IsGraphic() NATIVE

// GET and READ (docs/terminal.md#get-and-read); Get() is the class of GET's objects
EXTERN FUNCTION Accelerator( aGetList, nKey, [aMsg] ) NATIVE
EXTERN FUNCTION EraseGetMsg( [oGet], [aMsg] ) NATIVE
EXTERN FUNCTION Get() NATIVE
EXTERN FUNCTION GetActive( [oGet] ) NATIVE
EXTERN FUNCTION GetApplyKey( oGet, nKey, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ) NATIVE
EXTERN FUNCTION GetDoSetKey( bKey, oGet ) NATIVE
EXTERN FUNCTION GetNew( [nRow], [nCol], [bBlock], [cName], [cPicture], [cColorSpec] ) NATIVE
EXTERN FUNCTION GetPostValidate( oGet ) NATIVE
EXTERN FUNCTION GetPreValidate( oGet ) NATIVE
EXTERN FUNCTION GetReader( oGet, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ) NATIVE
EXTERN FUNCTION GUIApplyKey( oGet, oControl, aGetList, nKey, [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], ;
                            [cMsgColor] ) NATIVE
EXTERN FUNCTION GUIPostValidate( oGet, oControl ) NATIVE
EXTERN FUNCTION GUIPreValidate( oGet, oControl ) NATIVE
EXTERN FUNCTION GUIReader( oGet, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ) NATIVE
EXTERN FUNCTION HitTest( aGetList, nRow, nCol, [aMsg] ) NATIVE
EXTERN FUNCTION RangeCheck( oGet, xValue, xLower, xUpper ) NATIVE
EXTERN FUNCTION ReadExit( [lExit] ) NATIVE
EXTERN FUNCTION ReadFormat( [bFormat] ) NATIVE
EXTERN FUNCTION ReadInsert( [lInsert] ) NATIVE
EXTERN FUNCTION ReadKill( [lKill] ) NATIVE
EXTERN FUNCTION ReadKey() NATIVE
EXTERN FUNCTION ReadModal( aGetList, [nPos], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ) NATIVE
EXTERN FUNCTION ReadStats( nItem, [xNew] ) NATIVE
EXTERN FUNCTION ReadUpdated( [lUpdated] ) NATIVE
EXTERN FUNCTION ReadVar() NATIVE
EXTERN FUNCTION ShowGetMsg( [oGet], [aMsg] ) NATIVE
EXTERN FUNCTION ShowMsg( [aMsg], [lMode] ) NATIVE
EXTERN FUNCTION TBApplyKey( oGet, oBrowse, aGetList, nKey, [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], ;
                           [cMsgColor] ) NATIVE
EXTERN FUNCTION TBReader( oGet, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ) NATIVE
EXTERN FUNCTION Updated() NATIVE
EXTERN FUNCTION _CheckBox_( xValue, [cCaption], [cMessage], [cColor], [bFocus], [bState], [cStyle], [aBitmaps] ) NATIVE
EXTERN FUNCTION _ListBox_( nTop, nLeft, nBottom, nRight, xValue, aItems, [cCaption], [cMessage], [cColor], [bFocus], ;
                          [bState], [lDropDown], [lScrollBar], [cBitmap] ) NATIVE
EXTERN FUNCTION _PushButt_( [cCaption], [cMessage], [cColor], [bFocus], [bState], [cStyle], [nSizeX], [nSizeY], ;
                           [nCapXOff], [nCapYOff], [cBitmap], [nBmpXOff], [nBmpYOff] ) NATIVE
EXTERN FUNCTION _RadioGrp_( nTop, nLeft, nBottom, nRight, xValue, aButtons, [cCaption], [cMessage], [cColor], ;
                           [bFocus], [cStyle] ) NATIVE

// Dialogs, menus, browses and the editor (docs/terminal.md#alert, #achoice, #prompt-and-menu-to, #tbrowse, #dbedit,
// #browse, #memoedit); TBrowse() and TBColumn() are the classes of the browses' objects
EXTERN FUNCTION AChoice( nTop, nLeft, nBottom, nRight, acItems, [xSelectable], [cUserFunction], [nInitial], ;
                         [nWindowRow] ) NATIVE
EXTERN FUNCTION Alert( xMessage, [aOptions], [cColor] ) NATIVE
EXTERN FUNCTION __AtPrompt( nRow, nCol, xPrompt, [xMessage] ) NATIVE
EXTERN FUNCTION __MenuTo( bVar, cName ) NATIVE
EXTERN FUNCTION __MenuVar( [cName] ) NATIVE
EXTERN FUNCTION Browse( [nTop], [nLeft], [nBottom], [nRight] ) NATIVE
EXTERN FUNCTION dbEdit( [nTop], [nLeft], [nBottom], [nRight], [acColumns], [cUserFunction], [xPictures], ;
                        [xHeadings], [xHeadSeps], [xColSeps], [xFootSeps], [xFootings] ) NATIVE
EXTERN FUNCTION MemoEdit( [cString], [nTop], [nLeft], [nBottom], [nRight], [lEditMode], [xUserFunction], ;
                          [nLineLength], [nTabSize], [nTextBufferRow], [nTextBufferColumn], [nWindowRow], ;
                          [nWindowColumn] ) NATIVE
EXTERN FUNCTION TApplyKey( nKey, oBrowse ) NATIVE
EXTERN FUNCTION TBAddCol( aInfo, aColumn ) NATIVE
EXTERN FUNCTION TBBBlock( aInfo, [bBottom] ) NATIVE
EXTERN FUNCTION TBClose( aInfo ) NATIVE
EXTERN FUNCTION TBColumn() NATIVE
EXTERN FUNCTION TBColumnNew( [cHeading], [bBlock] ) NATIVE
EXTERN FUNCTION TBCreate( xOwner, [nTop], [nLeft], [nBottom], [nRight], [cColorSpec], [cBorder], [lAppend], ;
                          [lUpdate] ) NATIVE
EXTERN FUNCTION TBDelCol( aInfo, nPos ) NATIVE
EXTERN FUNCTION TBDisplay( aInfo, [lAgain] ) NATIVE
EXTERN FUNCTION TBEditCell( oBrowse, nKey ) NATIVE
EXTERN FUNCTION TBFBlock( aInfo, [bFilter] ) NATIVE
EXTERN FUNCTION TBGoBot( aInfo ) NATIVE
EXTERN FUNCTION TBGoTop( aInfo ) NATIVE
EXTERN FUNCTION TBInsCol( aInfo, aColumn, nPos ) NATIVE
EXTERN FUNCTION TBModal( oBrowse ) NATIVE
EXTERN FUNCTION TBMouse( oBrowse, nRow, nCol ) NATIVE
EXTERN FUNCTION TBrowse() NATIVE
EXTERN FUNCTION TBrowseDB( [nTop], [nLeft], [nBottom], [nRight] ) NATIVE
EXTERN FUNCTION TBrowseNew( [nTop], [nLeft], [nBottom], [nRight] ) NATIVE
EXTERN FUNCTION TBSBlock( aInfo, [bSeek] ) NATIVE
EXTERN FUNCTION TBSkip( aInfo, nRows ) NATIVE

// Clipper 5.3's controls, their default colors and the menus (docs/terminal.md#controls, #menus); CheckBoxControl(),
// PopUpMenu(), TopBarMenu() and the others are their classes
EXTERN FUNCTION ApplyDefau( cColor, ... ) NATIVE
EXTERN FUNCTION ButtnDefCo( cColor ) NATIVE
EXTERN FUNCTION CheckBox( nRow, nCol, [cCaption] ) NATIVE
EXTERN FUNCTION CheckBoxControl() NATIVE
EXTERN FUNCTION CheckDefCo( cColor ) NATIVE
EXTERN FUNCTION ComboDefCo( cColor ) NATIVE
EXTERN FUNCTION IsQuick( oMenu, nKey, [@nId] ) NATIVE
EXTERN FUNCTION IsShortcut( oMenu, nKey, [@nId] ) NATIVE
EXTERN FUNCTION ListBDefCo( cColor ) NATIVE
EXTERN FUNCTION ListBox( nTop, nLeft, nBottom, nRight, [lDropDown] ) NATIVE
EXTERN FUNCTION ListBoxControl() NATIVE
EXTERN FUNCTION MenuDefCol( cColor ) NATIVE
EXTERN FUNCTION MenuItem( cCaption, [xData], [nShortcut], [cMessage], [nId] ) NATIVE
EXTERN FUNCTION MenuItemControl() NATIVE
EXTERN FUNCTION MenuModal( oTopBar, nSelection, [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ) NATIVE
EXTERN FUNCTION PopUp( [nTop], [nLeft], [nBottom], [nRight] ) NATIVE
EXTERN FUNCTION PopUpMenu() NATIVE
EXTERN FUNCTION PushButton( nRow, nCol, [cCaption] ) NATIVE
EXTERN FUNCTION PushButtonControl() NATIVE
EXTERN FUNCTION RadGrDefCo( cColor ) NATIVE
EXTERN FUNCTION RadioButto( nRow, nCol, [cCaption] ) NATIVE
EXTERN FUNCTION RadioButton( nRow, nCol, [cCaption] ) NATIVE
EXTERN FUNCTION RadioButtonControl() NATIVE
EXTERN FUNCTION RadioGroup( nTop, nLeft, nBottom, nRight ) NATIVE
EXTERN FUNCTION RadioGroupControl() NATIVE
EXTERN FUNCTION RadItDefCo( cColor ) NATIVE
EXTERN FUNCTION ScrollBar( nStart, nEnd, nOffset, [bSBlock], [nOrient] ) NATIVE
EXTERN FUNCTION ScrollBarControl() NATIVE
EXTERN FUNCTION TopBar( nRow, nLeft, nRight ) NATIVE
EXTERN FUNCTION TopBarMenu() NATIVE

// The keyboard (docs/terminal.md#keys-and-events)
EXTERN FUNCTION FKLabel( nFunction ) NATIVE
EXTERN FUNCTION FKMax() NATIVE
EXTERN FUNCTION Inkey( [nSeconds], [nMask] ) NATIVE RESERVED CHECKED
EXTERN FUNCTION LastKey() NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION NextKey( [nMask] ) NATIVE
EXTERN FUNCTION SetCancel( [lCancel] ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION SetKey( nKey, [bAction] ) NATIVE
EXTERN FUNCTION SetTypeahead( [nSize] ) NATIVE
EXTERN FUNCTION Tone( nFrequency, [nDuration] ) NATIVE

// The base class of a terminal driver written in xBase, and the terminal it may use
// (docs/terminal.md#drivers-written-in-xbase)
EXTERN FUNCTION TerminalDriver() NATIVE
EXTERN FUNCTION TerminalDevice() NATIVE
EXTERN FUNCTION ConsoleDevice() NATIVE
EXTERN FUNCTION TerminalInUse() NATIVE

// The mouse (docs/terminal.md#the-mouse)
EXTERN FUNCTION MCol() NATIVE
EXTERN FUNCTION MDblClk( [nMilliseconds] ) NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION MHide() NATIVE
EXTERN FUNCTION MLeftDown() NATIVE
EXTERN FUNCTION MMiddleDown() NATIVE
EXTERN FUNCTION MPresent() NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION MRestState( cState ) NATIVE
EXTERN FUNCTION MRightDown() NATIVE
EXTERN FUNCTION MRow() NATIVE
EXTERN FUNCTION MSaveState() NATIVE
EXTERN FUNCTION MSetBounds( [nTop], [nLeft], [nBottom], [nRight] ) NATIVE
EXTERN FUNCTION MSetCursor( [lVisible] ) NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION MSetPos( nRow, nCol ) NATIVE
EXTERN FUNCTION MShow( [nShapeOrCol], [nRow], [lPixels] ) NATIVE RESULT INTEGER TOTAL

// Console and standard streams
EXTERN FUNCTION OutErr( ... ) NATIVE
EXTERN FUNCTION OutStd( ... ) NATIVE
EXTERN FUNCTION QOut( ... ) NATIVE
EXTERN FUNCTION QQOut( ... ) NATIVE

// Internal functions used by std.ch commands, by tests and by the runtime's xBase code
EXTERN FUNCTION __Accept( [xPrompt] ) NATIVE
EXTERN FUNCTION __AcceptStr() NATIVE
EXTERN FUNCTION __AltKeyChar( nKey ) NATIVE
EXTERN FUNCTION __ApplyDefaults( cColor, aDefaults ) NATIVE
EXTERN FUNCTION __ArgError( nSubCode, [lSubstitute] ) NATIVE ARGS
EXTERN FUNCTION __AwaitEach( xSource ) NATIVE
EXTERN FUNCTION __AwaitEachAwaits( oEnumerator ) NATIVE
EXTERN FUNCTION __AwaitEachKey( oEnumerator, nPosition ) NATIVE
EXTERN FUNCTION __BoxHit( nRow, nCol, nTop, nLeft, nBottom, nRight ) NATIVE
EXTERN FUNCTION __Break( [xValue] ) NATIVE
EXTERN FUNCTION __CapLength( cCaption ) NATIVE
EXTERN FUNCTION __CaptionKey( cCaption ) NATIVE
EXTERN FUNCTION __CaptionKeyShow( nRow, nCol, cCaption, cKeyColor ) NATIVE
EXTERN FUNCTION __CaptionShow( nRow, nCol, cCaption, cColor, cKeyColor ) NATIVE
EXTERN FUNCTION __CaptionText( cCaption ) NATIVE
EXTERN FUNCTION __ColorInverse( cColor ) NATIVE RESULT STRING TOTAL
EXTERN FUNCTION __ColorPair( nPair ) NATIVE
EXTERN FUNCTION __ColorWritten( cPair ) NATIVE RESULT STRING TOTAL
EXTERN FUNCTION __CallLines( [oError] ) NATIVE
EXTERN FUNCTION __CancelKey( lHeld ) NATIVE
EXTERN FUNCTION __CloseKey( lHeld ) NATIVE
EXTERN FUNCTION __ConsoleWrite( lNewLine, ... ) NATIVE
EXTERN FUNCTION __ControlError( cClass ) NATIVE
EXTERN FUNCTION __DbfHeader( cFile ) NATIVE
EXTERN FUNCTION __DirScan( [cSpec] ) NATIVE
EXTERN FUNCTION __Dispose( xValue ) NATIVE
EXTERN FUNCTION __FilePlaces( cName, [cExt] ) NATIVE
EXTERN FUNCTION __GcCollect( [lYoung] ) NATIVE
EXTERN FUNCTION __GcMemory() NATIVE
EXTERN FUNCTION __GetArray( bBase, cName, aSubscripts, [cPicture], [bValid], [bWhen] ) NATIVE
EXTERN FUNCTION __GetControl( bBlock, cName, [bValid], [bWhen] ) NATIVE
EXTERN FUNCTION __GetVar( bBlock, cName, [cPicture], [bValid], [bWhen] ) NATIVE
EXTERN FUNCTION __IsCollection( xValue ) NATIVE
EXTERN FUNCTION __KeyChar( xKey ) NATIVE
EXTERN FUNCTION __KeyText( nKey ) NATIVE
EXTERN FUNCTION __Keyboard( [xKeys] ) NATIVE
EXTERN FUNCTION __KeyboardTyped() NATIVE
EXTERN FUNCTION __KeyKind() NATIVE RESULT INTEGER TOTAL
EXTERN FUNCTION __LanguageCurrent() NATIVE
EXTERN FUNCTION __LanguageTexts( cId ) NATIVE
EXTERN FUNCTION __MemClear() NATIVE
EXTERN FUNCTION __MemNamesInUse( [lLetGo] ) NATIVE
EXTERN FUNCTION __MemRelease( ... ) NATIVE
EXTERN FUNCTION __MemReleaseAll( cSkeleton, lLike ) NATIVE PRIVATES
EXTERN FUNCTION __MemRestore( cFile, [lAdditive] ) NATIVE PRIVATES
EXTERN FUNCTION __MemSave( cFile, [cSkeleton], [lLike] ) NATIVE
EXTERN FUNCTION __PairsOf( cColors, nPairs ) NATIVE
EXTERN FUNCTION __Quit() NATIVE
EXTERN FUNCTION __ScreenBack() NATIVE
EXTERN FUNCTION __ScreenChanged( [lWhole], [aFrame] ) NATIVE
EXTERN FUNCTION __ScreenDump() NATIVE
EXTERN FUNCTION __ScreenCells( cText ) NATIVE
EXTERN FUNCTION __ScreenLeft( cText, nCells ) NATIVE RESULT STRING
EXTERN FUNCTION __ScreenPad( cText, nCells ) NATIVE RESULT STRING
EXTERN FUNCTION __Scoreboard( cText, [nCol], [lMove] ) NATIVE
EXTERN FUNCTION __ScreenKeep() NATIVE
EXTERN FUNCTION __SetFormat( [bFormat] ) NATIVE
EXTERN FUNCTION __SetFunction( nFunction, [cText] ) NATIVE
EXTERN FUNCTION __Split( cText, cSeparator ) NATIVE
EXTERN FUNCTION __BlockTree( bBlock ) NATIVE
EXTERN FUNCTION __CallWith( xFunction, [aArgs] ) NATIVE
EXTERN FUNCTION __SendWith( xValue, cMessage, [aArgs] ) NATIVE
EXTERN FUNCTION __Affix( cText, cPart, lEnd ) NATIVE
EXTERN FUNCTION __RangeCount( nRest, [nCount] ) NATIVE RESULT INTEGER RANGE 0 TO 9223372036854775807 TOTAL
EXTERN FUNCTION __RangeStart( nLen, [nStart] ) NATIVE RESULT INTEGER RANGE 0 TO 9223372036854775807 TOTAL
EXTERN FUNCTION __ScanValue( xTarget, xSearch, nStart, nCount ) NATIVE
EXTERN FUNCTION __Synchronize( oMutex ) NATIVE
EXTERN FUNCTION __TermRegister( oDriver, cName, [lDefault], [lKeep] ) NATIVE
EXTERN FUNCTION __TermFrame() NATIVE
EXTERN FUNCTION __TermCanAsk() NATIVE RESULT LOGICAL TOTAL
EXTERN FUNCTION __TermQuestion( lTake ) NATIVE
EXTERN FUNCTION __TermWholeScreen( oDriver ) NATIVE
EXTERN FUNCTION __TermPostKey( oDriver, nKey, [nKind] ) NATIVE
EXTERN FUNCTION __TermPostMouse( oDriver, nAction, nButton, nRow, nCol ) NATIVE
EXTERN FUNCTION __TermResized( oDriver, nRows, nCols ) NATIVE
EXTERN FUNCTION __TtyOpen() NATIVE
EXTERN FUNCTION __TtyClose() NATIVE
EXTERN FUNCTION __TtyMode( nMode, [cEnter], [cStop], [cEnd] ) NATIVE
EXTERN FUNCTION __TtySize() NATIVE
EXTERN FUNCTION __TtyErase() NATIVE
EXTERN FUNCTION __TtyErrorIsTerminal() NATIVE
EXTERN FUNCTION __TtyEvents() NATIVE
EXTERN FUNCTION __TtyRead( [nMilliseconds] ) NATIVE
EXTERN FUNCTION __TtyWrite( cBytes ) NATIVE
EXTERN FUNCTION __ConsoleOpen() NATIVE
EXTERN FUNCTION __ConsoleClose() NATIVE
EXTERN FUNCTION __ConsoleRaw() NATIVE
EXTERN FUNCTION __ConsoleSuspend() NATIVE
EXTERN FUNCTION __ConsoleResume() NATIVE
EXTERN FUNCTION __ConsoleHome() NATIVE
EXTERN FUNCTION __ConsoleSize() NATIVE
EXTERN FUNCTION __ConsoleResize( nRows, nCols ) NATIVE
EXTERN FUNCTION __ConsoleRead( [nMilliseconds] ) NATIVE
EXTERN FUNCTION __ConsoleCells( nRow, nCol, aCells, cAttrs ) NATIVE
EXTERN FUNCTION __ConsoleCursor( nRow, nCol, nSize ) NATIVE
EXTERN FUNCTION __ConsoleTitle( cTitle ) NATIVE
EXTERN FUNCTION __ConsoleText( cText ) NATIVE
EXTERN FUNCTION __TextRestore() NATIVE
EXTERN FUNCTION __TextSave( [cFile], [lPrinter], [cExt] ) NATIVE
EXTERN FUNCTION __TextOutputs( [cFile], [lPrinter], [cExt] ) NATIVE
EXTERN FUNCTION __TextOutputsEnd( aOpened ) NATIVE
EXTERN FUNCTION __Eject() NATIVE
EXTERN FUNCTION PRow() NATIVE
EXTERN FUNCTION PCol() NATIVE
EXTERN FUNCTION SetPRC( nRow, nCol ) NATIVE
EXTERN FUNCTION IsPrinter() NATIVE
EXTERN FUNCTION __TypeFile( cFile, [lPrint] ) NATIVE
EXTERN FUNCTION __ValueLess( x, y ) NATIVE
EXTERN FUNCTION __ValueMatches( xValue, xSearch ) NATIVE
EXTERN FUNCTION __Wait( [xPrompt] ) NATIVE
EXTERN FUNCTION __UserFunction( xName, nArgs ) NATIVE
EXTERN FUNCTION __WaitStateKey( xCaller, [cVar], [bAfter], [lOnce] ) NATIVE
EXTERN FUNCTION __SetCentury( [lOn] ) NATIVE
EXTERN FUNCTION __StdWrite( nHandle, ... ) NATIVE
EXTERN FUNCTION __TaskFail( [xValue], [cCalls] ) NATIVE
EXTERN FUNCTION __TaskUnobserved( xFailure, oTask ) NATIVE
EXTERN FUNCTION __ErrorCalls( oError ) NATIVE
