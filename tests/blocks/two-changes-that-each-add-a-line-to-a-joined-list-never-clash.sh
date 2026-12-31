section 'two changes that each add a line to a joined list never clash, and the queue tries the join itself'
# The list of test parts and the list of mocks join line by line (merge=union in .gitattributes). GitHub ignores that and
# calls two changes that each add a line there a clash; the queue tries the join with the project's own rules.
# Maya's rooftop-garden project stands in: changes each add a block to the parts list and a screen to the mocks list.
# One real temporary repository with a bare origin as the stand-in for GitHub; everything is read in one subshell run
# under set -e, as the queue runs, and the answers are compared below.
jl_dir=$(mktemp -d)
cp "$root/../.gitattributes" "$jl_dir/attrs"
cat > "$jl_dir/setup.sh" <<'S'
set -e
git init -q --bare -b main origin.git
git clone -q origin.git w 2>/dev/null; cd w
git config user.email maya@example.test; git config user.name Maya
mkdir -p plugin/tests scripts/ci src
cp ../attrs .gitattributes
printf '# parts\nbeds water the beds\nbeds read the sensors\n' > plugin/tests/parts.txt
printf '# mocks\nhome src/home.tsx design/home.html\n' > scripts/ci/mocks.txt
printf 'one\ntwo\nthree\n' > src/beds.ts
# The suite as this repository really has it: the runner with its blocks' list, and each block a file of its own, with
# its own line in the parts list. A second runner keeps its block lines in the runner itself, the old shape.
mkdir -p plugin/tests/blocks legacy
printf 'root=x\n. "$root/tests/blocks.list"\n# --- end of blocks: the summary\n' > plugin/tests/run.sh
printf '. "$root/tests/blocks/water.sh"\n' > plugin/tests/blocks.list
printf "section 'water'\n" > plugin/tests/blocks/water.sh
printf 'root=x\n. "$root/tests/blocks/water.sh"\n# --- end of blocks: the summary\n' > legacy/run.sh
git add -A; git commit -qm base; git push -q origin HEAD:main
for n in 1 2; do
  git checkout -q -b blk$n main
  printf "section 'block %s'\n" $n > plugin/tests/blocks/b$n.sh
  printf '. "$root/tests/blocks/b%s.sh"\n' $n >> plugin/tests/blocks.list
  printf 'beds block %s\n' $n >> plugin/tests/parts.txt
  git add -A; git commit -qm "block $n"; git push -q origin blk$n
  git checkout -q -b old$n main
  printf "section 'block %s'\n" $n > plugin/tests/blocks/b$n.sh
  sed -i "/^# --- end of blocks/i . \"\$root/tests/blocks/b$n.sh\"" legacy/run.sh
  git add -A; git commit -qm "old shape $n"; git push -q origin old$n
done
git checkout -q main
for n in 1 2 3; do
  git checkout -q -b pr$n main
  printf 'beds block number %s\n' $n >> plugin/tests/parts.txt
  printf 'screen%s src/s%s.tsx design/s%s.html\n' $n $n $n >> scripts/ci/mocks.txt
  git commit -qam "change $n"; git push -q origin pr$n
done
git checkout -q pr1; printf 'one\nMAIN\nthree\n' > src/beds.ts; git commit -qam "change 1 also edits a source file"; git push -q -f origin pr1
git checkout -q -b real main; printf 'one\nTWO\nthree\n' > src/beds.ts; printf 'beds real change\n' >> plugin/tests/parts.txt; git commit -qam real; git push -q origin real
git checkout -q -b real2 main; printf 'one\ntwo!\nthree\n' > src/beds.ts; git commit -qam real2; git push -q origin real2
git checkout -q -b mover main; sed -i 's/^beds read the sensors/wet read the sensors/' plugin/tests/parts.txt; git commit -qam mover; git push -q origin mover
git checkout -q -b other main; sed -i 's/^beds read the sensors/dry read the sensors/' plugin/tests/parts.txt; git commit -qam other; git push -q origin other
git checkout -q main; git merge -q --no-ff -m "land 1" pr1; git merge -q --no-ff -m "land block 1" blk1; git merge -q --no-ff -m "land old 1" old1; git push -q origin main
S
cat > "$jl_dir/facts.sh" <<'F'
# run from the working clone, as the queue's own checkout, under set -e
set -e
base=main; flaky_dir=$JL_DIR/flaky; here=$JL_ROOT/templates/scripts/ci; mkdir -p "$flaky_dir"
. "$JL_ROOT/templates/scripts/ci/lib.sh"; . "$JL_ROOT/templates/scripts/ci/git-bounded-lib.sh"
. "$JL_ROOT/templates/scripts/ci/queue/rules-generated.sh"; . "$JL_ROOT/templates/scripts/ci/queue/choose.sh"
git fetch -q origin
h() { git rev-parse "origin/$1"; }
fact() { printf '%s=%s\n' "$1" "$2" >> "$JL_DIR/facts"; }
yn() { if "$@" >/dev/null 2>&1; then echo yes; else echo no; fi; }
before=$(git rev-parse HEAD)
merge_tree_plain --write-tree --name-only origin/main "$(h pr2)" > "$JL_DIR/plain" 2>/dev/null && rc=0 || rc=$?
fact plainrc "$rc"; fact plainfiles "$(sed -n '2,3p' "$JL_DIR/plain" | tr -d '\r' | sort | tr '\n' ' ')"
tree=$(joined_by_rules "$(h pr2)") || tree=""
fact joined "$([ -n "$tree" ] && echo yes || echo no)"
fact lists "$(git show "$tree:plugin/tests/parts.txt" | grep -c 'block number') $(git show "$tree:scripts/ci/mocks.txt" | grep -c '^screen[12] ')"
git show "$tree:plugin/tests/parts.txt" | sed 's/^[a-z]* //' | sort | uniq -d > "$JL_DIR/dupes-ok"
fact plainjoin "$(yn joined_by_rules "$(h pr1)")"
fact real "$(yn joined_by_rules "$(h real)") $(yn joined_by_rules "$(h real2)")"
fact realfiles "$(merge_tree_plain --write-tree --name-only origin/main "$(h real)" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d' | tr -d '\r' | sort | tr '\n' ' ')"
# two changes that each add a block the way this repository really does: a block file, a line in blocks.list and a line in parts.txt
fact blocknew "$(yn joined_by_rules "$(h blk2)") $(yn merge_tree_plain --write-tree origin/main "$(h blk2)")"
fact blockold "$(yn joined_by_rules "$(h old2)")"
bt=$(joined_by_rules "$(h blk2)") || bt=""
mkdir -p "$JL_DIR/x/tests/blocks"
for p in tests/run.sh tests/blocks.list tests/blocks/b1.sh tests/blocks/b2.sh tests/blocks/water.sh; do git show "$bt:plugin/$p" > "$JL_DIR/x/$p"; done
cp "$JL_ROOT/tests/suite-text.mjs" "$JL_ROOT/tests/suite-script.mjs" "$JL_DIR/x/tests/"
root=$JL_DIR/x; . "$JL_ROOT/tests/parts-lib.sh"
fact suite "$(suite_text "$JL_DIR/x/tests/run.sh" | suite_blocks | tr '\n' ',')"
# the word the drain reads
pr_tsv() { printf 'b\t%s\tt\tfalse\tdirty\tmain\topen\t\n' "$JL_H"; }
JL_H=$(h pr3); fact word_union "$(pr_field 7 5)"
JL_H=$(h real); fact word_real "$(pr_field 7 5)"
JL_H=$(h real2); fact word_real2 "$(pr_field 7 5)"
# the round's own read (queue/reads.sh): GitHub says dirty for both a joined-list change and a real clash, both green
. "$JL_ROOT/templates/scripts/ci/queue/reads.sh"
pr_tsv() { cat "$flaky_dir/pr-$1.tsv"; }; rm -f "$flaky_dir"/pr-*.tsv "$flaky_dir"/join-* "$flaky_dir"/noticed
gh_err=$JL_DIR/gh.err
reads_pr() { case "$1" in 31) rp_b=pr3 ;; *) rp_b=real ;; esac; printf '%s\t%s\tt\tfalse\tdirty\tmain\topen\t\n' "$rp_b" "$(h "$rp_b")" > "$flaky_dir/pr-$1.tsv"; }
reads_head() { printf 'CI passed\tsuccess\t1\tcompleted\tsuccess\t-\t-\n' > "$reads_dir/$1.runs"; }
notify_conflict() { printf '%s: %s\n' "$1" "$(printf '%s' "$2" | tr '\n' ' ')" >> "$JL_DIR/notes"; }
drain_read_open "$(printf '31\tfalse\t%s\tmain\n32\tfalse\t%s\tmain\n' "$(h pr3)" "$(h real)")"
fact rows "$(printf '%s' "$open" | cut -f1,3,4 | tr '\t\n' ' _')"
fact notes "$(cat "$JL_DIR/notes" 2>/dev/null | tr '\n' '|')"
git for-each-ref --format='%(refname)' refs/queue | while read -r jl_ref; do git update-ref -d "$jl_ref"; done # the read's own refs, not the join's
# the two changes that move one block to different parts: joined cleanly, the block then named twice
mt=$(git merge-tree --write-tree mover other | head -n 1)
git show "$mt:plugin/tests/parts.txt" | sed 's/^[a-z]* //' | sort | uniq -d > "$JL_DIR/dupes-bad"
# landing alone: the push
pr2=$(h pr2)
said=$(join_push "$pr2" pr2) || said=failed
fact said "$said"
real0=$(h real); join_push "$(h real)" real >/dev/null 2>&1 || true
git fetch -q origin
fact pushed "$(git rev-list --parents -n 1 origin/pr2 | wc -w | tr -d ' ') $([ "$(git rev-parse origin/pr2^1)" = "$pr2" ] && echo yes || echo no) $([ "$(git rev-parse origin/pr2^2)" = "$(h main)" ] && echo yes || echo no)"
fact untouched "$([ "$(git rev-parse HEAD)" = "$before" ] && echo yes || echo no) $([ -z "$(git status --porcelain)" ] && echo yes || echo no)"
fact plain_after "$(yn merge_tree_plain --write-tree origin/main origin/pr2)"
fact realpush "$([ "$(h real)" = "$real0" ] && echo kept || echo moved)"
fact leftover "$(git worktree list | wc -l | tr -d ' ') $(git for-each-ref refs/queue | wc -l | tr -d ' ')"
F
( cd "$jl_dir" && sh setup.sh ) >/dev/null 2>&1
( cd "$jl_dir/w" && JL_DIR="$jl_dir" JL_ROOT="$root" sh "$jl_dir/facts.sh" ) > "$jl_dir/facts.out" 2>&1 || cat "$jl_dir/facts.out"
jl_f() { sed -n "s/^$1=//p" "$jl_dir/facts" | tr -d '\r'; }
eq "main takes the first change; the second then clashes with it on GitHub's plain join, in both lists" "1 plugin/tests/parts.txt scripts/ci/mocks.txt " "$(jl_f plainrc) $(jl_f plainfiles)"
eq "the queue's own join of that change with main is clean, and keeps both changes' lines once each" "yes 2 2" "$(jl_f joined) $(jl_f lists)"
eq "a joined list with every block once passes the check that each block is in exactly one part" "" "$(cat "$jl_dir/dupes-ok")"
eq "a change that merges plainly is no business of the join" "no" "$(jl_f plainjoin)"
eq "a real clash is still one, and a list clashing beside it does not hide it" "no no" "$(jl_f real)"
eq "a clash that is real says which files, the lists beside it included" "plugin/tests/parts.txt src/beds.ts " "$(jl_f realfiles)"
eq "the round reads the joined-list change as ready for a batch, and the real clash as conflicting" "31 MERGEABLE green_32 CONFLICTING green_" "$(jl_f rows)"
eq "only the real clash is told once, in the round that read it, naming its files" "32: plugin/tests/parts.txt src/beds.ts|" "$(jl_f notes)"
eq "GitHub's dirty reads as behind for a change that joins by the rules, and stays dirty for a real clash" "behind dirty dirty" "$(jl_f word_union) $(jl_f word_real) $(jl_f word_real2)"
eq "two changes that move one block to different parts join cleanly, and then the block is named twice, which the check fails" "read the sensors" "$(cat "$jl_dir/dupes-bad")"
eq "alone, the push says what it did and the branch moves onto a merge of the change and main" "yes 3 yes yes" "$(case "$(jl_f said)" in *"joined main into the branch"*) echo yes ;; *) echo "no: $(jl_f said)" ;; esac) $(jl_f pushed)"
eq "the checkout the queue ran in was never touched" "yes yes" "$(jl_f untouched)"
eq "the branch then merges plainly, so GitHub's own merge takes it once its checks are green" "yes" "$(jl_f plain_after)"
eq "a change with a real clash is never pushed to" "kept" "$(jl_f realpush)"
eq "the throwaway join leaves nothing behind: one worktree, no queue ref" "1 0" "$(jl_f leftover)"

# How it lands: serial.sh asks the join before it treats a clash as one; the two copies agree.
eq "the landing alone joins before it calls a clash, in both copies" "1 1" "$(grep -c 'joined_by_rules "\$head"' "$root/../scripts/ci/queue/serial.sh") $(grep -c 'joined_by_rules "\$head"' "$root/templates/scripts/ci/queue/serial.sh")"
eq "the project's and the plugin's copies of serial.sh, choose.sh and join.sh agree" "same same same" "$(cmp -s "$root/templates/scripts/ci/queue/join.sh" "$root/../scripts/ci/queue/join.sh" && echo same || echo differ) $(cmp -s "$root/templates/scripts/ci/queue/serial.sh" "$root/../scripts/ci/queue/serial.sh" && echo same || echo differ) $(cmp -s "$root/templates/scripts/ci/queue/choose.sh" "$root/../scripts/ci/queue/choose.sh" && echo same || echo differ)"
eq "both lists carry the union rule in .gitattributes" "2" "$(grep -c '^\(plugin/tests/parts.txt\|scripts/ci/mocks.txt\) merge=union$' "$root/../.gitattributes")"

# The runner is code, so it never takes the union rule; a new block edits no code. Proven on the suite's real shape.
eq "two changes that each add a block, a block file and its lines in the block list and the parts list, join without a person" "yes no" "$(jl_f blocknew)"
eq "the joined suite runs main's blocks and both new ones, each once, in order" "water,block 1,block 2," "$(jl_f suite)"
eq "a runner that keeps its own block lines still clashes in its runner, and is no business of the join" "no" "$(jl_f blockold)"

# The unstick pass's update step, run as written: one CI-starting step a pass. A change whose only clash is in a joined
# list is pushed to, and counts toward that one; a second waits for the next drain and is not pushed to at all.
jl_up=$(mktemp)
{ printf 'step() { for once in 1; do case update in\n'; sed -n '/^unstick_one()/,/^}/p' "$root/templates/scripts/ci/queue/choose.sh" | sed -n '/^      update)/,/^        continue ;;/p'; printf '    esac; done; }\n'; } > "$jl_up"
jl_step() ( us_started=$1; us_union=yes; us_pr=9; us_head=h; base=main; here=$root/templates/scripts/ci; calls=$(mktemp)
  . "$root/templates/scripts/ci/queue/choose.sh"
  say() { :; }; pr_field() { echo branch; }; sync_worktree() { :; }; join_push() { echo push >> "$calls"; echo pushed; }; gh_write() { echo update-branch >> "$calls"; }
  . "$jl_up"; step; echo "$(tr "\n" " " < "$calls" | sed "s/ $//") started=$us_started" )
eq "a joined-list change is pushed to when nothing started yet, and then counts as the pass's one; a second is not pushed to" "push started=yes started=yes" "$(jl_step no) $(jl_step yes | sed 's/^ *//')"
