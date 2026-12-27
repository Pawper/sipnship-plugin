# The design check in Node (#5481): every case, run through the shell it replaced and through the Node program on the
# same throwaway project, gives the same words and the same exit.
section 'the design check in node says what the shell says'
if command -v node >/dev/null 2>&1; then
  dn=$(mktemp -d)
  (
    cd "$dn" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p design/copy scripts/ci scripts/design src/parts android web/screen phone
    cp "$root/templates/scripts/design/design-lib.sh" scripts/design/
    cp "$root/templates/scripts/ci/"design-check* scripts/ci/
    cp "$root/templates/scripts/ci/design-allow.txt" scripts/ci/
    printf 'bed-art.ts\n' >> scripts/ci/design-allow.txt
    # stand-ins for the generators: they pass, so only this check's own steps speak
    printf 'process.exit(0)\n' > scripts/design/generate.mjs
    printf 'process.exit(0)\n' > scripts/design/copy-extract.mjs
    cat > design/tokens.json <<'EOF'
{"outputs": {"css": "src/tokens.css"},
 "type": {"families": [{"name": "Fern Sans"}, {"name": "Moss"}], "roles": [{"key": "heading"}, {"key": "rowClaim"}, {"key": "sentence"}]}}
EOF
    printf '# comment\nsrc/**/*.tsx\nsrc/**/*.ts\nsrc/**/*.css\n' > scripts/ci/design-ui.txt
    printf '# the page title\n<title>\n' > scripts/ci/tooltip-allow.txt
    printf 'user-facing calls:\n  Text\n  toast\nallowed literals:\n  [a-z0-9_.-]+\n  https?://[^[:space:]]+\n' > scripts/ci/copy-allow.txt
    printf 'screen phone/Screen.kt web/screen/\nbeds src/beds.tsx android/Beds.kt\n' > scripts/ci/parity.txt
    printf ':root { --color-soil: #000; }\n' > src/tokens.css
    printf 'Text(style = DesignType.Heading)\n' > phone/Screen.kt
    printf '<h1 className="type-heading" />\n' > web/screen/page.tsx
    printf '<h2 />\n' > src/beds.tsx
    printf 'Box()\n' > android/Beds.kt
    printf 'export const a = 1;\n' > src/a.ts
    git add -A && git commit -qm base && git tag start
  ) > /dev/null 2>&1
  # one case: the node program's answer on a line, then the shell's
  dn_both() {
    for dn_impl in "node scripts/ci/design-check.mjs" "sh scripts/ci/design-check-shell.sh"; do
      dn_out=$($dn_impl start $2 2>&1); dn_rc=$?
      printf '%s %s rc %s\n' "$1" "$(printf '%s\n' "$dn_out" | tr -d '\r' | tr '\n' '|')" "$dn_rc"
    done
  }
  (
    cd "$dn" || exit 1
    export SPEC_TEXT= PR_TEXT=
    git checkout -qb clean && printf 'export const b = "beds";\n' > src/b.ts && git add -A && git commit -qm clean
    dn_both clean HEAD
    git checkout -qb bad start
    cat > src/a.ts <<'EOF'
export const a = 1;
const soil = '#8a5a2b'; const sun = 0xFFffcc00; const gap = '12px 1px 0.5px 4.5dp';
// a comment may say #fff and 14px
const face = "Fern Sans"; const art = '#123'; // bed-art.ts
const wide = `${pct}%`; const h = 40.dp;
EOF
    cat > src/parts/deep.tsx <<'EOF'
<p title="Water the beds">Dry bed</p>
<input placeholder={'Name the bed'} aria-label="bed_name" />
toast('Watered'); Text("https://example.test/beds"); el.title = 'Soil'; el.setAttribute('title', x)
<title>Rooftop garden</title>
<span label={`bed ${n}`}>{count}</span>
EOF
    cat > src/beds.css <<'EOF'
.bed { padding: calc(var(--space-2) * 3) calc(var(--space-1) * -1); }
.row { width: calc(100% - var(--space-2) * 2); color: var(--colour-soil); margin: var(--color-soil); }
.own { --bed-gap: 2px; gap: var(--bed-gap); height: calc(2 * var(--radius-md)); } /* calc(var(--icon-s) * 4) */
EOF
    git add -A && git commit -qm bad
    dn_both literals HEAD
    SPEC_TEXT=$(printf 'Beds\nDesign: still being tried') dn_both allowed HEAD
    git checkout -qb screens start
    printf 'Text(style = DesignType.Heading)\nText(style = DesignType.RowClaim)\nimport a.type-sentence\n' > phone/Screen.kt
    printf '<h1 className="type-heading" /><p className="type-row-claim" /><p style={ROLES["sentence"]} />\n' > web/screen/page.tsx
    printf '<h2 className="type-sentence" />\n' > src/beds.tsx
    printf 'x\n' > web/screen/notes.tsx
    printf 'Box(AtText.rowClaim)\n' > android/Beds.kt
    printf 'fun x() = semantics.heading\n' > phone/Other.kt
    git add -A && git commit -qm screens
    dn_both pairs HEAD
    PR_TEXT=$(printf 'Beds\nParity: #9') dn_both pairs-allowed HEAD
    dn_both working-tree ''
  ) > "$dn.out" 2>&1
  dn_n=0; dn_same=0
  while IFS= read -r dn_a && IFS= read -r dn_b; do
    dn_n=$((dn_n + 1))
    [ "$dn_a" = "$dn_b" ] && dn_same=$((dn_same + 1))
    [ "$dn_a" = "$dn_b" ] || printf 'differs:\n  node:  %s\n  shell: %s\n' "$dn_a" "$dn_b"
  done < "$dn.out"
  eq "each of the design check's cases gives the same words and exit as the shell" "$dn_n" "$dn_same"
  eq "and there were cases to compare" "6" "$dn_n"
  eq "a clean change passes in node too" "yes" "$(grep -q '^clean .*Design check passed.* rc 0$' "$dn.out" && echo yes || echo no)"
  eq "and every kind of finding is named" "yes" "$(for w in 'literal colour' 'does not define' 'sizes-by-name' 'own tooltip' 'copy module'; do grep -q "^literals .*$w.* rc 1\$" "$dn.out" || { echo "no: $w"; exit; }; done; echo yes)"
  eq "and a screen pair's new gap and unpaired file are named" "yes" "$(for w in 'different type roles' 'in no pair'; do grep -q "^pairs .*$w.* rc 1\$" "$dn.out" || { echo "no: $w"; exit; }; done; echo yes)"
  rm -rf "$dn" "$dn.out"
  # A branch that merged in a commit that is not main itself but holds main's newer work (#6387): here a change
  # brought up ahead of another. What main added is not the branch's, what the branch added still is.
  dm=$(mktemp -d)
  (
    cd "$dm" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p design scripts/ci scripts/design src
    cp "$root/templates/scripts/design/design-lib.sh" scripts/design/
    cp "$root/templates/scripts/ci/"design-check* "$root/templates/scripts/ci/system-check.mjs" "$root/templates/scripts/ci/system-changes-read.mjs" scripts/ci/
    printf 'process.exit(0)\n' > scripts/design/generate.mjs
    printf '{}\n' > design/tokens.json; printf 'export const a = 1;\n' > src/a.ts
    git add -A && git commit -qm base
    git checkout -qb branch && printf 'notes\n' > notes.md && git add -A && git commit -qm branch
    git checkout -q main && printf "const soil = '#8a5a2b';\n" > src/soil.ts && printf 'BEDS_KEY=x\n' > .env.example && git add -A && git commit -qm main
    git checkout -qb landing && printf 'o\n' > other.md && git add -A && git commit -qm landing
    dm_all() {
      for dm_p in "node scripts/ci/design-check.mjs" "sh scripts/ci/design-check-shell.sh" "node scripts/ci/system-check.mjs"; do
        $dm_p "$(git merge-base main HEAD)" HEAD > /dev/null 2> "$dm.err"; printf '%s ' $?
      done
    }
    export SPEC_TEXT= PR_TEXT=
    git checkout -qb ahead branch && git merge -q --no-edit landing && dm_all && echo
    git checkout -qb own branch && printf "const sky = '#112233';\n" > src/sky.ts && printf 'WELL_KEY=x\n' > .env.sample && git add -A && git commit -qm own && git merge -q --no-edit landing
    dm_all; echo
    node scripts/ci/design-check.mjs "$(git merge-base main HEAD)" HEAD 2>&1 | grep -c 'soil\|sky'
  ) > "$dm.out" 2> /dev/null
  eq "what main added does not read as the branch's after a merge of a commit ahead of it (#6387)" "0 0 0 " "$(sed -n 1p "$dm.out")"
  eq "and what the branch itself added is still refused" "1 1 1  1" "$(sed -n 2p "$dm.out") $(sed -n 3p "$dm.out")"
  rm -rf "$dm" "$dm.out" "$dm.err"
else
  printf 'skip  node is not installed, so the node design check did not run\n'
fi
eq "design-check.sh runs the node program, and the shell where node is not" "1 1" "$(grep -c 'exec node "$here/design-check.mjs"' "$root/templates/scripts/ci/design-check.sh") $(grep -c 'exec sh "$here/design-check-shell.sh"' "$root/templates/scripts/ci/design-check.sh")"
