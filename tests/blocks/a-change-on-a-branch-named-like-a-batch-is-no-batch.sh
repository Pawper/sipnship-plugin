section 'a change on a branch named like a batch is no batch, and a real batch on any branch is'
# #4514, after #4327: the queue's serial landing, the nightly skipped-parts audit and the package
# type-check tell a batch by the mark in its body, never by its branch name. Maya's rooftop-garden
# change on a branch called batch-seedlings is an ordinary change; a batch is one on any branch.
bm_mark='<!-- merge-queue:batch -->'
bm_old='One integration run for the pull requests below'
eq "a look-alike branch is no batch; the mark, the rush mark and the old sentence are, on any branch" "no yes yes yes" "$(full_run_decide batch-seedlings '' 'web' '' 'Water the beds') $(full_run_decide batch-2026-12-10-150000 '' 'web' '' "$bm_mark") $(full_run_decide rush-5-on-main '' 'web' '' '<!-- merge-queue:rush -->') $(full_run_decide batch-2026-12-10-150000 '' 'web' '' "$bm_old")"

# The audit, with a fake gh that lists one merged change on batch-seedlings whose body is BM_BODY: a test
# part the batch needed and did not run is told, a look-alike's is not.
bm_dir=$(mktemp -d); mkdir -p "$bm_dir/bin"
cat > "$bm_dir/bin/gh" <<'G'
#!/bin/sh
case "$*" in
  "pr list"*) printf '7\tabc123\t%s\t_%s\t\n' "$BM_REF" "$(printf '%s' "$BM_BODY" | base64 | tr -d '\n')" ;;
  "pr diff"*) echo src/beds.ts ;;
  *) : ;;
esac
G
chmod +x "$bm_dir/bin/gh"
mkdir -p "$bm_dir/ci"; cp "$root"/templates/scripts/ci/*.sh "$bm_dir/ci/"
printf '%s\n' 'web src/*' '!parts web web=true' > "$bm_dir/ci/classes.txt"
bm_audit() { BM_BODY="$1" BM_REF="${2:-batch-seedlings}" PATH="$bm_dir/bin:$PATH" sh "$bm_dir/ci/skipped-parts-audit.sh" 2000-01-01 2>/dev/null | grep -c '^#7:' || true; }
eq "the audit reads a batch by its mark: a look-alike branch or text is not audited, a real batch is" "0 1 0" "$(bm_audit 'Water the beds') $(bm_audit "$bm_mark" batch-2026-12-10-150000) $(bm_audit "$bm_mark" seedlings)"

# The landing and the type-check give the decision the pull request's text as its fifth word.
bm_bad=""
for bm_f in scripts/ci/queue/serial.sh scripts/ci/skipped-parts-audit.sh scripts/ci/pkg-typecheck.sh plugin/templates/scripts/ci/queue/serial.sh plugin/templates/scripts/ci/skipped-parts-audit.sh; do
  grep -v '^[[:space:]]*#' "$root/../$bm_f" | grep 'full_run_decide ' | grep -q '"\$rules" "\(\$sp_body\|\${PR_TEXT:-}\|\$(gh api \)' || bm_bad="$bm_bad $bm_f"
done
eq "every other caller names the pull request's text as the decision's fifth word" "" "$bm_bad"
