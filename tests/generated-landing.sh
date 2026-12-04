# Sourced by run.sh's "template refresh" block, after the known_heal tests, which leave the checkout $kr (its
# templates a/x.sh, its branch kh-main as main) and its remote $kh_o. A change no longer commits the two lists
# made from the templates; the queue makes them when it lands (#3608, queue/rules-generated.sh). Every helper is
# run under set -e, the way the queue runs it: one that ended non-zero on an ordinary empty answer once stopped
# every batch.
gl_none=$(mktemp -d)
eq "each helper ends 0 on an empty answer, under set -e" "survived" "$( (set -e; a=$(generated_since "$gl_none" HEAD); b=$(generated_refresh "$gl_none" HEAD); c=$(generated_keep "$kr" HEAD); d=$(cd "$gl_none" && known_heal HEAD HEAD x); echo "survived$a$b$c$d") 2>/dev/null)"
eq "the newest landing on main that made the list is where the next making starts" "$(git -C "$kr" rev-parse kh-main~1)" "$(set -e; generated_since "$kr" kh-main)"
# A batch: one member's own copy of the list gives way to the batch's, then the batch makes it once at its end.
git -C "$kr" checkout -q -b gl-batch kh-main; gl_good=$(git -C "$kr" rev-parse HEAD)
git -C "$kr" checkout -q -b gl-m kh-main; printf 'water at dusk\n' > "$kr/plugin/templates/a/x.sh"; printf 'a/x.sh 0000\n' >> "$kr/plugin/templates/KNOWN.txt"; git -C "$kr" commit -q -am dusk
git -C "$kr" checkout -q gl-batch; git -C "$kr" merge -q --no-ff --no-edit gl-m
gl_out=$(set -e; generated_keep "$kr" "$gl_good")
eq "a member's own copy of the list gives way to the batch's, in its merge commit" "1 same 2" "$(printf '%s\n' "$gl_out" | grep -c 'gave way') $(git -C "$kr" diff --quiet "$gl_good" HEAD -- plugin/templates/KNOWN.txt && echo same) $(git -C "$kr" rev-list --parents -n 1 HEAD | wc -w | awk '{ print $1 - 1 }')"
gl_out=$(set -e; generated_refresh "$kr" kh-main)
eq "the batch's end makes the list once, holding the member's version" "1 1" "$(printf '%s\n' "$gl_out" | grep -c 'refreshed the known template hashes') $(grep -c "^a/x.sh $(norm_hash 'water at dusk')\$" "$kr/plugin/templates/KNOWN.txt")"
# Alone: a new owned template that no change listed is added on the branch before it lands.
git -C "$kr" checkout -q -b gl-new kh-main; printf 'compost on sundays\n' > "$kr/plugin/templates/a/y.sh"; printf 'a/x.sh\na/y.sh\n' > "$kr/plugin/templates/OWNED.txt"
git -C "$kr" add -A; git -C "$kr" commit -q -m compost; git -C "$kr" push -q origin gl-new
gl_out=$(cd "$kr" && set -e && known_heal gl-new kh-main gl-new)
eq "a new template is added to the list on the branch before it lands alone" "1 1" "$(printf '%s\n' "$gl_out" | grep -c 'lacked the version main would hold of a/y.sh') $(git -C "$kh_o" show gl-new:plugin/templates/KNOWN.txt | grep -c "^a/y.sh $(norm_hash 'compost on sundays')\$")"
eq "a commit the queue cannot make ends 0, not merged, under set -e" "1 survived" "$(cd "$kr" && (set -e; o=$(GIT_AUTHOR_NAME= GIT_COMMITTER_NAME= GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 known_heal gl-new kh-main gl-new); printf '%s\n' "$o" | grep -c 'could not add'; echo survived) 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
mkdir -p "$gl_none/scripts/ci"; printf 'packages/core/*\nrebuild: ./gradlew :core:jsPackage' > "$gl_none/scripts/ci/generated-paths.txt"
eq "a project's list with no final newline keeps its last line whole" "./gradlew :core:jsPackage" "$(cd "$gl_none" && set -e && eval "$(grep '^gen_cfg=' "$root/templates/scripts/ci/merge-queue.sh")" && rebuild_command "$gen_cfg")"
if command -v node >/dev/null 2>&1; then
  # A list that is whole with a manifest that is not: the manifest alone is made again on the branch.
  git -C "$kr" checkout -q -b gl-mf kh-main; mkdir -p "$kr/scripts/ci"
  printf '%s\n' 'import { readFileSync, writeFileSync } from "node:fs";' 'const n = readFileSync("plugin/templates/KNOWN.txt", "utf8").split("\n").filter(Boolean).length;' 'writeFileSync("plugin/shipped-manifest.json", `{ "lines": ${n} }\n`);' > "$kr/scripts/ci/gen-shipped-manifest.mjs"
  printf '{ "lines": 0 }\n' > "$kr/plugin/shipped-manifest.json"
  git -C "$kr" add -A; git -C "$kr" commit -q -m "a manifest"; git -C "$kr" push -q origin gl-mf
  gl_out=$(cd "$kr" && set -e && known_heal gl-mf kh-main gl-mf)
  eq "a stale manifest alone is made again on the branch" "1 0" "$(printf '%s\n' "$gl_out" | grep -c 'shipped manifest was not yet made') $(git -C "$kh_o" show gl-mf:plugin/shipped-manifest.json | grep -c '"lines": 0 ')"
fi
# Never an overlap, never main moving, never a clash in a batch.
eq "the queue's overlap list never names the two lists" "0 1" "$( (here="$root/templates/scripts/ci"; . "$here/queue/overlaps.sh"; queue_open_files() { printf '12\tplugin/templates/KNOWN.txt\n14\tplugin/templates/KNOWN.txt\n12\tbeds.ts\n14\tbeds.ts\n'; }; o=$(queue_overlap_lines 12); printf '%s\n' "$o" | grep -c KNOWN; printf '%s\n' "$o" | grep -c beds.ts) | tr '\n' ' ' | sed 's/ $//')"
eq "main moving only in the shipped manifest is not main moving" "" "$(. "$root/templates/scripts/ci/queue/choose.sh"; diff_names_quiet_filter 'plugin/shipped-manifest.json')"
eq "two changes that clash only in the two lists do not clash in a batch" "yes" "$(generated_only "$(landing_generated_paths)" "$(landing_generated_paths)")"
eq "the manifest the queue makes is the one a release publishes with the plugin, outside the app" "plugin/shipped-manifest.json" "$(set -e; landing_generated_paths | grep -x 'plugin/shipped-manifest.json'; landing_generated_paths | grep '^packages/' || true)"
mv "$gl_none" "$gl_none.done" 2>/dev/null || true
