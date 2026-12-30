#!/bin/sh
# What a sync report found, kept inside .git for the session brief to carry to the dashboard's "setup is current" item
# (#2703): counts, and the commit and plugin version they were read at, so a later commit or a newer plugin makes the
# reading stale and the brief drops it. Sourced by sync-templates.sh, after sync-applies.sh and sync-family.sh, whose
# left_out and kept_all it reads; needs apply, only, changed, edited, missing, known and version too.
#
# Whether the known list covers every release a project may be on (#2703, settled here): templates/KNOWN.txt is
# rebuilt by known-hashes.sh --all, which walks each owned path's full git history with no bound, so once an
# installed plugin carries it, it recognises a file from any release ever shipped, however old. The one way a sync
# run still cannot tell is a plugin copy old enough to predate KNOWN.txt's own introduction: it ships no such file,
# $known is empty, and no file can be judged plugin, edited or the project's own. That is said plainly, as "beyond
# the list", rather than guessed as current or counted at all; missing, left out and kept-as-a-family are not
# content judgements, but nothing here is trusted on that path either, so the item still shows only the plain fact.
keep_shipped() {
  [ -z "$only" ] && [ "$apply" = no ] && [ -d .git ] || return 0
  if [ -z "$known" ]; then
    printf '{"head":"%s","version":"%s","older":0,"edited":0,"beyondList":true}\n' "$(git rev-parse HEAD 2>/dev/null)" "$version" > .git/sipnship-shipped.json 2>/dev/null || true
    return 0
  fi
  ks_edited=0; ks_older=0; ks_purpose=0
  # A file the project keeps different on purpose, with its reason written in its list of exceptions
  # (scripts/ci/template-exceptions.txt, "PATH | WHY | ISSUE"), is the project's own decision: counted apart, never as the builder's turn (#3623).
  ks_exc=""
  [ -f scripts/ci/template-exceptions.txt ] && ks_exc=$(awk -F' [|] ' '/^[ \t]*#/ || NF < 2 { next } { gsub(/^[ \t]+|[ \t]+$/, "", $1); w = $2; gsub(/^[ \t]+|[ \t]+$/, "", w); if ($1 != "" && w != "") print $1 }' scripts/ci/template-exceptions.txt)
  for ks_p in $changed; do
    if [ -n "$ks_exc" ] && printf '%s\n' "$ks_exc" | grep -qxF "$ks_p"; then ks_purpose=$((ks_purpose + 1)); continue; fi
    case " $edited " in *" $ks_p "*) ks_edited=$((ks_edited + 1)) ;; *) ks_older=$((ks_older + 1)) ;; esac
  done
  ks_missing=$(printf '%s' "$missing" | wc -w | tr -d ' ')
  ks_older=$((ks_older + ks_missing))
  # left out (#2767): a shipped file this project has nothing to apply to; kept as a family: a file whose whole
  # family was held at the builder's generation. Both counted here as the setup item shows them, beside older and
  # edited; sync-applies.sh and sync-family.sh may not have run (an older sync-templates.sh), so absent reads as none.
  ks_leftout=$(printf '%s\n' "${left_out:-}" | grep -c . || true)
  ks_kept=$(printf '%s' "${kept_all:-}" | wc -w | tr -d ' ')
  printf '{"head":"%s","version":"%s","older":%s,"edited":%s,"missing":%s,"leftOut":%s,"keptFamily":%s%s}\n' \
    "$(git rev-parse HEAD 2>/dev/null)" "$version" "$ks_older" "$ks_edited" "$ks_missing" "$ks_leftout" "$ks_kept" "$([ "$ks_purpose" -gt 0 ] && printf ",\"keptOnPurpose\":%s" "$ks_purpose")" > .git/sipnship-shipped.json 2>/dev/null || true
}

# The release the last whole sync left this project on (specs/048-keeps-current):
# one line, committed with the sync, so the project's own machines can see that
# a newer release is out without asking the service.
release_file=.claude/sipnship-release.txt
# release_recorded: that version, or nothing where no sync has recorded one.
release_recorded() { [ ! -f "$release_file" ] || head -n 1 "$release_file" | tr -d ' \t\r'; }
