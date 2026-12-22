\ probe.f - dot with the faults the environment names. tests/dot.f builds it
\ from dot's source beside tests/ once per suite run; the probe's arguments
\ are dot's. Its MAIN rebinds dot's seams as the variables say and runs dot's
\ MAIN. An unset variable leaves its seam bound to the system's call.
\
\ DOTS_PROBE_RENAME=<dst> DOTS_PROBE_MOVED=<path>: a no-replace rename whose
\ destination ends with <dst> fails with EACCES once <path> no longer exists.
\ Until dot has moved <path> away the rename goes through, so the failure only
\ ever strikes mid-commit.
\
\ DOTS_PROBE_RANDOM=<hex>: the random cell holds the bytes the hex digits
\ spell, repeated, so add's random suffix is known. Hex that is empty, odd in
\ length or holds a non-hex digit ends the run with status 2.
\
\ DOTS_PROBE_WRITE, set to anything: every write to a file fails, while
\ create, rename and remove still work. stdout and stderr are not files dot
\ writes through the seam, so they are unaffected.
require src/lib/string.f
require src/lib/fs.f

create MAIN-ROW PATH-CAP allot

\ main.f, beside the tests/ folder this file is loaded from.
: MAIN-PATH$ ( -- str )
   SOURCE-ROOT:CURRENT$ s" ../main.f" MAIN-ROW FS:JOIN-PATH {: u:n :}
   MAIN-ROW u >str ;
MAIN-PATH$ required

package DOT-READ

: PROBE-SET? ( str -- bool )
   GETENV swap drop ;

\ ---- the rename ------------------------------------------------------------------

: RENAME-FAULT? ( str -- bool ) {: dst:str :}
   s" DOTS_PROBE_MOVED" GETENV drop {: moved:str :}
   dst s" DOTS_PROBE_RENAME" GETENV drop STR:ENDS-WITH?
   moved FS:EXISTS? 0= and ;
: PROBE-NOREPLACE ( str str -- n ) {: src:str dst:str :}
   dst RENAME-FAULT? if FS-ACCESS-DENIED exit then
   src dst RENAME-NOREPLACE-CAUSE ;
: BIND-RENAME ( -- )
   s" DOTS_PROBE_RENAME" PROBE-SET?
   s" DOTS_PROBE_MOVED" PROBE-SET? and 0= if exit then
   [: PROBE-NOREPLACE ;] is NOREPLACE-CAUSE ;

\ ---- the random cell -------------------------------------------------------------

create PINNED CELL allot

: BAD-HEX ( -- )
   s" tests/probe.f: DOTS_PROBE_RANDOM is not whole hex bytes" 2 die ;
\ A hex digit's value, or -1.
: HEX-VALUE ( n -- n ) {: c:n :}
   c [char] 0 >= c [char] 9 <= and if c [char] 0 - exit then
   c [char] a >= c [char] f <= and if c [char] a - 10 + exit then
   c [char] A >= c [char] F <= and if c [char] A - 10 + exit then
   -1 ;
: CHECK-HEX ( str -- ) {: hex:str :}
   hex STR:len 0= hex STR:len 2 mod 0<> or if BAD-HEX then
   hex STR:len 0 ?do
      hex STR:data i + c@ HEX-VALUE 0< if BAD-HEX then
   loop ;
\ The byte the hex digits spell at the pair.
: HEX-BYTE ( ^u8 -- u8 ) {: p:^ :}
   p c@ HEX-VALUE 16 * p 1+ c@ HEX-VALUE + >U8 ;
: PIN ( str -- ) {: hex:str :}
   hex CHECK-HEX
   hex STR:len 2 / {: bytes:n :}
   CELL 0 ?do
      hex STR:data i bytes mod 2 * + HEX-BYTE PINNED i + c!
   loop ;
: PINNED-CELL ( -- n ) PINNED @ ;
: BIND-RANDOM ( -- )
   s" DOTS_PROBE_RANDOM" PROBE-SET? 0= if exit then
   s" DOTS_PROBE_RANDOM" GETENV drop PIN
   [: PINNED-CELL ;] is RANDOM-CELL ;

\ ---- the file writes -------------------------------------------------------------

: WRITE-FAILS ( n str -- n ) drop drop -1 ;
: BIND-WRITE ( -- )
   s" DOTS_PROBE_WRITE" PROBE-SET? 0= if exit then
   [: WRITE-FAILS ;] is FILE-WRITE ;

public
: PROBE-MAIN ( -- ) BIND-RENAME BIND-RANDOM BIND-WRITE MAIN ;

;package

: MAIN ( -- ) DOT-READ:PROBE-MAIN ;
