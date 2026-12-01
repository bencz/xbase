// A send to an object whose class is not known (a parameter) versioned on its class (speculate-sends), the method then
// inlined in the version for the class: the method's own sends to Self there reach what the object's class does,
// resolved without testing its class again (ClassInfo::at, the dominating object.is).
FUNCTION Measure( o )
RETURN o:Total()

CLASS TPair
   VAR first INIT 1
   VAR last INIT 2
   METHOD Total() INLINE ::first + ::last
ENDCLASS
