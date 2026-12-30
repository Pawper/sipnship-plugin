#!/bin/sh
# Which test parts run on the project's Linux build machine, decided when a run starts, never fixed in the
# workflow. A project with no such machine is untouched: the list of parts is empty, or the machine is not
# online and idle, and every part runs where it always ran.
#   sh scripts/ci/linux-machine.sh share [linux]      how many parts main's check may run at once on the project's own machines
#       (with "linux", on its Linux ones): one fewer than are online, never under 1; nothing when unread
#   sh scripts/ci/linux-machine.sh online            yes when a runner with the Linux label is online and idle
#   sh scripts/ci/linux-machine.sh split PARTS_JSON   two lines, win=[...] and linux=[...]: the matrix's parts
#       split by scripts/ci/linux-parts.txt, all of them to win when no Linux machine is online
#   sh scripts/ci/linux-machine.sh door [NAME]        the Linux door: "linux" or "windows", the kind of machine NAME (or anything, with no name) goes to now
#   sh scripts/ci/linux-machine.sh placed NAME        yes when NAME (a job such as "checks") is in that list and a Linux machine is online and idle
# The read needs a token that may list the repository's runners (GH_TOKEN); with none, or when the read fails,
# the answer is no. With LINUX_BUSY_OK=yes (main's own check, #6880) a busy Linux machine counts as well as an idle one:
# its parts wait for Linux and never go to Windows while a Linux machine is online. The label is LINUX_RUNNER_LABEL, "linux-build" unless said otherwise. The parts list is
# LINUX_PARTS_FILE, scripts/ci/linux-parts.txt: one part name a line, "#" starts a comment.
here=$(dirname "$0")
label=${LINUX_RUNNER_LABEL:-linux-build}
list=${LINUX_PARTS_FILE:-$here/linux-parts.txt}

# names: the part names in the list, one a line.
names() { [ -f "$list" ] && sed 's/#.*//' "$list" | tr -d '\r' | awk 'NF { print $1 }'; }

online_once() {
  [ -n "$(names)" ] || { echo "Linux machine: no parts are listed for it." >&2; echo no; return 0; }
  [ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" ] || { echo "Linux machine: no token to read the runners with." >&2; echo no; return 0; }
  repo=${GITHUB_REPOSITORY:-}
  [ -n "$repo" ] || repo='{owner}/{repo}'
  rows=$(timeout 20 gh api "repos/$repo/actions/runners?per_page=100" \
    --jq '.runners[] | [.name, .status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>"${TMPDIR:-/tmp}/lm-err.$$") || {
    echo "Linux machine: could not read the runners ($(printf '%s %s' "$rows" "$(head -c 200 "${TMPDIR:-/tmp}/lm-err.$$" 2>/dev/null)" | tr '\r\n' '  ' | head -c 300))." >&2; rows=; }
  rows=$(printf '%s\n' "$rows" | tr -d '\r')
  [ -z "$rows" ] || echo "Linux machine: read these runners: $(printf '%s\n' "$rows" | awk -F '\t' '{ printf "%s(%s, busy %s) ", $1, $2, $3 }')" >&2
  rm -f "${TMPDIR:-/tmp}/lm-err.$$"
  seen=$(printf '%s\n' "$rows" | awk -F '\t' -v l="$label" -v b="${LINUX_BUSY_OK:-}" '$2 == "online" && ($3 == "false" || b == "yes") && index("," $4 ",", "," l ",") { print $1; exit }')
  [ -n "$seen" ] && { echo yes; return 0; }
  echo "Linux machine: none online and idle with the label $label." >&2
  echo no
}

# online: the one read, repeated while it says no only because every Linux machine is busy, for at most
# LINUX_IDLE_WAIT seconds (default 0: one read). A busy moment at the second a run starts then no longer sends
# every part to Windows; a machine that is offline, a missing token or an empty list answers at once.
online() {
  waited=0
  while :; do
    ans=$(online_once 2>"${TMPDIR:-/tmp}/lm-once.$$"); cat "${TMPDIR:-/tmp}/lm-once.$$" >&2
    busy=no; grep -q 'none online and idle' "${TMPDIR:-/tmp}/lm-once.$$" && grep -q ', busy true)' "${TMPDIR:-/tmp}/lm-once.$$" && busy=yes
    rm -f "${TMPDIR:-/tmp}/lm-once.$$"
    if [ "$ans" = yes ] || [ "$busy" != yes ] || [ "$waited" -ge "${LINUX_IDLE_WAIT:-0}" ]; then echo "$ans"; return 0; fi
    sleep "${LINUX_IDLE_STEP:-10}"; waited=$((waited + ${LINUX_IDLE_STEP:-10}))
  done
}

# share [linux]: the online machines the parts run on (labels self-hosted and, for the parts that stay off Linux, not the
# Linux build label; with "linux", with it), less one, never under 1. Nothing when they cannot be read.
share() {
  [ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" ] || return 0
  repo=${GITHUB_REPOSITORY:-}
  [ -n "$repo" ] || repo='{owner}/{repo}'
  rows=$(timeout 20 gh api "repos/$repo/actions/runners?per_page=100" \
    --jq '.runners[] | [.name, .status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null) || return 0
  printf '%s\n' "$rows" | tr -d '\r' | awk -F '\t' -v l="$label" -v kind="${1:-}" '
    { have = "," tolower($4) ","; lin = index(have, "," tolower(l) ",") > 0 }
    $2 == "online" && index(have, ",self-hosted,") && lin == (kind == "linux") { n++ }
    END { if (n) print (n > 1 ? n - 1 : 1) }'
}

case "$1" in
  share) share "${2:-}" ;;
  online) online ;;
  split)
    parts=${2:-[]}
    on=${LINUX_ONLINE:-}
    [ -n "$on" ] || on=$(online)
    wanted=$(names | paste -sd, -)
    printf '%s' "$parts" | tr -d '[]" \r\n' | tr ',' '\n' | awk -v on="$on" -v want=",$wanted," '
      NF { if (on == "yes" && index(want, "," $0 ",")) l = l (l == "" ? "" : ",") "\"" $0 "\""
           else w = w (w == "" ? "" : ",") "\"" $0 "\"" }
      END { print "win=[" w "]"; print "linux=[" l "]" }' ;;
  placed)
    # A job that is not a test part (the quick checks) asked for by name; the answer is the same read as the split's.
    want=${2:-}
    [ -n "$want" ] && names | grep -qx "$want" || { echo no; exit 0; }
    on=${LINUX_ONLINE:-}
    [ -n "$on" ] || on=$(online)
    [ "$on" = yes ] && echo yes || echo no ;;
  door)
    # The Linux door (#4984): the one entry point anything that may start on either kind of machine asks, and the
    # only word it needs back, "linux" or "windows". A job named in the parts list goes through only while a Linux
    # machine is online and idle; with no name, the question is just whether one is. Everything that starts a job
    # through the door asks here, so the choice is never made twice.
    want=${2:-}
    if [ -n "$want" ] && ! names | grep -qx "$want"; then echo windows; exit 0; fi
    on=${LINUX_ONLINE:-}
    [ -n "$on" ] || on=$(online)
    [ "$on" = yes ] && echo linux || echo windows ;;
  *) echo "usage: linux-machine.sh online | split PARTS_JSON | placed NAME | door [NAME] | share [linux]" >&2; exit 2 ;;
esac
