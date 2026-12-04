section 'a deploy that met a brief provider outage tries again'
dr_fx="$root/tests/fixtures/deploy"
dr_dir=$(mktemp -d)
dr_run() { # fixture, fails, tries: prints "exit runs"
  echo 0 > "$dr_dir/count"
  ( . "$root/templates/scripts/ci/deploy-lib.sh"
    STAND_IN_DIR="$dr_dir" STAND_IN_FIXTURE="$dr_fx/$1" STAND_IN_FAILS=$2 DEPLOY_TRIES=$3 DEPLOY_PAUSE=0
    export STAND_IN_DIR STAND_IN_FIXTURE STAND_IN_FAILS DEPLOY_TRIES DEPLOY_PAUSE
    deploy_with_retry sh "$dr_fx/stand-in.sh" > "$dr_dir/out" 2>&1; echo "$? $(cat "$dr_dir/count")" )
}
eq "with one try, a provider 503 fails at once, as before" "1 1" "$(dr_run provider-503.txt 9 1)"
eq "a 503 then success goes through on the second try" "0 2" "$(dr_run provider-503.txt 1 3)"
eq "the log says the try in plain words" "The hosting provider did not answer (503). Trying again, try 2 of 3." "$(grep '^The hosting' "$dr_dir/out")"
eq "when the tries run out it fails after three" "1 3" "$(dr_run provider-503.txt 9 3)"
eq "and the provider's own lines stay in the log, once per try" "3" "$(grep -c 'no healthy upstream' "$dr_dir/out")"
eq "a build error is not tried again" "1 1" "$(dr_run build-error.txt 9 3)"
eq "a deploy that works first time runs once" "0 1" "$(dr_run build-error.txt 0 3)"
eq "the Deploy workflow calls the retry, not the bare command" "1 0" "$(grep -c 'deploy_with_retry)' "$root/templates/.github/workflows/deploy.yml") $(grep -c 'npx wrangler deploy)' "$root/templates/.github/workflows/deploy.yml")"

