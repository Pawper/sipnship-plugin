section 'a direct gh comment or issue by an agent is refused where SipNShip posts it'
# #5235: Maya's rooftop-garden project, once connected, has comments and issues posted as SipNShip.
dp_base=$(mktemp -d)
dp_conn="$dp_base/connected"; dp_free="$dp_base/free"; dp_home="$dp_base/home"
for dp_d in "$dp_conn" "$dp_free"; do
  mkdir -p "$dp_d/.scratch"; git -C "$dp_d" init -q
  mark_set_up "$dp_d"
done
git -C "$dp_conn" remote add origin https://github.com/maya/rooftop-garden.git
git -C "$dp_free" remote add origin https://github.com/maya/herb-planner.git
mkdir -p "$dp_home"
printf '{\n  "version": 1,\n  "repos": {\n    "1": { "fullName": "maya/rooftop-garden", "token": "t" }\n  }\n}\n' > "$dp_home/tokens.json"

# dp_run KIND DIR COMMAND: the exit code of the shell hook (sh) or the Node program (node).
dp_json() { printf '{"session_id":"maya-session","cwd":"%s","tool_input":{"command":"%s","description":"Tell the group"}}' "$1" "$2"; }
dp_run() {
  case "$1" in
    sh) dp_json "$2" "$3" | SIPNSHIP_HOME="$dp_home" HOOK_LOG=0 CLAUDE_PROJECT_DIR="$2" sh "$root/hooks/scripts/block-loose-ends.sh" 2>"$dp_base/err"; echo $? ;;
    node) dp_json "$2" "$3" | SIPNSHIP_HOME="$dp_home" HOOK_LOG=0 CLAUDE_PROJECT_DIR="$2" node "$root/hooks/node/run.js" pre-bash --only block-loose-ends 2>"$dp_base/err"; echo $? ;;
  esac
}
dp_case() {
  dc_want=$1; dc_dir=$2; dc_cmd=$3; dc_say=$4
  for dc_kind in sh node; do
    eq "$dc_kind: $dc_say" "$dc_want" "$(dp_run "$dc_kind" "$dc_dir" "$dc_cmd")"
  done
}

dp_case 2 "$dp_conn" 'gh issue comment 12 --body-file .scratch/note.md' "a direct issue comment is refused"
dp_case 2 "$dp_conn" 'gh pr comment 40 --body hello' "a direct pull request comment is refused"
dp_case 2 "$dp_conn" 'gh api repos/{owner}/{repo}/issues/12/comments -f body=hello' "a REST comment is refused"
dp_case 2 "$dp_conn" 'gh api repos/maya/rooftop-garden/pulls/40/comments -F body=@.scratch/note.md' "a REST pull request comment is refused"
dp_case 2 "$dp_conn" 'gh api --method POST repos/maya/rooftop-garden/issues/12/comments --input .scratch/c.json' "an explicit POST to comments is refused"
dp_case 2 "$dp_conn" 'gh issue create --title Beds --label state:ready --body-file .scratch/b.md' "a direct issue create is refused"
dp_case 2 "$dp_conn" 'gh api repos/{owner}/{repo}/issues -f title=Beds -f labels[]=state:ready' "a REST issue create is refused"
dp_case 0 "$dp_conn" 'gh api repos/{owner}/{repo}/issues/12/comments' "reading comments passes"
dp_case 0 "$dp_conn" 'gh api --method GET repos/{owner}/{repo}/issues/12/comments -f per_page=5' "an explicit GET passes"
dp_case 0 "$dp_conn" 'gh api repos/{owner}/{repo}/issues/12/labels -f labels[]=state:ready' "another write passes"
dp_case 0 "$dp_conn" 'sh scripts/issue-open.sh Beds .scratch/b.md state:ready' "the project's issue script passes"
dp_case 0 "$dp_conn" 'sh plugin/scripts/drive/comment.sh 12 .scratch/note.md' "the project's comment script passes"
dp_case 0 "$dp_conn" 'gh issue view 12' "reading an issue passes"
dp_case 0 "$dp_free" 'gh issue comment 12 --body hello' "a project not connected is not changed"
dp_case 0 "$dp_free" 'gh issue create --title Beds --label state:ready' "a project not connected may create an issue directly"


# The words are the same in shell and Node, and name the helper.
for dp_c in 'gh pr comment 40 --body hello' 'gh issue create --title Beds'; do
  dp_run sh "$dp_conn" "$dp_c" >/dev/null; dp_a=$(cat "$dp_base/err")
  dp_run node "$dp_conn" "$dp_c" >/dev/null; dp_b=$(cat "$dp_base/err")
  eq "shell and Node say the same for: $dp_c" "$dp_a" "$dp_b"
done
dp_run sh "$dp_conn" 'gh pr comment 40 --body hello' >/dev/null
eq "a comment's refusal names the comment helper" "yes" "$(grep -q 'drive/comment.sh' "$dp_base/err" && echo yes || echo no)"
dp_run sh "$dp_conn" 'gh issue create --title Beds' >/dev/null
eq "an issue's refusal names issue-open.sh" "yes" "$(grep -q 'scripts/issue-open.sh' "$dp_base/err" && echo yes || echo no)"
