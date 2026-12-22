/*
 * std.ch - xbase standard commands.
 *
 * Loaded automatically by xbc before every source file (disable with -u,
 * replace with -u<file>). Commands are ordinary preprocessor rules: the
 * compiler itself knows nothing about them.
 *
 * Only commands whose runtime support exists are listed; this file grows
 * together with the runtime.
 */

#ifndef _STD_CH
#define _STD_CH

#include "set.ch"
#include "rtl.ch"   /* the runtime's EXTERN FUNCTION declarations */

#command DO WHILE <exp>                => while <exp>
#command END <x>                       => end
#command ENDDO <*x*>                   => enddo
#command ENDIF <*x*>                   => endif
#command ENDCASE <*x*>                 => endcase
#command ENDSEQUENCE                   => end
#command ENDFOR [<*x*>]                => next
#command NEXT <v> [TO <x>] [STEP <s>]  => next

#command STORE <v> TO <v1> [, <vN>]    => <v1> := [ <vN> := ] <v>

#command REQUEST <vars,...>            => EXTERNAL <vars>

/* SYNCHRONIZED oMutex ... END: the body runs holding the mutex, released however it ends (USING, the compiler's, over
 * the mutex's own releaser: nothing allocated). The whole word only: Sync(), Synchronize() stay calls. */
#xcommand SYNCHRONIZED <m>             => using __Synchronize( <m> )

/* AWAIT SYNCHRONIZED oMutex ... END: the same in an ASYNC function, which awaits the mutex (HoldAsync) instead of
 * waiting for it on its worker, and holds it across the AWAITs of the body. */
#xcommand AWAIT SYNCHRONIZED <m>       => using AWAIT <m>:HoldAsync()

/* Queries (docs/data.md#query-syntax): FROM x IN source [JOIN y IN source ON key EQUALS key] [LEFT JOIN ...] [WHERE
 * condition] [GROUP BY key INTO g] [ORDER BY key [DESCENDING], ...] SELECT expression, an expression that is the chain
 * of Queryable's methods. Clause by clause, left to right: __QueryWithoutSelect( { range variables }, query so far )
 * stands for what is read (__OrderedQueryWithoutSelect after ORDER BY, whose keys a comma continues), and every block
 * takes the range variables (a GROUP BY's group replaces them). A query that ends without SELECT is left a call of
 * those, which take no arguments: a compile error. The rules tried first are the last ones: ... DESCENDING before the
 * key alone. */
#xtranslate FROM <!x!> IN <s> => __QueryWithoutSelect( { <x> }, ( <s> ):AsQueryable() )
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) JOIN <!y!> IN <s> ON <k> EQUALS <ik> => ;
            __QueryWithoutSelect( { <v>, <y> }, <q>:Join( <s>, {| <v> | <k> }, {| <y> | <ik> } ) )
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) LEFT JOIN <!y!> IN <s> ON <k> EQUALS <ik> => ;
            __QueryWithoutSelect( { <v>, <y> }, <q>:LeftJoin( <s>, {| <v> | <k> }, {| <y> | <ik> } ) )
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) WHERE <w> => ;
            __QueryWithoutSelect( { <v> }, <q>:Where( {| <v> | <w> } ) )
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) GROUP BY <k> INTO <!g!> => ;
            __QueryWithoutSelect( { <g> }, <q>:GroupBy( {| <v> | <k> } ) )
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) ORDER BY <k> => ;
            __OrderedQueryWithoutSelect( { <v> }, <q>:OrderBy( {| <v> | <k> }, .F. ) )
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) ORDER BY <k> DESCENDING => ;
            __OrderedQueryWithoutSelect( { <v> }, <q>:OrderBy( {| <v> | <k> }, .T. ) )
#xtranslate __OrderedQueryWithoutSelect( { <v,...> }, <q> ), <k> => ;
            __OrderedQueryWithoutSelect( { <v> }, <q>:ThenBy( {| <v> | <k> }, .F. ) )
#xtranslate __OrderedQueryWithoutSelect( { <v,...> }, <q> ), <k> DESCENDING => ;
            __OrderedQueryWithoutSelect( { <v> }, <q>:ThenBy( {| <v> | <k> }, .T. ) )
#xtranslate __OrderedQueryWithoutSelect( { <v,...> }, <q> ) <c: WHERE, JOIN, LEFT, GROUP, ORDER> => ;
            __QueryWithoutSelect( { <v> }, <q> ) <c>
#xtranslate __QueryWithoutSelect( { <v,...> }, <q> ) SELECT <e>        => <q>:Select( {| <v> | <e> } )
#xtranslate __OrderedQueryWithoutSelect( { <v,...> }, <q> ) SELECT <e> => <q>:Select( {| <v> | <e> } )

/* Memory variables: a name or a skeleton (* any characters, ? one) is matched when the code runs. */
#command RELEASE <vars,...>            => __MemRelease( <"vars"> )
#command RELEASE ALL                   => __MemReleaseAll( "*", .T. )
#command RELEASE ALL LIKE <skel>       => __MemReleaseAll( #<skel>, .T. )
#command RELEASE ALL EXCEPT <skel>     => __MemReleaseAll( #<skel>, .F. )
#command CLEAR MEMORY                  => __MemClear()
#command SAVE [TO <(f)>] [ALL]         => __MemSave( <(f)>, "*", .T. )
#command SAVE TO <(f)> ALL LIKE <skel> => __MemSave( <(f)>, #<skel>, .T. )
#command SAVE TO <(f)> ALL EXCEPT <skel> => __MemSave( <(f)>, #<skel>, .F. )
#command SAVE ALL LIKE <skel> TO <(f)> => __MemSave( <(f)>, #<skel>, .T. )
#command SAVE ALL EXCEPT <skel> TO <(f)> => __MemSave( <(f)>, #<skel>, .F. )
#command RESTORE [FROM <(f)>] [<add: ADDITIVE>] => __MemRestore( <(f)>, <.add.> )

/* Scalar classes: values of the type answer the class's messages, as Self. */
#command ASSOCIATE CLASS <cls> WITH TYPE <type: ARRAY, BLOCK, CHARACTER, DATE, HASH, LOGICAL, NIL, NUMERIC> => ;
         ClassAssociate( <cls>(), <"type"> )

/* Work areas and tables (docs/rdd.md). A later rule wins: the plain forms come after the general ones. */
/* USE QUERY oQuery [ALIAS a] [NEW]: the query's elements as the records of a work area (docs/data.md). Before the rule
 * of USE <table>, which is tried first: USE of a table named QUERY stays one. */
#command USE QUERY <q> [ALIAS <a>] [<new: NEW>] => __dbUseQuery( <q>, <(a)>, <.new.> )
/* USE table DATABASE oDb [clauses]: the table of a Database as a work area (docs/data.md), DATABASE after the name. */
#command USE <(db)> DATABASE <oDb> [ALIAS <a>] [<new: NEW>] [<ex: EXCLUSIVE>] [<sh: SHARED>] [<ro: READONLY>] ;
            [INDEX <(index1)> [, <(indexN)>]] => ;
         __dbUseDatabase( <oDb>, <(db)>, <(a)>, <.new.>, iif( <.sh.> .or. <.ex.>, !<.ex.>, NIL ), <.ro.>, ;
                          { [<(index1)>] [, <(indexN)>] } )
#command USE                           => dbCloseArea()
#command USE <(db)> [VIA <rdd>] [ALIAS <a>] [<new: NEW>] [<ex: EXCLUSIVE>] [<sh: SHARED>] [<ro: READONLY>] ;
            [INDEX <(index1)> [, <(indexN)>]] => ;
         dbUseArea( <.new.>, <rdd>, <(db)>, <(a)>, iif( <.sh.> .or. <.ex.>, !<.ex.>, NIL ), <.ro.> ) ;
         [; dbSetIndex( <(index1)> )] [; dbSetIndex( <(indexN)> )]
#command SELECT <whatever>             => dbSelectArea( <(whatever)> )
#command SELECT <f>( [<list,...>] )    => dbSelectArea( <f>( <list> ) )
#command CLOSE <alias>                 => <alias>->( dbCloseArea() )
#command CLOSE                         => dbCloseArea()
#command CLOSE DATABASES               => dbCloseAll()
#command CLOSE ALL                     => dbCloseAll()
#command COMMIT                        => dbCommitAll()
#command UNLOCK                        => dbUnlock()
#command UNLOCK ALL                    => dbUnlockAll()
#command APPEND BLANK                  => dbAppend()

/* Copies between files (rdd/transfer.prg). DELIMITED WITH takes an expression or a name (BLANK, TAB, PIPE); in the
 * rule tried after it, Clipper's, the rest of the command as text. */
#command COPY [STRUCTURE] [EXTENDED] [TO <(f)>] => __dbCopyXStruct( <(f)> )
#command COPY [STRUCTURE] [TO <(f)>] [FIELDS <fields,...>] => __dbCopyStruct( <(f)>, { <(fields)> } )
#command COPY [TO <(f)>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [CODEPAGE <cp>] [DELIMITED [WITH <*delim*>]] => ;
         __dbDelim( .T., <(f)>, <(delim)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <cp> )
#command COPY [TO <(f)>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [CODEPAGE <cp>] [DELIMITED [WITH <(delim)>]] => ;
         __dbDelim( .T., <(f)>, <(delim)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <cp> )
#command COPY [TO <(f)>] [SDF] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [CODEPAGE <cp>] => ;
         __dbSDF( .T., <(f)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <cp> )
#command COPY [TO <(f)>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [VIA <rdd>] [CODEPAGE <cp>] => ;
         __dbCopy( <(f)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <rdd>, , <cp> )
#command APPEND [FROM <(f)>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [CODEPAGE <cp>] [DELIMITED [WITH <*delim*>]] => ;
         __dbDelim( .F., <(f)>, <(delim)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <cp> )
#command APPEND [FROM <(f)>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [CODEPAGE <cp>] [DELIMITED [WITH <(delim)>]] => ;
         __dbDelim( .F., <(f)>, <(delim)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <cp> )
#command APPEND [FROM <(f)>] [SDF] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [CODEPAGE <cp>] => ;
         __dbSDF( .F., <(f)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <cp> )
#command APPEND [FROM <(f)>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [VIA <rdd>] [CODEPAGE <cp>] => ;
         __dbApp( <(f)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <rdd>, , <cp> )
#command CREATE <(db)> [FROM <(src)>] [VIA <rdd>] [ALIAS <a>] [<new: NEW>] [CODEPAGE <cp>] => ;
         __dbCreate( <(db)>, <(src)>, <rdd>, <.new.>, <(a)> )
#command SORT [TO <(f)>] [ON <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
            [<rest: REST>] [ALL] [VIA <rdd>] [CODEPAGE <cp>] => ;
         __dbSort( <(f)>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <rdd> )
#command TOTAL [TO <(f)>] [ON <key>] [FIELDS <fields,...>] [FOR <for>] [WHILE <while>] [NEXT <next>] ;
            [RECORD <rec>] [<rest: REST>] [ALL] [VIA <rdd>] [CODEPAGE <cp>] => ;
         __dbTotal( <(f)>, <{key}>, { <(fields)> }, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <rdd> )
#command UPDATE [FROM <(alias)>] [ON <key>] [<rand: RANDOM>] [REPLACE <f1> WITH <x1> [, <fN> WITH <xN>]] => ;
         __dbUpdate( <(alias)>, <{key}>, <.rand.>, {|| _FIELD-><f1> := <x1> [, _FIELD-><fN> := <xN>] } )
#command JOIN [WITH <(alias)>] [TO <(f)>] [FIELDS <fields,...>] [FOR <for>] [VIA <rdd>] [CODEPAGE <cp>] => ;
         __dbJoin( <(alias)>, <(f)>, { <(fields)> }, iif( Empty( #<for> ), {|| .T. }, <{for}> ), <rdd> )
#command PACK                          => __dbPack()
#command ZAP                           => __dbZap()
#command GOTO <n>                      => dbGoTo( <n> )
#command GO <n>                        => dbGoTo( <n> )
#command GOTO TOP                      => dbGoTop()
#command GO TOP                        => dbGoTop()
#command GOTO BOTTOM                   => dbGoBottom()
#command GO BOTTOM                     => dbGoBottom()
#command SKIP                          => dbSkip( 1 )
#command SKIP <n>                      => dbSkip( <n> )
#command SKIP ALIAS <a>                => <a>->( dbSkip( 1 ) )
#command SKIP <n> ALIAS <a>            => <a>->( dbSkip( <n> ) )
#command SET DELETED <x:ON,OFF,&>      => Set( _SET_DELETED, <(x)> )
#command SET DELETED (<x>)             => Set( _SET_DELETED, <x> )
#command SET EXCLUSIVE <x:ON,OFF,&>    => Set( _SET_EXCLUSIVE, <(x)> )
#command SET EXCLUSIVE (<x>)           => Set( _SET_EXCLUSIVE, <x> )
#command SET SOFTSEEK <x:ON,OFF,&>     => Set( _SET_SOFTSEEK, <(x)> )
#command SET SOFTSEEK (<x>)            => Set( _SET_SOFTSEEK, <x> )
#command SET UNIQUE <x:ON,OFF,&>       => Set( _SET_UNIQUE, <(x)> )
#command SET UNIQUE (<x>)              => Set( _SET_UNIQUE, <x> )
#command SET MBLOCKSIZE TO <x>         => Set( _SET_MBLOCKSIZE, <x> )
#command SET MEMOBLOCK TO <x>          => Set( _SET_MBLOCKSIZE, <x> )
#command SET MFILEEXT TO <x>           => Set( _SET_MFILEEXT, <x> )
#command SET STRICTREAD <x:ON,OFF,&>   => Set( _SET_STRICTREAD, <(x)> )
#command SET STRICTREAD (<x>)          => Set( _SET_STRICTREAD, <x> )
#command SET OPTIMIZE <x:ON,OFF,&>     => Set( _SET_OPTIMIZE, <(x)> )
#command SET OPTIMIZE (<x>)            => Set( _SET_OPTIMIZE, <x> )
#command SET AUTOPEN <x:ON,OFF,&>      => Set( _SET_AUTOPEN, <(x)> )
#command SET AUTOPEN (<x>)             => Set( _SET_AUTOPEN, <x> )
#command SET AUTORDER TO <x>           => Set( _SET_AUTORDER, <x> )
#command SET AUTOSHARE TO <x>          => Set( _SET_AUTOSHARE, <x> )
#command SET FILECASE <(x)>            => Set( _SET_FILECASE, <(x)> )
#command SET FILECASE (<x>)            => Set( _SET_FILECASE, <x> )
#command SET DIRCASE <(x)>             => Set( _SET_DIRCASE, <(x)> )
#command SET DIRCASE (<x>)             => Set( _SET_DIRCASE, <x> )
#command SET DIRSEPARATOR <x>          => Set( _SET_DIRSEPARATOR, <x> )
#command SET DIRSEPARATOR TO <x>       => Set( _SET_DIRSEPARATOR, <x> )
#command SET HARDCOMMIT <x:ON,OFF,&>   => Set( _SET_HARDCOMMIT, <(x)> )
#command SET HARDCOMMIT (<x>)          => Set( _SET_HARDCOMMIT, <x> )
#command SET DBFLOCKSCHEME TO <x>      => Set( _SET_DBFLOCKSCHEME, <x> )
#command SET DBFLOCKSCHEME TO          => Set( _SET_DBFLOCKSCHEME, 0 )
#command SET RELATION TO               => dbClearRelation()
#command SET RELATION [<add:ADDITIVE>] [TO <exp1> INTO <(alias1)> [<scp1:SCOPED>] ;
            [, [TO] <expN> INTO <(aliasN)> [<scpN:SCOPED>]]] => ;
         if ( ! <.add.> ) ; dbClearRelation() ; end ;
         ; dbSetRelation( <(alias1)>, <{exp1}>, <"exp1">, <.scp1.> ) ;
         [ ; dbSetRelation( <(aliasN)>, <{expN}>, <"expN">, <.scpN.> ) ]
#command SET FILTER TO                 => dbClearFilter()
#command SET FILTER TO <xpr>           => dbSetFilter( <{xpr}>, <"xpr"> )
#command SET FILTER TO <x:&>           => if ( Empty( <(x)> ) ) ; dbClearFilter() ; ;
                                          else ; dbSetFilter( <{x}>, <(x)> ) ; end

/* Orders (indexes). INDEX ON without TO makes tag <tag> of the production file (CDX). */
#command INDEX ON <key> TAG <(tag)> [FOR <for>] [<all: ALL>] [WHILE <while>] [NEXT <next>] ;
            [RECORD <rec>] [<rest: REST>] [EVAL <eval>] [EVERY <every>] [<u: UNIQUE>] [<asc: ASCENDING>] ;
            [<d: DESCENDING>] [<a: ADDITIVE>] [<cur: USECURRENT>] [<cu: CUSTOM>] [<no: NOOPTIMIZE>] => ;
         ordCondSet( <"for">, <{for}>, <.all.>, <{while}>, <{eval}>, <every>, RecNo(), <next>, <rec>, <.rest.>, ;
                     <.d.>, , <.a.>, <.cur.>, <.cu.>, <.no.> ) ;
         ; ordCreate( , <(tag)>, <"key">, <{key}>, iif( <.u.>, .T., NIL ) )
#command INDEX ON <key> [TAG <(tag)>] TO <(file)> [FOR <for>] [<all: ALL>] [WHILE <while>] [NEXT <next>] ;
            [RECORD <rec>] [<rest: REST>] [EVAL <eval>] [EVERY <every>] [<u: UNIQUE>] [<asc: ASCENDING>] ;
            [<d: DESCENDING>] [<a: ADDITIVE>] [<cur: USECURRENT>] [<cu: CUSTOM>] [<no: NOOPTIMIZE>] => ;
         ordCondSet( <"for">, <{for}>, <.all.>, <{while}>, <{eval}>, <every>, RecNo(), <next>, <rec>, <.rest.>, ;
                     <.d.>, , <.a.>, <.cur.>, <.cu.>, <.no.> ) ;
         ; ordCreate( <(file)>, <(tag)>, <"key">, <{key}>, iif( <.u.>, .T., NIL ) )
#command SET INDEX TO                  => ordListClear()
#command SET INDEX TO <(index1)> [, <(indexN)>] [<a: ADDITIVE>] => ;
         if ! <.a.> ; ordListClear() ; end ; ordListAdd( <(index1)> ) [; ordListAdd( <(indexN)> )]
#command SET ORDER TO                  => ordSetFocus( 0 )
#command SET ORDER TO <n>              => ordSetFocus( <n> )
#command SET ORDER TO TAG <(tag)>      => ordSetFocus( <(tag)> )
#command SEEK <key> [<soft: SOFTSEEK>] [<last: LAST>] => ;
         dbSeek( <key>, iif( <.soft.>, .T., NIL ), iif( <.last.>, .T., NIL ) )
#command FIND <*text*>                 => dbSeek( <(text)> )
#command DELETE TAG <(tag)> [IN <(bag)>] [, <(tagN)> [IN <(bagN)>]] => ;
         ordDestroy( <(tag)>, <(bag)> ) [; ordDestroy( <(tagN)>, <(bagN)> )]
#command REINDEX [EVAL <eval>] [EVERY <every>] => ordCondSet( , , , , <{eval}>, <every> ) ; ordListRebuild()
#command REINDEX                       => ordListRebuild()
#command SET SCOPETOP TO               => ordScope( 0, NIL )
#command SET SCOPETOP TO <x>           => ordScope( 0, <x> )
#command SET SCOPEBOTTOM TO            => ordScope( 1, NIL )
#command SET SCOPEBOTTOM TO <x>        => ordScope( 1, <x> )
#command SET SCOPE TO                  => ordScope( 0, NIL ) ; ordScope( 1, NIL )
#command SET SCOPE TO <x>, <y>         => ordScope( 0, <x> ) ; ordScope( 1, <y> )
#command SET SCOPE TO <x>              => ordScope( 0, <x> ) ; ordScope( 1, <x> )
#command SET SCOPE TO , <y>            => ordScope( 1, <y> )
#command SET DESCENDING ON             => ordDescend( , , .T. )
#command SET DESCENDING OFF            => ordDescend( , , .F. )
#command SET DESCENDING (<x>)          => ordDescend( , , <x> )
#command CLOSE INDEXES                 => ordListClear()

/* Commands over a scope of records: FOR, WHILE, NEXT, RECORD, REST, ALL (dbEval). */
#command DELETE [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         dbEval( {|| dbDelete() }, <{for}>, <{while}>, <next>, <rec>, <.rest.> )
#command DELETE                        => dbDelete()
#command RECALL [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         dbEval( {|| dbRecall() }, <{for}>, <{while}>, <next>, <rec>, <.rest.> )
#command RECALL                        => dbRecall()
#command REPLACE [<f1> WITH <x1> [, <fN> WITH <xN>]] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
                 [<rest: REST>] [ALL] => ;
         dbEval( {|| _FIELD-><f1> := <x1> [, _FIELD-><fN> := <xN>] }, <{for}>, <{while}>, <next>, <rec>, <.rest.> )
#command REPLACE <f1> WITH <x1> [, <fN> WITH <xN>] => _FIELD-><f1> := <x1> [; _FIELD-><fN> := <xN>]
#command LOCATE [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         __dbLocate( <{for}>, <{while}>, <next>, <rec>, <.rest.> )
#command CONTINUE                      => __dbContinue()
#command COUNT [TO <var>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         <var> := 0 ; dbEval( {|| <var> := <var> + 1 }, <{for}>, <{while}>, <next>, <rec>, <.rest.> )
#command SUM <x1> [, <xN>] TO <v1> [, <vN>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
             [<rest: REST>] [ALL] => ;
         <v1> := [ <vN> := ] 0 ; ;
         dbEval( {|| <v1> := <v1> + <x1> [, <vN> := <vN> + <xN>] }, <{for}>, <{while}>, <next>, <rec>, <.rest.> )
/* AVERAGE counts the records in the memory variable __Avg, as Clipper's does (a PRIVATE of the function). */
#command AVERAGE <x1> [, <xN>] TO <v1> [, <vN>] [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] ;
             [<rest: REST>] [ALL] => ;
         M->__Avg := <v1> := [ <vN> := ] 0 ; ;
         dbEval( {|| M->__Avg := M->__Avg + 1, <v1> := <v1> + <x1> [, <vN> := <vN> + <xN>] }, ;
                 <{for}>, <{while}>, <next>, <rec>, <.rest.> ) ; ;
         <v1> := <v1> / M->__Avg [ ; <vN> := <vN> / M->__Avg ]

/* LIST and DISPLAY (docs/rdd.md#list-and-display): DISPLAY's scope is the current record unless one is given. */
#command LIST [<list,...>] [<off: OFF>] [<print: TO PRINTER>] [TO FILE <(file)>] [FOR <for>] [WHILE <while>] ;
              [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         __dbList( <.off.>, { <{list}> }, .T., <{for}>, <{while}>, <next>, <rec>, <.rest.>, <.print.>, <(file)> )
#command DISPLAY [<list,...>] [<off: OFF>] [<print: TO PRINTER>] [TO FILE <(file)>] [FOR <for>] [WHILE <while>] ;
                 [NEXT <next>] [RECORD <rec>] [<rest: REST>] [<all: ALL>] => ;
         __dbList( <.off.>, { <{list}> }, <.all.>, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <.print.>, <(file)> )

/* REPORT FORM and LABEL FORM (docs/rdd.md#report-form-and-label-form): a scope's records as a report or labels. */
#command REPORT FORM <(frm)> [HEADING <heading>] [<plain: PLAIN>] [<noeject: NOEJECT>] [<summary: SUMMARY>] ;
            [<nocon: NOCONSOLE>] [<print: TO PRINTER>] [TO FILE <(file)>] [FOR <for>] [WHILE <while>] ;
            [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         __ReportForm( <(frm)>, <.print.>, <(file)>, <.nocon.>, <{for}>, <{while}>, <next>, <rec>, <.rest.>, ;
                       <.plain.>, <heading>, <.noeject.>, <.summary.> )
#command LABEL FORM <(lbl)> [<sample: SAMPLE>] [<nocon: NOCONSOLE>] [<print: TO PRINTER>] [TO FILE <(file)>] ;
            [FOR <for>] [WHILE <while>] [NEXT <next>] [RECORD <rec>] [<rest: REST>] [ALL] => ;
         __LabelForm( <(lbl)>, <.print.>, <(file)>, <.nocon.>, <{for}>, <{while}>, <next>, <rec>, <.rest.>, <.sample.> )

#command ?  [<explist,...>]            => QOut( <explist> )
#command ?? [<explist,...>]            => QQOut( <explist> )

/* The screen (docs/terminal.md). @ <row>, <col> alone clears the row from the column on. */
#command CLS                           => Scroll() ; SetPos( 0, 0 )
#command CLEAR SCREEN                  => CLS
#command @ <row>, <col>                => Scroll( <row>, <col>, <row> ) ; SetPos( <row>, <col> )
#command @ <row>, <col> CLEAR          => Scroll( <row>, <col> ) ; SetPos( <row>, <col> )
#command @ <top>, <left> CLEAR TO <bottom>, <right> => ;
         Scroll( <top>, <left>, <bottom>, <right> ) ; SetPos( <top>, <left> )
/* @ SAY with a PICTURE, its clauses in any order; then without one (the later rule is tried first). */
#command @ <row>, <col> SAY <xpr> [PICTURE <pic>] [COLOR <color>] => ;
         DevPos( <row>, <col> ) ; DevOutPict( <xpr>, <pic> [, <color>] )
#command @ <row>, <col> SAY <xpr> [COLOR <color>] => DevPos( <row>, <col> ) ; DevOut( <xpr> [, <color>] )
#command @ <top>, <left>, <bottom>, <right> BOX <frame> [COLOR <color>] => ;
         DispBox( <top>, <left>, <bottom>, <right>, <frame> [, <color>] )
#command @ <top>, <left> TO <bottom>, <right> [<dbl: DOUBLE>] [COLOR <color>] => ;
         DispBox( <top>, <left>, <bottom>, <right>, IIf( <.dbl.>, 2, 1 ) [, <color>] )
#command SAVE SCREEN TO <var>          => <var> := SaveScreen( 0, 0, MaxRow(), MaxCol() )
#command RESTORE SCREEN FROM <screen>  => RestScreen( 0, 0, MaxRow(), MaxCol(), <screen> )
#command SAVE SCREEN                   => __ScreenKeep()
#command RESTORE SCREEN                => __ScreenBack()
#command SET CURSOR <x:ON,OFF,&>       => SetCursor( IIf( Upper( <(x)> ) == "ON", 1, 0 ) )
#command SET CURSOR (<x>)              => SetCursor( IIf( <x>, 1, 0 ) )
#command SET COLOR TO [<*spec*>]       => SetColor( #<spec> )
#command SET COLOR TO ( <c> )          => SetColor( <c> )
#command SET COLOUR TO [<*spec*>]      => SET COLOR TO [<spec>]

/* GET and READ (docs/terminal.md#get-and-read). @ ... GET adds a Get to GetList at the position, of the variable a
   block reads and assigns; an array's element is the element of the array at the subscripts as they are now (later
   rules are tried first: the subscripted forms before the plain one). RANGE is a VALID, COLOR the Get's colorDisp().
   A CAPTION ends one column left of the GET, measured on its text as written (quotes too), as Clipper's. */
#command @ <row>, <col> GET <var> [PICTURE <pic>] [VALID <valid>] [WHEN <when>] [CAPTION <cap>] [MESSAGE <msg>] ;
         [SEND <snd>] => ;
         SetPos( <row>, <col> ) ; ;
         AAdd( GetList, __GetVar( {| _1 | IIf( PCount() == 0, <var>, <var> := _1 ) }, <"var">, <pic>, <{valid}>, ;
                                  <{when}> ):display() ) ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):caption := <cap>] ;
         [; ATail( GetList ):capRow := <row> ; ATail( GetList ):capCol := <col> - __CapLength( #<cap> ) + 1] ;
         [; ATail( GetList ):message := <msg>] ; ATail( GetList ):display()
#command @ <row>, <col> GET <var>\[<s1,...>\] [PICTURE <pic>] [VALID <valid>] [WHEN <when>] [CAPTION <cap>] ;
         [MESSAGE <msg>] [SEND <snd>] => ;
         SetPos( <row>, <col> ) ; ;
         AAdd( GetList, __GetArray( {|| <var> }, <"var">, { <s1> }, <pic>, <{valid}>, <{when}> ):display() ) ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):caption := <cap>] ;
         [; ATail( GetList ):capRow := <row> ; ATail( GetList ):capCol := <col> - __CapLength( #<cap> ) + 1] ;
         [; ATail( GetList ):message := <msg>] ; ATail( GetList ):display()
#command @ <row>, <col> GET <var>\[<s1,...>\]\[<s2,...>\] [PICTURE <pic>] [VALID <valid>] [WHEN <when>] ;
         [CAPTION <cap>] [MESSAGE <msg>] [SEND <snd>] => ;
         SetPos( <row>, <col> ) ; ;
         AAdd( GetList, __GetArray( {|| <var> }, <"var">, { <s1>, <s2> }, <pic>, <{valid}>, <{when}> ):display() ) ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):caption := <cap>] ;
         [; ATail( GetList ):capRow := <row> ; ATail( GetList ):capCol := <col> - __CapLength( #<cap> ) + 1] ;
         [; ATail( GetList ):message := <msg>] ; ATail( GetList ):display()
#command @ <row>, <col> GET <var>\[<s1,...>\]\[<s2,...>\]\[<s3,...>\] [PICTURE <pic>] [VALID <valid>] ;
         [WHEN <when>] [CAPTION <cap>] [MESSAGE <msg>] [SEND <snd>] => ;
         SetPos( <row>, <col> ) ; ;
         AAdd( GetList, __GetArray( {|| <var> }, <"var">, { <s1>, <s2>, <s3> }, <pic>, <{valid}>, ;
                                    <{when}> ):display() ) ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):caption := <cap>] ;
         [; ATail( GetList ):capRow := <row> ; ATail( GetList ):capCol := <col> - __CapLength( #<cap> ) + 1] ;
         [; ATail( GetList ):message := <msg>] ; ATail( GetList ):display()
#command @ <row>, <col> SAY <say> [<sayClauses,...>] GET <var> [<getClauses,...>] => ;
         @ <row>, <col> SAY <say> [<sayClauses>] ; @ Row(), Col() + 1 GET <var> [<getClauses>]
#command @ <row>, <col> GET <var> [<clauses,...>] RANGE <lo>, <hi> [<moreClauses,...>] => ;
         @ <row>, <col> GET <var> [<clauses>] VALID {| _1 | RangeCheck( _1, , <lo>, <hi> ) } [<moreClauses>]
#command @ <row>, <col> GET <var> [<clauses,...>] COLOR <color> [<moreClauses,...>] => ;
         @ <row>, <col> GET <var> [<clauses>] SEND colorDisp( <color> ) [<moreClauses>]
#command @ [<clauses,...>] COLOUR [<moreClauses,...>] => @ [<clauses>] COLOR [<moreClauses>]
/* The GETs of controls (docs/terminal.md#the-gets-of-controls): the Get, not shown, its control (shown), the reader
   that edits it; SEND goes to the Get, GUISEND to its control. TBROWSE puts the browse in the rectangle. The bitmaps,
   sizes and offsets are a graphic mode's, kept by the controls. */
#command @ <row>, <col> GET <var> CHECKBOX [VALID <valid>] [WHEN <when>] [CAPTION <cap>] [MESSAGE <msg>] ;
         [COLOR <color>] [FOCUS <fblock>] [STATE <sblock>] [STYLE <style>] [SEND <snd>] [GUISEND <gsnd>] ;
         [BITMAPS <bitmaps>] => ;
         SetPos( <row>, <col> ) ; ;
         AAdd( GetList, __GetControl( {| _1 | IIf( PCount() == 0, <var>, <var> := _1 ) }, <"var">, <{valid}>, ;
                                      <{when}> ) ) ; ;
         ATail( GetList ):control := _CheckBox_( <var>, <cap>, <msg>, <color>, <{fblock}>, <{sblock}>, <style>, ;
                                                 <bitmaps> ):display() ; ;
         ATail( GetList ):reader := {| a, b, c, d, e, f | GUIReader( a, b, c, d, e, f ) } ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):control:<gsnd>]
#command @ <top>, <left>, <bottom>, <right> GET <var> LISTBOX <items> [VALID <valid>] [WHEN <when>] ;
         [CAPTION <cap>] [MESSAGE <msg>] [COLOR <color>] [FOCUS <fblock>] [STATE <sblock>] [<drop: DROPDOWN>] ;
         [<scroll: SCROLLBAR>] [SEND <snd>] [GUISEND <gsnd>] [BITMAP <bitmap>] => ;
         SetPos( <top>, <left> ) ; ;
         AAdd( GetList, __GetControl( {| _1 | IIf( PCount() == 0, <var>, <var> := _1 ) }, <"var">, <{valid}>, ;
                                      <{when}> ) ) ; ;
         ATail( GetList ):control := _ListBox_( <top>, <left>, <bottom>, <right>, <var>, <items>, <cap>, <msg>, ;
                                                <color>, <{fblock}>, <{sblock}>, <.drop.>, <.scroll.>, ;
                                                <bitmap> ):display() ; ;
         ATail( GetList ):reader := {| a, b, c, d, e, f | GUIReader( a, b, c, d, e, f ) } ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):control:<gsnd>]
#command @ <row>, <col> GET <var> PUSHBUTTON [VALID <valid>] [WHEN <when>] [CAPTION <cap>] [MESSAGE <msg>] ;
         [COLOR <color>] [FOCUS <fblock>] [STATE <sblock>] [STYLE <style>] [SEND <snd>] [GUISEND <gsnd>] ;
         [SIZE X <sizex> Y <sizey>] [CAPOFF X <capxoff> Y <capyoff>] [BITMAP <bitmap>] ;
         [BMPOFF X <bmpxoff> Y <bmpyoff>] => ;
         SetPos( <row>, <col> ) ; ;
         AAdd( GetList, __GetControl( {| _1 | IIf( PCount() == 0, <var>, <var> := _1 ) }, <"var">, <{valid}>, ;
                                      <{when}> ) ) ; ;
         ATail( GetList ):control := _PushButt_( <cap>, <msg>, <color>, <{fblock}>, <{sblock}>, <style>, <sizex>, ;
                                                 <sizey>, <capxoff>, <capyoff>, <bitmap>, <bmpxoff>, ;
                                                 <bmpyoff> ):display() ; ;
         ATail( GetList ):reader := {| a, b, c, d, e, f | GUIReader( a, b, c, d, e, f ) } ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):control:<gsnd>]
#command @ <top>, <left>, <bottom>, <right> GET <var> RADIOGROUP <buttons> [VALID <valid>] [WHEN <when>] ;
         [CAPTION <cap>] [MESSAGE <msg>] [COLOR <color>] [FOCUS <fblock>] [STYLE <style>] [SEND <snd>] ;
         [GUISEND <gsnd>] => ;
         SetPos( <top>, <left> ) ; ;
         AAdd( GetList, __GetControl( {| _1 | IIf( PCount() == 0, <var>, <var> := _1 ) }, <"var">, <{valid}>, ;
                                      <{when}> ) ) ; ;
         ATail( GetList ):control := _RadioGrp_( <top>, <left>, <bottom>, <right>, <var>, <buttons>, <cap>, <msg>, ;
                                                 <color>, <{fblock}>, <style> ):display() ; ;
         ATail( GetList ):reader := {| a, b, c, d, e, f | GUIReader( a, b, c, d, e, f ) } ;
         [; ATail( GetList ):<snd>] [; ATail( GetList ):control:<gsnd>]
#command @ <top>, <left>, <bottom>, <right> GET <var> TBROWSE <browse> [VALID <valid>] [WHEN <when>] ;
         [MESSAGE <msg>] [SEND <snd>] [GUISEND <gsnd>] => ;
         SetPos( <top>, <left> ) ; ;
         AAdd( GetList, __GetControl( {| _1 | IIf( PCount() == 0, <var>, <var> := _1 ) }, <"var">, <{valid}>, ;
                                      <{when}> ) ) ; ;
         ATail( GetList ):control := <browse> ; ATail( GetList ):control:nTop := <top> ; ;
         ATail( GetList ):control:nLeft := <left> ; ATail( GetList ):control:nBottom := <bottom> ; ;
         ATail( GetList ):control:nRight := <right> ; ATail( GetList ):control:configure() ; ;
         ATail( GetList ):reader := {| a, b, c, d, e, f | TBReader( a, b, c, d, e, f ) } ;
         [; ATail( GetList ):control:message := <msg>] [; ATail( GetList ):<snd>] ;
         [; ATail( GetList ):control:<gsnd>]
/* READ's MENU is a TopBarMenu its accelerators and clicks reach; MSG AT the row and the columns of the GETs'
   messages, in MSG COLOR. */
#command READ SAVE                     => ReadModal( GetList )
#command READ                          => ReadModal( GetList ) ; GetList := {}
#command READ [MENU <menu>] [MSG AT <row>, <left>, <right> [MSG COLOR <color>]] => ;
         ReadModal( GetList, NIL, <menu>, <row>, <left>, <right>, <color> ) ; GetList := {}
#command READ SAVE [MENU <menu>] [MSG AT <row>, <left>, <right> [MSG COLOR <color>]] => ;
         ReadModal( GetList, NIL, <menu>, <row>, <left>, <right>, <color> )
#command CLEAR GETS                    => ReadKill( .T. ) ; GetList := {}
#command CLEAR                         => CLEAR SCREEN ; CLEAR GETS
#command SET FORMAT TO <proc>          => __SetFormat( {|| <proc>() } )
#command SET FORMAT TO <proc>.<ext>    => __SetFormat( {|| <proc>() } )
#command SET FORMAT TO <x:&>           => __SetFormat( IIf( Empty( <(x)> ), NIL, &( "{||" + <(x)> + "()}" ) ) )
#command SET FORMAT TO                 => __SetFormat()
#command CLOSE FORMAT                  => __SetFormat()
#command CLEAR ALL                     => ;
         CLOSE DATABASES ; CLOSE FORMAT ; CLEAR MEMORY ; CLEAR GETS ; SET ALTERNATE OFF ; SET ALTERNATE TO

/* The settings GET, READ and the menus read; SET TALK and the other dBASE settings Clipper's std.ch drops: nothing. */
#command SET BELL <x:ON,OFF,&>         => Set( _SET_BELL, <(x)> )
#command SET BELL (<x>)                => Set( _SET_BELL, <x> )
#command SET CONFIRM <x:ON,OFF,&>      => Set( _SET_CONFIRM, <(x)> )
#command SET CONFIRM (<x>)             => Set( _SET_CONFIRM, <x> )
#command SET ESCAPE <x:ON,OFF,&>       => Set( _SET_ESCAPE, <(x)> )
#command SET ESCAPE (<x>)              => Set( _SET_ESCAPE, <x> )
#command SET INTENSITY <x:ON,OFF,&>    => Set( _SET_INTENSITY, <(x)> )
#command SET INTENSITY (<x>)           => Set( _SET_INTENSITY, <x> )
#command SET SCOREBOARD <x:ON,OFF,&>   => Set( _SET_SCOREBOARD, <(x)> )
#command SET SCOREBOARD (<x>)          => Set( _SET_SCOREBOARD, <x> )
#command SET DELIMITERS <x:ON,OFF,&>   => Set( _SET_DELIMITERS, <(x)> )
#command SET DELIMITERS (<x>)          => Set( _SET_DELIMITERS, <x> )
#command SET DELIMITERS TO <c>         => Set( _SET_DELIMCHARS, <c> )
#command SET DELIMITERS TO DEFAULT     => Set( _SET_DELIMCHARS, "::" )
#command SET DELIMITERS TO             => Set( _SET_DELIMCHARS, "::" )
#command SET WRAP <x:ON,OFF,&>         => Set( _SET_WRAP, <(x)> )
#command SET WRAP (<x>)                => Set( _SET_WRAP, <x> )
#command SET MESSAGE TO <n> [<cent: CENTER, CENTRE>] => Set( _SET_MESSAGE, <n> ) ; Set( _SET_MCENTER, <.cent.> )
#command SET MESSAGE TO                => Set( _SET_MESSAGE, 0 ) ; Set( _SET_MCENTER, .F. )
#command SET EOL <x>                   => Set( _SET_EOL, <x> )
#command SET EOL TO <x>                => Set( _SET_EOL, <x> )
#command @ <row>, <col> PROMPT <prompt> [MESSAGE <msg>] => __AtPrompt( <row>, <col>, <prompt>, <msg> )
#command MENU TO <v>                   => <v> := __MenuTo( {| _1 | IIf( PCount() == 0, <v>, <v> := _1 ) }, <"v"> )
#command SET TALK <*x*>                =>
#command SET ECHO <*x*>                =>
#command SET HEADING <*x*>             =>
#command SET MENU <*x*>                =>
#command SET STATUS <*x*>              =>
#command SET STEP <*x*>                =>
#command SET SAFETY <*x*>              =>
#command SET WINDOW TITLE TO <c>       => WindowTitle( <c> )
#command SET WINDOW RESIZABLE <x:ON,OFF,&> => WindowResizable( Upper( <(x)> ) == "ON" )
#command SET WINDOW RESIZABLE (<x>)    => WindowResizable( <x> )

/* The keyboard (docs/terminal.md#keys-and-events). INPUT runs what was typed as a macro, unless it is empty. */
#command KEYBOARD <c>                  => __Keyboard( <c> )
#command CLEAR TYPEAHEAD               => __Keyboard()
#command SET TYPEAHEAD TO <n>          => Set( _SET_TYPEAHEAD, <n> )
#command SET EVENTMASK TO <n>          => Set( _SET_EVENTMASK, <n> )
#command SET VIDEOMODE TO <x>          => Set( _SET_VIDEOMODE, <x> )
#command SET KEY <n> TO <proc>         => SetKey( <n>, {| p, l, v | <proc>( p, l, v ) } )
#command SET KEY <n> TO <proc> ( [<list,...>] ) => SET KEY <n> TO <proc>
#command SET KEY <n> TO <proc:&>       => ;
         IIf( Empty( <(proc)> ), SetKey( <n>, NIL ), SetKey( <n>, {| p, l, v | <proc>( p, l, v ) } ) )
#command SET KEY <n> [TO]              => SetKey( <n>, NIL )
#command SET FUNCTION <n> [TO] [<c>]   => __SetFunction( <n>, <c> )
#command WAIT [<c>]                    => __Wait( <c> )
#command WAIT [<c>] TO <var>           => <var> := __Wait( <c> )
#command ACCEPT [<c>] TO <var>         => <var> := __Accept( <c> )
#command INPUT [<c>] TO <var>          => IF ! Empty( __Accept( <c> ) ) ; <var> := &( __AcceptStr() ) ; END

/* TEXT ... ENDTEXT: each line between them, as written, through QOut(), then QQOut(); `text` is the preprocessor's
   form that takes the lines (see preprocessor.md). TO FILE echoes them to a file. */
#command TEXT                          => text QOut, QQOut
#command TEXT TO FILE <(file)>         => __TextSave( <(file)>, , ".prn" ) ; text QOut, __TextRestore
#command TEXT TO PRINTER               => __TextSave( , .T. ) ; text QOut, __TextRestore

/* The console's destinations (docs/terminal.md#the-consoles-destinations). */
#command SET CONSOLE <x:ON,OFF,&>      => Set( _SET_CONSOLE, <(x)> )
#command SET CONSOLE (<x>)             => Set( _SET_CONSOLE, <x> )
#command SET ALTERNATE <x:ON,OFF,&>    => Set( _SET_ALTERNATE, <(x)> )
#command SET ALTERNATE (<x>)           => Set( _SET_ALTERNATE, <x> )
#command SET ALTERNATE TO              => Set( _SET_ALTFILE, "" )
#command SET ALTERNATE TO <(file)> [<add: ADDITIVE>] => Set( _SET_ALTFILE, <(file)>, <.add.> )
#command CLOSE ALTERNATE               => Set( _SET_ALTFILE, "" )
#command TYPE <(file)> [<print: TO PRINTER>] [TO FILE <(dest)>] => ;
         __TypeFile( <(file)>, <.print.> ) [; COPY FILE <(file)> TO <(dest)>]
#command TYPE <(file)> [<print: TO PRINTER>] => __TypeFile( <(file)>, <.print.> )

/* Files and directories (docs/runtime.md#files): where files are made and looked for, the DOS file commands. */
#command SET PATH TO <*path*>          => Set( _SET_PATH, <(path)> )
#command SET PATH TO                   => Set( _SET_PATH, "" )
#command SET DEFAULT TO <(path)>       => Set( _SET_DEFAULT, <(path)> )
#command SET DEFAULT TO                => Set( _SET_DEFAULT, "" )
#command SET DATABASE TO <oDb>         => Set( _SET_DATABASE, <oDb> )
#command SET DATABASE TO               => Set( _SET_DATABASE, NIL )
#command ERASE <(file)>                => FErase( <(file)> )
#command DELETE FILE <(file)>          => FErase( <(file)> )
#command RENAME <(old)> TO <(new)>     => FRename( <(old)>, <(new)> )
#command COPY FILE <(src)> TO <(dest)> => __CopyFile( <(src)>, <(dest)> )
#command DIR [<(spec)>]                => __Dir( <(spec)> )

/* The printer (docs/terminal.md#the-printer). */
#command SET PRINTER <x:ON,OFF,&>      => Set( _SET_PRINTER, <(x)> )
#command SET PRINTER (<x>)             => Set( _SET_PRINTER, <x> )
#command SET PRINTER TO                => Set( _SET_PRINTFILE, "" )
#command SET PRINTER TO <(file)> [<add: ADDITIVE>] => Set( _SET_PRINTFILE, <(file)>, <.add.> )
#command SET DEVICE TO SCREEN          => Set( _SET_DEVICE, "SCREEN" )
#command SET DEVICE TO PRINTER         => Set( _SET_DEVICE, "PRINTER" )
#command SET MARGIN TO <n>             => Set( _SET_MARGIN, <n> )
#command SET MARGIN TO                 => Set( _SET_MARGIN, 0 )
#command EJECT                         => __Eject()

/* Settings (see set.ch); the runtime's Set() holds the values. */

#command SET DECIMALS TO <x>           => Set( _SET_DECIMALS, <x> )
#command SET DECIMALS TO               => Set( _SET_DECIMALS, 0 )
#command SET EXACT <x:ON,OFF,&>        => Set( _SET_EXACT, <(x)> )
#command SET EXACT (<x>)               => Set( _SET_EXACT, <x> )
#command SET FIXED <x:ON,OFF,&>        => Set( _SET_FIXED, <(x)> )
#command SET FIXED (<x>)               => Set( _SET_FIXED, <x> )

#define _DFSET( x, y ) Set( _SET_DATEFORMAT, iif( __SetCentury(), x, y ) )
#command SET DATE [TO] AMERICAN        => _DFSET( "mm/dd/yyyy", "mm/dd/yy" )
#command SET DATE [TO] ANSI            => _DFSET( "yyyy.mm.dd", "yy.mm.dd" )
#command SET DATE [TO] BRITISH         => _DFSET( "dd/mm/yyyy", "dd/mm/yy" )
#command SET DATE [TO] FRENCH          => _DFSET( "dd/mm/yyyy", "dd/mm/yy" )
#command SET DATE [TO] GERMAN          => _DFSET( "dd.mm.yyyy", "dd.mm.yy" )
#command SET DATE [TO] ITALIAN         => _DFSET( "dd-mm-yyyy", "dd-mm-yy" )
#command SET DATE [TO] JAPANESE        => _DFSET( "yyyy/mm/dd", "yy/mm/dd" )
#command SET DATE [TO] USA             => _DFSET( "mm-dd-yyyy", "mm-dd-yy" )
#command SET DATE FORMAT [TO] <f>      => Set( _SET_DATEFORMAT, <f> )
#command SET TIME FORMAT [TO] <f>      => Set( _SET_TIMEFORMAT, <f> )
#command SET CENTURY <x:ON,OFF,&>      => __SetCentury( <(x)> )
#command SET LANGUAGE TO <x>           => Set( _SET_LANGUAGE, <(x)> )
#command SET CODEPAGE TO <x>           => Set( _SET_CODEPAGE, <(x)> )
#command SET CENTURY (<x>)             => __SetCentury( <x> )
#command SET EPOCH TO <y>              => Set( _SET_EPOCH, <y> )

#command QUIT                          => __Quit()
#command CANCEL                        => __Quit()

#command RUN <*cmd*>                   => __Run( #<cmd> )
#command RUN ( <cmd> )                 => __Run( <cmd> )
#command ! <*cmd*>                     => RUN <cmd>
#command RUN = <xpr>                   => ( run := <xpr> )
#command RUN := <xpr>                  => ( run := <xpr> )

#command BREAK [<x>]                   => __Break( <x> )

/* Clipper's compiler takes the procedure files SET PROCEDURE and DO <proc>.PRG name into the program: here they are
 * modules of the program (docs/projects.md), so SET PROCEDURE does nothing and DO calls the procedure. CALL calls the
 * procedure (a function of the program, or a C function declared with EXTERN C FUNCTION) with the values; TEXTBLOCK's
 * line is a comment. */
#command SET PROCEDURE TO [<*f*>]      =>
#command CLOSE PROCEDURE               =>
#command DO <proc>.PRG [WITH <list,...>] => DO <proc> [WITH <list>]
#command CALL <!proc!> [WITH <list,...>] => <proc>( <list> )
#command CALL <!proc!>() [WITH <list,...>] => <proc>( <list> )
#xcommand TEXTBLOCK [<*x*>]            =>

#endif /* _STD_CH */
