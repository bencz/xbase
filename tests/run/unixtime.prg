// UnixTime(): the seconds since 1970-01-01 00:00:00 UTC, an integer. Its day is the local date's, give or take the
// time zone's day; it does not go back between calls.
PROCEDURE Main()
   LOCAL n := UnixTime(), nDay, nNext
   ? ValType( n ), n == Int( n ), n > 1700000000
   nDay := SToD( "19700101" ) + Int( n / 86400 )
   ? Abs( nDay - Date() ) <= 1
   nNext := UnixTime()
   ? nNext >= n, nNext - n < 5
RETURN
