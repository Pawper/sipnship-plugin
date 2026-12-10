# A number in a Hermes reply that waits on the builder becomes a link to its review (hermes/links.py).
section 'a Hermes reply links what waits on the builder'
hl_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hl_py=""
for hl_p in python3 python py; do "$hl_p" -c 'pass' >/dev/null 2>&1 && { hl_py=$hl_p; break; }; done
if [ -z "$hl_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "a #number that waits on the builder is linked to the review address the asks tool gave, an answered one, code, a link, another conversation and a later empty answer are left alone" \
    "hooks=ok quiet=ok linked=ok left=ok twice=ok other=ok notasks=ok cleared=ok" \
    "$("$hl_py" "$(hl_m "$root/tests/hermes-links-cases.py")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi
