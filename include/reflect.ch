/* reflect.ch - reflection on objects (docs/runtime.md#reflection): the elements of what ObjVars( oObject, .T. ) and
 * ObjMethods( oObject, .T. ) give for each member, and of each attribute ObjAttributes() gives.
 *
 * Only #define lines and C comments: the runtime (C) includes this same file, so the values are defined once. */

#ifndef XB_REFLECT_CH
#define XB_REFLECT_CH

/* A member's details: an array of MEMBER_LEN elements. */
#define MEMBER_NAME        1  /* its message in upper case */
#define MEMBER_DECLARED    2  /* its name as declared */
#define MEMBER_TYPE        3  /* its AS type's form ("NUMERIC", "CLASS Person", "ARRAY OF CLASS Line"), NIL without */
#define MEMBER_ATTRIBUTES  4  /* its attributes, as ObjAttributes() gives them */
#define MEMBER_SCOPE       5  /* MEMBER_EXPORTED, MEMBER_PROTECTED or MEMBER_HIDDEN */
#define MEMBER_READONLY    6  /* a READONLY variable (of a runtime class: one a message only reads), or an ACCESS
                                 whose name no message from outside the class assigns (no EXPORTED ASSIGN) */
#define MEMBER_CLASS       7  /* the class that declares it, in upper case */
#define MEMBER_SLOT        8  /* an instance variable's position among the object's variables; 0: none */
#define MEMBER_PARAMS      9  /* a method's parameters as its declaration names them: { { cName, cType }, ... } */
#define MEMBER_KIND       10  /* MEMBER_VARIABLE, MEMBER_CLASSVAR, MEMBER_METHOD or MEMBER_ACCESS */
#define MEMBER_LEN        10

/* MEMBER_SCOPE */
#define MEMBER_EXPORTED    0
#define MEMBER_PROTECTED   1
#define MEMBER_HIDDEN      2

/* MEMBER_KIND */
#define MEMBER_VARIABLE    1  /* an instance variable */
#define MEMBER_CLASSVAR    2  /* a class variable */
#define MEMBER_METHOD      3  /* a METHOD (an INLINE one too) */
#define MEMBER_ACCESS      4  /* an ACCESS method */

/* A parameter of MEMBER_PARAMS: an array of PARAM_LEN elements. */
#define PARAM_NAME         1  /* as declared */
#define PARAM_TYPE         2  /* its AS type's form, NIL without one */
#define PARAM_LEN          2

/* An attribute: an array of ATTRIBUTE_LEN elements. */
#define ATTRIBUTE_NAME     1  /* as written */
#define ATTRIBUTE_ARGS     2  /* its arguments' values, an array */
#define ATTRIBUTE_LEN      2

#endif
