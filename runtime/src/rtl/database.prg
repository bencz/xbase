// The common layer of data (docs/data.md#the-common-layer): a Database is a source of data of an engine, a Table a
// query of one of its tables that can also change it. Database():Open( cEngine, cWhere, [hOptions] ) gives the
// engine's Database (rdd/tables.prg: "DBF"; libraries register theirs with Database():Register( cEngine, bOpen )). An
// operation an engine does not have is an error that says so (DATA/1001): nothing is imitated.
#include "error.ch"

#define DATA_UNSUPPORTED 1001 // an operation the engine does not have
#define DATA_NOT_OPEN    1002 // a table that could not be opened, its open error handled
#define DATA_NOT_TABLE   1003 // a query whose elements a work area cannot hold (USE QUERY)

STATIC s_hEngines // the engines by name (upper case): the block that opens a Database of each

CLASS Database
   EXPORTED:
   METHOD Open( cEngine, cWhere, hOptions )
   METHOD Register( cEngine, bOpen )
   METHOD Engine() INLINE ""
   METHOD Table( cName ) INLINE __DataUnsupported( ::Engine(), "TABLE" )
   METHOD Tables() INLINE __DataUnsupported( ::Engine(), "TABLES" )
   METHOD Create( cName, aStruct ) INLINE __DataUnsupported( ::Engine(), "CREATE" )
   METHOD Drop( cName ) INLINE __DataUnsupported( ::Engine(), "DROP" )
   METHOD Exists( cName ) INLINE __DataUnsupported( ::Engine(), "EXISTS" )
   METHOD Supports( cFeature ) INLINE .F.
   METHOD Begin() INLINE __DataUnsupported( ::Engine(), "BEGIN" )
   METHOD Commit() INLINE __DataUnsupported( ::Engine(), "COMMIT" )
   METHOD Rollback() INLINE __DataUnsupported( ::Engine(), "ROLLBACK" )
   METHOD Transaction( bWork )
   METHOD Query( cSql, aParams ) INLINE __DataUnsupported( ::Engine(), "QUERY" )
   METHOD Execute( cSql, aParams ) INLINE __DataUnsupported( ::Engine(), "EXECUTE" )
   METHOD Close() INLINE NIL
   METHOD Dispose() INLINE ::Close()
ENDCLASS

// The Database of the engine cEngine (any letter case) at cWhere; an engine of no name is DATA/1001.
METHOD Open( cEngine, cWhere, hOptions ) CLASS Database
   LOCAL cName := IIF( ValType( cEngine ) $ "CM", Upper( AllTrim( cEngine ) ), "" )
   IF s_hEngines == NIL .OR. ! cName $ s_hEngines
      RETURN __DataUnsupported( cName, "OPEN" )
   ENDIF
RETURN Eval( s_hEngines[ cName ], cWhere, IIF( hOptions == NIL, { => }, hOptions ) )

// Makes bOpen( cWhere, hOptions ) the opening of the engine cEngine's Databases (replacing one of the name).
METHOD Register( cEngine, bOpen ) CLASS Database
   IF s_hEngines == NIL
      s_hEngines := { => }
   ENDIF
   s_hEngines[ Upper( AllTrim( cEngine ) ) ] := bOpen
RETURN Self

// bWork( Self ) in a transaction: committed when it ends, rolled back when it does not (an error, a BREAK, a QUIT,
// which then go on); its value.
METHOD Transaction( bWork ) CLASS Database
   LOCAL xResult, lDone := .F.
   ::Begin()
   BEGIN SEQUENCE
      xResult := Eval( bWork, Self )
      ::Commit()
      lDone := .T.
   ALWAYS
      IF ! lDone
         ::Rollback()
      ENDIF
   END SEQUENCE
RETURN xResult

// A table of a Database: a query of its rows (its provider the engine's) that can change it: Insert( hValues ), and
// over a query of it Update() and Delete() (Queryable).
CLASS Table INHERIT Queryable
   EXPORTED:
   VAR cName INIT ""
   METHOD Name() INLINE ::cName
   METHOD Structure() INLINE __DataUnsupported( ::ClassName(), "STRUCTURE" )
   METHOD Insert( hValues ) INLINE __DataUnsupported( ::ClassName(), "INSERT" )
ENDCLASS

// DATA/1001, an operation of cWhat (an engine, a class) that it does not have; the error block's value.
FUNCTION __DataUnsupported( cWhat, cOperation )
RETURN DataError( EG_UNSUPPORTED, DATA_UNSUPPORTED, "Operation not supported", ;
                  IIF( Empty( cWhat ), "", cWhat + ":" ) + cOperation )

// DATA/1002, a table that could not be opened (its open error handled, as NetErr() tells); the error block's value.
FUNCTION __DataNotOpen( cTable )
RETURN DataError( EG_OPEN, DATA_NOT_OPEN, "Table not open", cTable )

// DATA/1003, a query USE QUERY cannot make a table of, cWhy telling why; the error block's value.
FUNCTION __DataNotTable( cWhy )
RETURN DataError( EG_DATATYPE, DATA_NOT_TABLE, cWhy, "USE QUERY" )

STATIC FUNCTION DataError( nGenCode, nSubCode, cDescription, cOperation )
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := nGenCode
   oError:subSystem := "DATA"
   oError:subCode := nSubCode
   oError:description := cDescription
   oError:operation := cOperation
RETURN Eval( ErrorBlock(), oError )
