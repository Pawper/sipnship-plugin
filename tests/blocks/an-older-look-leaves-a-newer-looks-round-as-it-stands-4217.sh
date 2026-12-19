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
