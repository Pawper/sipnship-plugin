section 'an older look leaves the round a newer look proposed as it stands (drive, #4217)'
. "$root/scripts/drive/publish-round-lib.sh"
nl_t=$(printf '\t')
# Maya's rooftop-garden app: two looks minutes apart, from checkouts at different plugin versions.
nl_new="41${nl_t}Proposed next round: 3 agents. <!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[61]}],\"looked\":\"a\",\"held\":[]} --> <!-- sipnship-plugin 0.43.306 -->"
nl_old="41${nl_t}Proposed next round: 1 agent. <!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[62]}],\"looked\":\"a\",\"held\":[]} -->"
eq "the version a look ran as is read from its comment" "0.43.306" "$(look_version_of "$nl_new")"
eq "a comment from before looks said it has none" "" "$(look_version_of "$nl_old")"
eq "an older look leaves a newer look's round alone" "yes" "$(newer_look_posted "$nl_new" 0.43.305 && echo yes || echo no)"
eq "the same version publishes as before" "no" "$(newer_look_posted "$nl_new" 0.43.306 && echo yes || echo no)"
eq "a newer look replaces an older look's round" "no" "$(newer_look_posted "$nl_new" 0.43.310 && echo yes || echo no)"
eq "a round that names no version is never held against a look" "no" "$(newer_look_posted "$nl_old" 0.43.305 && echo yes || echo no)"
eq "a started round is no proposal to leave alone" "no" "$(newer_look_posted "41${nl_t}x <!-- sipnship-proposal {\"status\":\"started\",\"units\":[]} --> <!-- sipnship-plugin 0.43.999 -->" 0.43.305 && echo yes || echo no)"
eq "publish-round.sh says its version and leaves a newer look's round" "1 1" "$(grep -c "look_version" "$root/scripts/drive/publish-round.sh") $(grep -c "skip_for_newer_look" "$root/scripts/drive/publish-round.sh")"
# A look that planned only part of the board leaves a whole look's round from minutes ago.
pl_whole="42${nl_t}Proposed next round: 3 agents. <!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[61]}],\"looked\":\"2026-12-08T10:55:00-08:00\",\"held\":[]} -->"
pl_at=$(date -d "2026-12-08T11:03:00-08:00" +%s 2>/dev/null || echo 0)
eq "a look that ran short leaves a whole look's round from minutes ago" "yes" "$(PLAN_PARTIAL=yes partial_look_posted "$pl_whole" "$pl_at" && echo yes || echo no)"
eq "a whole look replaces it as before" "no" "$(partial_look_posted "$pl_whole" "$pl_at" && echo yes || echo no)"
eq "a round half an hour old is replaced by a short look" "no" "$(PLAN_PARTIAL=yes partial_look_posted "$pl_whole" "$((pl_at + 3600))" && echo yes || echo no)"
eq "a started round is never left by a short look" "no" "$(PLAN_PARTIAL=yes partial_look_posted "42${nl_t}x <!-- sipnship-proposal {\"status\":\"started\",\"units\":[]} -->" "$pl_at" && echo yes || echo no)"
