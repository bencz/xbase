// Drivers written in xBase registered by name: one as the default (USE without VIA, RddSetDefault()), one under a name
// the runtime has (DELIM), which replaces its driver, and one with lKeep, which gives way to the other of its name.
STATIC s_aLog := {}

INIT PROCEDURE RegisterDrivers()
   OneRowDriver():New( "plain", "from PLAIN" ):Register( .T. )
   OneRowDriver():New( "delim", "from my DELIM" ):Register()
   OneRowDriver():New( "twice", "the first" ):Register()
   OneRowDriver():New( "twice", "kept aside" ):Register( .F., .T. )
RETURN

PROCEDURE Main()
   ? RddSetDefault()
   USE anything NEW
   ? RddName(), Trim( FIELD->TEXT )
   USE anything VIA "DELIM" ALIAS second NEW
   ? RddName(), Trim( FIELD->TEXT )
   USE anything VIA "TWICE" ALIAS third NEW
   ? RddName(), Trim( FIELD->TEXT )
   RddSetDefault( "DBFNTX" ) // the runtime's still there
   ? RddSetDefault()
   CLOSE ALL
RETURN

// Tables of one record, whose field TEXT says which driver opened it.
CLASS OneRowDriver INHERIT DatabaseDriver
   VAR cText
   METHOD New( cName, cText ) INLINE ::Super:New( cName ), ::cText := cText, Self
   METHOD Open( cPath, lReadonly, lExclusive ) INLINE OneRow():New( ::cText )
ENDCLASS

CLASS OneRow INHERIT DriverTable
   VAR cText
   VAR nRecord INIT 1
   METHOD New( cText ) INLINE ::cText := cText, Self
   METHOD Fields() INLINE { { "TEXT", "C", 20, 0 } }
   METHOD LastRec() INLINE 1
   METHOD GoTo( nRecord ) INLINE ::nRecord := nRecord, .T.
   METHOD Get( nField ) INLINE IIF( ::nRecord == 1, PadR( ::cText, 20 ), Space( 20 ) )
ENDCLASS
