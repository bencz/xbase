// SIx's functions of a table's sharing and locks, its rollback, semaphores and ROX locks (docs/rdd.md#six-tables)
REQUEST DBFCDX

PROCEDURE Main()
   LOCAL i, h, c := Space( 4 ), oThread, nUnlocked, oErr

   ? "no area", sx_GetLocks(), sx_IsFLocked(), sx_IsShared(), sx_IsReadonly(), sx_TableName() + "|", ;
     sx_TableType(), sx_IDType()
   ? "no area", sx_IsLocked(), sx_Rlock(), sx_Rlock( { 1, 2 } ), sx_Unlock(), sx_Rollback(), sx_Rollback( 0 )

   FErase( "six_lk.dbf" )
   dbCreate( "six_lk", { { "NAME", "C", 10, 0 }, { "V", "C", 12, 0 } } )
   USE six_lk SHARED
   FOR i := 1 TO 5
      APPEND BLANK
      REPLACE NAME WITH "r" + Str( i, 1 )
   NEXT
   UNLOCK
   ? "shared", sx_IsShared(), sx_IsReadonly(), sx_IsFLocked(), sx_TableName()

   // Records locked, the others kept; an array: each, a logical each; anything but a number: the current record
   GO 2
   ? "rlock", sx_Rlock(), List( sx_GetLocks() ), sx_Rlock( 4 ), List( sx_GetLocks() )
   ? List( sx_Rlock( { 1, 3, "x", 99 } ) ), List( sx_GetLocks() )
   // Whether another user holds the lock: the area's own stays held (the reference lets it go)
   ? "islocked", sx_IsLocked(), sx_IsLocked( 5 ), sx_IsLocked( 2 ), sx_IsLocked( "x" ), List( sx_GetLocks() )
   sx_Unlock( 4 )
   ? List( sx_GetLocks() )
   sx_Unlock( { 1, 3 } )
   ? List( sx_GetLocks() )
   sx_Unlock()
   ? List( sx_GetLocks() )
   sx_Rlock( { 1, 2 } )
   sx_Unlock( "x" )
   ? List( sx_GetLocks() )
   ? "flock", FLock(), sx_IsFLocked(), List( sx_GetLocks() ), sx_IsLocked( 3 )
   UNLOCK
   ? sx_IsFLocked()

   // Another area of the table: its locks are another user's
   GO 3
   RLock()
   SELECT 2
   USE six_lk SHARED ALIAS other
   ? "other", sx_IsLocked( 3 ), sx_IsLocked( 4 ), sx_Rlock( 3 ), List( sx_GetLocks() ), List( sx_Rlock( { 3, 4 } ) )
   USE
   SELECT 1

   // The current record's changes not written go; a record appended and not written stays, blank
   REPLACE NAME WITH "changed"
   ? "rollback", sx_Rollback(), FIELD->NAME
   GO 3
   ? FIELD->NAME
   APPEND BLANK
   REPLACE NAME WITH "new"
   ? "rollback append", sx_Rollback(), FIELD->NAME + "|", RecNo(), LastRec()
   GO BOTTOM
   ? RecNo(), FIELD->NAME + "|"
   ? "rollback nothing", sx_Rollback(), sx_Rollback( 1 ), sx_Rollback( 9 ), sx_Rollback( "x" )
   CLOSE
   USE six_lk EXCLUSIVE
   GO 2
   REPLACE NAME WITH "excl"
   ? "rollback excl", sx_Rollback(), FIELD->NAME
   APPEND BLANK
   REPLACE NAME WITH "gone"
   ? sx_Rollback(), RecNo(), LastRec(), FIELD->NAME + "|"
   CLOSE
   USE six_lk EXCLUSIVE
   ? "after", LastRec()
   GO BOTTOM
   ? FIELD->NAME + "|"
   CLOSE
   // with 0, the areas the relations lead to too; with the area's number, that area alone
   USE six_lk SHARED
   SELECT 2
   USE six_lk ALIAS child SHARED
   SELECT 1
   SET RELATION TO RecNo() + 1 INTO child
   GO 1
   RLock()
   REPLACE NAME WITH "parent"
   child->( RLock() )
   child->NAME := "child"
   ? "relation", sx_Rollback( 0 ), FIELD->NAME, child->NAME
   REPLACE NAME WITH "parent"
   child->NAME := "child"
   ? "area", sx_Rollback( 2 ), FIELD->NAME, child->NAME, sx_Rollback( 1 ), FIELD->NAME
   CLOSE ALL

   USE six_lk READONLY SHARED
   ? "readonly", sx_IsReadonly(), sx_IsShared()
   CLOSE
   USE six_lk EXCLUSIVE
   ? "exclusive", sx_IsShared(), sx_IsLocked(), sx_Rlock(), List( sx_GetLocks() ), sx_IsFLocked(), FLock(), ;
     sx_IsFLocked()
   CLOSE

   // Semaphores: a file of the name (lower case, ".sem" added), its first two bytes the count of users
   FErase( "six_sem.sem" )
   ? "issem none", sx_IsSem( "Six_Sem" ), sx_IsSem(), sx_IsSem( "" ), sx_KillSem( "Six_Sem" )
   ? "make", sx_MakeSem( "Six_Sem" ), sx_MakeSem( "SIX_SEM" ), sx_IsSem( "six_sem" ), File( "six_sem.sem" )
   h := FOpen( "six_sem.sem" )
   ? FRead( h, @c, 4 ), Hex( Left( c, 2 ) )
   FClose( h )
   ? "kill", sx_KillSem( "Six_Sem" ), sx_IsSem( "Six_Sem" ), sx_KillSem( "Six_Sem" ), File( "six_sem.sem" ), ;
     sx_IsSem( "Six_Sem" ), sx_KillSem( "Six_Sem" )
   ? "noarg", sx_MakeSem(), sx_MakeSem( 1 ), sx_KillSem(), sx_MakeSem( {} )
   ? "path", sx_MakeSem( "six_none/x" ), sx_MakeSem( "six_sem.b" ), File( "six_sem.b" ), File( "six_sem.b.sem" ), ;
     sx_KillSem( "six_sem.b" ), File( "six_sem.b" )
   // a file of no count (empty): a new semaphore; one byte: none
   h := FCreate( "six_sem.sem" )
   FClose( h )
   ? "empty", sx_MakeSem( "six_sem" ), sx_KillSem( "six_sem" ), File( "six_sem.sem" )
   h := FCreate( "six_sem.sem" )
   FWrite( h, "x" )
   FClose( h )
   ? "short", sx_MakeSem( "six_sem" ), sx_KillSem( "six_sem" ), sx_IsSem( "six_sem" )
   FErase( "six_sem.sem" )
   // an order's name, with a table open: the controlling order's by default
   FErase( "six_lk.cdx" )
   USE six_lk SHARED VIA "DBFCDX"
   INDEX ON FIELD->NAME TAG SixTag
   ? "order", sx_MakeSem(), File( "sixtag.sem" ), sx_IsSem( 1 ), sx_KillSem( "SixTag" ), sx_MakeSem( 0 ), ;
     sx_KillSem( 1 ), sx_MakeSem( 5 ), File( "sixtag.sem" )

   // ROX locks: the order file's read lock held for the program; holds count
   ? "rox none", sx_IsMyROX(), sx_IsROXLock()
   ? "rox lock", sx_ROXLock(), sx_IsMyROX(), sx_IsROXLock(), sx_ROXLock( "SixTag" ), sx_ROXLock( 1 ), ;
     sx_ROXLock( 5 ), sx_ROXLock( "zz" ), sx_ROXLock( 0 )
   ? sx_IsMyROX( "sixtag" ), sx_IsMyROX( 0 ), sx_IsMyROX( 9 )
   // another area's hold is another user's: it reads, and its change of a key cannot wait for this flow (its write
   // error; the record's change rolled back)
   SELECT 2
   USE six_lk SHARED VIA "DBFCDX" ALIAS other
   ordSetFocus( 1 )
   ? "other", sx_IsMyROX(), sx_IsROXLock(), ordKeyCount()
   GO 1
   RLock()
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      REPLACE NAME WITH "zz"
      UNLOCK
   RECOVER USING oErr
      ? "other's change", oErr:subsystem, oErr:genCode, oErr:subCode, sx_Rollback(), FIELD->NAME
   END SEQUENCE
   USE
   SELECT 1
   // the holder changes keys: the write lock for each change, the hold kept
   GO 2
   RLock()
   REPLACE NAME WITH "a2"
   UNLOCK
   ? "holder", sx_IsMyROX(), ordKeyCount(), KeysInOrder()
   // while another area of the flow holds one too, the holder's change cannot have the write lock: its write error,
   // the hold and its read lock kept
   SELECT 2
   USE six_lk SHARED VIA "DBFCDX" ALIAS other
   ordSetFocus( 1 )
   ? "both", sx_ROXLock(), sx_IsMyROX()
   SELECT 1
   GO 4
   RLock()
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      REPLACE NAME WITH "b4"
      UNLOCK
   RECOVER USING oErr
      ? "holder's change", oErr:subsystem, oErr:genCode, oErr:subCode, sx_Rollback(), FIELD->NAME
   END SEQUENCE
   UNLOCK
   ? "kept", sx_IsMyROX(), ordKeyCount(), KeysInOrder()
   other->( dbCloseArea() )
   SELECT 1
   ? "unlock", sx_ROXUnlock(), sx_IsMyROX(), sx_ROXUnlock(), sx_IsMyROX(), sx_ROXUnlock(), sx_IsMyROX()
   ? "unlock none", sx_ROXUnlock(), sx_IsMyROX(), sx_IsROXLock()
   // another thread's change waits until the hold goes
   sx_ROXLock()
   oThread := ThreadStart( {|| ThreadChange() } )
   TaskDelay( 300 ):Wait()
   nUnlocked := ElapsedMs()
   sx_ROXUnlock()
   ? "thread waited", oThread:Join() >= nUnlocked
   GO TOP
   ? KeysInOrder()
   // the file's close lets the holds go
   sx_ROXLock()
   sx_ROXLock()
   CLOSE
   USE six_lk SHARED VIA "DBFCDX"
   ordSetFocus( 1 )
   ? "after close", sx_IsMyROX(), sx_IsROXLock()
   ordSetFocus( 0 )
   ? "no order", sx_ROXLock(), sx_IsMyROX(), sx_IsROXLock(), sx_MakeSem()
   CLOSE
   ? "no area", sx_ROXLock(), sx_IsMyROX(), sx_IsROXLock(), sx_MakeSem(), sx_ROXUnlock()
   USE six_lk EXCLUSIVE VIA "DBFCDX"
   ? "exclusive", sx_ROXLock( 1 ), sx_IsMyROX( 1 ), sx_IsROXLock( 1 ), sx_ROXUnlock( 1 ), sx_IsMyROX( 1 )
   CLOSE
   FErase( "six_lk.ntx" )
   USE six_lk SHARED
   INDEX ON FIELD->NAME TO six_lk
   ? "ntx", sx_ROXLock(), sx_IsMyROX(), sx_IsROXLock(), sx_ROXUnlock(), sx_IsMyROX()
   CLOSE
   FErase( "six_lk.dbf" )
   FErase( "six_lk.cdx" )
   FErase( "six_lk.ntx" )
RETURN

// In a thread: a key of the table changed, at the time it is done.
STATIC FUNCTION ThreadChange()
   LOCAL nDone

   USE six_lk SHARED VIA "DBFCDX"
   ordSetFocus( 1 )
   GO 3
   RLock()
   REPLACE NAME WITH "a3"
   UNLOCK
   nDone := ElapsedMs()
   USE
RETURN nDone

STATIC FUNCTION KeysInOrder()
   LOCAL c := ""

   GO TOP
   DO WHILE ! Eof()
      c += AllTrim( FIELD->NAME ) + " "
      SKIP
   ENDDO
RETURN c

STATIC FUNCTION List( a )
   LOCAL c := "{", x

   IF ValType( a ) != "A"
      RETURN ValType( a )
   ENDIF
   FOR EACH x IN a
      c += IIf( Len( c ) > 1, ", ", "" ) + IIf( ValType( x ) == "L", IIf( x, ".T.", ".F." ), LTrim( Str( x ) ) )
   NEXT
RETURN c + "}"

STATIC FUNCTION Hex( c )
   LOCAL r := "", i

   FOR i := 1 TO Len( c )
      r += SubStr( "0123456789ABCDEF", Int( Asc( SubStr( c, i, 1 ) ) / 16 ) + 1, 1 ) + ;
           SubStr( "0123456789ABCDEF", Asc( SubStr( c, i, 1 ) ) % 16 + 1, 1 )
   NEXT
RETURN r
