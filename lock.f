\ Serialize dot writers before they load any issue state. The current directory
\ exists even for `dot init`, and locking it leaves no lock file in it.
require src/lib/fs-lock.f

package DOT-LOCK
public
: ACQUIRE ( -- )
   [: s" ." FS-LOCK:OPEN-DIR FS-LOCK:WAIT ;] catch
   0<> if s" Cannot lock current directory" 1 die then ;
;package
