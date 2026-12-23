/* json.ch - the JSON serializer's options and the JSON functions' error codes (JsonSerializer,
 * rtl/jsonserializer.prg; JsonEncode, JsonDecode, rtl/json.c; docs/json.md). Only #define lines and C comments: the
 * runtime's C includes it too. */

#ifndef XB_JSON_CH
#define XB_JSON_CH

/* JsonSerializerOptions:PropertyNamingPolicy: how a member's name as declared becomes its JSON name (JsonName( cName )
 * names it itself). A codeblock there is called with the declared name and returns the JSON name. */
#define JSON_NAMING_DECLARED  0  /* as declared (the default): cFirstName */
#define JSON_NAMING_CAMEL     1  /* camelCase: FirstName, URLPath become firstName, urlPath */
#define JSON_NAMING_PASCAL    2  /* PascalCase: firstName becomes FirstName */
#define JSON_NAMING_SNAKE     3  /* snake_case: FirstName, URLPath become first_name, url_path */
#define JSON_NAMING_KEBAB     4  /* kebab-case: first-name, url-path */
#define JSON_NAMING_LOWER     5  /* lower case: firstname */
#define JSON_NAMING_UPPER     6  /* upper case: FIRSTNAME */

/* JsonSerializerOptions:DefaultIgnoreCondition, and the argument of the attribute JsonIgnore( [nCondition] ). */
#define JSON_IGNORE_NEVER          0  /* always written */
#define JSON_IGNORE_ALWAYS         1  /* never written nor read (JsonIgnore()'s default) */
#define JSON_IGNORE_WHEN_NULL      2  /* not written when NIL */
#define JSON_IGNORE_WHEN_DEFAULT   3  /* not written when NIL, .F., 0, "" or the empty date */

/* JsonSerializerOptions:NumberHandling, bits. */
#define JSON_NUMBERS_STRICT        0  /* numbers are JSON numbers */
#define JSON_NUMBERS_READ_STRING   1  /* a numeric member also takes a string holding a JSON number: "12" */
#define JSON_NUMBERS_WRITE_STRING  2  /* numbers are written as strings of their JSON text: "12", "0.5" */

/* JsonSerializerOptions:UnmappedMemberHandling: a key of a JSON object that names no member being read. */
#define JSON_UNMAPPED_SKIP         0  /* left alone */
#define JSON_UNMAPPED_DISALLOW     1  /* an error */

/* The subcodes (subsystem BASE) of JsonEncode's and JsonDecode's errors (rtl/json.c), and of the serializer's. */
#define JSON_ERROR_ENCODE          9063
#define JSON_ERROR_DECODE          9064
#define JSON_ERROR_SERIALIZE       9065
#define JSON_ERROR_DESERIALIZE     9066

#endif
