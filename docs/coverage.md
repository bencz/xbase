# Coverage

Inventory of the commands and runtime functions of the language, and what xbase implements. It is the work map:
update it in the same change that implements an item. Status: **done** (behavior checked against Clipper/Harbour),
*missing*.

Functions: 559 of 562 done. Commands (`std.ch` families): 157 of 157 done.

## Statements (grammar)

Statements are part of the compiler's grammar ([compiler.md](compiler.md#grammar)), not `std.ch` rules.

**FUNCTION**, **PROCEDURE**, **LOCAL**, **STATIC**, **RETURN**, **IF**, **DO CASE**, **SWITCH**, **WHILE**, **FOR**,
**FOR EACH**, **EXIT**, **LOOP**, **DO ... WITH**, **PRIVATE**, **PUBLIC**, **MEMVAR**, **FIELD**, **AREA** (xbase's:
[data.md](data.md#work-areas-and-queries)), **PARAMETERS**, **INIT PROCEDURE**, **EXIT PROCEDURE**, **EXTERN FUNCTION**
(an xbase declaration), **EXTERN C FUNCTION** (a C function, xbase's own: [ffi.md](ffi.md)), **STRUCTURE**, **UNION**,
**OPAQUE STRUCTURE** and **EXTERN C CALLBACK** (C's structures and callbacks, xbase's own), **BEGIN SEQUENCE** (with
`WITH` and `ALWAYS`), **TRY** (an xbase statement), **WITH OBJECT**, **USING** (an xbase statement), **YIELD**
(generators; asynchronous ones in `ASYNC` functions), **ASYNC FUNCTION**, **ASYNC PROCEDURE**, **ASYNC METHOD**, the
**AWAIT** operator and **AWAIT FOR EACH** (xbase's own), **DECLARE**, **EXTERNAL** (Clipper's name list), **ANNOUNCE**,
**CLASS ... ENDCLASS** and **METHOD** (xbase's classes, with **ABSTRACT**, **FINAL**, **INTERFACE ... ENDINTERFACE** and
**IMPLEMENTS**, and xbase's **ATTRIBUTE** lines on a class and its members, which reflection reads); `AS type` after a
declared name wherever Harbour takes one (a hint for the optimizer, as Harbour ignores it:
[compiler.md](compiler.md#grammar); a class member's is kept for reflection)

## Commands (std.ch)

Grouped by their leading words; each group covers every variant of the command.

**!**, **?**, **??**, **@**, **ACCEPT**, **APPEND**, **APPEND BLANK**, **AVERAGE**, **CALL**, **CANCEL**, **CLEAR**,
**CLEAR ALL**, **CLEAR GETS**, **CLEAR MEMORY**, **CLEAR SCREEN**, **CLEAR TYPEAHEAD**, **CLOSE**, **CLOSE ALL**,
**CLOSE ALTERNATE**, **CLOSE DATABASES**, **CLOSE FORMAT**, **CLOSE INDEXES**, **CLOSE PROCEDURE**, **CLS**, **COMMIT**,
**CONTINUE**, **COPY**, **COPY FILE**, **COUNT**, **CREATE**, **DELETE**, **DELETE FILE**, **DELETE TAG**, **DIR**,
**DISPLAY**, **DO**, **EJECT**, **END**, **ENDCASE**, **ENDDO**, **ENDFOR**, **ENDIF**, **ENDSEQUENCE**, **ERASE**,
**FIND**, **GO**, **GOTO**, **INDEX ON**, **INPUT**, **JOIN**, **KEYBOARD**, **LABEL FORM**, **LIST**, **LOCATE**,
**MENU**, **NEXT**, **PACK**, **QUIT**, **READ**, **READ SAVE**, **RECALL**, **REINDEX**, **RELEASE**, **RELEASE ALL**,
**RENAME**, **REPLACE**, **REPORT FORM**, **REQUEST**, **RESTORE**, **RESTORE SCREEN**, **RUN**, **SAVE**, **SAVE ALL**,
**SAVE SCREEN**, **SAVE TO**, **SEEK**, **SELECT**, **SET ALTERNATE**, **SET AUTOPEN**, **SET AUTORDER**, **SET
AUTOSHARE**, **SET BELL**, **SET CENTURY**, **SET CODEPAGE** (an xbase command), **SET COLOR**, **SET COLOUR**, **SET
CONFIRM**, **SET CONSOLE**, **SET CURSOR**, **SET DATE**, **SET DBFLOCKSCHEME** (an extension of Harbour's:
[rdd.md](rdd.md#the-file-protocol)), **SET DECIMALS**, **SET DEFAULT**, **SET DELETED**, **SET DELIMITERS**, **SET
DESCENDING**, **SET DEVICE**, **SET DIRCASE** (an extension of Harbour's: [runtime.md](runtime.md#files)), **SET
DIRSEPARATOR** (an extension of Harbour's: [runtime.md](runtime.md#files)), **SET ECHO**, **SET EOL**, **SET EPOCH**,
**SET ESCAPE**, **SET EVENTMASK**, **SET EXACT**, **SET EXCLUSIVE**, **SET FILECASE** (an extension of Harbour's:
[runtime.md](runtime.md#files)), **SET FILTER**, **SET FIXED**, **SET FORMAT**, **SET FUNCTION**, **SET HARDCOMMIT** (an
extension of Harbour's: [rdd.md](rdd.md#settings)), **SET HEADING**, **SET INDEX**, **SET INTENSITY**, **SET KEY**,
**SET LANGUAGE** (an xbase command), **SET MARGIN**, **SET MBLOCKSIZE**, **SET MEMOBLOCK**, **SET MENU**, **SET
MESSAGE**, **SET MFILEEXT**, **SET OPTIMIZE**, **SET ORDER**, **SET PATH**, **SET PRINTER**, **SET PROCEDURE**, **SET
RELATION**, **SET SAFETY**, **SET SCOPE**, **SET SCOPEBOTTOM**, **SET SCOPETOP**, **SET SCOREBOARD**, **SET SOFTSEEK**,
**SET STATUS**, **SET STEP**, **SET STRICTREAD**, **SET TALK**, **SET TIME** (Harbour's `SET TIME FORMAT`:
[runtime.md](runtime.md#functions)), **SET TYPEAHEAD**, **SET UNIQUE**, **SET VIDEOMODE**, **SET WRAP**, **SKIP**,
**SORT**, **STORE**, **SUM**, **TEXT**, **TEXTBLOCK**, **TOTAL**, **TYPE**, **UNLOCK**, **UPDATE**, **USE**, **WAIT**,
**ZAP**; xbase's own: **SET WINDOW** ([terminal.md](terminal.md#settings-without-a-clipper-form)), **SYNCHRONIZED**,
**AWAIT SYNCHRONIZED** ([concurrency.md](concurrency.md#threads)), **USE QUERY**, **USE ... DATABASE**, **SET DATABASE**
([data.md](data.md#work-areas-and-queries))

Other standard headers, each to be provided with the matching runtime support: `common.ch` (provided: the logical
constants, the `IS...()` type tests through `ValType()`, `DEFAULT ... TO`, `UPDATE ... IF ... TO`), `inkey.ch`
(provided), `set.ch` (partial), `error.ch` (provided: the severities and generic codes), `fileio.ch`, `directry.ch` and
`dbstruct.ch` (provided), `box.ch` and `setcurs.ch` (provided), `getexit.ch` (provided), `color.ch` (provided),
`memoedit.ch` (provided), `achoice.ch` and `dbedit.ch` (provided), `tbrowse.ch` (provided), `browsys.ch` (provided: the
arrays of the functions over a browse), `button.ch` (provided), `ord.ch` (provided:
`ordScope()`'s bounds and `dbOrderInfo()`'s codes; its commands are `std.ch`'s), `dbinfo.ch` and `rddsys.ch` (provided),
`assert.ch` (provided: `ASSERT`, nothing with `NDEBUG`), `simpleio.ch` (provided: `?`, `??` through `OutStd()`, `ACCEPT`
from the standard input), `blob.ch` (provided: values by pointer and the root of FlexFile memo files too,
[rdd.md](rdd.md#information-functions)); xbase's own `terminal.ch` (provided: what a terminal driver uses,
[terminal.md](terminal.md#drivers-written-in-xbase)) and `dborder.ch` (provided: what a data driver that keeps orders
uses, [rdd.md](rdd.md#drivers-written-in-xbase)).

## Functions

### Databases (RDD core) (121 of 121 done)

**AFields**, **Alias**, **Bof**, **dbAppend**, **dbClearFilter** (**dbClearFil**, the name Clipper documents),
**dbClearIndex** (**dbClearInd**, the name Clipper documents), **dbClearRelation** (**dbClearRel**, the name Clipper
documents), **dbCloseAll**, **dbCloseArea**, **dbCommit**, **dbCommitAll**, **dbCreate**, **dbCreateIndex**
(**dbCreateInd**, the name Clipper documents), **dbDelete**, **dbEval**, **Dbf**, **DBFBLOB**, **DBFDBT** (Harbour's, a
driver here: [rdd.md](rdd.md#drivers)), **dbFieldInfo**, **dbFileGet**, **dbFilePut**, **dbFilter**, **DBFMEMO**,
**DBFSMT** (Harbour's, a driver here: [rdd.md](rdd.md#drivers)), **dbGoBottom**, **dbGoto**, **dbGoTop**, **dbInfo**,
**dbOrderInfo**, **dbRecall**, **dbRecordInfo**, **dbReindex**, **dbRelation**, **dbRLock**, **dbRLockList**,
**dbRSelect**, **dbRUnlock**, **dbSeek**, **dbSelectArea** (**dbSelectAr**, the name Clipper documents),
**dbSetDriver**, **dbSetFilter**, **dbSetIndex**, **dbSetOrder**, **dbSetRelation** (**dbSetRelat**, the name Clipper
documents), **dbSkip**, **dbStruct**, **dbTableExt**, **dbUnlock**, **dbUnlockAll**, **dbUseArea**, **Deleted**,
**Delim**, **Eof**, **FCount**, **FieldGet**, **FieldName**, **FieldPos**, **FieldPut**, **FLock**, **Found**,
**Header**, **IndexExt**, **IndexKey**, **IndexOrd**, **LastRec**, **Lock**, **LUpdate**, **MemoSetSuper**, **NetErr**,
**ordBagClear** (an extension of Harbour's: [rdd.md](rdd.md#orders)), **ordBagExt**, **ordBagName**, **ordCondSet**,
**ordCount**, **ordCreate**, **ordCustom** (an extension of Harbour's: [rdd.md](rdd.md#orders)), **ordDescend**,
**ordDestroy**, **ordFindRec** (an extension of Harbour's: [rdd.md](rdd.md#orders)), **ordFor**, **ordIsUnique**,
**ordKey**, **ordKeyAdd**, **ordKeyCount**, **ordKeyDel**, **ordKeyGoto**, **ordKeyNo**, **ordKeyRelPos** (an extension
of Harbour's: [rdd.md](rdd.md#orders)), **ordKeyVal**, **ordListAdd**, **ordListClear**, **ordListRebuild**,
**ordName**, **ordNumber**, **ordScope**, **ordSetFocus**, **ordSetRelation**, **ordSkipRaw** (an extension of
Harbour's: [rdd.md](rdd.md#orders)), **ordSkipUnique**, **ordWildSeek** (an extension of Harbour's:
[rdd.md](rdd.md#orders)), **rddList**, **rddName**, **rddRegister** ([rdd.md](rdd.md#drivers)), **rddSetDefault**,
**RDDSYS**, **RecCount**, **RecNo**, **RecSize**, **RLock**, **SDF**, **Select**, **Used**, **_DBF**, **_DBFCDX**,
**_dtxCondSet**

### Databases (SIx/HiPer-SEEK extensions) (115 of 115 done)

SIx 3's functions of orders, keys and drivers: [rdd.md](rdd.md#six-functions); of tables, memos, locks, encryption,
compression and triggers: [rdd.md](rdd.md#six-tables); HiPer-SEEK indexes: [rdd.md](rdd.md#hiper-seek-indexes).

**hs_Add**, **hs_Close**, **hs_Create**, **hs_Delete**, **hs_Filter**, **hs_IfDel**, **hs_Index**, **hs_KeyCount**,
**hs_Next**, **hs_Open**, **hs_Replace**, **hs_Set**, **hs_Undelete**, **hs_Verify**, **hs_Version** (HiPer-SEEK
indexes: [rdd.md](rdd.md#hiper-seek-indexes)), **rdd_Count**, **rdd_Info**, **rdd_Name**, **sxChar**, **sxDate**,
**sxLog**, **sxNum**, **sx_AutoOpen**, **sx_AutoShare**, **sx_Blob2File**, **sx_Chill**, **sx_ClrScope**,
**sx_Compress**, **sx_dbCreate**, **sx_DbfDecrypt**, **sx_DbfEncrypt**, **sx_Decompress**, **sx_Decrypt**,
**sx_DefTrigger**, **sx_Descend**, **sx_DToP**, **sx_Encrypt**, **sx_Error**, **sx_FCompress**, **sx_FDecompress**,
**sx_File2Blob**, **sx_FileOrder**, **sx_FNameParser**, **sx_Freeze**, **sx_GetLocks**, **sx_IDType**,
**sx_IndexCount**, **sx_IndexName**, **sx_IndexType**, **sx_IniHeader**, **sx_IsDBT**, **sx_IsFLocked**,
**sx_IsLocked**, **sx_IsMyROX**, **sx_IsReadonly**, **sx_IsReindex**, **sx_IsROXLock**, **sx_IsSem**, **sx_IsShared**,
**sx_I_IndexName**, **sx_I_TagName**, **sx_KeyAdd**, **sx_KeyCount**, **sx_KeyData**, **sx_KeyDrop**, **sx_KeyGoto**,
**sx_KeyNo**, **sx_KeySincluded**, **sx_KeySkip**, **sx_KillSem**, **sx_KillTag**, **sx_LockRetry**, **sx_MakeSem**,
**sx_MemoBlk**, **sx_MemoExt**, **sx_MemoPack**, **sx_PToD**, **sx_Rlock**, **sx_Rollback**, **sx_ROXLock**,
**sx_ROXUnlock**, **sx_SeekLast**, **sx_SetFileOrd**, **sx_SetMemoBlock**, **sx_SetPass**, **sx_SetScope**,
**sx_SetTag**, **sx_SetTrigger**, **sx_SetTurbo**, **sx_SkipUnique**, **sx_SlimFast**, **sx_SortOption**, **sx_Step**,
**sx_StrXCheck**, **sx_TableName**, **sx_TableType**, **sx_TagCount**, **sx_TagInfo**, **sx_TagNo**, **sx_TagOrder**,
**sx_Tags**, **sx_TagUnique**, **sx_Thermometer**, **sx_TurboArea**, **sx_Unlock**, **sx_Version**, **sx_VFGet**,
**sx_VSigLen**, **sx_Warm**, **sx_WildMatch**, **sx_WildSeek**, **_sxOpenInit**, **_sx_IniInit**, **_sx_StrCompress**,
**_sx_StrDecompress**

### Dates and times (13 of 13 done)

**CDoW**, **CMonth**, **CToD**, **Date**, **Day**, **DoW**, **DToC**, **DToS**, **Month**, **Seconds**, **SToD**,
**Time**, **Year**

### Arrays (12 of 12 done)

**AAdd**, **AClone**, **ACopy**, **ADel**, **AEval**, **AFill**, **AIns**, **Array**, **AScan**, **ASize**, **ASort**,
**ATail**

### Files, directories and environment (23 of 23 done)

**ADir**, **CurDir**, **DirChange**, **Directory**, **DiskChange**, **DiskName**, **DiskSpace**, **FClose**,
**FCreate**, **FErase**, **FError**, **File**, **FOpen**, **FRead**, **FReadStr**, **FRename**, **FSeek**,
**FSetDevMod**, **FWrite**, **GetEnv**, **IsDisk**, **MemoRead**, **MemoWrit** ([runtime.md](runtime.md#files))

### Screen, keyboard, mouse and UI (124 of 124 done)

Built on one terminal interface (screen model of character and color cells, cursor; the keyboard's queue) with drivers
([terminal.md](terminal.md)): plain standard output (pipes, tests, servers), a dump of the screen for tests, xbase's
own terminal driver (Linux, macOS, BSD) and the Windows console. The driver is chosen when the program starts or by a
runtime switch on the command line, never by an environment variable.

**Accelerator** (Harbour's: [terminal.md](terminal.md#get-and-read)), **AChoice**, **Alert**, **ApplyDefau**,
**Browse**, **ButtnDefCo**, **CheckBox**, **CheckDefCo**, **Col**, **ColorSelect**, **ComboDefCo**, **dbEdit**,
**DevOut**, **DevOutPict**, **DevPos**, **DispBegin**, **DispBox**, **DispCount**, **DispEnd**, **DispOut**,
**DispOutAt**, **EraseGetMsg** (Harbour's: [terminal.md](terminal.md#get-and-read)), **GetActive**, **GetApplyKey**,
**GetClrBack**, **GetClrFore**, **GetClrPair**, **GetDoSetKey**, **GetNew**, **GetPairLen**, **GetPairPos**,
**GetPostValidate**, **GetPreValidate**, **GetReader**, **GUIApplyKey**, **GUIPostValidate**, **GUIPreValidate**,
**GUIReader**, **HitTest** (Harbour's: [terminal.md](terminal.md#get-and-read)), **Inkey**, **IsQuick** (Harbour's:
[terminal.md](terminal.md#menus)), **IsShortcut**, **LastKey**, **ListBDefCo**, **ListBox**, **MaxCol**, **MaxRow**,
**MCol**, **MDblClk**, **MemoEdit**, **MenuDefCol**, **MenuItem**, **MenuModal**, **MHide**, **MLeftDown**,
**MPresent**, **MRestState**, **MRightDown**, **MRow**, **MSaveState**, **MSetBounds**, **MSetCursor**, **MSetPos**,
**MShow**, **NextKey**, **OutErr**, **OutStd**, **PCol**, **Popup**, **PRow**, **PushButton**, **QOut**, **QQOut**,
**RadGrDefCo**, **RadioButton** (**RadioButto**, the name Clipper documents), **RadioGroup**, **RadItDefCo**,
**RangeCheck**, **ReadExit**, **ReadFormat**, **ReadInsert**, **ReadKill**, **ReadModal**, **ReadStats** (Harbour's, set
more safely: [terminal.md](terminal.md#get-and-read)), **ReadUpdated**, **ReadVar**, **Row**, **Scroll**, **ScrollBar**,
**SetBlink**, **SetClrPair**, **SetColor**, **SetCursor**, **SetKey**, **SetPos**, **SetPosBS**, **SetPRC**,
**ShowGetMsg** (Harbour's: [terminal.md](terminal.md#get-and-read)), **ShowMsg** (Harbour's:
[terminal.md](terminal.md#get-and-read)), **TApplyKey**, **TBAddCol**, **TBApplyKey**, **TBBBlock**, **TBClose**,
**TBColumnNew**, **TBCreate**, **TBDelCol**, **TBDisplay**, **TBEditCell**, **TBFBlock**, **TBGoBot**, **TBGoTop**,
**TBInsCol**, **TBModal**, **TBMouse**, **TBReader**, **TBrowseNew**, **TBSBlock**, **TBSkip**, **Updated**,
**_CHECKBOX_**, **_LISTBOX_**, **_PUSHBUTT_**, **_RADIOGRP_**

### Errors (4 of 4 done)

**DosError**, **ErrorBlock**, **ErrorNew**, **ErrorSys**

### Numbers and math (21 of 21 done)

**Abs**, **Bin2I**, **Bin2L**, **Bin2W**, **Descend**, **Exp**, **I2Bin**, **Int**, **IsPrinter**, **L2Bin**,
**LenNum**, **Log**, **Max**, **Min**, **Mod**, **Round**, **Sqrt**, **Str**, **SubStr**, **Transform**, **Val**

### Strings (33 of 33 done)

**AllTrim**, **Asc**, **At**, **Chr**, **HardCR**, **IsAlpha**, **IsDigit**, **IsLower**, **IsUpper**, **Left**,
**Len**, **Lower**, **LTrim**, **MemoLine**, **MemoTran**, **MLCount**, **MLCToPos**, **MLPos**, **MPosToLC**, **PadC**,
**PadL**, **PadR**, **RAt**, **Replicate**, **Right**, **RTrim**, **SoundEx**, **Space**, **StrTran**, **StrZero**,
**Stuff**, **Upper**, **Word**

### Language, settings and runtime (93 of 96 done)

**AltD**, **AMPM**, **Break**, **cftsAdd**, **cftsClose**, **cftsCrea**, **cftsDelete**, **cftsIfDel**, **cftsNext**,
**cftsOpen**, **cftsRecN**, **cftsReplac**, **cftsSet**, **cftsUndel**, **cftsVeri**, **cftsVers** (HiPer-SEEK's, not
Clipper 5.3's: [rdd.md](rdd.md#hiper-seek-indexes)), **CLIPPER520** (Clipper 5.2's mark, Harbour's), **CLIPPER530** (the
mark Clipper's modules link against: [runtime.md](runtime.md#clippers-internal-functions)), **Days**, **dbDrop** (an
extension of Harbour's: [rdd.md](rdd.md#a-tables-files)), **dbExists** (an extension of Harbour's:
[rdd.md](rdd.md#a-tables-files)), **DBFCDX**, **DBFMDX** (the driver and its MDX orders: [rdd.md](rdd.md#drivers)),
**DBFFPT** (the driver: [rdd.md](rdd.md#drivers)), **DBFNDX** (the driver and its NDX orders: [rdd.md](rdd.md#drivers)),
**DBFNSX** (the driver, its NSX orders and SMT memos: [rdd.md](rdd.md#drivers)), **DBFNTX**, **DbgShadow**, **dbRename**
(an extension of Harbour's: [rdd.md](rdd.md#a-tables-files)), **DefPath**, **DirRemove**, **Do**, **ElapTime**,
**Empty**, **ErrorInHandler**, **ErrorLevel**, **Eval**, **FieldBlock**, **FieldDec**, **FieldLen**, **FieldType**,
**FieldWBlock**, **FKLabel**, **FKMax**, **Get**, **GetE**, *IOUSR_Register* (Harbour's, not Clipper 5.3's:
[runtime.md](runtime.md#clippers-internal-functions)), *IOUSR_SetError* (Harbour's), **IsAffirm**, **IsColor**,
**IsDefColor**, **IsNegative**, **MakeDir**, **Memory**, **MemVarBlock**, **MMiddleDown** (Harbour's:
[terminal.md](terminal.md#the-mouse)), **NationMsg**, **NetName**, **NoSnow**, **OS**, **Pad**, **PCount**,
**ProcFile**, **ProcLine**, **ProcName**, **PValue**, **rddInfo** (an extension of Harbour's:
[rdd.md](rdd.md#information-functions)), **ReadKey**, **RestScreen**, **SaveScreen**, **Secs**, **Set**, **SetCancel**,
**SetMode**, **SetTypeahead**, **SIXCDX** (the driver: [rdd.md](rdd.md#drivers)), **sx_ClearOrder**, **sx_FindRec**
([rdd.md](rdd.md#six-functions)), *SYMBOL* (no function of Clipper 5.3, nor here:
[runtime.md](runtime.md#clippers-internal-functions)), **SYSINIT**, **TBColumn**, **TBrowse**, **TBrowseDB**, **Tone**,
**TopBar**, **Trim**, **TString**, **Type**, **ValType**, **Version**, **_eInstVar**, **_GetNumCol**, **_IsGraphic**,
**_NatMsgVer**, **_NatSortVer**, **_SetVideoMode**

## xbase functions

Functions of xbase's own runtime, beyond Clipper's: **ElapsedMs** (milliseconds since the program started, from a
monotonic clock, for timing), **UnixTime** (the seconds since 1970-01-01 00:00:00 UTC, the system's clock),
**FOpenRegular** (a regular file opened for reading, optionally beneath a folder without a symbolic link and of one
name unless allowed: see
[runtime.md](runtime.md#files)), the bit functions **BitAnd**, **BitOr**, **BitXor**, **BitNor**, **BitNot**,
**BitShl**, **BitShr** (see [runtime.md](runtime.md#functions)), the unsigned integers' **UInt64** and **Int64**
([runtime.md](runtime.md#unsigned-integers)), **Throw** (`Break()` for `TRY`), the character functions
**CharAsc**, **CharAt**, **CharChr**, **CharLeft**, **CharLen**, **CharRight**, **CharSubStr** and **CPConvert** (see
[runtime.md](runtime.md#codepages)), the window's **WindowTitle** and **WindowResizable**
([terminal.md](terminal.md#settings-without-a-clipper-form)), the class **TerminalDriver**, the base of a terminal
driver written in xBase, the classes **TerminalDevice** and **ConsoleDevice**, the terminal and the Windows console
such a driver uses, and **TerminalInUse**, the driver in use ([terminal.md](terminal.md#drivers-written-in-xbase)).

Math, from the CA-Tools library ([runtime.md](runtime.md#functions)): **ACos**, **ASin**, **ATan**, **Atn2**,
**Ceiling**, **Cos**, **Cosh**, **Cot**, **DToR**, **Fact**, **Floor**, **Log10**, **Pi**, **RToD**, **Sign**,
**Sin**, **Sinh**, **Tan**, **Tanh**.

JSON ([json.md](json.md)): **JsonEncode**, **JsonDecode** (values, and objects through their classes' reflection);
**JsonSerializer** and **JsonSerializerOptions** (xbase's, after .NET's: objects by their declarations and attributes;
the constants of `json.ch`), `__JsonDate()`, `__JsonEncodePlain()`, `__JsonNumber()`, `__JsonRead()`.

Hashes ([runtime.md](runtime.md#hashes)): **Hash**, **HAllocate**, **HCaseMatch**, **HClear**, **HClone**, **HCopy**,
**HDel**, **HDelAt**, **HEval**, **HFill**, **HGet**, **HGetDef**, **HHasKey**, **HKeyAt**, **HKeys**, **HMerge**,
**HPairAt**, **HPos**, **HScan**, **HSet**, **HSort**, **HValueAt**, **HValues**.

Threads ([concurrency.md](concurrency.md#threads)): **AtomicInt**, **Condition**, **Mutex** (with `LockAsync`,
`HoldAsync`, and its holder's `Dispose`), **Semaphore** (with `WaitAsync`), **ThreadStart** (the `Thread` object's
`Join` and `IsAlive`).

Tasks ([concurrency.md](concurrency.md#tasks)): **CancellationTokenSource** (and its token), **Channel**,
**TaskCompletionSource**, **TaskDelay**, **TaskFromResult**, **TaskRun**, **TaskTimeout**, **TaskUnobservedBlock**
(xbase: the failures of tasks nothing observed), **TaskWhenAll**, **TaskWhenAny**, **TaskWorkers** (xbase: the pool's
workers alive, its target and its most), **TaskYield** (the `Task` object's `Result`, `Wait`, `IsCompleted`, `IsFailed`,
`IsCanceled`, `Error`, `ContinueWith`).

Sockets ([concurrency.md](concurrency.md#sockets), xbase's): **Socket** (TCP streams and UDP datagrams over IPv4 and
IPv6; the codes of `socket.ch`), **SocketErrorText** (the text of a code of `socket.ch`).

TLS, the `tls` library ([libraries.md](libraries.md#tls), xbase's): **TlsStream** (TLS over any stream, client and
server, ALPN and SNI), **TlsClientContext**, **TlsServerContext** (the codes of `tls.ch`).

Objects ([runtime.md](runtime.md#classes)): **ClassAssociate** (`ASSOCIATE CLASS`), **ObjAttributes**,
**ObjClassNumber**, **ObjFromClass**, `__ObjGetSlot()`, `__ObjSetSlot()`, `__TypeLetters()` (xbase's reflection,
[runtime.md](runtime.md#reflection); the constants of `reflect.ch`), **Enumerable** (the class
collections inherit; the built-in types' classes are `SCALAR CLASS`es), **OrderedEnumerable** (the class of `OrderBy`'s
ordered sequences), **ObjHasMethod**, **ObjHasVar**, **ObjImplements**, **ObjIsKindOf**, **ObjMethods**, **ObjSend**,
**ObjVars**; the interfaces `IEnumerable`, `IEnumerator`, `IOrderedEnumerable` and `IDisposable`. Expression trees
([data.md](data.md#expression-trees), xbase): a block's `Expression()`, the abstract class `Expression` (no function: it
makes no objects) and its classes **LambdaExpr**, **ParameterExpr**, **ConstantExpr**, **VariableExpr**, **FieldExpr**,
**UnaryExpr**, **BinaryExpr**, **IIfExpr**, **CallExpr**, **SendExpr**, **MemberExpr**, **IndexExpr**, **ArrayExpr**,
**HashExpr**, **OtherExpr**. Queries ([data.md](data.md#queries), xbase): the interfaces `IQueryable`, `IQueryProvider`,
`IGrouping`; the common layer: **Database** (`Open`, `Register`), **Table**, **DbfDatabase**, **DbfTable**,
**WorkArea**, **TableQueryProvider**, **dbArea()**, drivers written in xBase (**DatabaseDriver**, the abstract
`DriverTable`, `__RddRegister()`: [rdd.md](rdd.md#drivers-written-in-xbase)), `__DataUnsupported()`, `__QueryTests()`,
`__QueryKept()`, `__QueryComparisons()`, `__AreaObject()`,
`__AreaGeneration()`, `__AreaCheck()`, `__DataNotOpen()`, `__dbOpenOwn()`, `__dbRow()`, `__dbFieldsFit()`; a query as a
work area: **AsField()**, `__dbUseQuery()`, `__dbUseDatabase()`, `__AreaRecords()`, `__AreaKeeps()`,
`__AreaPacks()`, `__AreaWritable()`,
`__QueryChain()`, `__RowIs()`, `__DataNotTable()`, `__dbStructFits()`, `__dbFieldHeld()`;
**Queryable** (`From`, its operators and values, their `...Async` forms), **OrderedQueryable**, the abstract
`QueryProvider`, **MemoryQueryProvider**, **Grouping**, **SourceExpr**, **QueryExpr**, **ValueLookup** (keys equal by
value), `__ValueKey()`, `__ValueEqual()`, `__ValueKeys()`, `__ValuePosition()`; `Row` objects; `Enumerable`'s
`AsQueryable`, `Join`, `LeftJoin`, `GroupJoin`, `DefaultIfEmpty`; the query syntax `FROM ... SELECT ...` of `std.ch`.
