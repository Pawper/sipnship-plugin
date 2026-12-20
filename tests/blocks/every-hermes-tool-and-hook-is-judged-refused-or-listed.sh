# Every Hermes tool is mapped to a hook, refused with a reason or allowed on purpose; every hook has a Hermes counterpart or a listed gap; a helper's copy is held to the clean-folder rule.
section 'every Hermes tool and hook is judged or refused or listed'
hg_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hg_py=""
for hg_p in python3 python py; do "$hg_p" -c 'pass' >/dev/null 2>&1 && { hg_py=$hg_p; break; }; done
if [ -z "$hg_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "each tool is in one of the three lists, each hook has a counterpart or a listed gap, and a helper's copy is held to the clean-folder rule" \
    "tool-in-one-list=ok tool-names-pinned=ok refused-send_message=ok refused-cronjob_manage=ok refused-execute_code=ok refused-skill_manage=ok refused-manage_connections=ok mcp-prefix=ok installed-hermes-tools-listed=ok hook-without-counterpart-or-listing=ok listing-without-hook=ok page-names-each-listing=ok copy-clean=ok copy-scratch-is-clean=ok copy-unclean=ok stop-says-so=ok" \
    "$("$hg_py" "$(hg_m "$root/tests/hermes-gaps-cases.py")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi
