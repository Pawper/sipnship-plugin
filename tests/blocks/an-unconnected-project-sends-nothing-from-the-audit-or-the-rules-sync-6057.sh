section 'a project that is not connected sends nothing from the audit or the rules sync (#6057)'
# Maya's rooftop-garden app: her workflows may ask GitHub for an identity token, and only a connected project does.
nc_d=$(mktemp -d); mkdir -p "$nc_d/bin"
cat > "$nc_d/bin/curl" <<'FAKECURL'
#!/bin/sh
cat > /dev/null
printf 'curl %s\n' "$*" >> "$NC_LOG"
printf '{"value":"run-token"}'
FAKECURL
cat > "$nc_d/bin/gh" <<'FAKEGH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$NC_LOG"
[ -z "$NC_APP_ISSUE" ] || printf '%s\n' "$NC_APP_ISSUE"
exit "${NC_GH_EXIT:-0}"
FAKEGH
chmod +x "$nc_d/bin/curl" "$nc_d/bin/gh"
nc_run() {  # CHECK SAID APP_ISSUE [GH_EXIT]
  : > "$nc_d/log"
  ( PATH="$nc_d/bin:$PATH"; export PATH
    NC_LOG="$nc_d/log" NC_APP_ISSUE=$3 NC_GH_EXIT=${4:-0} SIPNSHIP_CONNECTED_CHECK=$1 SIPNSHIP_CONNECTED=$2
    ACTIONS_ID_TOKEN_REQUEST_URL='https://run.example/token?x=1' ACTIONS_ID_TOKEN_REQUEST_TOKEN=req
    GITHUB_REPOSITORY=maya/rooftop GITHUB_REPOSITORY_ID=77 SIPNSHIP_HOME="$nc_d/home"
    export NC_LOG NC_APP_ISSUE NC_GH_EXIT SIPNSHIP_CONNECTED_CHECK SIPNSHIP_CONNECTED ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN GITHUB_REPOSITORY GITHUB_REPOSITORY_ID SIPNSHIP_HOME
    unset SIPNSHIP_REPO_TOKEN SIPNSHIP_REPO_ID
    . "$root/templates/scripts/ci/service-auth.sh"
    service_sign_in && echo signed || echo none )
}
nc_asked() { grep -c '^curl ' "$nc_d/log"; }
eq "not connected: no sign-in" "none" "$(nc_run 1 '' '')"
eq "not connected: no identity token is asked for, so nothing can be sent" "0" "$(nc_asked)"
eq "not connected: the one read is GitHub's, for what the app opened here" "1" "$(grep -c 'gh api repos/maya/rooftop/issues?creator=sipnship%5Bbot%5D' "$nc_d/log")"
eq "a read that fails is not connected, whatever it printed" "none 0" "$(nc_run 1 '' '{"message":"Not Found"}' 1) $(nc_asked)"
eq "the app has opened something here: signed in" "signed 1" "$(nc_run 1 '' 12) $(nc_asked)"
eq "the project says it is connected: signed in, with no read" "signed 0" "$(nc_run 1 yes '') $(grep -c '^gh ' "$nc_d/log")"
eq "the project says it is not: nothing, even where the app once wrote" "none 0" "$(nc_run 1 no 12) $(nc_asked)"
eq "a workflow that does not ask for the check signs in as before" "signed 1" "$(nc_run '' '' '') $(nc_asked)"
for nc_w in audit rules-sync; do
  eq "$nc_w asks for the check" "1" "$(grep -c 'SIPNSHIP_CONNECTED_CHECK: "1"' "$root/templates/.github/workflows/$nc_w.yml")"
done
mv "$nc_d" "$nc_d.done" 2>/dev/null || true
