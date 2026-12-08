# The Hermes plugin (hermes/) is a translator over hooks/hooks.json: the refusals here are the hooks' own words.
section 'a Hermes agent meets the same rules'
hr_py=""
for hr_p in python3 python py; do "$hr_p" -c 'pass' >/dev/null 2>&1 && { hr_py=$hr_p; break; }; done
if [ -z "$hr_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  hr_dir=$(mktemp -d "${TMPDIR:-/tmp}/hr-XXXXXX"); git init -q "$hr_dir/p" 2>/dev/null; mkdir -p "$hr_dir/p/scripts/ci"
  : > "$hr_dir/p/scripts/ci/merge-queue.sh"; : > "$hr_dir/p/notes.txt"
  hr_p_dir="$hr_dir/p"; command -v cygpath >/dev/null 2>&1 && hr_p_dir=$(cygpath -m "$hr_p_dir")
  hr_cases="$root/tests/hermes-rules-cases.py"; command -v cygpath >/dev/null 2>&1 && hr_cases=$(cygpath -m "$hr_cases")
  eq "delete, forced push, direct merge, a deleting patch, typed text and run code are refused in the hooks' words; ordinary work is not" \
    "delete=ok force=ok merge=ok patch=ok typed=ok code=ok plain=ok write=ok read=ok" \
    "$("$hr_py" "$hr_cases" "$hr_p_dir" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi
