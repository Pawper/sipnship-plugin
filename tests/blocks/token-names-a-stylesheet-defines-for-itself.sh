section 'token names a stylesheet defines for itself'
if command -v node >/dev/null 2>&1; then
  tn=$(mktemp -d)
  (
    cd "$tn" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p design scripts/ci scripts/design src/styles src/node_modules/x
    cp "$root/templates/scripts/ci/design-check.sh" "$root/templates/scripts/ci/design-allow.txt" scripts/ci/
    cp "$root/templates/scripts/design/design-lib.sh" scripts/design/
    printf '{"outputs": {"css": "src/design.generated.css"}}\n' > design/tokens.json
    printf 'src/**/*.css\n' > scripts/ci/design-ui.txt
    printf ':root { --color-ink: #111; --space-gutter: 20px; --parts-bed-gap: 10px; }\n' > src/design.generated.css
    printf '.a { color: var(--color-ink); }\n' > src/styles/a.css
    printf '.b { --handle-line: var(--color-ink); }\n' > src/top.css
    printf ':root { --hidden-name: 1; }\n' > src/node_modules/x/dep.css
    git add -A && git commit -qm base && git tag start
    git checkout -q -b local && printf '.a { border-color: var(--handle-line); }\n' >> src/styles/a.css && git commit -qam local
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
    git checkout -q -b undefined start && printf '.a { border-color: var(--nowhere); }\n' >> src/styles/a.css && git commit -qam undefined
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
    git checkout -q -b hidden start && printf '.a { border-color: var(--hidden-name); }\n' >> src/styles/a.css && git commit -qam hidden
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
    git checkout -q -b multiple start && printf '.a { gap: calc(var(--space-gutter) / 2); }\n' >> src/styles/a.css && git commit -qam multiple
    sh scripts/ci/design-check.sh start HEAD 2>&1 | grep -c 'Rule sizes-by-name'
    SPEC_TEXT="$(printf 'T\nDesign: the bed spacing is still being tried')" sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
    git checkout -q -b named start && printf '.a { gap: var(--parts-bed-gap); }\n' >> src/styles/a.css && git commit -qam named
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
  ) > "$tn.out" 2>&1
  eq "a custom property a stylesheet defines in its top folder is defined" "0" "$(sed -n 1p "$tn.out")"
  eq "a name nothing defines still fails" "1" "$(sed -n 2p "$tn.out")"
  eq "a name only a dependency defines still fails" "1" "$(sed -n 3p "$tn.out")"
  eq "the check fails a new multiple of a general token, naming the rule sizes-by-name" "1" "$(sed -n 4p "$tn.out")"
  eq "a Design: line lets it through" "0" "$(sed -n 5p "$tn.out")"
  eq "the part's own token by name passes" "0" "$(sed -n 6p "$tn.out")"
  # The browser's own tooltip, only where the project keeps scripts/ci/tooltip-allow.txt.
  tt=$(mktemp -d)
  (
    cd "$tt" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p design scripts/ci scripts/design src/parts android
    cp "$root/templates/scripts/ci/design-check.sh" "$root/templates/scripts/ci/design-allow.txt" scripts/ci/
    cp "$root/templates/scripts/design/design-lib.sh" scripts/design/
    printf '{}\n' > design/tokens.json
    printf 'src/**/*.ts\nandroid/**/*.kt\n' > scripts/ci/design-ui.txt
    printf 'export const a = 1;\n' > src/top.ts && printf 'export const b = 1;\n' > src/parts/deep.ts && printf 'val c = 1\n' > android/A.kt
    git add -A && git commit -qm base && git tag start
    git checkout -q -b without && printf 'export const t = `<b title="Bed 3">3</b>`;\n' >> src/top.ts && git commit -qam without
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
    git checkout -q -b attr start && printf '# A page title stays.\n<title>\n' > scripts/ci/tooltip-allow.txt && git add -A && git commit -qm allow && git tag allowed
    printf 'export const t = `<b title="Bed 3">3</b>`;\n' >> src/top.ts && git commit -qam attr
    sh scripts/ci/design-check.sh allowed HEAD 2>&1 | grep -c 'src/top.ts:2: '
    git checkout -q -b deep allowed && printf 'export const t = `<b title=${x}>3</b>`;\nexport const u = (e: HTMLElement) => { e.title = "Bed 3"; };\n' >> src/parts/deep.ts && git commit -qam deep
    sh scripts/ci/design-check.sh allowed HEAD 2>&1 | grep -c 'src/parts/deep.ts:[23]: '
    git checkout -q -b fine allowed && printf 'export const p = `<title>Garden</title><b data-title="Bed 3">3</b>`;\n// never a title="x"\nexport const q = (r: { title: string }) => r.title === "x";\n' >> src/top.ts && printf 'toolbar.title = "Beds"\n' >> android/A.kt && git commit -qam fine
    sh scripts/ci/design-check.sh allowed HEAD >/dev/null 2>&1; echo $?
    # a file sitting directly in the source folder is read for literals too (a plain pathspec skipped it)
    git checkout -q -b literal start && printf 'export const bg = "#ff0000";\n' >> src/top.ts && git commit -qam literal
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
    git checkout -q -b literal-deep start && printf 'export const bg = "#ff0000";\n' >> src/parts/deep.ts && git commit -qam literal-deep
    sh scripts/ci/design-check.sh start HEAD >/dev/null 2>&1; echo $?
  ) > "$tt.out" 2>&1
  eq "without the allow file a title passes, the step is the project's choice" "0" "$(sed -n 1p "$tt.out")"
  eq "a title attribute added to a UI file fails, named by file and line" "1" "$(sed -n 2p "$tt.out")"
  eq "a file deeper in the folder and .title set from script fail too" "2" "$(sed -n 3p "$tt.out")"
  eq "a page title, a data attribute, a comment, a comparison and a native file pass" "0" "$(sed -n 4p "$tt.out")"
  eq "a raw colour in a file directly under the web source folder fails" "1" "$(sed -n 5p "$tt.out")"
  eq "and one in a deeper folder still does" "1" "$(sed -n 6p "$tt.out")"
else
  printf 'skip  node is not installed, so the design check did not run\n'
fi


