section 'a branch is moved only from inside its own worktree'
# #4822: the Node check refuses a branch moved from outside its own worktree, and lets ordinary commands through.
bm_root="$(cd "$root" && pwd)"
bm() { node -e 'const R=require(process.argv[1]);process.stdout.write(R.branchMoveReason(process.argv[2],process.argv[3],()=>"rooftop-beds"))' "$root/hooks/node/reasons.js" "$1" "${2:-$bm_root}"; }
bm_refused() { [ -n "$(bm "$1" "$2")" ] && echo refused || echo allowed; }
for c in 'git branch -f main HEAD' 'git branch -D rooftop-old' 'git branch --force main abc123' \
  'git branch -M rooftop-old rooftop-new' 'git update-ref refs/heads/main abc123' 'git update-ref -d refs/heads/rooftop-old' \
  'git symbolic-ref HEAD refs/heads/main' 'git checkout -B main origin/main' 'git switch -C main origin/main' \
  'git -C ../other reset --hard' 'git -C /elsewhere/checkout checkout main' 'git --git-dir=/elsewhere/.git reset --hard' \
  'git -C /elsewhere/checkout merge main' 'git fetch && git branch -f main HEAD'; do
  eq "refused: $c" "refused" "$(bm_refused "$c")"
done
for c in 'git status' 'git branch -d rooftop-old' 'git -C ../wt commit -m x' 'git branch' 'git branch -a' 'git branch rooftop-new' 'git branch -M rooftop-renamed' 'git checkout -b rooftop-new' \
  'git switch -c rooftop-new' 'git checkout -B rooftop-beds' 'git switch -C rooftop-beds' 'git reset --hard origin/main' \
  'git symbolic-ref --short HEAD' 'git update-ref refs/heads/rooftop-beds abc123' 'git update-ref refs/tags/v1 abc123' \
  'git -C ../other status' 'git -C /elsewhere/checkout log --oneline' 'git -C /elsewhere/checkout worktree list' \
  'git -C . reset --hard' 'git commit -m x' 'git push -u origin rooftop-beds'; do
  eq "allowed: $c" "allowed" "$(bm_refused "$c")"
done
eq "a path inside this worktree is this worktree" "allowed" "$(bm_refused "git -C $bm_root/packages reset --hard")"
eq "the refusal reaches the hook in plain words" "2" "$(printf '{"command":"git branch -f main HEAD","description":"moving main","cwd":"%s"}' "$bm_root" | CLAUDE_PROJECT_DIR=$bm_root node "$root/hooks/node/run.js" pre-bash --only block-loose-ends >/dev/null 2>&1; echo $?)"
eq "an ordinary command passes the hook" "0" "$(printf '{"command":"git status","description":"status","cwd":"%s"}' "$bm_root" | CLAUDE_PROJECT_DIR=$bm_root node "$root/hooks/node/run.js" pre-bash --only block-loose-ends >/dev/null 2>&1; echo $?)"
