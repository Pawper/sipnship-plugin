section 'the brief says when the installed plugin lags'
. "$root/hooks/scripts/session-brief-versions.sh"
eq "installed behind the release, with changes waiting" "Plugin: The drive runs 0.40.0; 0.43.0 is released and 5 changes wait on a release. Bring the installed copy up with plugin/scripts/release/update-installed.sh." "$(plugin_lag_line 0.40.0 0.43.0 0.43.0 5)"
eq "the repository ahead of the release is named too" "Plugin: The drive runs 0.43.0; 0.43.1 is released and the repository is at 0.44.0. Bring the installed copy up with plugin/scripts/release/update-installed.sh." "$(plugin_lag_line 0.43.0 0.43.1 0.44.0 0)"
eq "one change waiting is said in the singular" "1" "$(plugin_lag_line 0.40.0 0.43.0 0.43.0 1 | grep -c 'and 1 change waits on a release')"
eq "an installed copy that is current says nothing" "" "$(plugin_lag_line 0.43.1 0.43.1 0.43.1 0)"
eq "an installed copy ahead of the release says nothing" "" "$(plugin_lag_line 0.44.0 0.43.1 0.43.1 2)"
eq "a release that cannot be read says nothing" "" "$(plugin_lag_line 0.40.0 '' '' 0)"
eq "no installed version known, nothing" "" "$(plugin_lag_line '' 0.43.1 0.43.1 0)"
eq "versions compare by number, not by text" "yes no no" "$(ver_lt 0.9.0 0.10.0) $(ver_lt 0.10.0 0.9.0) $(ver_lt 0.43.1 0.43.1)"
eq "a project-scoped copy older than the user's is named as one to remove" "Plugin: a project-scoped copy at 0.20.2 is older than the user-scoped 0.43.0; remove it, since two copies make the version a guess." "$(plugin_extra_copy_line 0.43.0 0.20.2)"
eq "a project copy that is not older is left alone" "" "$(plugin_extra_copy_line 0.43.0 0.43.0)"
pv_fx=$(mktemp -d)
printf '{\n "plugins": {\n  "other@other": [\n   { "scope": "project", "version": "0.1.0" }\n  ],\n  "sipnship@sipnship": [\n   {\n    "scope": "user",\n    "version": "0.43.0"\n   },\n   {\n    "scope": "project",\n    "version": "0.20.2"\n   },\n   {\n    "scope": "project",\n    "version": "0.23.9"\n   }\n  ]\n }\n}\n' > "$pv_fx/installed_plugins.json"
eq "the installed copies are read from the plugin list, this plugin's block only" "user=0.43.0 project=0.20.2,0.23.9" "$(plugin_copies_read "$pv_fx/installed_plugins.json" sipnship@sipnship)"
eq "the release procedure names the installed-copy step last, and the script exists" "1 1" "$(grep -c 'update-installed.sh' "$root/README.md") $([ -f "$root/scripts/release/update-installed.sh" ] && echo 1 || echo 0)"

