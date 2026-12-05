// ord.ch alone gives dbFieldInfo()'s DBS_NAME to DBS_DEC, as Clipper's does.
#include "ord.ch"
x := dbFieldInfo( DBS_NAME, 1 ) + dbFieldInfo( DBS_DEC, 1 )
