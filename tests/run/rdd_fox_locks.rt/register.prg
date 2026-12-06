// A library's INIT procedure, which runs before the program's code: it registers rdd_fox_locks.c's driver.
EXTERN FUNCTION FoxRegister() NATIVE

INIT PROCEDURE FoxRegistration()
   FoxRegister()
RETURN
