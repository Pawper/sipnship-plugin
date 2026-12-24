section 'every plugin block run by itself, on request, in a job of its own, without ever ending the audit (#3977)'
# Maya's rooftop-garden app is the sample project; the blocks here are stand-ins: "watering" passes, "sunlight" leans on a
# neighbour and always fails, "pruning" fails once because the machine was busy, "trellis" never finishes.
ba_top="$root/.."
ba_dir=$(mktemp -d)
mkdir -p "$ba_dir/scripts/ci" "$ba_dir/plugin/tests" "$ba_dir/.github/workflows"
cp "$ba_top/scripts/ci/blocks-alone.sh" "$ba_dir/scripts/ci/blocks-alone.sh"
cp "$ba_top/.github/workflows/audit.yml" "$ba_dir/.github/workflows/audit.yml"
# The door's look is counted: one per run, however many blocks.
cat > "$ba_dir/plugin/tests/linux-door.sh" <<'EOF_DOOR'
door_place() { echo look >> "$BA_LOOKS"; SIPNSHIP_DOOR_DISTRO=Ubuntu; SIPNSHIP_DOOR_NODE=yes; return 0; }
EOF_DOOR
cat > "$ba_dir/run.sh" <<'EOF_RUN'
#!/bin/sh
[ "$1" = --block ] || exit 2
echo "$2 saw ${SIPNSHIP_DOOR_DISTRO:-nothing}" >> "$BA_SAW"
[ -z "$BA_LATE" ] || sleep "$BA_LATE"
case "$2" in
  watering) echo "ok" ;;
  sunlight) printf 'FAIL  the beds are lit\n      expected: yes\n      actual:   no (needs the watering block first)\n'; exit 1 ;;
  pruning) if [ -f "$BA_DIR/pruned" ]; then echo ok; else : > "$BA_DIR/pruned"; echo "FAIL  busy"; exit 1; fi ;;
  trellis) [ -z "$BA_HANG" ] || sleep 20; exit 124 ;;
esac
EOF_RUN
ba_line=$(grep -m1 'sh scripts/ci/blocks-alone.sh' "$ba_dir/.github/workflows/audit.yml" | sed 's/^ *//')
eq "the workflow runs the script on one guarded line" "yes" "$(case "$ba_line" in *'|| true') echo yes ;; *) echo "$ba_line" ;; esac)"
# The time limit is over every block, the quick ones too, so a limit of a second would end one of them on a busy machine and name it for that
# (#5622). Here every block is late (BA_LATE) under a limit none comes near, and "trellis" ends the way a limit ends a block (status 124).
# The real limit ending a block that never finishes has its own run below, with no other block under it.
ba_out=$(cd "$ba_dir" && mkdir -p .scratch && BA_DIR="$ba_dir" BA_LOOKS="$ba_dir/looks" BA_SAW="$ba_dir/saw" BA_LATE=2 BA_HANG= RUN_SH="$ba_dir/run.sh" SUITE_ROOT="$ba_dir/plugin" \
  BLOCKS="$(printf 'watering\nsunlight\npruning\ntrellis')" BLOCK_SECONDS=300 bash -eo pipefail -c "$ba_line; echo after-the-line-rc=\$?" 2>&1)
eq "a failing block does not end the step: the line after it runs" "yes" "$(printf '%s\n' "$ba_out" | grep -q 'after-the-line-rc=0' && echo yes)"
eq "the block that leans on a neighbour is named, with its reason" "yes" "$(grep -q '^- sunlight' "$ba_dir/.scratch/blocks-alone.txt" && grep -q 'needs the watering block first' "$ba_dir/.scratch/blocks-alone.txt" && echo yes)"
eq "a block that failed once only because the machine was busy is not named" "0" "$(grep -c '^- pruning' "$ba_dir/.scratch/blocks-alone.txt")"
eq "a block that never finishes is named for it" "yes" "$(grep -A2 '^- trellis' "$ba_dir/.scratch/blocks-alone.txt" | grep -q 'did not finish in 300 seconds' && echo yes)"
eq "a block that passes is not named" "0" "$(grep -c '^- watering' "$ba_dir/.scratch/blocks-alone.txt")"
eq "the machine's Linux is looked at once for the whole run" "1" "$(wc -l < "$ba_dir/looks" | tr -d ' ')"
eq "every block was handed the door's choice" "yes" "$(grep -vc 'saw Ubuntu' "$ba_dir/saw" | grep -qx 0 && echo yes)"
eq "the job is on request only, has a time limit, and has a line saying what it is for" "yes" \
  "$(grep -q "inputs.blocks_alone" "$ba_top/.github/workflows/audit.yml" && grep -q 'timeout-minutes: 120' "$ba_top/.github/workflows/audit.yml" && grep -q '^blocks-alone | ' "$ba_top/.github/jobs.txt" && echo yes)"
(cd "$ba_dir" && BA_DIR="$ba_dir" BA_LOOKS="$ba_dir/looks" BA_SAW="$ba_dir/saw" BA_LATE= BA_HANG=1 RUN_SH="$ba_dir/run.sh" SUITE_ROOT="$ba_dir/plugin" \
  BLOCKS=trellis BLOCK_SECONDS=1 bash -eo pipefail -c "$ba_line") >/dev/null 2>&1
eq "a block that really hangs is ended at the limit and named for it" "yes" "$(grep -A2 '^- trellis' "$ba_dir/.scratch/blocks-alone.txt" | grep -q 'did not finish in 1 seconds' && echo yes)"
rm -rf "$ba_dir"
