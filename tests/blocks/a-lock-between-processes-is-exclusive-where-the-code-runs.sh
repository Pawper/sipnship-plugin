section 'a lock between processes is exclusive where the code runs (4471)'
# mkdir as a lock was not exclusive on the Linux build machines (uutils' mkdir): two racers both won.
. "$root/hooks/scripts/lock-lib.sh"
lk_dir=$(mktemp -d "${SUITE_TMP_ROOT:-${TMPDIR:-/tmp}}/lk.XXXXXX")
lk_both=0; lk_none=0; lk_r=0
while [ "$lk_r" -lt 25 ]; do
  lk_r=$((lk_r + 1)); lk_w="$lk_dir/r$lk_r"; mkdir -p "$lk_w"; : > "$lk_w/won"
  lk_i=0
  while [ "$lk_i" -lt 8 ]; do
    lk_i=$((lk_i + 1))
    ( while [ ! -e "$lk_w/go" ]; do :; done; lock_take "$lk_w/lock" && echo "$lk_i" >> "$lk_w/won" ) &
  done
  : > "$lk_w/go"; wait
  lk_n=$(wc -l < "$lk_w/won" | tr -d ' ')
  [ "$lk_n" -le 1 ] || lk_both=$((lk_both + 1))
  [ "$lk_n" -ge 1 ] || lk_none=$((lk_none + 1))
done
eq "eight racers for one lock: exactly one wins in every one of 25 rounds" "0 0" "$lk_both $lk_none"
# With a bound, a dead holder's lock is broken by one of several that find it, never by two.
lk_b=0; lk_r=0
while [ "$lk_r" -lt 15 ]; do
  lk_r=$((lk_r + 1)); lk_w="$lk_dir/s$lk_r"; mkdir -p "$lk_w"; : > "$lk_w/won"
  printf '999999\n%s\n' "$(( $(date +%s) - 5000 ))" > "$lk_w/lock"
  lk_i=0
  while [ "$lk_i" -lt 6 ]; do
    lk_i=$((lk_i + 1))
    ( while [ ! -e "$lk_w/go" ]; do :; done; lock_take "$lk_w/lock" 300 && echo "$lk_i" >> "$lk_w/won" ) &
  done
  : > "$lk_w/go"; wait
  [ "$(wc -l < "$lk_w/won" | tr -d ' ')" = 1 ] || lk_b=$((lk_b + 1))
done
eq "a lock left by a dead holder is taken over by exactly one of six, in every round" "0" "$lk_b"
lk_f="$lk_dir/one"
lock_take "$lk_f" && lock_take "$lk_f" 300; lk_again=$?
eq "a held lock inside its bound is refused" "1" "$lk_again"
eq "the holder is this process and the lock is two lines" "$$ 2" "$(lock_holder "$lk_f" | cut -d' ' -f1) $(wc -l < "$lk_f" | tr -d ' ')"
printf '4242\n%s\n' "$(date +%s)" > "$lk_f"; lock_give "$lk_f"
eq "another process's lock is not given away" "yes" "$([ -e "$lk_f" ] && echo yes || echo no)"
printf '%s\n%s\n' "$$" "$(date +%s)" > "$lk_f"; lock_give "$lk_f"
eq "giving a lock taken here frees it" "no" "$([ -e "$lk_f" ] && echo yes || echo no)"
# The queue's exclusive make, and the claim's one seat, raced the same way (6051).
. "$root/templates/scripts/ci/queue/file-lock.sh"
. "$root/scripts/drive/claim-begin-lib.sh"
lk_stub="$lk_dir/free.sh"; echo 'echo free' > "$lk_stub"
git init -q "$lk_dir/repo"
lk_q=0; lk_s=0; lk_r=0
while [ "$lk_r" -lt 10 ]; do
  lk_r=$((lk_r + 1)); lk_w="$lk_dir/q$lk_r"; mkdir -p "$lk_w"; : > "$lk_w/won"; : > "$lk_w/sat"
  lk_i=0
  while [ "$lk_i" -lt 6 ]; do
    lk_i=$((lk_i + 1))
    ( while [ ! -e "$lk_w/go" ]; do :; done; queue_make_new "$lk_w/claim" && echo "$lk_i" >> "$lk_w/won" ) &
    ( cd "$lk_dir/repo" || exit 1; while [ ! -e "$lk_w/go" ]; do :; done; claim_begin "$lk_stub" 7 "token-$lk_r" "" >> "$lk_w/sat" ) &
  done
  : > "$lk_w/go"; wait
  [ "$(wc -l < "$lk_w/won" | tr -d ' ')" = 1 ] || lk_q=$((lk_q + 1))
  [ "$(grep -c '^free' "$lk_w/sat") $(grep -c '^taken:' "$lk_w/sat")" = "1 5" ] || lk_s=$((lk_s + 1))
done
eq "six callers of the queue's exclusive make: exactly one wins in every round" "0" "$lk_q"
eq "six agents beginning at once on one token: exactly one passes and the rest are told taken, in every round" "0" "$lk_s"
mkdir -p "$lk_dir/repo/.git/sipnship-begun/7-old-token"
eq "a seat an earlier version left as a folder is still taken" "1" "$( (cd "$lk_dir/repo" && claim_begin "$lk_stub" 7 old-token "") | grep -c '^taken:')"
# A plain mkdir read as "another has it" is refused on the pull request. The check is this repository's own.
lk_check="$root/../scripts/ci/mkdir-lock-check.sh"
if [ -f "$lk_check" ]; then
  git init -q "$lk_dir/bad"
  printf '%s\n' 'mkdir "$d" 2>/dev/null || continue' 'if mkdir "$d"; then :; fi' 'a && ! mkdir "$d" 2>&1' '{ mkdir -m 700 "$d" 2>&1 || exit 1; }' > "$lk_dir/bad/lock.sh"
  git -C "$lk_dir/bad" add lock.sh
  lk_out=$( (cd "$lk_dir/bad" && sh "$lk_check") 2>&1 ); lk_rc=$?
  eq "each way of reading a plain mkdir as a lock is refused" "1 4" "$lk_rc $(printf '%s\n' "$lk_out" | grep -c '^  lock\.sh:')"
  printf '%s\n' 'mkdir -p "$d" || exit 1' 'mkdir "$d"' 'mkdir "$d"; [ -d "$d" ] || exit 1' '# mkdir "$d" || exit 1' 'echo "could not mkdir" || true' 'mkdir "$d" || exit 1 # mkdir-ok: a name of its own' > "$lk_dir/bad/lock.sh"
  git -C "$lk_dir/bad" add lock.sh
  (cd "$lk_dir/bad" && sh "$lk_check") >/dev/null 2>&1
  eq "making a folder that claims nothing is let through" "0" "$?"
fi
rm -rf "$lk_dir"
