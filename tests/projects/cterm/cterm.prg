// The test library CTERM: its INIT procedure registers its terminal driver, written in C (driver.c), as the default,
// before the terminal opens. A program only has to link the library to use it.
EXTERN FUNCTION CTermRegister() NATIVE LIBRARY CTerm

INIT PROCEDURE CTermRegistration()
   CTermRegister()
RETURN
