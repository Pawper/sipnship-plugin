section 'deploy targets'
dt_tpl=$(cat "$root/templates/.github/workflows/deploy.yml")
dt_ci=$(printf 'jobs:\n  a:\n    runs-on: [self-hosted, windows]\n    steps:\n      - name: a\n        shell: %s\n' "'C:\PROGRA~1\Git\bin\bash.exe --noprofile --norc -eo pipefail {0}'")
dt_win=$(. "$root/scripts/sync/sync-lib.sh"; filled_text "$dt_tpl" "$(ci_runs_on "$dt_ci")" "$(ci_shell "$dt_ci")")
dt_job() { printf '%s\n' "$2" | awk -v j="  $1:" '$0 == j {f=1; next} /^  [a-z-]*:$/ {f=0} f'; }
eq "the target defaults to vercel" "vercel" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; t=$(json_string '{"path": "runner"}' target); echo "${t:-vercel}")"
eq "the Vercel jobs still run on the vercel and runner paths" "1 1" "$(printf '%s\n' "$dt_tpl" | grep -c "needs.deploy.outputs.path == 'vercel' ||") $(printf '%s\n' "$dt_tpl" | grep -c "needs.deploy.outputs.path == 'runner'")"
eq "the Cloudflare steps run only on the cloudflare path, in the job that looks, so no second machine is waited for" "0 3" "$(printf '%s\n' "$dt_tpl" | grep -c '^  deploy-cloudflare:') $(dt_job deploy "$dt_tpl" | grep -c "^        if: steps.plan.outputs.deploy == 'yes' && steps.plan.outputs.path == 'cloudflare'")"
eq "a timed run's job is named plan, so its look is never a deploy under way" "1" "$(dt_job deploy "$dt_tpl" | grep -c "name: .*github.event_name == 'schedule' .*'plan' || 'deploy'")"
eq "the workers in deploy order" "packages/service packages/web" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; json_words '{"target": "cloudflare", "workers": ["packages/service", "packages/web"]}' workers)"
eq "each Worker deploys with wrangler in its folder, assets first when it has the script" "1 1" "$(dt_job deploy "$dt_tpl" | grep -c '(cd "$w" && deploy_with_retry)') $(dt_job deploy "$dt_tpl" | grep -c '(cd "$w" && npm run assets)')"
eq "the Cloudflare deploy step has both secrets" "2" "$(dt_job deploy "$dt_tpl" | grep -cE 'CLOUDFLARE_(API_TOKEN|ACCOUNT_ID): \$\{\{ secrets')"
eq "the job that deploys asks for any of the project's own machines, so it never waits for one kind (#6905)" "1" "$(dt_job deploy "$dt_win" | grep -c "runs-on: .*fromJSON('\[\"self-hosted\"\]')")"
eq "its first step puts Git's bash on the path, and every step after it is plain bash, which every kind has" "Put Git's bash on the path 0" "$(dt_job deploy "$dt_win" | sed -n 's/^      - name: //p' | head -1) $(dt_job deploy "$dt_win" | grep -E '^        shell:' | grep -vcE 'shell: (node \{0\}|bash )')"
eq "the sync takes a rendered copy as current, CRLF or not" "yes yes" "$(. "$root/scripts/sync/sync-lib.sh"; same_text "$dt_win" "$(filled_text "$dt_tpl" "$(ci_runs_on "$dt_ci")" "$(ci_shell "$dt_ci")")" | tr -d '\n'; printf ' '; same_text "$(printf '%s\n' "$dt_win" | sed 's/$/\r/')" "$dt_win")"
# A scheduled plan with no deploy set up (no deploy-lib.sh, or an older one) ends green.
dt_plan=$(dt_job deploy "$dt_tpl" | awk '/name: Plan the deploy/ {f=1} r && /^      [-#]/ {exit} f && /^        run: \|/ {r=1; next} r' | sed 's/^          //')
dt_old=$(mktemp -d); mkdir -p "$dt_old/scripts/ci"; : > "$dt_old/out"
dt_run() { (cd "$dt_old" && GITHUB_OUTPUT="$dt_old/out" GITHUB_EVENT_NAME=$1 bash -c "$dt_plan" > /dev/null 2>&1; echo $?); }
eq "a scheduled plan with no deploy scripts ends green and says no deploy" "0 deploy=no" "$(dt_run schedule) $(grep deploy= "$dt_old/out" | head -1)"
eq "a run somebody asked for fails there, never quiet" "1" "$(dt_run workflow_dispatch)"
printf 'json_string() { :; }\n' > "$dt_old/scripts/ci/deploy-lib.sh"
eq "an older lib missing a helper counts the same" "0" "$(dt_run schedule)"
rm -rf "$dt_old"
