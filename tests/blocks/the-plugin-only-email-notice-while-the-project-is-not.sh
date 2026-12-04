section 'the plugin-only email notice, while the project is not connected (#2116)'
eq "connected when the tokens file names the repository" "yes" "$(service_connected 'maya/rooftop-garden' '{"version":1,"repos":{"1":{"fullName":"maya/rooftop-garden","token":"t"}}}')"
eq "not connected with no match in the tokens file" "no" "$(service_connected 'maya/rooftop-garden' '{"version":1,"repos":{}}')"
eq "not connected with no tokens file at all" "no" "$(service_connected 'maya/rooftop-garden' '')"
eq "still subscribed on one of two is named" "1" "$(subscribed_warn_line "$(printf '48\ttrue\n52\tfalse')" | grep -c '^You are still subscribed to #48,')"
eq "a read with no custom subscription counts as still subscribed (GitHub's default for the issue's own author)" "1" "$(subscribed_warn_line "$(printf '48\t')" | grep -c '#48')"
eq "both already unsubscribed, no line" "" "$(subscribed_warn_line "$(printf '48\tfalse\n52\tfalse')")"
eq "no issues could be read at all, no line" "" "$(subscribed_warn_line "")"
eq "the brief wires the check up, gated on the owner section and the service connection" "1 1 1" "$(grep -c 'has owner && \[ "\$have_gh" = yes \]' "$root/hooks/scripts/session-brief-network.sh") $(grep -c 'service_connected "\$gh_repo"' "$root/hooks/scripts/session-brief-network.sh") $(grep -c 'slot s11 s_subscribed' "$root/hooks/scripts/session-brief.sh")"
eq "bootstrap says the email behaviour once, and how to turn it off" "1 1" "$(grep -c '2116' "$root/skills/project-bootstrap/SKILL.md") $(grep -c 'Unsubscribe' "$root/skills/project-bootstrap/SKILL.md")"

