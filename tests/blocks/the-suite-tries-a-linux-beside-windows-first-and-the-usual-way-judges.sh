section 'the suite tries a Linux beside Windows first, and the usual way judges'
# The door (tests/linux-door.sh) with a stand-in wsl.exe and uname on the path: the stand-in's
# "Linux" is this machine's own sh, so nothing here needs a real Linux. A tiny fixture plugin
# stands in for the suite: its runner passes or fails a block by name, and by where it runs
# (the original folder holds a file the copy never gets, because git ignores it).
ld=$(mktemp -d); ld_bin=$ld/bin; mkdir -p "$ld_bin" "$ld/repo/plugin/tests"
cat > "$ld_bin/uname" <<'LDEOF'
#!/bin/sh
case "$1" in -s) echo MINGW64_NT-10.0 ;; *) echo MINGW64_NT-10.0 ;; esac
LDEOF
cat > "$ld_bin/wsl.exe" <<'LDEOF'
#!/bin/sh
echo "$*" >> "$LD_LOG"
[ "$LD_WSL" = hang ] && exec sleep 30
[ -z "$LD_SLOW" ] || sleep "$LD_SLOW"
if [ "$1" = -l ]; then
  [ "$LD_WSL" = none ] && { echo "Windows Subsystem for Linux has no installed distributions."; exit 1; }
  printf 'U\000b\000u\000n\000t\000u\000\n\000'; exit 0
fi
shift 2; [ "$1" = -- ] && shift
[ "$1 $2" = "sh -s" ] && { cat >/dev/null; printf '/usr/bin/git\n/usr/bin/tar\n/usr/bin/mktemp\n'; [ "$LD_NODE" = no ] || printf '/usr/bin/node\n'; exit 0; }
exec "$@"
LDEOF
cat > "$ld/repo/plugin/tests/run.sh" <<'LDEOF'
#!/bin/sh
[ "$1" = --block ] || exit 2
here=copy; [ -f ONLY-HERE ] && here=usual
pass=0
case "$2" in
  ok-everywhere) pass=1 ;;
  fails-everywhere) pass=0 ;;
  differs-in-linux) [ "$here" = usual ] && pass=1 ;;
  needs-node) if [ "$here" = usual ]; then pass=1; else echo "tests/x.sh: node: not found"; pass=2; fi ;;
  names-node) [ "$here" = usual ] && pass=1 ;;
  sees-the-tree) [ "$(cat data.txt)" = edited ] && [ -f new.txt ] && [ ! -e gone.txt ] && pass=1 ;;
esac
printf '\n# %s (%s)\n' "$2" "$here"
if [ "$pass" = 1 ]; then printf 'ok    a\n\n1 passed, 0 failed\n'; exit 0
elif [ "$pass" = 0 ]; then printf 'FAIL  a\n\n0 passed, 1 failed\n'; exit 1
else exit 127; fi
LDEOF
printf 'section %s\nnode tests/check.mjs\n' "'names-node'" >> "$ld/repo/plugin/tests/run.sh"
cp "$root/tests/linux-door-inner.sh" "$ld/repo/plugin/tests/"
chmod +x "$ld_bin/uname" "$ld_bin/wsl.exe" "$ld/repo/plugin/tests/run.sh"
printf 'ONLY-HERE\n' > "$ld/repo/.gitignore"
printf 'old\n' > "$ld/repo/plugin/data.txt"; printf 'x\n' > "$ld/repo/plugin/gone.txt"
( cd "$ld/repo" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false \
  && git add -A && git commit -q -m base && printf 'edited\n' > plugin/data.txt && printf 'n\n' > plugin/new.txt \
  && : > plugin/ONLY-HERE && rm plugin/gone.txt )
ld_fx=$ld/repo/plugin
# ld_run PLACE KIND NAME...: the door as run.sh drives it, in a shell of its own; prints what it printed, then rc=N and whether the usual way ran.
# The probe's bound is over every look at wsl.exe, the ones that answer too, so a bound of a few seconds would end an answering stand-in on a
# busy machine and read as no Linux (#5622). Only the hanging one is given 2 s, which the stand-in timeout below records and ends at once; the
# others are given a bound no real start comes near. LD_SLOW makes each of them late.
ld_run() {
  ld_w=$1; ld_k=$2; shift 2
  : > "$ld/log"; rm -f "$ld/usual"
  (
    unset SIPNSHIP_DOOR_DISTRO RUN_PART; SIPNSHIP_TEST_PLACE=${LD_PLACE:-auto}; export SIPNSHIP_TEST_PLACE; PATH=$ld_bin:$PATH; LD_WSL=$ld_w; LD_LOG=$ld/log; LD_NODE=${LD_NODE:-yes}; export LD_WSL LD_LOG LD_NODE
    SIPNSHIP_DOOR_PROBE_SECONDS=600; [ "$ld_w" != hang ] || SIPNSHIP_DOOR_PROBE_SECONDS=2; LD_SLOW=${LD_SLOW:-}; export SIPNSHIP_DOOR_PROBE_SECONDS LD_SLOW
    fail_fast=no
    door_usual_block() { echo used > "$ld/usual"; ( cd "$ld_fx" && sh tests/run.sh --block "$1" ); }
    if door_place; then door_run_blocks "$ld_fx" "$ld_k" "$@"; ld_rc=$?; [ "$ld_rc" -ne 98 ] && exit "$ld_rc"; fi
    door_usual_block "$1"
  ) 2>&1
  echo "rc=$?"
}
ld_o=$(ld_run ok block ok-everywhere)
eq "a block that passes in Linux is passed, with a line saying where it ran" "yes yes yes" "$(printf '%s\n' "$ld_o" | grep -q 'ran in Linux (Ubuntu)' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '(copy)' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes)"
eq "and the usual way is not run for it" "no" "$([ -f "$ld/usual" ] && echo yes || echo no)"
ld_o=$(LD_SLOW=3 ld_run ok block ok-everywhere)
eq "a Linux that answers late, as on a busy machine, is still a Linux" "yes no" "$(printf '%s\n' "$ld_o" | grep -q 'ran in Linux (Ubuntu)' && echo yes) $([ -f "$ld/usual" ] && echo yes || echo no)"
ld_o=$(ld_run ok block differs-in-linux)
eq "a block that fails in Linux is run the usual way, and that result is the result" "yes yes yes yes" "$(printf '%s\n' "$ld_o" | grep -q 'runs the usual way (1 checks differ there)' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '(usual)' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes) $([ -f "$ld/usual" ] && echo yes)"
eq "Linux's own failure is not shown as the block's result" "0" "$(printf '%s\n' "$ld_o" | grep -c '^FAIL ')"
ld_o=$(ld_run ok block fails-everywhere)
eq "a block red the usual way too is red" "yes yes" "$(printf '%s\n' "$ld_o" | grep -q '^rc=1$' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '0 passed, 1 failed' && echo yes)"
ld_o=$(ld_run ok block needs-node)
eq "a block that cannot run there says why, and runs the usual way" "yes yes" "$(printf '%s\n' "$ld_o" | grep -q 'runs the usual way (that Linux has no Node)' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes)"
# A Node a version manager installed is found: the newest one, unless the path already has a node.
for ld_v in v9.1.0 v24.2.0; do mkdir -p "$ld/home/.nvm/versions/node/$ld_v/bin"; printf '#!/bin/sh\n' > "$ld/home/.nvm/versions/node/$ld_v/bin/node"; chmod +x "$ld/home/.nvm/versions/node/$ld_v/bin/node"; done
ld_want=$(PATH=/usr/bin:/bin; command -v node || echo "$ld/home/.nvm/versions/node/v24.2.0/bin/node")
eq "a Node only a version manager's shell would have is put on the path, the newest one" "$ld_want" "$( . "$root/tests/linux-door.sh"; HOME=$ld/home PATH=/usr/bin:/bin sh -c "$DOOR_PATH_LINES
command -v node" )"
ld_o=$(ld_run ok block sees-the-tree)
eq "the copy is the tree as it stands: an edit and a new file are there, a deleted file is not" "yes" "$(printf '%s\n' "$ld_o" | grep -q 'ran in Linux' && echo yes)"
ld_o=$(ld_run ok part ok-everywhere differs-in-linux needs-node sees-the-tree)
eq "a part says once how many blocks ran the usual way and why, and adds up its checks" "yes yes yes" "$(printf '%s\n' "$ld_o" | grep -c '^tests: 2 of 4 blocks ran the usual way (1 checks differ there; that Linux has no Node)$' | grep -q '^1$' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^4 passed, 0 failed$' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes)"
ld_o=$(ld_run none block ok-everywhere)
eq "no Linux: one line, then the usual way, the same result" "1 yes yes" "$(printf '%s\n' "$ld_o" | grep -c '^tests: ') $(printf '%s\n' "$ld_o" | grep -q 'no Linux beside Windows here' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes)"
# A stand-in timeout, used only for the hanging wsl.exe: it records the limit it was given and answers 124 at once, so the test
# checks what was asked of the bound and not how many seconds went by. For every other case it hands over to the real timeout.
cat > "$ld_bin/timeout" <<'LDEOF'
#!/bin/sh
[ "$LD_WSL" = hang ] || { PATH=${PATH#"$(dirname "$0")":}; exec timeout "$@"; }
[ "$1" = -k ] && shift 2
echo "$1" >> "$LD_LOG.limits"
exit 124
LDEOF
chmod +x "$ld_bin/timeout"
rm -f "$ld/log.limits"
ld_o=$(ld_run hang block ok-everywhere); mv "$ld_bin/timeout" "$ld/timeout.off"
eq "a wsl.exe that hangs means none, bound by the probe's limit, and the usual way runs" "yes yes" "$(grep -q '^2$' "$ld/log.limits" 2>/dev/null && echo yes) $(printf '%s\n' "$ld_o" | grep -q '(usual)' && echo yes)"
ld_o=$(LD_PLACE=usual ld_run ok block ok-everywhere)
eq "the forcing switch skips the Linux entirely, saying nothing, never asking it" "0 0 yes" "$(printf '%s\n' "$ld_o" | grep -c '^tests: ') $(wc -l < "$ld/log" | tr -d ' ') $(printf '%s\n' "$ld_o" | grep -q '(usual)' && echo yes)"
# The real runner, the real door: a small real block, with the stand-in on the path.
ld_real() { ( unset RUN_PART RUN_ROOT SIPNSHIP_DOOR_DISTRO; SIPNSHIP_TEST_PLACE=${LD_PLACE:-auto}; export SIPNSHIP_TEST_PLACE; PATH=$ld_bin:$PATH; LD_WSL=$1; LD_LOG=$ld/log; export LD_WSL LD_LOG; : > "$ld/log"; sh "$root/tests/run.sh" --block json_field 2>&1; echo "rc=$?" ); }
ld_o=$(LD_PLACE=usual ld_real ok)
eq "the runner with the switch runs the block the usual way and never starts wsl.exe" "yes 0 0" "$(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes) $(printf '%s\n' "$ld_o" | grep -c '^tests: ') $(wc -l < "$ld/log" | tr -d ' ')"
ld_o=$(ld_real none)
eq "the runner with no Linux says one line and passes the block as it always did" "1 yes" "$(printf '%s\n' "$ld_o" | grep -c '^tests: ') $(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && printf '%s\n' "$ld_o" | grep -q 'reads a string field' && echo yes)"
ld_o=$(LD_NODE=no ld_run ok block names-node)
eq "a Linux without node: a block that names node is not tried there, and runs the usual way" "yes yes 0" "$(printf '%s\n' "$ld_o" | grep -q 'runs the usual way (that Linux has no Node)' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '(usual)' && echo yes) $(grep -c 'inner.sh' "$ld/log")"
ld_o=$(LD_NODE=no ld_run ok part ok-everywhere names-node names-node)
eq "and a part says it once, for all of them, and still tries the blocks that do not name node" "yes yes yes" "$(printf '%s\n' "$ld_o" | grep -q '^tests: 2 of 3 blocks ran the usual way (that Linux has no Node (x2))$' && echo yes) $(printf '%s\n' "$ld_o" | grep -q 'ran in Linux' && echo yes) $(printf '%s\n' "$ld_o" | grep -q '^3 passed, 0 failed$' && echo yes)"
ld_o=$(ld_run ok block names-node)
eq "a Linux with node does try a block that names node" "yes" "$(printf '%s\n' "$ld_o" | grep -q 'runs the usual way (1 checks differ there)' && echo yes)"
# A chosen list of blocks (SUITE_BLOCKS, what a change touched) is made by the usual road, not the Linux door: the real runner, one small
# real block of its part chosen, the stand-in wsl.exe on the path. A whole part takes the machine's turn, so the busy-machine
# reading is stood in and the turn is a folder of this block's own: the same result beside a build machine's job (#5803).
ld_part() { ( unset RUN_PART RUN_ROOT SIPNSHIP_DOOR_DISTRO TOUCHED_OWN TEST_TOUCHED_FILES SUITE_DEALT_PART; SUITE_RUNNER_BUSY=no; SUITE_TURN_DIR=$ld/turn; export SUITE_RUNNER_BUSY SUITE_TURN_DIR;SIPNSHIP_TEST_PLACE=${LD_PLACE:-auto}; export SIPNSHIP_TEST_PLACE; PATH=$ld_bin:$PATH; LD_WSL=$1; LD_LOG=$ld/log; export LD_WSL LD_LOG; : > "$ld/log"; SUITE_BLOCKS=json_field; export SUITE_BLOCKS; sh "$root/tests/run.sh" --part "$(part_of json_field)" 2>&1; echo "rc=$?" ); }
ld_o=$(ld_part ok)
eq "a part with a chosen list runs the usual way, never starting wsl.exe" "yes 1 0" "$(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes) $(printf '%s\n' "$ld_o" | grep -c '^# ') $(wc -l < "$ld/log" | tr -d ' ')"
ld_o=$(LD_PLACE=usual ld_part ok)
eq "a chosen list with the switch runs the usual way, never starting wsl.exe" "yes 0" "$(printf '%s\n' "$ld_o" | grep -q '^rc=0$' && echo yes) $(wc -l < "$ld/log" | tr -d ' ')"
