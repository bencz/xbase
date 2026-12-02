// What a level holds besides the hero (creatures, items, the chest): an actor that answers the hero's touch and the
// hero's sword, each kind in its own way. The level asks, it does not look at what kind a thing is.
ABSTRACT CLASS Thing INHERIT Actor
   METHOD Touch( oPlay )                 INLINE NIL
   METHOD Sword( oPlay )                 INLINE NIL
ENDCLASS
