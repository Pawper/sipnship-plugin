# The Hermes plugin (hermes/) is a translator over hooks/hooks.json: the refusals here are the hooks' own words.
section 'a Hermes agent meets the same rules'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
hr_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hr_dir=$(mktemp -d "${TMPDIR:-/tmp}/hr-XXXXXX"); git init -q "$hr_dir/p" 2>/dev/null; mkdir -p "$hr_dir/p/scripts/ci" "$hr_dir/hermes"
: > "$hr_dir/p/scripts/ci/merge-queue.sh"; : > "$hr_dir/p/notes.txt"
mark_set_up "$hr_dir/p"

eq "installing makes a profile of SipNShip's own once, turns the rules on in it, and leaves the builder's profile alone but for tool search" \
  "no-hermes-command builders-folder=untouched named=ok named-keeps-its-settings=ok tools=ok tools-by-name=ok no-tool-search-still-set-up=ok root=ok verified=ok soul=ok kept=ok" \
  "$(node "$(hr_m "$root/tests/hermes-install-cases.js")" "$(hr_m "$hr_dir/hermes")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

git -C "$hr_dir/p" remote add up https://github.com/example/app 2>/dev/null
eq "the settings for an agent with no sign-in send a push nowhere and give gh no real token" \
  "sipnship-blocked://example/app blocked-by-sipnship" \
  "$(hr_env=$(node "$(hr_m "$root/hooks/node/no-sign-in.js")" | node -e 'const e=JSON.parse(require("fs").readFileSync(0,"utf8"));for(const k in e)console.log(`export ${k}=\x27${e[k]}\x27`)'); eval "$hr_env"; printf '%s %s' "$(git -C "$hr_dir/p" remote get-url --push up)" "$GH_TOKEN")"

hr_rm=$(printf '{"tool_input":{"command":"git push origin HEAD","description":"Push"},"cwd":"%s"}' "$(hr_m "$hr_dir/p")")
eq "a Claude agent, which has the sign-in, is not refused a push" "0" \
  "$(printf '%s' "$hr_rm" | HOOK_LOG=0 SIPNSHIP_NO_SIGN_IN= CLAUDE_PROJECT_DIR=$(hr_m "$hr_dir/p") node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1; printf '%s' "$?")"

hr_py=""
for hr_p in python3 python py; do "$hr_p" -c 'pass' >/dev/null 2>&1 && { hr_py=$hr_p; break; }; done
if [ -z "$hr_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "delete, forced push, merge, run code, pushing and GitHub writes are refused; a helper started with no model named is refused, a tool no rule can read is refused and the ones allowed on purpose are not; a helper is refused a delete, a forced push and a merge; a command runs with the sign-in out of reach; a hand-off gets a work copy and its helper is moved there with the sign-in still out of reach; lost rules refuse everything" \
    "delete=ok force=ok merge=ok patch=ok typed=ok code=ok plain=ok write=ok read=ok push=ok remote=ok ghwrite=ok restore=ok agent-no-model=ok agent-no-model-tasks=ok agent-model-on-call=ok agent-model-delegation=ok agent-model-own=ok control-not-an-agent=ok send-refused=ok job-refused=ok browser-refused=ok mcp-refused=ok web-allowed=ok skill-read-allowed=ok hidden=ok copy=ok moved=ok file=ok helper-delete=ok helper-force=ok helper-merge=ok helper-patch-delete=ok helper-hand-on=ok home-control=ok home=ok home-process=ok terminal-cd-up=ok terminal-cd-bare=ok terminal-tilde=ok terminal-dots=ok terminal-absolute=ok terminal-home-word=ok terminal-flag-path=ok terminal-chained=ok terminal-plain-allowed=ok terminal-inside-allowed=ok terminal-relative-allowed=ok terminal-root-allowed=ok terminal-root-backslashes-allowed=ok terminal-null-allowed=ok terminal-url-allowed=ok terminal-workdir=ok terminal-typed=ok terminal-words=ok file-read-dotdot=ok file-read-tilde=ok file-read-absolute=ok file-write-absolute=ok file-write-tilde=ok file-write-git=ok file-search-outside=ok file-patch-outside=ok file-patch-dotdot=ok file-symlink-out=ok file-read-allowed=ok file-read-root-spelling-allowed=ok file-write-allowed=ok file-search-allowed=ok pointer=ok lost=ok oldpointer=ok" \
    "$("$hr_py" "$(hr_m "$root/tests/hermes-rules-cases.py")" "$(hr_m "$hr_dir/p")" "$(hr_m "$hr_dir/hermes-rounds/profiles/sipnship-rounds/plugins/sipnship/__init__.py")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

# A test never writes to SipNShip's real Hermes root for rounds, on this computer or on a build machine: nothing in it was created,
# changed or removed while this block ran.
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
