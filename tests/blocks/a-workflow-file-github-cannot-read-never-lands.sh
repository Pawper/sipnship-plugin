section 'a workflow file GitHub cannot read never lands'
# The sample project is Maya's rooftop-garden app: the workflow waters the beds. One file at a time, read the way GitHub reads it.
wf_chk="$root/templates/scripts/ci/workflows-check.mjs"
wf_dir=$(mktemp -d)
# wf NAME: the check on the file NAME in the folder (text on stdin); prints "exit-code NAME:LINE" for the first refusal.
wf() { cat > "$wf_dir/$1"; ( cd "$wf_dir" && out=$(node "$wf_chk" "$1" 2>&1 >/dev/null); rc=$?; printf "%s %s\n" "$rc" "$(printf "%s\n" "$out" | head -n 1 | cut -d: -f1,2)" ); }

eq "the line that stopped the drive on 3 December, a plain value with a colon and a space, is refused and its line named" "1 colon.yml:7" "$(wf colon.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Water the beds: now
        run: echo beds
EOF
)"
eq "a colon and a space on a line that continues the value is refused too" "1 more.yml:6" "$(wf more.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    env: tomatoes
      basil: yes
    steps:
      - run: echo beds
EOF
)"
eq "a value cut short by a space and # that leaves a quote open is refused" "1 cut.yml:7" "$(wf cut.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - name: Water
        run: echo "beds #1"
EOF
)"
eq 'a ${{ }} cut short by a comment is refused' "1 cutx.yml:7" "$(wf cutx.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - name: Water
        if: ${{ github.ref == 'main' # only main }}
        run: echo beds
EOF
)"
eq "the same text as a block of text, and a value in quotes, pass" "0 " "$(wf block.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - name: "Water the beds: now"
        run: |
          echo "beds #1: wet"
          echo 'done: yes'
EOF
)"
eq "a tab in the indent is refused" "1 tab.yml:4" "$(printf 'on: push\njobs:\n  water:\n\truns-on: ubuntu-latest\n' | wf tab.yml)"
eq "a quoted value that is never closed is refused" "1 open.yml:2" "$(wf open.yml <<'EOF'
on: push
name: "Water the beds
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - run: echo beds
EOF
)"
eq "a list in brackets that is never closed is refused" "1 flow.yml:4" "$(wf flow.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: [self-hosted, windows
    steps:
      - run: echo beds
EOF
)"
eq "an alias with no anchor is refused" "1 alias.yml:5" "$(wf alias.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    env: *beds
    steps:
      - run: echo beds
EOF
)"
eq "the same key twice in one block is refused" "1 twice.yml:5" "$(wf twice.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    runs-on: windows-latest
    steps:
      - run: echo beds
EOF
)"
eq "a line indented less than the block above it, matching nothing, is refused" "1 less.yml:6" "$(wf less.yml <<'EOF'
on: push
jobs:
    water:
        runs-on: ubuntu-latest
        steps:
      - run: echo beds
EOF
)"
eq "a file with no on is refused" "1 noon.yml:1" "$(wf noon.yml <<'EOF'
name: Water
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - run: echo beds
EOF
)"
eq "a file with no jobs is refused" "1 nojobs.yml:1" "$(wf nojobs.yml <<'EOF'
on: push
name: Water
EOF
)"
eq "a job with neither runs-on nor uses is refused, at the job" "1 norun.yml:3" "$(wf norun.yml <<'EOF'
on: push
jobs:
  water:
    steps:
      - run: echo beds
EOF
)"
eq "a step that is not a set of key and value lines is refused" "1 plain.yml:6" "$(wf plain.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - echo beds
EOF
)"
eq "a step with neither run nor uses is refused" "1 empty.yml:6" "$(wf empty.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - name: Water
EOF
)"
eq "a needs that names no job is refused, at the needs" "1 needs.yml:6" "$(wf needs.yml <<'EOF'
on: push
jobs:
  plant:
    runs-on: ubuntu-latest
    steps: [{ run: echo seeds }]
    needs: dig
  water:
    runs-on: ubuntu-latest
    steps:
      - run: echo beds
EOF
)"
eq "runs-on written at the depth of a job name is refused" "1 depth.yml:3" "$(wf depth.yml <<'EOF'
on: push
jobs:
  runs-on: ubuntu-latest
  water:
    runs-on: ubuntu-latest
    steps:
      - run: echo beds
EOF
)"
eq "a step key left at the depth of the steps list is refused" "1 shallow.yml:7" "$(wf shallow.yml <<'EOF'
on: push
jobs:
  water:
    runs-on: ubuntu-latest
    steps:
      - run: echo beds
        shel: bash
EOF
)"
eq "legal but odd YAML passes: anchors, aliases, text blocks, quoted colons, flow lists, a list level with its key, folded values" "0 " "$(wf odd.yml <<'EOF'
# Maya's workflow, written in every legal way
name: 'Water: the beds'
"on":
  push:
    branches: [main, 'release/**']
  workflow_dispatch:
env: &beds
  PLANT: "tomatoes: red"
  NOTE: a plain value with a # inside, no space before it#ok
jobs:
  plant:
    runs-on: [self-hosted, windows]
    env: *beds
    needs:
    - water
    steps:
    - uses: actions/checkout@v4
    - name: Plant
      run: >-
        echo one
        echo two: three
      shell: bash # a comment after a value
    - { name: Brace, run: "echo {x}: y" }
    - name: A value that goes
        on over two lines
      run: echo ok
  water:
    runs-on: ubuntu-latest
    steps:
      - run: echo "it said done"
        if: ${{ github.ref == 'refs/heads/main' }}
  reuse:
    uses: ./.github/workflows/water.yml
    with:
      beds: 4
    secrets: inherit
EOF
)"
# What GitHub reads and every run would then fail on.
wf_job() { printf 'on: push\npermissions:\n  contents: read\njobs:\n  plan:\n    runs-on: x\n    steps:\n      - run: echo seeds\n  water:\n    runs-on: x\n    steps:\n'; cat; }
eq "a job reading a job it does not need is refused" "1 reads.yml:9" "$(printf '      - run: echo ${{ needs.plan.result }}\n' | wf_job | wf reads.yml)"
eq "one reading a step it does not have is refused" "1 step.yml:9" "$(printf '      - run: echo ${{ steps.pick.outputs.bed }}\n' | wf_job | wf step.yml)"
eq "a repository script with no checkout is refused, at the step" "1 bare.yml:12" "$(printf '      - run: sh scripts/water.sh\n' | wf_job | wf bare.yml)"
eq "after a checkout it passes, and a script tested for or only echoed passes without one" "0 |0 " "$(printf '      - uses: actions/checkout@v4\n      - run: sh scripts/water.sh\n' | wf_job | wf out.yml)|$(printf '      - run: |\n          if [ -f scripts/water.sh ]; then sh scripts/water.sh; fi\n          echo "then: sh scripts/more.sh"\n' | wf_job | wf soft.yml)"
eq "a cancel without the grant is refused" "1 grant.yml:13" "$(printf '      - uses: actions/checkout@v4\n      - run: sh scripts/ci/failure-report.sh cancel\n' | wf_job | wf grant.yml)"
mkdir -p "$wf_dir/.github/workflows"
printf '      - uses: actions/checkout@v4\n      - run: sh scripts/gone.sh\n' | wf_job > "$wf_dir/.github/workflows/gone.yml"
eq "a script that is not in the repository is refused" "1" "$(cd "$wf_dir" && node "$wf_chk" 2>&1 | grep -c 'gone.yml:13: .*which is not in this repository')"
# A step switched off by its own hashFiles test of a file that is absent never runs; an unguarded one still would.
wf_guard() { printf '      - uses: actions/checkout@v4\n      - if: %s\n        run: sh scripts/gone.sh\n' "$1" | wf_job > "$wf_dir/.github/workflows/guard.yml"; ( cd "$wf_dir" && node "$wf_chk" .github/workflows/guard.yml >/dev/null 2>&1; echo $? ); }
eq "a step guarded by a hashFiles test of an absent file passes, in either form" "0 0" "$(wf_guard "hashFiles('design/beds.json') != ''") $(wf_guard "\${{ hashFiles('design/beds.json') }}")"
eq "an unguarded step, one guarded by something else, and one that runs when the file is absent are still refused" "1 1 1" "$(wf_guard "github.ref == 'main'") $(wf_guard "hashFiles('design/beds.json') == ''") $(wf_guard "github.ref == 'main' || hashFiles('design/beds.json') != ''")"
eq "a comparison in another part, as the template writes it, does not hide the absent-file test" "0" "$(wf_guard "github.event_name == 'pull_request' && hashFiles('design/beds.json') != ''")"
eq "a negated condition, and one whose file test means absent, are still refused" "1 1" "$(wf_guard "\${{ !cancelled() && hashFiles('design/beds.json') != '' }}") $(wf_guard "github.event_name == 'pull_request' && hashFiles('design/beds.json') == ''")"
mkdir -p "$wf_dir/design"; : > "$wf_dir/design/beds.json"
eq "the same guard on a file that is present does not hide a missing script" "1" "$(wf_guard "hashFiles('design/beds.json') != ''")"
eq "every workflow here and every one the plugin ships passes, with no argument" "0" "$(cd "$root/.." && node "$wf_chk" >/dev/null 2>&1; echo $?)"
eq "the checks job runs it, here and in the template, and the quick checks read it from there" "1 1" "$(grep -c 'workflows-check.mjs' "$root/../.github/workflows/ci.yml") $(grep -c 'workflows-check.mjs' "$root/templates/.github/workflows/ci.yml")"

# A step holding ${{ }} is one expression to GitHub, which refuses the file past 21000 characters as it rewrites it.
# wf_long NAME LINES FIRST: a step of LINES lines of 100 characters after the line FIRST.
wf_long() { { printf 'on: push\njobs:\n  water:\n    runs-on: ubuntu-latest\n    steps:\n      - run: |\n          %s\n' "$3"
  awk -v n="$2" 'BEGIN { s = "echo "; while (length(s) < 99) s = s "b"; for (i = 0; i < n; i++) print "          " s }'; } | wf "$1"; }
eq "a step with an expression in it, past the limit, is refused and its line named" "1 long.yml:6" "$(wf_long long.yml 220 'echo ${{ github.ref }}')"
eq "one under the limit passes, and so does a long one with no expression" "0 |0 " "$(wf_long under.yml 200 'echo ${{ github.ref }}')|$(wf_long plain.yml 220 'echo beds')"
eq "quotes count twice, as GitHub rewrites them: shorter text full of them is refused" "1 quoted.yml:6" "$(wf_long quoted.yml 190 "echo \${{ github.ref }} $(printf "%01100d" 0 | tr 0 "'")")"
eq "the nightly audit's step runs a script of its own, shipped and here alike" "1 same" \
  "$(grep -cE '^ +\. scripts/ci/nightly-audit\.sh$' "$root/templates/.github/workflows/audit.yml") $(for f in nightly-audit nightly-audit-runners; do cmp -s "$root/templates/scripts/ci/$f.sh" "$root/../scripts/ci/$f.sh" || exit 1; done; echo same)"
eq "and the plugin owns it and the runners' look it reads" "2" "$(grep -cxE 'scripts/ci/nightly-audit(-runners)?\.sh' "$root/templates/OWNED.txt")"
