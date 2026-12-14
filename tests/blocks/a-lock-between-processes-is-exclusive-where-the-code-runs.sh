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
rm -rf "$lk_dir"
