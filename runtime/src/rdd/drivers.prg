// Database drivers written in xBase (docs/rdd.md#drivers-written-in-xbase). A library's class inherits DatabaseDriver,
// gives Open() (and Create(), for dbCreate()), and registers an object of it by name from an INIT procedure
// (oDriver:Register( [lDefault], [lKeep] )): USE ... VIA its name opens tables through it, and with lDefault USE
// without VIA does (lKeep: a driver of the name registered by another before or after it stays). Open() gives an
// object of a class that inherits DriverTable, whose methods the runtime sends as the work area needs them
// (rdd/objdriver.c): one table, its fields of DBF's kinds (C N D L M), its records numbered from 1 to LastRec().

CLASS DatabaseDriver
   EXPORTED:
   VAR cName INIT ""
   METHOD New( cName ) INLINE ::cName := Upper( cName ), Self
   METHOD Name() INLINE ::cName
   // Whether it was registered (not, with lKeep, when another driver has the name).
   METHOD Register( lDefault, lKeep ) INLINE __RddRegister( Self, ::cName, lDefault == .T., lKeep == .T. )
   // The table of cPath opened (lReadonly: no change; lExclusive: no other user), a DriverTable; NIL when it cannot
   // be (its error raised, or the Open error the work area raises).
   METHOD Open( cPath, lReadonly, lExclusive ) INLINE __DataUnsupported( ::cName, "OPEN" )
   // Whether the table of cPath was made with the structure aStruct (dbStruct()'s form, checked as DBF checks one).
   METHOD Create( cPath, aStruct ) INLINE __DataUnsupported( ::cName, "CREATE" ), .F.
ENDCLASS

// An open table of a driver written in xBase. The runtime asks for its fields once, after Open(), then moves to a
// record (GoTo) before it reads or writes it; outside 1 .. LastRec() it gives the blank record's values itself. A
// method answers .F. for "not done", anything else is done. What a table cannot do is DATA/1001; locks always succeed
// (no other user to wait for) unless Lock() says otherwise.
ABSTRACT CLASS DriverTable
   EXPORTED:
   // The fields: { cName, cType, nLength, nDecimals } each, as dbStruct() gives them.
   METHOD Fields() ABSTRACT
   METHOD LastRec() ABSTRACT
   METHOD GoTo( nRecord ) ABSTRACT
   // The value of field nField (from 1) of the current record.
   METHOD Get( nField ) ABSTRACT
   // Field nField of the current record takes xValue, what a DBF field of its type and size holds of a value.
   METHOD Put( nField, xValue ) INLINE __DataUnsupported( ::ClassName(), "PUT" ), .F.
   // A new blank record after the last, current; its number (0: none, its error raised; AppendLocked(): another user's
   // lock keeps it from being added, the work area's append lock error, as a DBF table's, which sets NetErr()).
   METHOD Append() INLINE __DataUnsupported( ::ClassName(), "APPEND" ), 0
   METHOD AppendLocked() INLINE -1
   METHOD Deleted() INLINE .F.
   METHOD SetDeleted( lDeleted ) INLINE __DataUnsupported( ::ClassName(), "DELETE" )
   METHOD Flush( lHeader ) INLINE .T.
   METHOD Sync() INLINE .T.
   // Takes (lOn) or releases record nRecord's lock (0: the file's): whether it is had.
   METHOD Lock( nRecord, lOn ) INLINE .T.
   METHOD Pack() INLINE __DataUnsupported( ::ClassName(), "PACK" ), .F.
   METHOD Zap() INLINE __DataUnsupported( ::ClassName(), "ZAP" ), .F.
   // The date of the last change, NIL for none.
   METHOD LastUpdate() INLINE NIL
   METHOD Close() INLINE NIL
ENDCLASS
