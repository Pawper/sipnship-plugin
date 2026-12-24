section 'no test run reaches the service, and a look reads past a sample round (#5850)'
ns_dir=$(mktemp -d)
ns_env=$( ACTIONS_ID_TOKEN_REQUEST_URL='https://run.example/token?x=1' ACTIONS_ID_TOKEN_REQUEST_TOKEN=req SIPNSHIP_REPO_TOKEN=tok SIPNSHIP_REPO_ID=7 SIPNSHIP_URL=https://sipnship.dev
  export ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN SIPNSHIP_REPO_TOKEN SIPNSHIP_REPO_ID SIPNSHIP_URL
  suite_no_service "$ns_dir"
  . "$root/templates/scripts/ci/service-auth.sh"
  service_sign_in && echo signed || echo none )
eq "every sign-in a note could use is forgotten" "none" "$ns_env"
ns_rc=$( suite_no_service "$ns_dir"; curl -s -X POST https://sipnship.dev/v1/repos/7/log-comment >/dev/null 2>&1; echo $? )
eq "a note that would leave the machine is refused, and written down" "7 https://sipnship.dev/v1/repos/7/log-comment" "$ns_rc $(cat "$ns_dir/.sent" 2>/dev/null)"

. "$root/scripts/drive/areas-lib.sh"
ns_list='# areas
plugin plugin/
queue scripts/ci/'
ns_t=$(printf '\t')
ns_real="1${ns_t}bot${ns_t}<!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[12],\"areas\":[\"plugin\"]}],\"held\":[]} -->"
ns_sample="2${ns_t}bot${ns_t}<!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[214],\"areas\":[\"watering\"]}],\"held\":[{\"issues\":[223],\"areas\":[\"seeds\"]}]} -->"
ns_reply="3${ns_t}maya${ns_t}all"
ns_bare="4${ns_t}bot${ns_t}<!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[],\"held\":[]} -->"
ns_all=$(printf '%s\n' "$ns_real" "$ns_sample" "$ns_reply" "$ns_bare")
eq "a round on none of the project's areas is read past; the rest stays" "$(printf '%s\n' "$ns_real" "$ns_reply" "$ns_bare")" "$(without_sample_rounds "$ns_list" "$ns_all")"
eq "a project with no list of areas reads every round" "$ns_all" "$(without_sample_rounds "" "$ns_all")"
mv "$ns_dir" "$ns_dir.done" 2>/dev/null || true
