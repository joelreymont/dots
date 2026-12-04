\ dot.f - the integration harness: each case seeds a store, runs bin/dot in it
\ and states the exact rc, stdout, stderr and resulting `.dots` tree.
\
\ A case is a word of a case file, which DOT-CASE runs under the case's name:
\
\    : QUICK-ADD ( -- )
\       s" Fix the bug" RUN  s" A" SAVE-ID
\       0 RC=  s\" <A>\n" OUT=  s" " ERR=  s\" d .dots\n…" TREE=
\    ;
\    s" quick-add" ' QUICK-ADD DOT-CASE
\
\ DOT-CASE makes a fresh store `<root>/<section>/<name>/` holding `.dots/archive`;
\ the store's name is the case's, so the prefix dot derives from it is too. It
\ runs the word under catch, so a throw fails the case with its code and the run
\ goes on, then prints PASS or FAIL with `<section>/<name>`. RUN's
\ argument is dot's argv with `|` between arguments: `s" add|Fix it|-d|"` is
\ `dot add "Fix it" -d ""`, the empty string no argument at all, and an
\ argument `@A` the id SAVE-ID captured as A. bin/dot runs with the store as
\ its working directory, the null device as stdin, stdout and stderr in the
\ files `out` and `err` beside `.dots`, and an environment of PATH, HOME (on
\ Windows USERPROFILE and SystemRoot) and TZ=UTC only, HOME and USERPROFILE
\ being the empty folder `home` in the suite's root, not the runner's, under
\ umask 022 off Windows, for at most RUN-MS. TREE$ is the store's `.dots` in
\ byte order, one line per entry: `d <path>`, `l <path> -> <target>`,
\ `p <path>` for any other non-file, and `f <path>` followed by the file's
\ lines, each indented two spaces, a `\` line when the bytes lack a final
\ newline, and a `.` line. Every compared text is masked: each captured id
\ reads `<A>`, `<B>`…, and each generated timestamp
\ (2026-10-15T11:05:55.731062+00:00) reads `<time>`.
\
\ A seed's path is relative to `.dots/`; `../<name>` reaches beside it. PUT
\ writes a file and LINK makes a symlink to the target, each making the
\ directories above it; PUT-FIFO makes a named pipe and PUT-ISSUE writes a task
\ in dot's frontmatter. MODE sets permission bits, `.` being `.dots` itself,
\ and RM-DIR removes a directory tree: `s" archive" RM-DIR` leaves a store
\ without an archive. FILE$ is a path beside `.dots` for a Habu fs word no seed
\ covers: `s" .git" FILE$ FS:MAKE-DIRS`. MOVE-TOP reaches a path too deep for
\ FILE$: a case seeds it under `.dots/a` and renames `a` to its long name.
\
\ SAVE-ID captures the id on stdout's first line: the whole line, as add prints
\ it, or the first `"id"` of a JSON line, as `add --json` and `ls --json` print
\ it. ID= states a captured id's text, its eight random hex digits read as
\ `<hex>`: `s" A" s" proj-fix-the-bug-<hex>" ID=`. SAVE-AFTER captures the rest
\ of stdout's first line after a marker, the new id in slugify's `old -> new`
\ line: `s" archive -> " s" A" SAVE-AFTER`.
\
\ RUN-PROBE, RUN-PINNED and RUN-LIMITED run dot as RUN does, but as
\ tests/probe.f, which START builds once per suite run from dot's source and
\ which rebinds dot's seams as the DOTS_PROBE_* variables they set say. `s" slugify" s" .dots/new.md"
\ s" .dots/old.md" RUN-PROBE` fails dot's no-replace rename to a destination
\ ending `.dots/new.md` with EACCES once `.dots/old.md`, a path from the
\ store, has moved. RUN-PINNED pins the random bytes, so add's id ends
\ `-5eed1d00`. RUN-LIMITED fails every write dot makes to a file, while its
\ stdout and stderr still work.
\ RUN-NO-GIT runs dot as RUN does with PATH the empty directory `no-git`
\ beside `.dots`, so dot finds no git.
\ GIT runs git in the store as RUN runs dot, so RC=, OUT= and ERR= check git's
\ rc and output. RUN-HB runs this hb with `--load <script> -- <main.f>`
\ as RUN runs bin/dot, for a probe script that loads dot's source to reach a
\ path no command can. RUN's other variants give dot another stdout:
\ RUN-CLOSED none, fd 1 closed; RUN-BROKEN a pipe with no reader; RUN-READONLY
\ the null device opened read-only; `n RUN-PIPE` a pipe the harness reads n
\ bytes at a time to EOF, and `n RUN-HANGUP` one it closes after the first n
\ bytes, both keeping what they read in `out`. SPAWN starts dot and WAIT
\ reaps it, for concurrent writers; after `n CHILD` both and the checks use
\ `out-<n>` and `err-<n>`.
\
\ Beside RC=, OUT=, ERR= and TREE=, MODE= checks a path's permission bits,
\ SAME-LINE that two files hold the same line under a prefix, unmasked, and
\ DIR= a directory beside `.dots` in TREE$'s form.
require src/lib/error.f
require src/lib/string.f
require src/lib/byte-buffer.f
require src/lib/fs.f
require src/lib/fs-mutate.f
require src/lib/fs-list.f
require src/lib/fs-lock.f
require src/lib/os-file.f
require src/lib/fd.f
require src/lib/process.f
require src/lib/process-argv.f
require src/lib/process-env.f
require src/lib/spawn.f
require src/lib/engine-id.f
require src/lib/fmt.f
require src/lib/ffi-abi.f
require src/lib/test/runner.f
require src/lib/adt/result.f

package DOT-T

10000 constant RUN-MS                   \ the longest one dot command may take
124 constant ARG-SEP                    \ `|` between RUN's arguments
26 constant ID-MAX                      \ ids A through Z
512 constant ID-CAP                     \ main.f refuses a longer id
8 constant HEX-U                        \ the random hex digits ending a new id
64 constant NAME-CAP
128 constant LABEL-CAP
$12 constant UMASK                      \ 022: dot creates files rw-r--r--
$1FF constant PERMISSIONS               \ a mode's rwxrwxrwx bits

create DOT-BUF PATH-CAP allot        \ bin/dot, absolute
variable DOT-U
create GIT-BUF PATH-CAP allot        \ git, resolved on PATH
create STORE-BUF PATH-CAP allot      \ the current case's store
variable STORE-U
create FILE-BUF PATH-CAP allot       \ a path inside the store
variable FILE-U
create REPO-BUF PATH-CAP allot       \ a path inside the repository
variable REPO-U
create PROBE-BUF PATH-CAP allot      \ the probe START builds, absolute
variable PROBE-U
create ROOT-BUF PATH-CAP allot       \ a path inside the suite's root
create HOME-BUF PATH-CAP allot       \ the empty home START makes, absolute
variable HOME-U
create WALK-BUF PATH-CAP allot       \ the entry TREE$ visits
variable WALK-U
variable REL-AT                         \ where WALK-BUF's store-relative path starts
PATH-CAP SPAN-BUFFER: LINK-BUF
create SECTION-BUF NAME-CAP allot
variable SECTION-U
create CASE-BUF NAME-CAP allot
variable CASE-U
create LABEL-BUF LABEL-CAP allot
variable LABEL-U
create ICACLS-BUF PATH-CAP allot     \ Windows' icacls.exe, absolute
variable ICACLS-U
4096 constant ICACLS-CAP                \ the most of each icacls stream kept
create ICACLS-OUT ICACLS-CAP allot
create ICACLS-ERR ICACLS-CAP allot
create IDS ID-MAX ID-CAP * allot
create ID-US ID-MAX cells allot
variable RC                             \ the last command's rc; RUN-MS passing is 124
variable EARLY                          \ 1: WAITING already reaped the child
variable EARLY-RC
variable LOCK-FD
variable CHILD-K                        \ -1: `out` and `err`; else `out-<n>` and `err-<n>`
128 constant CHUNK-CAP                  \ the most one read of a pipe asks for
create CHUNK CHUNK-CAP allot

create TEXT BUF:HDR-BYTES allot         \ a seeded file's bytes, or what a pipe gave
create SNAP BUF:HDR-BYTES allot         \ TREE$
create MASKED BUF:HDR-BYTES allot       \ the text a check compares
create REL BUF:HDR-BYTES allot          \ the store-relative path DOTS$ forms
DYNAMIC-BUFFER RAW u8                   \ a file read back
DYNAMIC-BUFFER NAMES u8                 \ the open directories' names, each NUL-ended, innermost last
variable NAMES-U

\ ---- text ---------------------------------------------------------------------

: B+ ( str ^a -- ) {: a:str b:^ :}
   a str> BUF:N>BLEN b BUF:APPEND-SPAN ;

: B$ ( ^a -- str )
   BUF:SPAN$ BUF:BLEN>N >str ;

: COPY! ( str str ^n -- ) {: a:str dst:str lenp:^ :}
   a STR:len dst STR:len > if E-STR-CAPACITY throw then
   a STR:data dst STR:data a STR:len BYTE-COPY
   a STR:len lenp ! ;

: JOIN! ( str str ^u8 ^n -- ) {: a:str b:str dst:^ lenp:^ :}
   a b dst FS:JOIN-PATH lenp ! ;

: STORE$ ( -- str ) STORE-BUF STORE-U @ >str ;

\ A path inside the store; the next call reuses the buffer.
: FILE$ ( str -- str )
   STORE$ swap FILE-BUF FILE-U JOIN!
   FILE-BUF FILE-U @ >str ;

\ A path inside the repository, the directory the run started in; the next
\ call reuses the buffer.
: REPO$ ( str -- str )
   SOURCE-ROOT:CWD$ swap REPO-BUF REPO-U JOIN!
   REPO-BUF REPO-U @ >str ;

: DOTS$ ( str -- str ) {: a:str :}
   REL BUF:CLEAR s" .dots/" REL B+ a REL B+ REL B$ FILE$ ;

\ Make the directories above the path.
: PARENTS ( str -- ) {: f:str :}
   f STR:len begin dup 0 > while
      dup 1- f STR:data + c@ [char] / = if 1- f STR:data swap >str FS:MAKE-DIRS 0 else 1- then
   repeat drop ;

: READ-FILE ( str -- str ) {: a:str :}
   a FS:FILE-SIZE {: size:n :}
   size 1+ RAW-RESERVE
   a 0 RAW size FS:READ-ALL {: got:n :}
   0 RAW got >str ;

\ ---- ids and masking ------------------------------------------------------------

: ID-SLOT ( n -- ^u8 ) {: k:n :}
   k 0 < if E-TBL-BOUNDS throw then
   k ID-MAX >= if E-TBL-BOUNDS throw then
   k ID-CAP * IDS + ;

: ID-U-PTR ( n -- ^n ) {: k:n :}
   k 0 < if E-TBL-BOUNDS throw then
   k ID-MAX >= if E-TBL-BOUNDS throw then
   k cells ID-US + ;

: ID$ ( n -- str ) {: k:n :}
   k ID-SLOT k ID-U-PTR @ >str ;

: IDS-RESET ( -- )
   ID-MAX 0 ?do 0 i ID-U-PTR ! loop ;

: LETTER ( str -- n ) {: a:str :}
   a STR:len 1 <> if E-TBL-BOUNDS throw then
   a STR:data c@ [char] A - ;

\ The saved id an argument `@A` names, else the argument itself.
: EXPAND ( str -- str ) {: a:str :}
   a STR:len 2 <> if a exit then
   a STR:data c@ [char] @ <> if a exit then
   a STR:data 1+ 1 >str LETTER {: k:n :}
   k ID$ dup STR:len 0= if E-TBL-BOUNDS throw then ;

\ The saved id the text starts with, or -1.
: ID-AT ( str -- n ) {: a:str :}
   ID-MAX 0 ?do
      i ID$ {: id:str :}
      id STR:len 0 > id STR:len a STR:len <= and if
         a STR:data id STR:len >str id STR:= if i unloop exit then
      then
   loop -1 ;

: JSON-ID-KEY ( -- str ) s\" {\"id\":\"" ;

\ The id a line of dot's output names: the first `id` of a JSON line, as in
\ `{"id":"…"` and `[{"id":"…"`, empty when unterminated, else the whole line.
\ The ids dot makes need no JSON escape.
: LINE-ID ( str -- str ) {: a:str :}
   a s" [" STR:STARTS-WITH? if 1 else 0 then {: list:n :}
   a STR:data list + a STR:len list - >str JSON-ID-KEY STR:STARTS-WITH? 0= if a exit then
   list JSON-ID-KEY STR:len + {: at:n :}
   a STR:data at + a STR:len at - >str [char] " STR:INDEX-OF MATCH option
      none OF a STR:data 0 >str ENDOF
      some OF IDX>N {: end:n :} a STR:data at + end >str ENDOF
   ;MATCH ;

: HEX-BYTE? ( n -- bool ) {: c:n :}
   c STR:DIGIT? c [char] a >= c [char] f <= and or ;

\ Whether the text ends in HEX-U lowercase hex digits, a new id's random part.
: HEX-TAIL? ( str -- bool ) {: a:str :}
   a STR:len HEX-U < if false exit then
   HEX-U 0 ?do
      a str> + HEX-U - i + c@ HEX-BYTE? 0= if false unloop exit then
   loop true ;

: TIME-SHAPE ( -- str ) s" dddd-dd-ddTdd:dd:dd.dddddd+dd:dd" ;

: TIME-BYTE? ( n n -- bool ) {: c:n want:n :}
   want [char] d = if c STR:DIGIT? exit then
   want [char] + = if c [char] + = c [char] - = or exit then
   c want = ;

\ Whether the text starts with a timestamp dot generates.
: TIME-AT? ( str -- bool ) {: a:str :}
   TIME-SHAPE {: shape:str :}
   a STR:len shape STR:len < if false exit then
   shape STR:len 0 ?do
      a STR:data i + c@ shape STR:data i + c@ TIME-BYTE? 0= if false unloop exit then
   loop true ;

: MASK ( str -- str ) {: a:str :}
   MASKED BUF:CLEAR
   0 begin dup a STR:len < while {: at:n :}
      a STR:data at + a STR:len at - >str ID-AT {: k:n :}
      k 0 >= if
         [char] < MASKED BUF:APPEND-BYTE
         k [char] A + MASKED BUF:APPEND-BYTE
         [char] > MASKED BUF:APPEND-BYTE
         at k ID$ STR:len +
      else a STR:data at + a STR:len at - >str TIME-AT? if
         s" <time>" MASKED B+
         at TIME-SHAPE STR:len +
      else
         a STR:data at + c@ MASKED BUF:APPEND-BYTE
         at 1+
      then then
   repeat drop
   MASKED B$ ;

\ ---- the store's tree -----------------------------------------------------------

: WALK$ ( -- str ) WALK-BUF WALK-U @ >str ;
: REL$ ( -- str ) WALK-BUF REL-AT @ + WALK-U @ REL-AT @ - >str ;

\ Step into a child of the visited entry; the old length steps back out.
: WALK-PUSH ( str -- n ) {: a:str :}
   WALK-U @ {: old:n :}
   old a STR:len + 1+ PATH-CAP > if E-FS-CAPACITY throw then
   [char] / WALK-BUF old + c!
   a STR:data WALK-BUF old + 1+ a STR:len BYTE-COPY
   old a STR:len + 1+ WALK-U !
   old ;

: ENTRY ( str -- )
   SNAP B+ s"  " SNAP B+ REL$ SNAP B+ ;

: SNAP-FILE ( -- )
   s" f" ENTRY 10 SNAP BUF:APPEND-BYTE
   WALK$ READ-FILE {: a:str :}
   0 begin dup a STR:len < while {: from:n :}
      a 10 from STR:SPLIT-NEXT drop {: line:str next:n :}
      s"   " SNAP B+ line SNAP B+ 10 SNAP BUF:APPEND-BYTE
      next
   repeat drop
   a STR:len 0 > if
      a str> + 1- c@ 10 <> if s\" \\\n" SNAP B+ then
   then
   s\" .\n" SNAP B+ ;

: SNAP-LINK ( -- )
   s" l" ENTRY s"  -> " SNAP B+
   WALK$ LINK-BUF FS:READ-LINK {: n:n :}
   LINK-BUF SPAN:$ STR:data n >str SNAP B+ 10 SNAP BUF:APPEND-BYTE ;

\ Append the name, NUL-ended: a name holds any byte but NUL and `/`.
: NAME+ ( str -- ) {: a:str :}
   NAMES-U @ {: at:n :}
   at a STR:len + 1+ NAMES-RESERVE
   a STR:data 0 NAMES at + a STR:len BYTE-COPY
   0 0 NAMES at a STR:len + + c!
   at a STR:len + 1+ NAMES-U ! ;

\ The names of the visited directory, appended to NAMES; answers where they
\ start and end.
: LIST ( -- n n )
   NAMES-U @ {: at:n :}
   WALK$ [: NAME+ ;] FS-LIST:EACH
   at NAMES-U @ ;

: NAME@ ( n -- str ) {: at:n :}
   0 NAMES at + {: a:^ :}
   0 begin a over + c@ 0<> while 1+ repeat {: u:n :}
   a u >str ;

variable BEST

\ The offset of the name at or after at, before end, that follows the one at
\ prev (-1: none) in byte order; -1 when no name follows it.
: NEXT-NAME ( n n n -- n ) {: at:n end:n prev:n :}
   -1 BEST !
   at begin dup end < while {: from:n :}
      prev 0 < if true else prev NAME@ from NAME@ STR:< then
      if
         BEST @ 0 < if true else from NAME@ BEST @ NAME@ STR:< then
         if from BEST ! then
      then
      from NAME@ STR:len 1+ from +
   repeat drop
   BEST @ ;

: SNAP-ENTRY ( -- )
   WALK$ FS:SYMLINK? if SNAP-LINK exit then
   WALK$ FS:FILE? if SNAP-FILE exit then
   WALK$ FS:DIR? 0= if s" p" ENTRY 10 SNAP BUF:APPEND-BYTE exit then
   s" d" ENTRY 10 SNAP BUF:APPEND-BYTE
   LIST {: at:n end:n :}
   -1 begin at end rot NEXT-NAME dup 0 >= while {: name:n :}
      name NAME@ WALK-PUSH {: old:n :}
      RECURSE
      old WALK-U !
      name
   repeat drop
   at NAMES-U ! ;

: SNAP$ ( str -- str ) {: a:str :}
   SNAP BUF:CLEAR
   0 NAMES-U !
   STORE$ WALK-BUF PATH-CAP >str WALK-U COPY!
   WALK-U @ 1+ REL-AT !
   a WALK-PUSH drop
   WALK$ FS:SYMLINK? WALK$ FS:EXISTS? or if SNAP-ENTRY then
   SNAP B$ ;

: TREE$ ( -- str ) s" .dots" SNAP$ ;

\ The text's first line that starts with the prefix, else an empty span.
: LINE-AT ( str str -- str ) {: a:str p:str :}
   0 begin dup a STR:len < while {: from:n :}
      a 10 from STR:SPLIT-NEXT drop {: line:str next:n :}
      line STR:len p STR:len >= if
         line STR:data p STR:len >str p STR:= if line exit then
      then
      next
   repeat drop
   a STR:data 0 >str ;

\ Windows has neither call: no named pipe is a directory entry, and no umask.
HB-TARGET-WINDOWS? 0= [if]
PROCESS-SYMBOLS
FUNCTION: MKFIFO-CALL mkfifo ( ^u8 u32 -- i32 ) ;FUNCTION
FUNCTION: SET-UMASK umask ( n -- n ) ;FUNCTION
420 constant FIFO-MODE                  \ 0644
: MASK-FILES ( -- ) UMASK SET-UMASK drop ;
[then]
\ A new file on Windows takes its rights from its folder's inherited ACEs.
HB-TARGET-WINDOWS? [if]
: MASK-FILES ( -- ) ;
[then]

\ ---- running dot ----------------------------------------------------------------

\ The parent's value of the variable; the run dies when the parent lacks it.
: ENV-COPY ( str -- ) {: a:str :}
   a GETENV {: v:str :}
   v STR:data NULL-PTR = if
      SB-RESET s" tests: the environment lacks " SB-APPEND a SB-APPEND SB$ 2 die
   then
   a v PROC-ENV+ ;

: ARGV+ ( str -- ) {: a:str :}
   a STR:len 0= if exit then
   a ARG-SEP 0 begin STR:SPLIT-NEXT while {: arg:str next:n :}
      arg EXPAND PROC-ARGV+
      a ARG-SEP next
   repeat drop drop ;

\ The stream's file, `out` or `err`, suffixed with CHILD's number.
: STREAM$ ( str -- str ) {: a:str :}
   SB-RESET a SB-APPEND
   CHILD-K @ 0 >= if [char] - SB-APPEND-C CHILD-K @ FMT:SB-INT then
   SB$ FILE$ ;

: OPEN-OUT ( str -- n ) {: a:str :}
   a STREAM$ s" " FS:WRITE-ALL
   a STREAM$ FS:OPEN-APPEND-FD ;

: OPEN-NULL ( -- n )
   OS-FILE:NULL-PATH STR:data OS-FILE:OPEN-RD {: fd:n :}
   fd 0 < if E-FS-OPEN throw then
   fd ;

: CLOSE ( n -- )
   FS:CLOSE-FD 0<> if E-FS-IO throw then ;

\ A request for the prepared program, argv and environment in the directory,
\ with stdin in, stdout out (closed when out is -1) and stderr err.
: LAUNCH-REQUEST ( ^u8 ^^u8 ^^u8 n n n str -- PROCESS:request )
   {: pathz argv envp in:n out:n err:n dir:str :}
   pathz dup ZLEN >str PROCESS:NEW PROCESS:HERMETIC
   argv PROCESS:ARGV-ROWS envp PROCESS:ENV-ROWS
   dir PROCESS:CWD
   0 >FD in >FD PROCESS:FD
   out 0 >= if 1 >FD out >FD PROCESS:FD else 1 >FD PROCESS:CLOSED then
   2 >FD err >FD PROCESS:FD ;

\ The empty folder START makes for HOME, so no run reads the runner's.
: HOME$ ( -- str )
   HOME-BUF HOME-U @ >str ;

\ Start the program in the store with the argv and PATH PROC-ARGV+ and PROC-ENV+
\ built and the fd as its stdout, which LAUNCH-PATHED closes once the child
\ holds it; -1 starts the child with stdout closed. stdin is the null device and
\ stderr the `err` file.
: LAUNCH-PATHED ( str n -- pid ) {: prog:str out:n :}
   HB-TARGET-WINDOWS? if
      s" USERPROFILE" HOME$ PROC-ENV+  s" SystemRoot" ENV-COPY
   else s" HOME" HOME$ PROC-ENV+ then
   s" TZ" s" UTC" PROC-ENV+
   OPEN-NULL {: in:n :}
   s" err" OPEN-OUT {: err:n :}
   [: prog PROC-ARGV-PREPARE PROC-ENV-PREPARE in out err STORE$
      LAUNCH-REQUEST PROCESS:SPAWN ;]
   [: PROC-ARGV-ENV-RESET ;] finally {: pid:pid :}
   in CLOSE err CLOSE
   out 0 >= if out CLOSE then
   pid ;

\ LAUNCH-PATHED with the parent's PATH.
: LAUNCH ( str n -- pid )
   s" PATH" ENV-COPY LAUNCH-PATHED ;

\ Make dot's argv the |-separated arguments; answers bin/dot for LAUNCH.
: DOT-ARGV ( str -- str )
   PROC-ARGV-ENV-RESET
   ARGV+
   DOT-BUF DOT-U @ >str ;

\ The path without its last component.
: PARENT$ ( str -- str ) {: p:str :}
   p STR:data p STR:len p FS:BASENAME STR:len - 1- >str ;

\ A path inside the suite's root; the next call reuses the buffer.
: ROOT$ ( str -- str )
   ROOT-BUF GT-PATH ROOT-BUF swap >str ;

\ Build tests/probe.f into `probe` in the suite's root as build.sh builds
\ bin/dot: from the Habu root, two folders above this hb's path, which the
\ kernel reports with its links resolved, with HABU_OUT and TMPDIR under the
\ suite's root. The build's stdout goes to `probe-log` there and its stderr to
\ this run's; a failed build ends the run with its status.
: BUILD-PROBE ( -- )
   s" probe" PROBE-BUF GT-PATH PROBE-U !
   ENGINE-ID:OWN-PATH {: hb:str :}
   PROC-ARGV-ENV-RESET
   s" --load" PROC-ARGV+
   s" tools/hb-build.f" PROC-ARGV+
   s" --" PROC-ARGV+
   s" tests/probe.f" REPO$ PROC-ARGV+
   s" -o" PROC-ARGV+
   PROBE-BUF PROBE-U @ >str PROC-ARGV+
   s" PATH" ENV-COPY
   s" HOME" HOME$ PROC-ENV+
   s" probe-out" ROOT$ FS:MAKE-DIRS
   s" HABU_OUT" s" probe-out" ROOT$ PROC-ENV+
   s" probe-tmp" ROOT$ FS:MAKE-DIRS
   s" TMPDIR" s" probe-tmp" ROOT$ PROC-ENV+
   OPEN-NULL {: in:n :}
   s" probe-log" ROOT$ s" " FS:WRITE-ALL
   s" probe-log" ROOT$ FS:OPEN-APPEND-FD {: out:n :}
   [: hb PROC-ARGV-PREPARE PROC-ENV-PREPARE in out 2 hb PARENT$ PARENT$
      LAUNCH-REQUEST PROCESS:SPAWN ;]
   [: PROC-ARGV-ENV-RESET ;] finally {: pid:pid :}
   in CLOSE out CLOSE
   pid PROCESS:WAIT PROCESS:STATUS>RC RC>N {: rc:n :}
   rc 0<> if s" tests/run.f: the probe did not build" rc die then ;

\ `<section>/<case>`, the name PASS and FAIL lines give.
: CASE$ ( -- str )
   SB-RESET SECTION-BUF SECTION-U @ >str SB-APPEND [char] / SB-APPEND-C
   CASE-BUF CASE-U @ >str SB-APPEND SB$ ;

\ A check's name: the case's, then what it compares.
: LABEL ( str -- str ) {: a:str :}
   CASE$ LABEL-BUF LABEL-CAP >str LABEL-U COPY!
   LABEL-U @ a STR:len + 1+ LABEL-CAP > if E-STR-CAPACITY throw then
   32 LABEL-BUF LABEL-U @ + c!
   a STR:data LABEL-BUF LABEL-U @ + 1+ a STR:len BYTE-COPY
   LABEL-U @ a STR:len + 1+ LABEL-U !
   LABEL-BUF LABEL-U @ >str ;

: FIRST-LINE$ ( -- str )
   s" out" STREAM$ READ-FILE 10 0 STR:SPLIT-NEXT 2drop ;

\ Keep the text as the letter's id; an empty or oversized one fails the case.
: KEEP-ID ( str str -- ) {: id:str la:str :}
   la LETTER {: k:n :}
   id STR:len 0 > id STR:len ID-CAP <= and {: ok:bool :}
   ok s" id" LABEL GT-CHECK
   ok if
      id STR:data k ID-SLOT id STR:len BYTE-COPY
      id STR:len k ID-U-PTR !
   then ;

public

\ ---- the run --------------------------------------------------------------------

\ The root under $HB_TMP or $TMPDIR, bin/dot from the script's argument and
\ the probe, built.
: START ( -- )
   SCRIPT-ARGC 1 <> if s" usage: hb --load tests/run.f -- bin/dot" 2 die then
   s" dots" GT-START
   0 SCRIPT-ARGV$ {: a:str :}
   a PATH-ABSOLUTE? if
      a DOT-BUF PATH-CAP >str DOT-U COPY!
   else
      SOURCE-ROOT:CWD$ a DOT-BUF DOT-U JOIN!
   then
   DOT-BUF DOT-U @ >str FS:FILE? 0= if s" tests/run.f: no dot binary at the argument" 2 die then
   s" home" HOME-BUF GT-PATH HOME-U !  HOME$ FS:MAKE-DIRS
   BUILD-PROBE
   MASK-FILES
   TEXT 256 BUF:N>BLEN BUF:INIT
   SNAP 4096 BUF:N>BLEN BUF:INIT
   MASKED 4096 BUF:N>BLEN BUF:INIT
   REL 256 BUF:N>BLEN BUF:INIT ;

\ The report: exit 0 when every case passed, else 2 keeping the root.
: FINISH ( -- )
   GT-FAILURES 0<> if
      GT-ROOT FS:CLEANUP-FORGET
      s" stores kept in " type GT-ROOT type cr
   then
   GT-REPORT ;

: SECTION ( str -- )
   SECTION-BUF NAME-CAP >str SECTION-U COPY! ;

\ Seed `.dots/<path>` with the bytes.
: PUT ( str str -- ) {: path:str a:str :}
   path DOTS$ PARENTS
   path DOTS$ a FS:WRITE-ALL ;

\ Seed `.dots/<path>` as a symlink to the target.
: LINK ( str str -- ) {: target:str path:str :}
   path DOTS$ PARENTS
   target path DOTS$ FS:MAKE-SYMLINK ;

\ Make `.dots/<path>` a named pipe, which Windows keeps outside every folder.
HB-TARGET-WINDOWS? 0= [if]
: PUT-FIFO ( str -- )
   DOTS$ FS:>PATHZ FIFO-MODE MKFIFO-CALL 0<> if E-FS-IO throw then ;
[then]

\ Bits for MODE: READ-ONLY refuses new entries in a directory, WRITABLE
\ restores it.
$16D constant READ-ONLY                 \ r-xr-xr-x
$1ED constant WRITABLE                  \ rwxr-xr-x
$100 constant OWNER-R                   \ r--------
$80 constant OWNER-W                    \ -w-------

\ Stage icacls's argv `.dots/<path> /remove:d *S-1-1-0`; a `/deny` staged
\ after it makes one run leave Everyone exactly the denies it names.
: ICACLS-ARGV ( str -- ) {: path:str :}
   PROC-ARGV-ENV-RESET
   path DOTS$ PROC-ARGV+
   s" /remove:d" PROC-ARGV+ s" *S-1-1-0" PROC-ARGV+ ;
: ICACLS ( -- )
   s" SystemRoot" ENV-COPY
   SB-RESET s" SystemRoot" GETENV SB-APPEND s" \System32\icacls.exe" SB-APPEND
   SB$ ICACLS-BUF PATH-CAP >str ICACLS-U COPY!
   ICACLS-BUF ICACLS-U @ >str
   ICACLS-OUT ICACLS-CAP >LEN ICACLS-ERR ICACLS-CAP >LEN RUN-MS >MS
   RUN-ARGV-ENV-CAPTURE
   MATCH result
      ok OF PCAP-CAPTURED:UNMAKE 2drop ENDOF
      err OF PCAP-FAILED:UNMAKE {: o:len e:len c:rc :}
         s" icacls" LABEL GT-FAIL+
         s" runner: icacls rc " type c RC>N FMT:.INT cr
         ICACLS-OUT o LEN>N >str type
         ICACLS-ERR e LEN>N >str type
      ENDOF
   ;MATCH ;

\ Set the permission bits of `.dots/<path>`; `.` is `.dots` itself. On Windows,
\ where READONLY stops neither entry changes nor reads, cleared owner bits deny Everyone.
: MODE ( str n -- ) {: path:str mode:n :}
   HB-TARGET-WINDOWS? 0= if path DOTS$ mode FS:CHMOD-MODE exit then
   mode OWNER-R and 0= {: no-r:bool :}
   path DOTS$ FS:DIR? if
      mode OWNER-W and 0= {: no-w:bool :}
      path ICACLS-ARGV
      no-r no-w or if
         s" /deny" PROC-ARGV+
         no-r no-w and if s" *S-1-1-0:(RD,WD,AD,DC,DE)" PROC-ARGV+
         else no-r if s" *S-1-1-0:(RD)" PROC-ARGV+
         else s" *S-1-1-0:(WD,AD,DC,DE)" PROC-ARGV+ then then
         \ Else a child's own DELETE lets it move.
         no-w if s" *S-1-1-0:(OI)(CI)(NP)(IO)(DE)" PROC-ARGV+ then
      then
      ICACLS exit
   then
   path DOTS$ mode FS:CHMOD-MODE
   path ICACLS-ARGV
   no-r if s" /deny" PROC-ARGV+ s" *S-1-1-0:(RD)" PROC-ARGV+ then
   ICACLS ;

\ Remove the directory tree `.dots/<path>`.
: RM-DIR ( str -- )
   DOTS$ FS:REMOVE-TREE ;

\ Seed a task file in the frontmatter dot writes.
: PUT-ISSUE ( str str str n -- )
   {: path:str title:str status:str prio:n :}
   TEXT BUF:CLEAR
   s\" ---\ntitle: " TEXT B+ title TEXT B+
   s\" \nstatus: " TEXT B+ status TEXT B+
   s\" \npriority: " TEXT B+ SB-RESET prio FMT:SB-INT SB$ TEXT B+
   s\" \ncreated-at: 2026-01-01T00:00:00Z\n---\n" TEXT B+
   path TEXT B$ PUT ;

\ A path beside `.dots` for a Habu fs word no seed covers.
EXPORT FILE$

\ A deep path, `.dots/<255 a>/`, MID-N folders of 255 bytes, `<236 z>/p.md`, is
\ PATH-CAP - 8 bytes and would pass PATH-CAP joined to the store's absolute
\ path, so FILE$ cannot form it. A case seeds it with the top folder
\ `.dots/a`, `true MOVE-TOP` renames that to its long name, NAME-MAX `a`s,
\ before dot runs, and `false MOVE-TOP` renames it back before the tree is
\ read. TOP$ is the top
\ folder, long or short; D-NAME is the deep path's last folder's length.
255 constant NAME-MAX                   \ the longest name a folder can have
236 constant D-NAME                     \ the deep path's last folder name
create TOP BUF:HDR-BYTES allot          \ the deep path's top folder
TOP 512 BUF:N>BLEN BUF:INIT
create HELD BUF:HDR-BYTES allot         \ one store path while FILE$ forms another
HELD 1024 BUF:N>BLEN BUF:INIT
: TOP$ ( bool -- str ) {: long:bool :}
   TOP BUF:CLEAR s" .dots/" TOP B+
   long if NAME-MAX else 1 then 0 ?do [char] a TOP BUF:APPEND-BYTE loop
   TOP B$ ;
: MOVE-TOP ( bool -- ) {: long:bool :}
   HELD BUF:CLEAR long 0= TOP$ FILE$ HELD B+
   HELD B$ long TOP$ FILE$ FS:RENAME-FILE ;

create LONG BUF:HDR-BYTES allot         \ a long path, or the tree holding it
LONG 1024 BUF:N>BLEN BUF:INIT
: L+ ( str -- ) str> BUF:N>BLEN LONG BUF:APPEND-SPAN ;
: L$ ( -- str ) LONG BUF:SPAN$ BUF:BLEN>N >str ;
: L-BYTES ( n n -- ) {: c:n k:n :} k 0 ?do c LONG BUF:APPEND-BYTE loop ;
\ Append k folders of NAME-MAX bytes, `<255 x>/<255 y>/<255 x>/...`, joined by
\ `/`; their letters sort after `t.md`.
: MIDS+ ( n -- ) {: k:n :}
   k 0 ?do i 0<> if s" /" L+ then [char] x i 1 and + NAME-MAX L-BYTES loop ;
\ Append `<255 x's>/<255 y's>`, a folder 511 bytes below its root.
: DEEP+ ( -- ) 2 MIDS+ ;
PATH-CAP 511 - 256 / constant MID-N     \ the deep path's 255-byte folders below the top
\ Append a deep parent's folders below the top, MID-N of them and `<n z>`.
: DEEP-PARENT+ ( n -- ) {: du:n :}
   MID-N MIDS+ s" /" L+ [char] z du L-BYTES ;
\ Append the tree line `d <dir><folders>` of each of the first 1 to MID-N of
\ the folders DEEP-PARENT+ appends below dir.
: MID-LINES+ ( str -- ) {: dir:str :}
   MID-N 0 ?do s" d " L+ dir L+ i 1+ MIDS+ s\" \n" L+ loop ;

\ Start bin/dot in the store with the |-separated arguments.
: SPAWN ( str -- pid )
   DOT-ARGV s" out" OPEN-OUT LAUNCH ;

\ Wait for the child, at most RUN-MS, and keep its rc.
: WAIT ( pid -- ) {: pid:pid :}
   EARLY @ 0<> if EARLY-RC @ RC ! 0 EARLY ! exit then
   pid RUN-MS >MS PROCESS:WAIT-BOUNDED {: o:PROCESS:ending :}
   o MATCH PROCESS:ending
      timeout OF
         pid PROCESS:KILL-TREE
         pid PROCESS:WAIT MATCH PROCESS:status
            exited OF drop ENDOF
            signaled OF drop ENDOF
         ;MATCH
      ENDOF
      exited OF drop ENDOF
      signaled OF drop ENDOF
   ;MATCH
   o PROCESS:ENDING>DEADLINE-RC RC>N RC ! ;

: RUN ( str -- )
   SPAWN WAIT ;

\ Make the probe's argv the |-separated arguments; answers the probe START
\ built for LAUNCH.
: PROBE-ARGV ( str -- str )
   PROC-ARGV-ENV-RESET
   ARGV+
   PROBE-BUF PROBE-U @ >str ;

\ RUN with every write dot makes to a file failing.
: RUN-LIMITED ( str -- )
   PROBE-ARGV {: prog:str :}
   s" DOTS_PROBE_WRITE" s" 1" PROC-ENV+
   prog s" out" OPEN-OUT LAUNCH WAIT ;

\ RUN with dot's no-replace rename to a destination ending with dst failing
\ with EACCES once the path `moved`, from the store, has moved.
: RUN-PROBE ( str str str -- ) {: a:str dst:str moved:str :}
   a PROBE-ARGV {: prog:str :}
   s" DOTS_PROBE_RENAME" dst PROC-ENV+
   s" DOTS_PROBE_MOVED" moved PROC-ENV+
   prog s" out" OPEN-OUT LAUNCH WAIT ;

\ RUN with the random bytes pinned: add's id ends `-5eed1d00`.
: RUN-PINNED ( str -- )
   PROBE-ARGV {: prog:str :}
   s" DOTS_PROBE_RANDOM" s" 5eed1d00" PROC-ENV+
   prog s" out" OPEN-OUT LAUNCH WAIT ;

\ RUN with PATH the empty directory `no-git` beside `.dots`: dot finds no git.
: RUN-NO-GIT ( str -- )
   DOT-ARGV {: prog:str :}
   s" no-git" FILE$ FS:MAKE-DIRS
   s" PATH" s" no-git" FILE$ PROC-ENV+
   prog s" out" OPEN-OUT LAUNCH-PATHED WAIT ;

\ Run git in the store with the |-separated arguments as RUN runs dot.
: GIT ( str -- ) {: a:str :}
   s" git" GIT-BUF RESOLVE-EXECUTABLE {: gu:n :}
   PROC-ARGV-ENV-RESET
   a ARGV+
   GIT-BUF gu >str s" out" OPEN-OUT LAUNCH WAIT ;

\ Run this hb with `--load <script> -- <main.f>` in the store as RUN runs
\ bin/dot, the script a path from the repository root: a probe that loads
\ dot's source.
: RUN-HB ( str -- ) {: a:str :}
   PROC-ARGV-ENV-RESET
   s" --load" PROC-ARGV+
   a REPO$ PROC-ARGV+
   s" --" PROC-ARGV+
   s" main.f" REPO$ PROC-ARGV+
   ENGINE-ID:OWN-PATH s" out" OPEN-OUT LAUNCH WAIT ;

private

\ Run bin/dot with its stdout a pipe the harness reads at most chunk bytes at a
\ time into `out`, closing its end after max bytes, or at EOF when max is -1.
: READ-PIPE ( str n n -- ) {: a:str chunk:n max:n :}
   chunk 1 < chunk CHUNK-CAP > or if E-STR-CAPACITY throw then
   FD:PIPE-PAIR {: rd:fd wr:fd :}
   rd FD:FD-CLOEXEC!
   a DOT-ARGV wr FD>N LAUNCH {: pid:pid :}
   TEXT BUF:CLEAR
   0 begin {: total:n :}
      max 0 < if chunk else max total - chunk min then {: want:n :}
      want 0 > if rd FD>N CHUNK want SPAN:MAKE read else 0 then {: got:n :}
      got 0 < if E-FS-IO throw then
      CHUNK got >str TEXT B+
      total got +  got 0=
   until drop
   rd FD>N CLOSE
   pid WAIT
   s" out" STREAM$ TEXT B$ FS:WRITE-ALL ;

public

\ Run bin/dot with fd 1 closed.
: RUN-CLOSED ( str -- )
   DOT-ARGV -1 LAUNCH WAIT ;

\ Run bin/dot with its stdout a pipe whose read end is already closed.
: RUN-BROKEN ( str -- ) {: a:str :}
   FD:PIPE-PAIR {: rd:fd wr:fd :}
   rd FD>N CLOSE
   a DOT-ARGV wr FD>N LAUNCH WAIT ;

\ Run bin/dot with its stdout the null device opened read-only.
: RUN-READONLY ( str -- )
   DOT-ARGV OPEN-NULL LAUNCH WAIT ;

\ Run bin/dot with its stdout a pipe the harness reads chunk bytes at a time
\ to EOF, keeping the bytes in `out`.
: RUN-PIPE ( str n -- )
   -1 READ-PIPE ;

\ Run bin/dot with its stdout a pipe the harness closes after reading n bytes,
\ which `out` keeps.
: RUN-HANGUP ( str n -- ) {: a:str max:n :}
   a CHUNK-CAP max READ-PIPE ;

\ Later SPAWNs, RUNs and checks use `out-<n>` and `err-<n>`; -1 restores `out`
\ and `err`, as each case starts.
: CHILD ( n -- )
   CHILD-K ! ;

\ The child is still running after ms: it waits on something the case holds.
: WAITING ( pid n -- pid ) {: pid:pid ms:n :}
   pid ms >MS PROCESS:WAIT-BOUNDED {: o:PROCESS:ending :}
   o MATCH PROCESS:ending
      timeout OF true ENDOF
      exited OF drop false ENDOF
      signaled OF drop false ENDOF
   ;MATCH {: waiting:bool :}
   waiting 0= if o PROCESS:ENDING>DEADLINE-RC RC>N EARLY-RC ! 1 EARLY ! then
   waiting s" waiting" LABEL GT-CHECK
   pid ;

\ Hold, then release, the exclusive lock dot's writers take on the store.
: HOLD ( -- )
   STORE$ FS-LOCK:OPEN-DIR {: fd:fd :}
   fd FS-LOCK:TRY 0= if E-FS-IO throw then
   fd FD>N LOCK-FD ! ;

: RELEASE ( -- )
   LOCK-FD @ CLOSE -1 LOCK-FD ! ;

\ Capture the id add printed on its first stdout line as the letter's id.
: SAVE-ID ( str -- ) {: la:str :}
   FIRST-LINE$ LINE-ID la KEEP-ID ;

\ Capture the rest of the first stdout line after the marker as the letter's id.
: SAVE-AFTER ( str str -- ) {: m:str la:str :}
   FIRST-LINE$ {: line:str :}
   line m STR:STARTS-WITH? if
      line STR:data m STR:len + line STR:len m STR:len - >str la KEEP-ID
   else line STR:data 0 >str la KEEP-ID then ;

\ Run the case's word on a fresh store, then print PASS or FAIL with its name.
: DOT-CASE ( str [ -- ] -- ) {: a:str body :}
   a CASE-BUF NAME-CAP >str CASE-U COPY!
   GT-ROOT CASE$ STORE-BUF STORE-U JOIN!
   STORE$ FS:EXISTS? if s" tests: two cases are named " type CASE$ type cr s" tests: duplicate case" 2 die then
   s" .dots/archive" FILE$ FS:MAKE-DIRS
   IDS-RESET
   -1 CHILD-K !
   0 EARLY !
   -1 LOCK-FD !
   GT-FAILURES {: before:n :}
   body catch {: code:n :}
   code 0 s" throw" LABEL GT-CHECK-N
   LOCK-FD @ 0 >= if RELEASE then
   GT-FAILURES before = if s" PASS " else s" FAIL " then type
   CASE$ type cr ;

\ ---- the checks -----------------------------------------------------------------

\ A failed comparison prints both texts after the runner's failure record.
: CHECK$ ( str str str -- )
   {: got:str want:str name:str :}
   got want STR:= 0= if
      name GT-FAIL+
      s" runner: expected string:" type cr want type cr
      s" got string:" type cr got type cr
   then ;

: RC= ( n -- )
   RC @ swap s" rc" LABEL GT-CHECK-N ;

: OUT= ( str -- ) {: want:str :}
   s" out" STREAM$ READ-FILE MASK want s" stdout" LABEL CHECK$ ;

: ERR= ( str -- ) {: want:str :}
   s" err" STREAM$ READ-FILE MASK want s" stderr" LABEL CHECK$ ;

: TREE= ( str -- ) {: want:str :}
   TREE$ MASK want s" tree" LABEL CHECK$ ;

\ The letter's captured id is the text, `<hex>` standing for its random part.
: ID= ( str str -- ) {: la:str want:str :}
   la LETTER ID$ {: id:str :}
   MASKED BUF:CLEAR
   id HEX-TAIL? if
      id str> HEX-U - >str MASKED B+ s" <hex>" MASKED B+
   else id MASKED B+ then
   MASKED B$ want s" id-text" LABEL CHECK$ ;

\ The snapshot of a directory beside `.dots`, named as the store sees it.
: DIR= ( str str -- ) {: a:str want:str :}
   a SNAP$ MASK want s" dir" LABEL CHECK$ ;

: MODE= ( str n -- ) {: a:str want:n :}
   a DOTS$ FS:STAT-MODE PERMISSIONS and want s" mode" LABEL GT-CHECK-N ;

\ `.dots/<a>` and `.dots/<b>` hold the same line under the prefix, unmasked:
\ two times one command wrote.
: SAME-LINE ( str str str -- ) {: a:str b:str p:str :}
   a DOTS$ READ-FILE p LINE-AT {: x:str :}
   x STR:len 0 > s" line" LABEL GT-CHECK
   TEXT BUF:CLEAR x TEXT B+
   b DOTS$ READ-FILE p LINE-AT TEXT B$ s" same line" LABEL CHECK$ ;

;package
