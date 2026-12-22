\ Checked CLI output: partial writes continue; failed writes are fatal.
require src/lib/fd.f
require src/lib/fmt.f
require src/lib/os-file.f

package DOT-IO
create CHAR-BUF 1 allot
variable OUTPUT-READY
: WRITE-FAIL ( -- )
   s" I/O error" 1 die ;
: INIT-OUTPUT ( -- )
   OUTPUT-READY @ if exit then
   [: 1 >FD FD:FD-NOSIGPIPE! ;] catch 0<> if WRITE-FAIL then
   1 OUTPUT-READY ! ;
public
: PRINT ( str -- )
   {: a:str :}
   a STR:len 0= if exit then
   INIT-OUTPUT
   0 begin dup a STR:len < while
      {: at:n :}
      1 a STR:data at + a STR:len at - >str OS-FILE:WRITE
      {: written:n :}
      written 0 <= if WRITE-FAIL then
      at written +
   repeat drop ;
: PRINT-BYTE ( u8 -- ) CHAR-BUF c! CHAR-BUF 1 >str PRINT ;
: NL ( -- ) 10 PRINT-BYTE ;
: PRINTLN ( str -- ) PRINT NL ;
: INT ( n -- ) SB-RESET FMT:SB-INT SB$ PRINT ;
;package
