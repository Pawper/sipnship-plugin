# Sourced by run.sh's "template refresh" block, after generated-landing.sh. The landing that moves the shipped
# manifest to plugin/shipped-manifest.json is itself landed by the queue main already has, whose makers still name
# the old file (packages/service/src/shipped-manifest.generated.ts): the queue runs main's copy of its scripts, never
# the change's. Built in a throwaway repository: main holds the old file and its maker refreshes it after the change
# branched; the change adds the new file and leaves the old one alone; main's own makers then land it in a batch,
# called as batch.sh calls them, under set -e. Then the next landing, with the change's makers, makes the new file,
# and a later change retires the old one, which stays retired.
fl_old=packages/service/src/shipped-manifest.generated.ts; fl_new=plugin/shipped-manifest.json
fl=$(mktemp -d); fl_q=$(mktemp -d)
git -C "$fl" init -q -b main; git -C "$fl" config user.email q@example.com; git -C "$fl" config user.name queue; git -C "$fl" config core.autocrlf false
mkdir -p "$fl/plugin/templates/a" "$fl/scripts/ci" "$fl/packages/service/src"
printf 'a/x.sh\n' > "$fl/plugin/templates/OWNED.txt"; printf 'beds\n' > "$fl/plugin/templates/a/x.sh"; printf 'a/x.sh 0001\n' > "$fl/plugin/templates/KNOWN.txt"
# main's generator writes the old file; the change's writes the new one. Each counts the known list's lines.
fl_gen() { printf '%s\n' 'import { readFileSync, writeFileSync } from "node:fs";' 'const n = readFileSync("plugin/templates/KNOWN.txt", "utf8").split("\n").filter(Boolean).length;' "$1" > "$fl/scripts/ci/gen-shipped-manifest.mjs"; }
fl_gen "writeFileSync(\"$fl_old\", \`export const lines = \${n};\\n\`);"; printf 'export const lines = 1;\n' > "$fl/$fl_old"
git -C "$fl" add -A; git -C "$fl" commit -q -m "main before the move"; fl_b0=$(git -C "$fl" rev-parse HEAD)
# main's makers: today's, naming the old file, without the guard that keeps a removed list removed.
sed -e "s#$fl_new#$fl_old#g" -e '/cat-file -e "HEAD:\$gk_p"/d' "$root/templates/scripts/ci/queue/rules-generated.sh" > "$fl_q/rules-generated.sh"
sed -e "s#$fl_new#$fl_old#g" "$root/templates/scripts/ci/queue/rules-checkout.sh" > "$fl_q/rules-checkout.sh"
fl_main() { . "$fl_q/rules-checkout.sh"; . "$fl_q/rules-generated.sh"; }
fl_new_q() { . "$root/templates/scripts/ci/queue/rules-checkout.sh"; . "$root/templates/scripts/ci/queue/rules-generated.sh"; }
# The change: the new generator and the new file; the old file untouched.
git -C "$fl" checkout -q -b move "$fl_b0"
fl_gen "writeFileSync(\"$fl_new\", \`{ \"lines\": \${n} }\\n\`);"; printf '{ "lines": 1 }\n' > "$fl/$fl_new"
git -C "$fl" add -A; git -C "$fl" commit -q -m "the move"
# Meanwhile on main: a template changes and main's maker refreshes the old file, in the landing's own commit.
git -C "$fl" checkout -q main; printf 'beds and paths\n' > "$fl/plugin/templates/a/x.sh"; printf 'a/x.sh 0001\na/x.sh 0002\n' > "$fl/plugin/templates/KNOWN.txt"
printf 'export const lines = 2;\n' > "$fl/$fl_old"; git -C "$fl" commit -q -am "a template, and the old file refreshed"
eq "the change still merges cleanly with a main whose maker refreshed the old file since it branched" "clean" "$(git -C "$fl" merge-tree --write-tree main move >/dev/null 2>&1 && echo clean || echo conflict)"
# The batch, with main's own makers: the member merge, its keep step, then the batch's end.
git -C "$fl" checkout -q -b batch main; fl_good=$(git -C "$fl" rev-parse HEAD)
fl_out=$( (set -e; fl_main; git -C "$fl" merge -q --no-ff --no-edit move; k=$(generated_keep "$fl" "$fl_good"); r=$(generated_refresh "$fl" main); echo "survived $k$r") 2>&1)
eq "main's own makers land it in a batch and end 0, under set -e" "survived" "$(printf '%s\n' "$fl_out" | tail -n 1 | cut -d' ' -f1)"
eq "after that landing main has the new file, and the old one as main's maker last made it" "1 lines = 2;" "$(git -C "$fl" show batch:"$fl_new" | grep -c '"lines"') $(git -C "$fl" show batch:"$fl_old" | grep -o 'lines = 2;')"
# Main's own makers never commit the new file (they compare only the old one), so it lands as the change made it,
# and the next landing makes it. Whatever they wrote into the batch's checkout is thrown away with it, as here.
eq "main holds the change's own copy of the new file after that landing" "1" "$(git -C "$fl" show batch:"$fl_new" | tr -dc '0-9')"
# Those makers leave exactly the new file uncommitted in the batch's checkout; any other file left there fails here.
eq "only the new file is left uncommitted by main's old makers" " M $fl_new" "$(git -C "$fl" status --porcelain)"
git -C "$fl" checkout -q -- "$fl_new"
# Had the change removed the old file, it would conflict with each refresh of it on main (removed against changed,
# which no retry settles) and, brought up to date, main's keep step would put it back: why the move leaves it alone.
eq "removed in the change, it would conflict with main's refresh of it" "conflict" "$(git -C "$fl" checkout -q -b rm-stale move && git -C "$fl" rm -q "$fl_old" && git -C "$fl" commit -q -m "remove" && { git -C "$fl" merge-tree --write-tree main rm-stale >/dev/null 2>&1 && echo clean || echo conflict; })"
# The batch step takes the removal there, by the queue's own helper; a removal beside any other conflict is left to it.
git -C "$fl" checkout -q -b rm-batch main; fl_out=$( (set -e; fl_new_q; landing_generated_paths() { printf '%s\n' plugin/templates/KNOWN.txt "$fl_new" "$fl_old"; }; git -C "$fl" merge -q --no-ff --no-edit rm-stale >/dev/null 2>&1 || generated_take_removal "$fl" rm-stale; echo survived) 2>&1)
eq "a batch takes the removal of a generated list, and leaves its folder clean, under set -e" "survived gone 2" "$(printf '%s\n' "$fl_out" | tail -n 1) $(git -C "$fl" cat-file -e rm-batch:"$fl_old" 2>/dev/null && echo present || echo gone)$(git -C "$fl" status --porcelain) $(git -C "$fl" rev-list --parents -n 1 rm-batch | wc -w | awk '{ print $1 - 1 }')"
git -C "$fl" checkout -q -b rm-other move; printf 'gravel\n' > "$fl/plugin/templates/a/x.sh"; git -C "$fl" rm -q "$fl_old"; git -C "$fl" commit -q -am "removed, and a template too"
git -C "$fl" checkout -q -b rm-batch2 main; fl_out=$( (fl_new_q; landing_generated_paths() { printf '%s\n' plugin/templates/KNOWN.txt "$fl_new" "$fl_old"; }; git -C "$fl" merge -q --no-ff --no-edit rm-other >/dev/null 2>&1; generated_take_removal "$fl" rm-other; echo "$?") 2>&1)
eq "any other conflict beside it is not settled" "1" "$(printf '%s\n' "$fl_out" | tail -n 1)"
git -C "$fl" merge --abort
git -C "$fl" checkout -q -b rm-early "$fl_good"; git -C "$fl" checkout -q -b rm-move move; git -C "$fl" merge -q --no-edit main; git -C "$fl" rm -q "$fl_old"; git -C "$fl" commit -q -m "remove too early"
git -C "$fl" checkout -q rm-early; fl_out=$( (set -e; fl_main; git -C "$fl" merge -q --no-ff --no-edit rm-move; generated_keep "$fl" "$fl_good" >/dev/null; echo survived) 2>&1)
eq "removed in the same change, main's keep step would put the old file back" "survived present" "$(printf '%s\n' "$fl_out" | tail -n 1) $(git -C "$fl" cat-file -e rm-early:"$fl_old" 2>/dev/null && echo present || echo gone)"
# The next landing runs the change's own makers: the new file is made, the old one is never touched again.
git -C "$fl" checkout -q batch; fl_b1=$(git -C "$fl" rev-parse HEAD); git -C "$fl" checkout -q -b next batch
printf 'beds, paths and a pond\n' > "$fl/plugin/templates/a/x.sh"; git -C "$fl" commit -q -am "another template"
git -C "$fl" checkout -q -b batch2 "$fl_b1"; fl_out=$( (set -e; fl_new_q; git -C "$fl" merge -q --no-ff --no-edit next; k=$(generated_keep "$fl" "$fl_b1"); r=$(generated_refresh "$fl" "$fl_b1"); echo "survived $k$r") 2>&1)
eq "the next landing makes the new file, under set -e, and leaves the old one as it was" "survived 2 lines = 2;" "$(printf '%s\n' "$fl_out" | tail -n 1 | cut -d' ' -f1) $(git -C "$fl" show batch2:"$fl_new" | tr -dc '0-9') $(git -C "$fl" show batch2:"$fl_old" | grep -o 'lines = 2;')"
# The retirement, once the change's makers are main's: removed in a change, it stays removed in a batch.
git -C "$fl" checkout -q -b retire batch2; git -C "$fl" rm -q "$fl_old"; git -C "$fl" commit -q -m "retire the old file"
fl_b2=$(git -C "$fl" rev-parse batch2); git -C "$fl" checkout -q -b batch3 batch2
fl_out=$( (set -e; fl_new_q; landing_generated_paths() { printf '%s\n' plugin/templates/KNOWN.txt "$fl_new" "$fl_old"; }; git -C "$fl" merge -q --no-ff --no-edit retire; generated_keep "$fl" "$fl_b2" >/dev/null; echo survived) 2>&1)
eq "a list a change removes stays removed in its batch, even one the queue still names" "survived gone present" "$(printf '%s\n' "$fl_out" | tail -n 1) $(git -C "$fl" cat-file -e batch3:"$fl_old" 2>/dev/null && echo present || echo gone) $(git -C "$fl" cat-file -e batch3:"$fl_new" 2>/dev/null && echo present || echo gone)"
eq "the current makers leave a batch's folder clean" "" "$(git -C "$fl" status --porcelain)"
mv "$fl" "$fl.done" 2>/dev/null || true; mv "$fl_q" "$fl_q.done" 2>/dev/null || true
