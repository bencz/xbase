// USE QUERY <q> [ALIAS a] [NEW] opens a query as a work area; USE of a table named QUERY, with any clause, stays USE.
USE QUERY oQ
USE QUERY oQ ALIAS q NEW
USE QUERY cli:Where( {| c | c:ID > 1 } ) NEW
USE QUERY ( oQ ) NEW
USE query
USE query NEW
USE query SHARED
USE query EXCLUSIVE NEW
USE query ALIAS x NEW
USE query INDEX qi
