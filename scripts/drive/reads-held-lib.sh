#!/bin/sh
# Pure helper for planning a round (specs/023-drive-on-work): text in, text out.
# bundle-lib.sh's plan_units keeps what it names apart from other work.

# READS_AWK: reads_held as an awk function, used below and by the plan
# (plan-ready-lib.sh, #3955). No apostrophe may appear in it.
READS_AWK='
  function reads_held(text, files,   f, n, i, any, code, docs, L, s, p, seg, q) {
    # A design for the builder read is named so in its title ("Design: ..."): it is held for the read whatever files its words guess, never in a unit with code work (#3823).
    if (text ~ /^[Dd]esign:/) return 1
    n = split(files, f, /[,\n]/)
    for (i = 1; i <= n; i++) {
      if (f[i] == "") continue
      any = 1
      if (f[i] !~ /^(specs|design\/mocks|docs)\//) code = 1
      if (f[i] !~ /^(specs|design\/mocks)\//) docs = 1
    }
    if (code) return 0
    # A build of an approved design often names its spec folder alone and is code work all the same (#5584).
    if (any && !docs && text !~ /^[Bb]uild:/) return 1
    n = split(tolower(text), L, "\n")
    for (i = 1; i <= n; i++) {
      s = L[i]; gsub(/\r/, "", s)
      if (s ~ /(held|waits?) for (the )?(owner|builder|your)(\047s)? read|(owner|builder)(\047s)? (to )?read (it|the draft)/) return 1
      # "draft", then within 80 characters of the same sentence, a read it is for.
      for (p = index(s, "draft"); p; p = index(s, "draft")) {
        s = substr(s, p + 5); q = index(s, "."); seg = q ? substr(s, 1, q - 1) : s
        if (match(seg, /for (the )?(owner|builder|your)(\047s)? read|to read/) && RSTART <= 81) return 1
      }
    }
    return 0
  }
'

# reads_held TEXT FILES
# "yes" when the change an issue asks for will be held for the builder's read
# when it opens, and so must never share a pull request with work that needs no
# read (specs/023-drive-on-work): a change under the specs or the mocks folders
# alone, or an issue that says it is a draft for the builder's read and touches
# no code. FILES are the guessed files, comma separated. A body that merely
# talks about drafts but names code files is code work.
reads_held() {
  RH_TEXT=$1 RH_FILES=$2 awk "$READS_AWK"'BEGIN { print reads_held(ENVIRON["RH_TEXT"], ENVIRON["RH_FILES"]) ? "yes" : "no" }'
}
