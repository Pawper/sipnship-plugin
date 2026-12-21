#!/bin/sh
# The plugin ships a built copy of the server, made from the packages' source (scripts/mcp/generate.mjs) and checked
# in. Each change rebuilds it on its own branch, so two changes put together, or one on a main that has moved, leave
# a copy that matches neither: the batch went red with no change at fault (#5247). The batch makes it once, from its
# merged tree, as it does the template lists. Only the plugin's home has the generator; elsewhere this does nothing.
# Sourced by merge-queue.sh; functions only.

# server_copy_refresh DIR BASE: in the checkout at DIR, after its last merge, build the copy and commit it when it
# differs; say which, and how long it took. Always returns 0: a copy that cannot be made never stops a batch, since a
# build broken on one machine would then stop every batch that changes a package. The batch goes on with the copy it
# has, and the copy's own test says if that is stale.
server_copy_refresh() {
  sc_out=plugin/console/mcp-server.generated.js
  [ -f "$1/scripts/mcp/generate.mjs" ] && [ -f "$1/$sc_out" ] || return 0
  sc_began=$(date +%s); sc_rc=0
  sc_err=$( (cd "$1" && node scripts/mcp/generate.mjs) 2>&1) || sc_rc=$?
  sc_took="$(( $(date +%s) - sc_began ))s"
  if [ "$sc_rc" -eq 0 ]; then
    if gitb -C "$1" diff --quiet -- "$sc_out"; then echo "the plugin's copy of the server was already current ($sc_took)"; return 0; fi
    if git -C "$1" add "$sc_out" >/dev/null 2>&1 && git -C "$1" commit -q -m "Rebuild the plugin's copy of the server" >/dev/null 2>&1; then
      echo "rebuilt the plugin's copy of the server from the batch's tree ($sc_took)"; return 0
    fi
    sc_err="the rebuilt copy could not be committed"
  fi
  git -C "$1" checkout -q HEAD -- "$sc_out" >/dev/null 2>&1 || true
  sc_why=$(printf '%s\n' "$sc_err" | tr -d '\r' | grep -m 1 -E 'Error|error|could not' | sed 's/^[[:space:]]*//' | cut -c1-200)
  echo "could not rebuild the plugin's copy of the server (${sc_why:-no reason given}); the batch goes on with the copy it has, and its own test will say if that copy is stale"
  return 0
}
