#!/bin/sh
# What the drive says about an issue that may be the owner's (functions only;
# owner_decision_hit is in drive-lib.sh). Sourced by plan.sh. The reading itself
# is one set of awk functions (owner_awk_lib), which the plan's one-pass
# snapshot (snapshot-rows-lib.sh) runs for every ready issue at once and the
# shell functions below run for one (#3876).

# owner_awk_lib: the awk functions every reading below shares.
# owner_fields needs nphrase, phrase[] (lowercased), phrase_raw[] and noask[].
owner_awk_lib() {
  cat <<'EOF_OWNER_AWK'
function flat(s) { s = s "\n"; gsub(/[\t\r]/, " ", s); gsub(/\n+/, " ", s); return s }
# PHRASE (lowercased) as a whole word in X.
function word(x, p,   i, b, a, rest, off) {
  off = 0; rest = x
  if (length(p) == 0) return 0   # an empty phrase matches everywhere and never advances (#1937)
  while (length(rest) > 0 && (i = index(rest, p)) > 0) {
    b = (off + i > 1) ? substr(x, off + i - 1, 1) : " "
    a = substr(x, off + i + length(p), 1); if (a == "") a = " "
    if (b !~ /[a-z0-9]/ && a !~ /[a-z0-9]/) return 1
    off += i; rest = substr(x, off + 1)
  }
  return 0
}
function in_open(text, p, mode,   t, s, end) {
  t = tolower(flat(text))
  if (mode == "title") return word(t, p)
  while (length(t) > 0) {
    if (!match(t, /[.!?]+( +|$)/)) { s = t; end = ""; t = "" }
    else { s = substr(t, 1, RSTART - 1); end = substr(t, RSTART, RLENGTH); t = substr(t, RSTART + RLENGTH) }
    if (index(end, "?") || s ~ /(question|decision): / || s ~ /^ *(question|decision)s?:/) { if (word(s, p)) return 1 }
  }
  return 0
}
function context(text, p,   t, n, s, i, x) {
  t = flat(text); n = split(t, s, /[.!?] +/)
  for (i = 1; i <= n; i++) if (index(tolower(s[i]), p)) { x = s[i]; sub(/^ +/, "", x); return substr(x, 1, 160) }
  return ""
}
function decision_open(title, body,   lb, i) {
  lb = tolower(body)
  if (index(lb, "builder answer:") || index(lb, "owner answer:")) return ""
  for (i = 1; i <= nphrase; i++) if (in_open(title, phrase[i], "title") || in_open(body, phrase[i], "body")) return phrase_raw[i]
  return ""
}
function owner_fields(num, title, body,   hit) {
  if (nphrase == 0) return "no"
  hit = decision_open(title, body)
  if (hit == "" || (num in noask)) return "no"
  return "yes\tmatched \"" hit "\" in: " context(title " " body, tolower(hit))
}
function owner_trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
# The phrases (one a line, OD_PHRASES) and the declined issues (OD_NOASK's first column), read once.
function owner_setup(   np, ph, i, nn, na, f) {
  np = split(ENVIRON["OD_PHRASES"], ph, "\n")
  for (i = 1; i <= np; i++) { gsub(/\r/, "", ph[i]); ph[i] = owner_trim(ph[i]); if (ph[i] == "") continue; nphrase++; phrase_raw[nphrase] = ph[i]; phrase[nphrase] = tolower(ph[i]) }
  nn = split(ENVIRON["OD_NOASK"], na, "\n")
  for (i = 1; i <= nn; i++) { split(na[i], f, "\t"); gsub(/\r/, "", f[1]); if (f[1] != "") noask[f[1]] = 1 }
}
EOF_OWNER_AWK
}

# owner_decision_context TEXT PHRASE
# The sentence of TEXT that holds PHRASE (ignoring case), on one line and cut
# at 160 characters, so a proposal's ask-owner line shows what matched in one
# look: a phrase such as "prices" also matches the verb. Nothing when absent.
owner_decision_context() {
  OD_T=$1 OD_P=$2 awk "$(owner_awk_lib)"'
    BEGIN { c = context(ENVIRON["OD_T"], tolower(ENVIRON["OD_P"])); if (c != "") print c }'
}

# owner_decision_declined NUM FILE
# "yes" when the drive already judged, on reading the issue in full, that it
# needs no ask (FILE holds one "NUM" or "NUM<TAB>why" per line): it is not
# proposed as an ask-owner again every tick.
owner_decision_declined() {
  [ -f "$2" ] || { echo no; return 0; }
  if tr -d '\r' < "$2" | cut -f1 | grep -qx "$1"; then echo yes; else echo no; fi
}

# owner_decision_open TITLE BODY PHRASES
# The first owner-decision phrase the issue leaves open, or nothing. A phrase
# in passing is not a decision: it counts only as a whole word in the title,
# or in a sentence the issue marks as a question (it ends in "?" or says
# "question:" or "decision:"), and never when the body already holds an
# answer from the owner ("Builder answer:" or "Owner answer:").
owner_decision_open() {
  OD_T=$1 OD_B=$2 OD_PHRASES=$3 OD_NOASK='' awk "$(owner_awk_lib)"'
    BEGIN { owner_setup(); h = decision_open(ENVIRON["OD_T"], ENVIRON["OD_B"]); if (h != "") print h }'
}

# owner_phrase_in_open TEXT PHRASE title|body
# Success when PHRASE stands as a whole word in TEXT (title) or in a marked
# sentence of it (body).
owner_phrase_in_open() {
  OD_T=$1 OD_P=$2 OD_M=$3 awk "$(owner_awk_lib)"'
    BEGIN { exit in_open(ENVIRON["OD_T"], tolower(ENVIRON["OD_P"]), ENVIRON["OD_M"]) ? 0 : 1 }'
}

# owner_issue_fields NUM TITLE BODY PHRASES
# The snapshot fields after "ready" for an issue: "yes<TAB>matched PHRASE in:
# SENTENCE" when the issue leaves an owner-decision phrase open (see
# owner_decision_open) and the drive has not judged it to need no ask
# (.scratch/drive/no-ask.txt), else "no". A match is a candidate.
owner_issue_fields() {
  oi_noask=""; [ -f .scratch/drive/no-ask.txt ] && oi_noask=$(cat .scratch/drive/no-ask.txt 2>/dev/null)
  OD_N=$1 OD_T=$2 OD_B=$3 OD_PHRASES=$4 OD_NOASK=$oi_noask awk "$(owner_awk_lib)"'
    BEGIN { owner_setup(); print owner_fields(ENVIRON["OD_N"], ENVIRON["OD_T"], ENVIRON["OD_B"]) }'
}
