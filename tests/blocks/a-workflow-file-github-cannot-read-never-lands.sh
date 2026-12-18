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
eq "every workflow here and every one the plugin ships passes, with no argument" "0" "$(cd "$root/.." && node "$wf_chk" >/dev/null 2>&1; echo $?)"
eq "the checks job runs it, here and in the template, and the quick checks read it from there" "1 1" "$(grep -c 'workflows-check.mjs' "$root/../.github/workflows/ci.yml") $(grep -c 'workflows-check.mjs' "$root/templates/.github/workflows/ci.yml")"
