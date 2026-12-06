// _DBFCDX, Clipper 5.3's DBFCDX without its memos (its tables' memos DBT files, its orders CDX), and DBFMEMO over it:
// MemoSetSuper() takes the first driver it is given for the run, the later ones change nothing (Clipper's set-once
// chain). The expected output is Clipper's, running this same program (its output sent to a file). The tables start
// with "rdc", deleted at the end.
REQUEST DBFMEMO
REQUEST _DBFCDX

FIELD NUM, DATA1

PROCEDURE Main()
   dbCreate( "rdc1", { { "NUM", "N", 5, 0 }, { "DATA1", "M", 10, 0 } }, "_DBFCDX" )
   ? "_dbfcdx", File( "rdc1.dbt" ), File( "rdc1.fpt" )
   USE rdc1 VIA "_DBFCDX"
   APPEND BLANK
   DATA1 := "a dbt memo"
   INDEX ON NUM TAG num
   ? "used", RddName(), Lower( ordBagExt() ), ordName( 1 ), File( "rdc1.cdx" ), DATA1
   CLOSE
   ? "super", MemoSetSuper( "_DBFCDX" ), MemoSetSuper(), MemoSetSuper( "DBFNTX" ), MemoSetSuper()
   dbCreate( "rdc2", { { "NUM", "N", 5, 0 }, { "DATA1", "M", 10, 0 } }, "DBFMEMO" )
   USE rdc2 VIA "DBFMEMO"
   APPEND BLANK
   NUM := 2
   DATA1 := { "over", "cdx" }
   INDEX ON NUM TAG num
   ? "over", Lower( ordBagExt() ), ordName( 1 ), File( "rdc2.cdx" ), File( "rdc2.dbv" ), DATA1[ 2 ]
   CLOSE
   FErase( "rdc1.dbf" )
   FErase( "rdc1.dbt" )
   FErase( "rdc1.cdx" )
   FErase( "rdc2.dbf" )
   FErase( "rdc2.dbv" )
   FErase( "rdc2.cdx" )
RETURN
