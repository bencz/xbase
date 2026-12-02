// A module of its own: its blocks' trees read its own STATICs.
STATIC s_cOther := "other module"

FUNCTION OtherModuleBlock()
RETURN {| r | r:NAME == s_cOther }
