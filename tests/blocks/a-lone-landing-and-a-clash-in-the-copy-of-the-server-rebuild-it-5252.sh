section 'a lone landing and a clash in the copy of the server are settled by rebuilding it (queue, #5252)'
# The built copy of the server is made from the source a change edits. A batch made it from its own tree; a change
# landing alone still carried its own copy, and two members whose copies clashed lost one of them. Both run here
# through the real merge-queue.sh in a git sandbox, with a stand-in generator that joins two source files into one line.
. "$root/tests/prove-once-sandbox.sh"
sc_q="$root/templates/scripts/ci/queue"
eq "the server's source can leave the copy stale" "yes" "$( . "$sc_q/server-copy.sh"; server_copy_needed "$(printf 'docs/a.md\npackages/core/src/beds.ts')" )"
eq "a change to the web app cannot" "no" "$( . "$sc_q/server-copy.sh"; server_copy_needed "$(printf 'packages/web/src/beds.ts\ndocs/a.md')" )"
sc_base=$(pwd)/.scratch/server-copy.$$
mkdir -p "$sc_base"
sc_copy=plugin/console/mcp-server.generated.js
# sc_seed DIR: pos_setup's sandbox with the generator, two sources and the built copy on main.
sc_seed() {
  pos_setup "$1" >/dev/null 2>&1
  ( cd "$1/seed" && mkdir -p scripts/mcp packages/core plugin/console \
    && printf '%s\n' "import { readFileSync, writeFileSync } from 'node:fs';" "const r = (p) => readFileSync(p, 'utf8').trim();" "writeFileSync('plugin/console/mcp-server.generated.js', r('packages/core/a.ts') + r('packages/core/b.ts') + '\\n');" > scripts/mcp/generate.mjs \
    && echo A > packages/core/a.ts && echo B > packages/core/b.ts && echo AB > "$sc_copy" && echo "$sc_copy" >> scripts/ci/generated-paths.txt \
    && git add -A && git -c user.name=Maya -c user.email=maya@example.com commit -q -m "The server and its copy" && git push -q "$1/origin.git" HEAD:refs/heads/main )
  git -C "$1/work" config core.autocrlf false; git -C "$1/work" fetch -q origin main; git -C "$1/work" reset -q --hard FETCH_HEAD
}
# sc_change DIR N SOURCE TEXT [COPY]: pull request N writes TEXT to a source file, and COPY to the built copy when given.
sc_change() {
  ( cd "$1/seed" && git checkout -q main && git checkout -q -b "maya/pr-$2" && echo "$4" > "packages/core/$3.ts" && { [ -z "${5:-}" ] || echo "$5" > "$sc_copy"; } \
    && git -c user.name=Maya -c user.email=maya@example.com commit -q -am "Change $2" && git push -q "$1/origin.git" "HEAD:refs/heads/maya/pr-$2" "HEAD:refs/pull/$2/head" )
  sc_s=$(git -C "$1/seed" rev-parse HEAD)
  printf 'maya/pr-%s\t%s\tChange %s\tfalse\tclean\tmain\topen\t\n' "$2" "$sc_s" "$2" > "$1/gh/pr-$2"
  printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\ntests (web)\tsuccess\nscreens\tsuccess\nCI passed\tsuccess\n' > "$1/gh/checks-$sc_s"
  echo "$sc_s"
}
sc_at() { git --git-dir="$1/origin.git" show "$2:$sc_copy" 2>/dev/null; }

# Two members whose copies clash: both ride, and the copy is built from the batch's tree.
sc_d=$sc_base/pair; sc_seed "$sc_d"
sc_change "$sc_d" 12 a A2 A2B >/dev/null; sc_change "$sc_d" 14 b B2 AB2 >/dev/null
printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$sc_d/gh/checks-batch"; : > "$sc_d/gh/calls"
sc_out=$(QUEUE_IN_DRAIN=1 pos_queue "$sc_d" --batch 12 14)
eq "a clash only in the copy drops no member" "12=yes 14=yes" "12=$(pos_landed "$sc_d" 12) 14=$(pos_landed "$sc_d" 14)"
eq "and main holds the copy built from the merged sources" "A2B2" "$(sc_at "$sc_d" main)"

# A change landing alone, main having moved in the server's source since it branched.
sc_d=$sc_base/lone; sc_seed "$sc_d"
sed -i '/!prove-once/d' "$sc_d/seed/scripts/ci/classes.txt"
( cd "$sc_d/seed" && git -c user.name=Maya -c user.email=maya@example.com commit -q -am "Checks on each change" && git push -q "$sc_d/origin.git" HEAD:refs/heads/main )
git -C "$sc_d/work" fetch -q origin main; git -C "$sc_d/work" reset -q --hard FETCH_HEAD
sc_head=$(sc_change "$sc_d" 12 a A2 A2B)
( cd "$sc_d/seed" && git checkout -q main && echo B2 > packages/core/b.ts && git -c user.name=Maya -c user.email=maya@example.com commit -q -am "More beds" && git push -q "$sc_d/origin.git" HEAD:refs/heads/main )
: > "$sc_d/gh/calls"
sc_out=$(QUEUE_IN_DRAIN=1 pos_queue "$sc_d" --serial 12)
eq "it is not merged with the copy it carries" "0" "$(grep -c -- '-X PUT repos/{owner}/{repo}/pulls/12/merge' "$sc_d/gh/calls")"
eq "the copy for what main would hold is built on its branch" "A2B2" "$(sc_at "$sc_d" refs/heads/maya/pr-12)"
eq "and it says why it waits" "1" "$(printf '%s\n' "$sc_out" | grep -c "^#12 waiting: the plugin's copy of the server was rebuilt")"
eq "a branch whose copy is already right is left alone and lands" "1 1" "$( sc_now=$(git --git-dir="$sc_d/origin.git" rev-parse refs/heads/maya/pr-12)
  printf 'maya/pr-12\t%s\tChange 12\tfalse\tclean\tmain\topen\t\n' "$sc_now" > "$sc_d/gh/pr-12"; cp "$sc_d/gh/checks-$sc_head" "$sc_d/gh/checks-$sc_now"; rm -f "$sc_d/work/.scratch/queue/pr-12.tsv"
  QUEUE_IN_DRAIN=1 pos_queue "$sc_d" --serial 12 >/dev/null
  echo "$(grep -c -- '-X PUT repos/{owner}/{repo}/pulls/12/merge' "$sc_d/gh/calls") $([ "$(git --git-dir="$sc_d/origin.git" rev-parse refs/heads/maya/pr-12)" = "$sc_now" ] && echo 1 || echo 0)" )"
rm -rf "$sc_base"
