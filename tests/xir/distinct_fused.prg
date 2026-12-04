// Distinct names nothing of its module (its keys are the runtime's, __ValueKeys() and __ValuePosition()), so it runs
// in its caller's loop, its key block inlined there: no gen.new.
FUNCTION Kinds( a )
RETURN a:Distinct( {| x | x % 3 } ):Count()
