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
   // Whether its tables keep orders (INDEX ON, SEEK: their Order... messages, rdd/objindex.c); none by default.
   METHOD Orders() INLINE .F.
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
   // The orders of a driver whose Orders() is .T. (rdd/objindex.c, dborder.ch, docs/rdd.md#drivers-written-in-xbase).
   // A key is its bytes in hexadecimal (their order the key's), whatever its type. A bag's orders: { aOrder, ... }
   // (dborder.ch's ORDER_*), NIL for none.
   METHOD OrderBag( cBag ) INLINE __DataUnsupported( ::ClassName(), "ORDERBAG" )
   // An order made (lFresh: the bag's others removed; one of the name replaced) of the keys cKeys of the records
   // aRecnos, nKeyLen bytes each (lWhole: every record was offered, no scope stopped the build): its handle, NIL for
   // none (its error raised). The driver keeps those keys (OrderKey() changes them) or computes the same ones itself.
   METHOD OrderCreate( cBag, cTag, cKey, cFor, lUnique, lDescending, lFresh, cKeys, aRecnos, nKeyLen, nKeyDec, ;
                       lWhole ) INLINE __DataUnsupported( ::ClassName(), "ORDERCREATE" )
   METHOD OrderRemove( nHandle ) INLINE __DataUnsupported( ::ClassName(), "ORDERREMOVE" ), .F.
   // The cursor works in the order's own order (a descending one's first entry its greatest key), equal keys by record
   // number; a move gives { nRecno, cKey }, NIL for none, or with records of the order marked { nRecno, cKey, .T. }
   // (dborder.ch's ORDER_ENTRY_*; a count then { nCount, .T. }: ORDER_COUNT_*), the work area then giving them their
   // keys (OrderMarked(), OrderKey()) and asking again. nHow is ORDER_MOVE_*: the first, the last, the one after the
   // entry (cKey, nRecno), the one before it.
   METHOD OrderMove( nHandle, nHow, cKey, nRecno ) INLINE __DataUnsupported( ::ClassName(), "ORDERMOVE" )
   // The first entry whose key's first nLen bytes come at or after cKey's (lLast: the last at or before them).
   METHOD OrderSeek( nHandle, cKey, nLen, lLast ) INLINE __DataUnsupported( ::ClassName(), "ORDERSEEK" )
   // The entry (cKey, nRecno), or the first after where it would be.
   METHOD OrderFind( nHandle, cKey, nRecno ) INLINE __DataUnsupported( ::ClassName(), "ORDERFIND" )
   // A bound is ORDER_BOUND_*'s array (NIL: none). The entries from aLo on and before aHi; those from aLo on and before
   // the entry (cKey, nRecno) (cKey NIL: all of them); the nK-th from aLo on (from 0).
   METHOD OrderCount( nHandle, aLo, aHi ) INLINE __DataUnsupported( ::ClassName(), "ORDERCOUNT" ), 0
   METHOD OrderCountBefore( nHandle, aLo, cKey, nRecno ) INLINE ;
      __DataUnsupported( ::ClassName(), "ORDERCOUNTBEFORE" ), 0
   METHOD OrderSelect( nHandle, aLo, nK ) INLINE __DataUnsupported( ::ClassName(), "ORDERSELECT" )
   // Record nRecord's entry changed (before the order is read again): its new key cKey (NIL: none, a record its FOR
   // leaves out); whether it was kept (.F.: after an error it raised).
   METHOD OrderKey( nHandle, nRecord, cKey ) INLINE __DataUnsupported( ::ClassName(), "ORDERKEY" ), .F.
   // Records whose entries are no longer their keys (rows another program wrote): { nRecno, ... } of some of them, NIL
   // for none. When an answer says there are some, the work area gives each its key (OrderKey()), then asks again.
   METHOD OrderMarked( nHandle ) INLINE NIL
   METHOD Close() INLINE NIL
ENDCLASS
