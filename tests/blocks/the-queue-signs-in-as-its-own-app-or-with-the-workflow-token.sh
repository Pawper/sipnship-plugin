section 'the queue signs in as its own App or with the workflow token'
# The App's token is minted with openssl (fake key, fake host answers).
ap_dir=.scratch/app-token.$$
mkdir -p "$ap_dir/bin"
openssl genrsa -out "$ap_dir/key.pem" 2048 >/dev/null 2>&1
openssl rsa -in "$ap_dir/key.pem" -pubout -out "$ap_dir/pub.pem" >/dev/null 2>&1
cat > "$ap_dir/bin/curl" <<'CURL'
#!/bin/sh
hdr=$(cat)
printf '%s\n' "$hdr" > "$AP_DIR/header"
printf '%s\n' "$*" >> "$AP_DIR/curl.log"
case "$*" in
  *"/access_tokens"*) printf '{"token":"ghs_faketoken","expires_at":"x"}\n' ;;
  *"/installation"*) [ -f "$AP_DIR/noinstall" ] && echo '{"message":"Not Found"}' || printf '{\n  "id": 99,\n  "account": {}\n}\n' ;;
esac
CURL
chmod +x "$ap_dir/bin/curl"
ap_tok=$(AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_APP_ID=123 QUEUE_APP_KEY="$(cat "$ap_dir/key.pem")" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/queue-app-token.sh" 2>/dev/null)
eq "the queue App's token is minted from the key" "ghs_faketoken" "$ap_tok"
eq "it asked for the repository's installation, then its token" "1 1" "$(grep -c 'repos/maya/rooftop-garden/installation' "$ap_dir/curl.log") $(grep -c 'app/installations/99/access_tokens' "$ap_dir/curl.log")"
ap_jwt=$(sed 's/^Authorization: Bearer //' "$ap_dir/header")
ap_h=${ap_jwt%%.*}; ap_rest=${ap_jwt#*.}; ap_b=${ap_rest%%.*}; ap_s=${ap_rest#*.}
ap_pad() { v=$(printf '%s' "$1" | tr '_-' '/+'); case $((${#v} % 4)) in 2) v="$v==" ;; 3) v="$v=" ;; esac; printf '%s' "$v"; }
ap_pad "$ap_s" | openssl base64 -d -A > "$ap_dir/sig.bin" 2>/dev/null
printf '%s.%s' "$ap_h" "$ap_b" > "$ap_dir/signed.txt"
eq "the signed request verifies against the key's public half" "Verified OK" "$(openssl dgst -sha256 -verify "$ap_dir/pub.pem" -signature "$ap_dir/sig.bin" "$ap_dir/signed.txt" 2>&1 | tr -d '\r')"
eq "it names the App as the issuer" "yes" "$(ap_pad "$ap_b" | openssl base64 -d -A 2>/dev/null | grep -q '"iss":"123"' && echo yes || echo no)"
eq "with no App set up it prints nothing and is not an error" "" "$(AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_APP_ID= QUEUE_APP_KEY= GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/queue-app-token.sh" 2>/dev/null)"
: > "$ap_dir/noinstall"
AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_APP_ID=123 QUEUE_APP_KEY="$(cat "$ap_dir/key.pem")" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/queue-app-token.sh" >/dev/null 2>&1; ap_code=$?
eq "an App not installed on the repository fails without a token" "1" "$ap_code"
eq "the key is never printed by the script" "0" "$(grep -c 'echo.*[$]QUEUE_APP_KEY' "$root/templates/scripts/ci/queue-app-token.sh")"
# The identity token: asked for by the run, never kept.
cat > "$ap_dir/bin/curl" <<'CURL'
#!/bin/sh
cat > "$AP_DIR/id-header"
printf '%s\n' "$*" >> "$AP_DIR/id-curl.log"
printf '{"count":1,"value":"aaa.bbb.ccc"}\n'
CURL
ap_id=$( . "$root/templates/scripts/ci/service-auth.sh"; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" SIPNSHIP_HOME="$ap_dir/home" ACTIONS_ID_TOKEN_REQUEST_URL="https://run.example/token?x=1" ACTIONS_ID_TOKEN_REQUEST_TOKEN=req GITHUB_REPOSITORY_ID=77 service_sign_in && echo "$sv_token $sv_id" )
eq "a workflow with id-token signs in with its identity token and the repository's id" "aaa.bbb.ccc 77" "$ap_id"
eq "the identity token's audience is the SipNShip address" "1" "$(grep -c 'audience=https://sipnship.dev' "$ap_dir/id-curl.log")"
ap_no=$( unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN SIPNSHIP_REPO_TOKEN; . "$root/templates/scripts/ci/service-auth.sh"; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" SIPNSHIP_HOME="$ap_dir/home" service_sign_in && echo signed || echo none )
eq "with neither an identity token nor a connected machine it does not sign in" "none" "$ap_no"
eq "no secret named SIPNSHIP_REPO_TOKEN or a publish switch is asked of the project" "0" "$(grep -c 'SIPNSHIP_REPO_TOKEN\|QUEUE_PUBLISH_STATE' "$root/templates/SETUP.md")"
# With no queue App: the queue starts CI itself, and says plainly when a workflow change waits.
cat > "$ap_dir/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/gh.log"
exit 0
GH
chmod +x "$ap_dir/bin/gh"
: > "$ap_dir/gh.log"
( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_OWN_TOKEN=yes QUEUE_MERGE_TOKEN= ci_dispatch batch-2026-11-03 ) >/dev/null
eq "with the workflow's own token the queue dispatches CI on the ref" "1" "$(grep -c 'actions/workflows/ci.yml/dispatches -f ref=batch-2026-11-03' "$ap_dir/gh.log")"
: > "$ap_dir/gh.log"
( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; base=main; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_OWN_TOKEN=no QUEUE_MERGE_TOKEN=app ci_dispatch main ) >/dev/null
( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; base=main; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_OWN_TOKEN= QUEUE_MERGE_TOKEN= ci_dispatch main ) >/dev/null
eq "landing on main always starts its check, whatever token landed it: ci.yml has no push trigger to catch it otherwise (#2973)" "2" "$(grep -c 'actions/workflows/ci.yml/dispatches -f ref=main' "$ap_dir/gh.log")"
: > "$ap_dir/gh.log"
( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; base=main; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" QUEUE_OWN_TOKEN=no QUEUE_MERGE_TOKEN=app ci_dispatch batch-2026-11-03 ) >/dev/null
eq "a fresh batch branch is not dispatched with a real token: opening its pull request already starts CI" "0" "$(wc -l < "$ap_dir/gh.log" | tr -d ' ')"
# #3117: a dispatch for main itself marks it, so a second place does not
# start another full check for the same landing (main_gate_now, below).
md_dir=$(mktemp -d)
( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; base=main; flaky_dir="$md_dir"; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" ci_dispatch main ) >/dev/null
eq "dispatching main's own check marks it dispatched" "yes" "$([ -f "$md_dir/main-dispatched" ] && echo yes || echo no)"
rm -rf "$md_dir"; md_dir=$(mktemp -d)
( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; base=main; flaky_dir="$md_dir"; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" ci_dispatch batch-2026-11-03 ) >/dev/null
eq "dispatching a batch branch marks nothing for main" "no" "$([ -f "$md_dir/main-dispatched" ] && echo yes || echo no)"
rm -rf "$md_dir"
# main_wait_state: a live read of main's own current head, starting its check when none is running (#2973).
cat > "$ap_dir/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/gh.log"
case "$*" in
  *"commits/abc123/check-runs"*) printf 'CI passed\tsuccess\t1\n' ;;
  *"commits/def456/check-runs"*) printf 'CI passed\tin_progress\t2\n' ;;
  *"check-runs"*) : ;;
  *) exit 0 ;;
esac
GH
chmod +x "$ap_dir/bin/gh"
eq "a finished check on main's own head reads straight through" "green" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state abc123 )"
# A batch's full run stands as main's check when the merge leaves main with the very tree it tested (#3695).
bp_repo=$(mktemp -d); bp_g() { git -C "$bp_repo" -c core.autocrlf=false -c user.name=maya -c user.email=maya@example.com "$@"; }
bp_g init -q -b main; echo beds > "$bp_repo/beds.txt"; bp_g add -A; bp_g commit -q -m "the beds"
bp_g checkout -q -b batch-1; echo frost > "$bp_repo/frost.txt"; bp_g add -A; bp_g commit -q -m "frost alerts"; bp_batch=$(bp_g rev-parse HEAD)
bp_g checkout -q main; bp_g merge -q --no-ff -m "the batch" batch-1; bp_merge=$(bp_g rev-parse HEAD)
bp_g checkout -q -b batch-2 "$bp_batch"; echo pump > "$bp_repo/pump.txt"; bp_g add -A; bp_g commit -q -m "the pump"; bp_late=$(bp_g rev-parse HEAD)
bp_g checkout -q main; echo seeds > "$bp_repo/seeds.txt"; bp_g add -A; bp_g commit -q -m "seeds, landed meanwhile"; bp_g merge -q --no-ff -m "a batch onto a main that moved" batch-2; bp_moved=$(bp_g rev-parse HEAD)
eq "main merged from a batch whose run passed, with the very same tree, is proven and is not checked again" "yes" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/old-batch.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; gitb() { git -C "$bp_repo" "$@"; }; pr_rollup() { [ "$1" = "$bp_batch" ] && echo green; }; batch_proves "$bp_merge" && echo yes || echo no )"
eq "a batch merged onto a main that had moved is not the code its run tested, and is checked" "no" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/old-batch.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; gitb() { git -C "$bp_repo" "$@"; }; pr_rollup() { echo green; }; batch_proves "$bp_moved" && echo yes || echo no )"
eq "a plain commit on main, as a serial landing leaves, is never proven by a batch" "no" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/old-batch.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; gitb() { git -C "$bp_repo" "$@"; }; pr_rollup() { echo green; }; batch_proves "$bp_batch" && echo yes || echo no )"
eq "a batch whose own run did not pass proves nothing" "no" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/old-batch.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; gitb() { git -C "$bp_repo" "$@"; }; pr_rollup() { echo red; }; batch_proves "$bp_merge" && echo yes || echo no )"
eq "main's own head reads green from the batch's run, and no second check is started for it" "green|" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/old-batch.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; gitb() { git -C "$bp_repo" "$@"; }; started=""; ci_dispatch() { started=yes; }; say() { :; }; pr_rollup() { [ "$1" = "$bp_batch" ] && echo green; }; printf '%s|' "$(main_wait_state "$bp_merge")"; printf '%s' "$started" )"
eq "the batch asks before it starts main's check after its merge" "1" "$(grep -c 'if batch_proves "$merged_sha"; then say' "$root/templates/scripts/ci/queue/batch.sh")"
# ol_case ROLLUP MAIN: a batch left green by an earlier run, landed by the settling path, in the queue's own call form (#3891).
ol_case() { ( set -e; . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/old-batch.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; ol_r=$1; ol_n="$bp_repo/dispatched"; : > "$ol_n"
  gh() { case "$*" in *"/pulls/7/merge"*) echo "$bp_merge" ;; *dispatches*) echo started >> "$ol_n" ;; esac; }; pr_rollup() { [ "$1" = "$bp_batch" ] && echo "$ol_r"; }
  if [ "$2" = down ]; then gitb() { return 128; }; fetch_base() { return 1; }; else gitb() { git -C "$bp_repo" "$@"; }; fetch_base() { return 0; }; fi
  x=$(old_batch_land 7 ""); printf '%s|%s' "$x" "$(grep -c started "$ol_n")" ) 2>/dev/null; }
eq "a settled batch that proves main starts no second check, and prints only the merge's sha" "$bp_merge|0" "$(ol_case green up)"
eq "a settled batch that does not prove main starts main's check once" "$bp_merge|1" "$(ol_case red up)"
eq "a settled batch whose main cannot be read starts main's check once, never skipped on a guess" "$bp_merge|1" "$(ol_case green down)"
eq "a check already running on main's own head is pending" "pending" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state def456 )"
: > "$ap_dir/gh.log"
eq "nothing has checked main's own head yet: it reads as pending once started" "pending" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; say() { :; }; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state ghi789 )"
eq "starting it dispatches CI on the branch (a workflow_dispatch's ref is a branch, not a sha)" "1" "$(grep -c 'actions/workflows/ci.yml/dispatches -f ref=main' "$ap_dir/gh.log")"
eq "with no head to ask about there is nothing to wait for" "" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state )"
# #3073: the rollup is empty, but the run list itself shows a run truly
# queued for that head; trust the run list, never guess, and never dispatch again.
cat > "$ap_dir/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/gh.log"
case "$*" in
  *"runs?head_sha=mno654"*) printf '5001\tqueued\n' ;;
  *"check-runs"*) : ;;
  *) exit 0 ;;
esac
GH
chmod +x "$ap_dir/bin/gh"
: > "$ap_dir/gh.log"
eq "a run truly queued on the run list is pending, even with an empty rollup" "pending" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir="$ap_dir/mw1"; mkdir -p "$flaky_dir"; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state mno654 )"
eq "trusting the run list dispatches nothing more" "0" "$(grep -c 'dispatches -f ref=main' "$ap_dir/gh.log")"
# #3073: nothing at all, on the rollup or the run list. The first look
# dispatches and trusts it for one round; a second look with still nothing
# is not waited on again.
cat > "$ap_dir/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/gh.log"
case "$*" in
  *"check-runs"*) : ;;
  *) exit 0 ;;
esac
GH
chmod +x "$ap_dir/bin/gh"
: > "$ap_dir/gh.log"
mw2_dir="$ap_dir/mw2"; mkdir -p "$mw2_dir"
eq "the first look finds nothing, dispatches once and trusts it: pending" "pending" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir="$mw2_dir"; say() { :; }; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state jkl321 )"
eq "the second look still finds nothing, on the run list either: none, not waited on again" "none" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir="$mw2_dir"; say() { :; }; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state jkl321 )"
eq "the second look dispatches no further run" "1" "$(grep -c 'dispatches -f ref=main' "$ap_dir/gh.log")"
# #3144: that "none" used to come from an awk pipeline's exit code handed
# straight to a bare assignment (mw_busy=$(... && echo yes)); under set -e,
# the same set merge-queue.sh itself runs under, nothing busy made that
# pipeline exit 1 and ended the whole run right there, before main_wait_state
# ever returned a word -- never as the "#N ..." line the pull request
# waiting on this call was owed. A drain behind a release landed minutes
# earlier hit this every time: main's own check had already finished, so a
# later look always found nothing busy.
mw3_dir="$ap_dir/mw3"; mkdir -p "$mw3_dir"; : > "$mw3_dir/mainwait-xyz999"
eq "a 'none' read, under the set -e the real queue runs under, still returns a word instead of ending the run silently" "none" "$(set -e; . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir="$mw3_dir"; say() { :; }; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state xyz999)"
# #3305: main's head carries a finished green run of its own check, while the
# queue's own drain job and the drive's look job are in flight on the same
# commit. Those are never main's check: main reads green, and a change lands.
cat > "$ap_dir/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/gh.log"
case "$*" in
  *"runs?head_sha=fin305"*) printf '9001\tcompleted\tsuccess\t812\n' ;;
  *"runs?head_sha=fly305"*) printf '9002\tin_progress\t\t813\n9001\tcompleted\tsuccess\t812\n' ;;
  *"commits/"*"check-runs"*) printf 'CI passed\tsuccess\t1\nqueue-drain\tin_progress\t2\nlook\tin_progress\t3\n' ;;
  *) exit 0 ;;
esac
GH
chmod +x "$ap_dir/bin/gh"
mw5_dir="$ap_dir/mw5"; mkdir -p "$mw5_dir"
eq "drain and look jobs in flight on main's head do not hide its finished green check" "green" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir="$mw5_dir"; say() { :; }; job_real_outcome() { echo "$2"; }; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state fin305 )"
eq "a run of main's own check truly in flight is waited on, and its number is kept" "pending 813" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir="$mw5_dir"; say() { :; }; job_real_outcome() { echo "$2"; }; AP_DIR="$ap_dir" PATH="$ap_dir/bin:$PATH" main_wait_state fly305 ) $(cat "$mw5_dir/mainwait-run")"
eq "a wait on main's run is bounded by minutes, and past the bound the change is brought in" "2 1" "$(grep -c 'QUEUE_MAIN_WAIT_MINUTES:-45' "$root/templates/scripts/ci/queue/serial.sh" | tr -d ' ') $(grep -c 'ms=none; ms_say=none' "$root/templates/scripts/ci/queue/serial.sh")"
eq "the wait line names the run it waits on" "1" "$(grep -c 'main.s own check is \$ms_word\${ms_run:+ (run \$ms_run)}' "$root/templates/scripts/ci/queue/serial.sh")"
printf 'refusing to allow an integration to create or update workflow without workflows permission\n' > "$ap_dir/err"
eq "a refused workflow change is said to wait for a drain on a machine" "1" "$(QUEUE_OWN_TOKEN=yes; . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; workflow_wait_note "$ap_dir/err" | grep -c 'waits for a drain run on your machine')"
eq "the note is silent with an App, or for another refusal" "00" "$( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; QUEUE_OWN_TOKEN=no workflow_wait_note "$ap_dir/err" | wc -c | tr -d ' ')$( printf 'not mergeable\n' > "$ap_dir/err2"; QUEUE_OWN_TOKEN=yes; . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; workflow_wait_note "$ap_dir/err2" | wc -c | tr -d ' ')"
eq "a dispatched run always runs the gate (the proof the check counts rests on this)" "run" "$(sed -n '/workflow_dispatch/p' "$root/templates/scripts/ci/gate-lib.sh" | grep -q 'echo run' && echo run)"
eq "the batch and serial merges start CI after a landing (old-batch.sh's own dispatch, queue/old-batch.sh, is shared by the drain's settling and batch.sh's landing an earlier green batch instead of closing it, #3576)" "1 1 1 1" "$(grep -c 'ci_dispatch "\$base"' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'ci_dispatch "\$base"' "$root/templates/scripts/ci/queue/batch.sh") $(grep -c 'ci_dispatch "\$branch"' "$root/templates/scripts/ci/queue/batch.sh") $(grep -c 'ci_dispatch "\$base"' "$root/templates/scripts/ci/queue/old-batch.sh")"
eq "the audit and Deploy sign in as the queue App and fall back to their old tokens" "1 1" "$(grep -c 'steps.app.outputs.token || secrets.RUNNER_WATCH_TOKEN' "$root/templates/.github/workflows/audit.yml") $(grep -c 'steps.app.outputs.token || secrets.ADMIN_TOKEN' "$root/templates/.github/workflows/deploy.yml")"
# The drain's own sign-in step, run as the workflow writes it, with each way stubbed: SipNShip's own app first,
# then the project's queue App, then QUEUE_TOKEN, then none (the workflow's own token).
# The folder is named from the root of the disk: the step runs from inside it, where a relative name on PATH finds
# no stand-in git, and the real one writes the fake sign-in into the enclosing repository (#5892).
si_dir="$ap_dir/signin"; mkdir -p "$si_dir/scripts/ci" "$si_dir/bin"; si_dir=$(cd "$si_dir" && pwd)
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/git.log"\n' "$si_dir" > "$si_dir/bin/git"; chmod +x "$si_dir/bin/git"
printf '[ -z "$SI_MAIN" ] || echo "$SI_MAIN"\n' > "$si_dir/scripts/ci/queue-landing-token.sh"
printf '[ -z "$SI_APP" ] || echo "$SI_APP"\n' > "$si_dir/scripts/ci/queue-app-token.sh"
awk '/^      - name: Sign in as the queue$/ { s = 1; next } s && /^        run: \|/ { r = 1; next } r && !/^          / { exit } r' "$root/templates/.github/workflows/queue-drain.yml" | sed 's/^          //' > "$si_dir/step.sh"
si_run() { : > "$si_dir/out"; ( cd "$si_dir" && PATH="$si_dir/bin:$PATH" GIT_DIR="$si_dir/no-repository" GITHUB_OUTPUT=out SI_MAIN="$1" SI_APP="$2" QUEUE_TOKEN="$3" sh -e step.sh >/dev/null 2>&1 ); sed -n 's/^token=//p' "$si_dir/out"; }
eq "a landing signs in as SipNShip's own app first, whatever else the project has" "main" "$(si_run main app pasted)"
eq "without it, the project's own queue App, then QUEUE_TOKEN, then nothing" "app|pasted|" "$(si_run '' app pasted)|$(si_run '' '' pasted)|$(si_run '' '' '')"
eq "every sign-in header is written through the stand-in git, never the real one" "3" "$(grep -c '^config --local http.https://github.com/.extraheader AUTHORIZATION' "$si_dir/git.log")"
# With no queue identity at all the drain lands nothing and says what to set, unless the project opts in (#6026).
si_stop() { : > "$si_dir/out"; ( cd "$si_dir" && PATH="$si_dir/bin:$PATH" GIT_DIR="$si_dir/no-repository" GITHUB_OUTPUT=out LAND_WITH_OWN_TOKEN="$1" sh -e step.sh >/dev/null 2>&1 ); sed -n 's/^stop=//p' "$si_dir/out"; }
eq "no queue identity: the drain stops, and a project that opts in lands with the workflow's token" "yes|" "$(si_stop '')|$(si_stop yes)"
eq "a sign-in with a token sets no stop" "" "$(: > "$si_dir/out"; ( cd "$si_dir" && PATH="$si_dir/bin:$PATH" GIT_DIR="$si_dir/no-repository" GITHUB_OUTPUT=out SI_MAIN=main sh -e step.sh >/dev/null 2>&1 ); sed -n "s/^stop=//p" "$si_dir/out")"
eq "the drain, the keeping step and the faster place's try wait on that stop" "3" "$(grep -c "steps.app.outputs.stop != 'yes'" "$root/templates/.github/workflows/queue-drain.yml")"
# A token for each thing the queue does (#5294): the helper says what it wants and takes only that back.
pu_dir="$ap_dir/purpose"; mkdir -p "$pu_dir/bin"
printf '#!/bin/sh\ncat >/dev/null\nprintf "%%s\\n" "$*" >> "$PU_DIR/log"\nprintf "%%s\\n" "$PU_BODY"\n' > "$pu_dir/bin/curl"; chmod +x "$pu_dir/bin/curl"
pu_ask() { PU_DIR="$pu_dir" PU_BODY="$1" PATH="$pu_dir/bin:$PATH" SIPNSHIP_REPO_TOKEN=run SIPNSHIP_REPO_ID=77 sh "$root/templates/scripts/ci/queue-landing-token.sh" $2 2>/dev/null; }
eq "a purpose is asked for and its token taken" "t-var 1" "$(pu_ask '{"token":"t-var","purpose":"variables"}' variables) $(grep -c 'landing-token?purpose=variables' "$pu_dir/log")"
eq "a token that does not say the purpose asked for is not taken" "" "$(pu_ask '{"token":"t-land"}' variables)"
eq "with no purpose it asks for a landing's, as before" "t-land" "$(pu_ask '{"token":"t-land"}' '')"
# Every workflow the queue starts: SipNShip's dispatch token first, else the queue's write token.
printf '#!/bin/sh\n[ -z "$PU_TOKEN" ] || echo "$PU_TOKEN"\n' > "$pu_dir/queue-landing-token.sh"; mkdir -p "$pu_dir/queue"
pu_start() { ( here="$pu_dir"; base=main; . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/deploy.sh" 2>/dev/null; gh() { echo "$GH_TOKEN" >> "$pu_dir/started"; [ "$PU_REFUSE" != yes ] || [ "$GH_TOKEN" != sip ]; }
  QUEUE_MERGE_TOKEN=write; : > "$pu_dir/started"; PU_TOKEN=$1 PU_REFUSE=$2 ACTIONS_ID_TOKEN_REQUEST_URL=$3 GH_TOKEN=wf; export PU_TOKEN; eval "$4" >/dev/null; tr '\n' ' ' < "$pu_dir/started" ); }
eq "Deploy is started with SipNShip's own token where it hands one out" "sip " "$(pu_start sip no url deploy_start)"
eq "a refused start falls back to the queue's write token" "sip write " "$(pu_start sip yes url deploy_start)"
eq "with no token, or outside a run, it starts as before" "write |write " "$(pu_start '' no url deploy_start)|$(pu_start sip no '' deploy_start)"
eq "a release workflow and the queue's own checks start the same way" "sip |sip " "$(pu_start sip no url 'gh_write api -X POST repos/o/r/actions/workflows/release.yml/dispatches -f ref=main')|$(pu_start sip no url 'gh_write api -X POST repos/o/r/actions/workflows/ci.yml/dispatches -f ref=main')"
eq "any other write never takes the token that only starts workflows" "write " "$(pu_start sip no url 'gh_write api -X POST repos/o/r/issues/48/labels -f labels[]=queue:paused')"
# The rules sync's own sign-in step, run as the workflow writes it.
printf 'echo "$1" > asked; [ -z "$SI_MAIN" ] || echo "$SI_MAIN"\n' > "$si_dir/scripts/ci/queue-landing-token.sh"
awk '/^      - name: Sign in as the queue$/ { s = 1; next } s && /^        run: \|/ { r = 1; next } r && !/^          / { exit } r' "$root/templates/.github/workflows/rules-sync.yml" | sed 's/^          //' > "$si_dir/step.sh"
eq "the rules sync signs in as SipNShip first, for its own purpose" "main sync" "$(si_run main app pasted) $(cat "$si_dir/asked")"
eq "and falls back to the queue App, then QUEUE_TOKEN" "app|pasted" "$(si_run '' app pasted)|$(si_run '' '' pasted)"
mv "$ap_dir" "$ap_dir.done" 2>/dev/null || true


