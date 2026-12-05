// ord.ch and dbstruct.ch both define DBS_NAME to DBS_DEC, as Clipper's do: the same values, so including both, in
// either order, warns of no redefinition.
#include "ord.ch"
#include "dbstruct.ch"
#include "ord.ch"
PROCEDURE Main()
   ? DBS_NAME, DBS_TYPE, DBS_LEN, DBS_DEC, DBS_ALEN, DBOI_CUSTOM
RETURN
