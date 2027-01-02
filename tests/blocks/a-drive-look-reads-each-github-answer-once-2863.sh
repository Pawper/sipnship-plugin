section 'a drive look reads each GitHub answer once (#2863)'
. "$root/scripts/drive/look-cache-lib.sh"
eq "a REST read may be kept for the look" "yes" "$(look_read api 'repos/{owner}/{repo}/pulls?state=open&per_page=100' --jq '.[].number')"
eq "a list read with fields and GET named is a read too" "yes" "$(look_read api -X GET 'repos/{owner}/{repo}/issues' -f state=closed -f per_page=100 --jq '.[].number')"
eq "a comment posted is never kept" "no" "$(look_read api -X POST 'repos/{owner}/{repo}/issues/900/comments' -f body=Hello)"
eq "fields with no method are a POST, so never kept" "no" "$(look_read api 'repos/{owner}/{repo}/issues/20/labels' -f 'labels[]=state:ready')"
eq "nor GraphQL, nor the budget's own free reading" "no no" "$(look_read api graphql -f query=x) $(look_read api rate_limit)"
eq "an endpoint is found past the options and their values" "repos/{owner}/{repo}/issues/900/comments?page=2" "$(look_path api --jq '.[] | .body' 'repos/{owner}/{repo}/issues/900/comments?page=2' --paginate)"
eq "an issue's comments, a pull request and its issue share one part" "issue-900 issue-42 issue-42" "$(look_bucket 'repos/{owner}/{repo}/issues/900/comments?per_page=100&page=2') $(look_bucket 'repos/{owner}/{repo}/pulls/42') $(look_bucket 'repos/{owner}/{repo}/issues/42')"
eq "lists, commits and the rest each have their own" "lists lists lists commits actions other" "$(look_bucket 'repos/{owner}/{repo}/pulls?state=open&per_page=100') $(look_bucket 'repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1') $(look_bucket 'repos/{owner}/{repo}/issues/comments?since=2026-11-28T08:00:00Z') $(look_bucket 'repos/{owner}/{repo}/commits/sha42/check-runs?per_page=100') $(look_bucket 'repos/{owner}/{repo}/actions/runs/5001/jobs') $(look_bucket user)"
eq "a write to an issue empties it and the lists; any other write empties everything" "issue-900 lists|all|all" "$(look_drops 'repos/{owner}/{repo}/issues/900/comments' | tr '\n' ' ' | sed 's/ $//')|$(look_drops 'repos/{owner}/{repo}/issues/comments/123')|$(look_drops 'repos/{owner}/{repo}/merges')"
eq "a request's own key is the same whatever --jq reads from it" "same" "$([ "$(look_key api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')" = "$(look_key api 'repos/{owner}/{repo}/pulls/41' --jq '.title')" ] && echo same || echo different)"
eq "a different path, or different fields, keys differently" "different different" "$([ "$(look_key api 'repos/{owner}/{repo}/pulls/41')" = "$(look_key api 'repos/{owner}/{repo}/pulls/42')" ] && echo same || echo different) $([ "$(look_key api 'repos/{owner}/{repo}/issues' -f state=open)" = "$(look_key api 'repos/{owner}/{repo}/issues' -f state=closed)" ] && echo same || echo different)"
eq "cond_get's own --include and -H never make the look's own count see a different request (#3203)" "same" "$([ "$(look_key api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')" = "$(look_key api 'repos/{owner}/{repo}/pulls/41' --include -H 'If-None-Match: x')" ] && echo same || echo different)"
# The look's own gh, in front of the suite's stand-in: a repeat is answered from the look's folder, a write empties what it changed.
lc_dir=$(mktemp -d); mkdir -p "$lc_dir/cache"; : > "$lc_dir/log"
lc_gh() { SIPNSHIP_HOME="$lc_dir/home-gh" LOOK_LOG="$lc_dir/log" LOOK_FIXTURES="$fx/look-count" SIPNSHIP_REAL_GH="$fx/look-count/gh" SIPNSHIP_LOOK_CACHE="$lc_dir/cache" sh "$root/scripts/drive/look-gh/gh" "$@"; }
lc_gh api 'repos/{owner}/{repo}/issues/900/comments?per_page=100&page=2' --jq '.[].body' >/dev/null
lc_gh api 'repos/{owner}/{repo}/issues/900/comments?per_page=100&page=2' --jq '.[] | .id' >/dev/null
lc_gh api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref' >/dev/null
eq "the same request read twice is one call, whatever --jq reads from it" "call cached call" "$(cut -f5 "$lc_dir/log" | tr '\n' ' ' | sed 's/ $//')"
eq "...and its answer is the same both times" "branch41 branch41" "$(lc_gh api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref') $(lc_gh api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')"
: > "$lc_dir/log"
lc_gh api -X POST 'repos/{owner}/{repo}/issues/900/comments' -f body=Proposed >/dev/null
lc_gh api 'repos/{owner}/{repo}/issues/900/comments?per_page=100&page=2' --jq '.[].body' >/dev/null
lc_gh api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref' >/dev/null
# The stand-in's answer never changes, so the fresh read of the issue is answered "unchanged"; GitHub would send the new comment.
eq "after a comment is posted the issue is asked for afresh, and another issue's answer is kept" "POST call|GET same|GET cached" "$(cut -f2,5 "$lc_dir/log" | tr '\t' ' ' | tr '\n' '|' | sed 's/|$//')"
eq "the budget's reading is never kept, and goes straight through" "call call" "$(: > "$lc_dir/log"; lc_gh api rate_limit >/dev/null; lc_gh api rate_limit >/dev/null; cut -f5 "$lc_dir/log" | tr '\n' ' ' | sed 's/ $//')"
eq "outside a look its gh is the real one, untouched" "call call" "$(: > "$lc_dir/log"; for i in 1 2; do LOOK_LOG="$lc_dir/log" SIPNSHIP_REAL_GH="$fx/look-count/gh" SIPNSHIP_LOOK_CACHE="$lc_dir/gone" sh "$root/scripts/drive/look-gh/gh" api 'repos/{owner}/{repo}/pulls/41' >/dev/null; done; cut -f5 "$lc_dir/log" | tr '\n' ' ' | sed 's/ $//')"
eq "turned off, or already inside a look, no cache is started" "| |" "$(LOOK_CACHE=off; look_cache_begin "$root/scripts/drive"; printf '%s|' "${SIPNSHIP_LOOK_CACHE:-}"; SIPNSHIP_LOOK_CACHE="$lc_dir/cache"; HOME="$lc_dir"; LOOK_CACHE=on; look_cache_begin "$root/scripts/drive"; [ "$SIPNSHIP_LOOK_CACHE" = "$lc_dir/cache" ] && printf ' |')"
eq "begun where the wrapper is already first on the path, a look keeps the real gh it was given and never names the wrapper (#3685)" "$fx/look-count/gh" "$( (unset SIPNSHIP_LOOK_CACHE; PATH="$root/scripts/drive/look-gh:$PATH"; SIPNSHIP_REAL_GH="$fx/look-count/gh"; SIPNSHIP_HOME="$lc_dir/home-3685"; . "$root/scripts/drive/look-cache-lib.sh"; look_cache_begin "$root/scripts/drive"; printf '%s' "$SIPNSHIP_REAL_GH") )"
eq "with no real gh named there, no cache is begun rather than the wrapper named as itself" "none" "$( (unset SIPNSHIP_LOOK_CACHE SIPNSHIP_REAL_GH; PATH="$root/scripts/drive/look-gh:/usr/bin:/bin"; SIPNSHIP_HOME="$lc_dir/home-3685b"; . "$root/scripts/drive/look-cache-lib.sh"; look_cache_begin "$root/scripts/drive"; printf '%s' "${SIPNSHIP_LOOK_CACHE:-none}") )"
eq "the wrapper named as its own real gh says so and ends, never runs itself again" "127 1" "$(SIPNSHIP_REAL_GH="$root/scripts/drive/look-gh/gh" sh "$root/scripts/drive/look-gh/gh" api repos/x/y/tags 2>"$lc_dir/self.err"; printf '%s ' "$?"; grep -c 'its own wrapper' "$lc_dir/self.err")"
eq "a look's folder is the plugin's own, never the project's, and goes when the look ends" "yes yes" "$( (unset SIPNSHIP_LOOK_CACHE; PATH="$fx/look-count:$PATH"; SIPNSHIP_HOME="$lc_dir/home"; look_cache_begin "$root/scripts/drive"; case "$SIPNSHIP_LOOK_CACHE" in "$lc_dir/home/look-cache/"*) [ -d "$SIPNSHIP_LOOK_CACHE" ] && printf 'yes ' ;; esac; look_cache_end; [ -d "$SIPNSHIP_LOOK_CACHE" ] || echo yes) )"
eq "the wake check starts the cache, empties it after the plan, and service posts empty it too" "1 1 1 1" "$(grep -c '^\. "\$here/look-cache-lib.sh"; look_cache_begin' "$root/scripts/drive/wake-check.sh") $(grep -c '^look_cache_drop all' "$root/scripts/drive/wake-check.sh") $(grep -c 'SIPNSHIP_LOOK_CACHE' "$root/scripts/drive/note-post-lib.sh") $(grep -c 'SIPNSHIP_LOOK_CACHE' "$root/scripts/drive/log-post-lib.sh")"
# cond_get: a read a look repeats from the look before it (#3203). cg_dir's home folder stands in for
# ~/.sipnship across several separate "looks" (each its own cond_get call, PATH pointing straight at the
# stand-in as a look between two others would, outside any one look's own folder), so its kept ETag and
# answer survive from one call to the next the way look-cache's own folder, wiped at look_cache_end, never
# does. cond_get calls through to whatever `gh` is on PATH (not a look's own gh directly), so a call made
# from inside a real look still shares that look's own cache with a plain `gh api` call to the same
# request; that is proven by the whole-look measurement below, unaffected by cond_get's own calls.
cg_dir=$(mktemp -d); cg_home="$cg_dir/home"; mkdir -p "$cg_home"
cg_log="$cg_dir/log"; cg_bin="$cg_dir/bin"; mkdir -p "$cg_bin"
cp "$fx/look-count/gh" "$cg_bin/gh"; chmod +x "$cg_bin/gh"
cg_env() { SIPNSHIP_HOME="$cg_home" LOOK_LOG="$cg_log" LOOK_FIXTURES="$fx/look-count" PATH="$cg_bin:$PATH" "$@"; }
: > "$cg_log"
cg_a=$(cg_env cond_get api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')
cg_b=$(cg_env cond_get api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')
eq "the same read repeated from a later look answers the same both times" "branch41 branch41" "$cg_a $cg_b"
eq "...and GitHub is still asked each time, once changed and once not" "2" "$(grep -c "pulls/41" "$cg_log")"
eq "a kept answer survives only under the plugin's home folder, outside any one look's own folder" "0" "$(find "$cg_home/look-cache" -mindepth 1 2>/dev/null | wc -l | tr -d ' ')"
: > "$cg_log"
cg_c=$(cg_env cond_get api 'repos/{owner}/{repo}/pulls/41' --jq '.title')
eq "a different --jq keeps its own answer, kept from gh's own already-filtered output, not a kept answer re-filtered with no jq on the machine" "$(printf 'Change 41\thttps://github.com/maya/rooftop-garden/pull/41')" "$cg_c"
eq "with no gh at all, and nothing kept yet, it fails like a plain call rather than hanging or crashing" "rc=1" "$(SIPNSHIP_HOME="$cg_dir/empty" PATH=/nonexistent cond_get api x 2>/dev/null; echo "rc=$?")"
cg_lc_dir=$(mktemp -d); mkdir -p "$cg_lc_dir/cache"; : > "$cg_lc_dir/log"
cg_lc_env() { LOOK_LOG="$cg_lc_dir/log" LOOK_FIXTURES="$fx/look-count" SIPNSHIP_REAL_GH="$fx/look-count/gh" SIPNSHIP_LOOK_CACHE="$cg_lc_dir/cache" SIPNSHIP_HOME="$cg_home" PATH="$root/scripts/drive/look-gh:$PATH" "$@"; }
cg_lc_env sh "$root/scripts/drive/look-gh/gh" api 'repos/{owner}/{repo}/pulls/42' --jq '.head.ref' >/dev/null
cg_lc_env cond_get api 'repos/{owner}/{repo}/pulls/42' --jq '.title' >/dev/null
eq "inside a real look, cond_get's own read still shares that look's own cache with a plain gh api call to the same request" "call cached" "$(cut -f5 "$cg_lc_dir/log" | tr '\n' ' ' | sed 's/ $//')"
# A look reads only what changed (#4779): a plain read is asked for only if it changed since it was last read, in any look.
. "$root/scripts/drive/look-across-lib.sh"
eq "a plain read may be asked for only if it changed" "yes yes" "$(look_across api 'repos/{owner}/{repo}/issues/42/comments?per_page=100' --jq '.[].body') $(look_across api 'repos/{owner}/{repo}/pulls?state=open&per_page=100')"
eq "not one that names its own headers or cache, asks for every page, or asks since a time" "no no no no" "$(look_across api x --include) $(look_across api x --cache 9s) $(look_across api x --paginate) $(look_across api 'repos/{owner}/{repo}/issues/comments?since=2026-11-28T08:00:00Z&per_page=100')"
la_dir=$(mktemp -d); : > "$la_dir/log"
la_gh() { la_look=$1; shift; mkdir -p "$la_dir/$la_look"; SIPNSHIP_HOME="$la_dir/home" LOOK_LOG="$la_dir/log" LOOK_FIXTURES="$fx/look-count" SIPNSHIP_REAL_GH="$fx/look-count/gh" SIPNSHIP_LOOK_CACHE="$la_dir/$la_look" sh "$root/scripts/drive/look-gh/gh" "$@"; }
la_a=$(la_gh one api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')
la_b=$(la_gh two api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref')
eq "a later look is answered the same, and GitHub says unchanged, which is no call" "branch41 branch41 call same" "$la_a $la_b $(cut -f5 "$la_dir/log" | tr '\n' ' ' | sed 's/ $//')"
eq "an unchanged answer never enters the look's cache, where a plain read would be handed it empty" "0" "$(find "$la_dir/two" -type f ! -name 'seen-*' | wc -l | tr -d ' ')"
eq "an empty answer prints nothing, as gh does" "0 0" "$(la_gh one api 'repos/{owner}/{repo}/issues/5/events' | wc -c | tr -d ' ') $(la_gh two api 'repos/{owner}/{repo}/issues/5/events' | wc -c | tr -d ' ')"
printf '#!/bin/sh\nprintf "HTTP/2.0 403 Forbidden\\r\\n\\r\\n"; echo "{\\"message\\":\\"rate limit\\"}"; echo "gh: rate limit (HTTP 403)" >&2; exit 1\n' > "$la_dir/refusing"; chmod +x "$la_dir/refusing"
la_out=$(SIPNSHIP_HOME="$la_dir/home" SIPNSHIP_REAL_GH="$la_dir/refusing" SIPNSHIP_LOOK_CACHE="$la_dir/one" sh "$root/scripts/drive/look-gh/gh" api 'repos/{owner}/{repo}/pulls/99' 2>"$la_dir/err"; echo "rc=$?")
eq "a refusal is handed on as gh said it, so a spent hour is never read as a missing issue" '{"message":"rate limit"}|rc=1|1' "$(printf '%s' "$la_out" | tr '\n' '|')|$(grep -c 'HTTP 403' "$la_dir/err")"
# The plan names one issue's comments the way the rest of a wake does (#5877): one page where one page holds them.
op_u='repos/{owner}/{repo}/issues/42/comments?per_page=100'
op_said() { ( COMMENT_COUNTS=$(printf '42\t12\t\n43\t140\twaiting'); . "$root/scripts/drive/issue-reads-lib.sh"; plan_gh_run() { printf '%s\n' "$*"; }; gh "$@" ); }
eq "a short thread asked for in every page is asked as its one page" "api $op_u&page=1 --jq .[]" "$(op_said api --paginate "$op_u" --jq '.[]')"
eq "a plain read names its page the same way" "api $op_u&page=1" "$(op_said api "$op_u")"
eq "a long thread, or one with no count, still reads every page" "api --paginate repos/{owner}/{repo}/issues/43/comments?per_page=100|api --paginate repos/{owner}/{repo}/issues/44/comments?per_page=100" \
  "$(op_said api --paginate 'repos/{owner}/{repo}/issues/43/comments?per_page=100')|$(op_said api --paginate 'repos/{owner}/{repo}/issues/44/comments?per_page=100')"
eq "a comment posted is sent as it is" "api -X POST $op_u -f body=Hello" "$(op_said api -X POST "$op_u" -f body=Hello)"
eq "one list gives each thread's comment count and the issues waiting on the builder" "43 |140" \
  "$( . "$root/scripts/drive/issue-reads-lib.sh"; . "$root/scripts/drive/comments-page-lib.sh"; gh() { printf '42\t12\t\n43\t140\twaiting\n'; }; plan_open_threads; printf '%s|' "$PLAN_WAITING"; printf '%s\n' "$COMMENT_COUNTS" | awk -F'\t' '$1 == 43 { print $2 }')"
# One whole look, counted by script and by kind against the stand-in (tests/look-count.sh): measured 62 calls with
# the shared reads off and 46 with them on, the drive issue's 15 reads down to 7. Publishing reads the drive issue's two
# pages afresh (#7381), since a round posted while the look ran must be the one it edits: 8, the newest page three times.
lk_dir=$(mktemp -d)
lk_out=$(timeout 900 sh "$root/tests/look-count.sh" "$lk_dir" 2>/dev/null)
eq "a look answers repeated reads from its own folder" "yes" "$(printf '%s\n' "$lk_out" | sed -n 's/^calls: [0-9]* (answered from the look.s own reads: \([0-9]*\))$/\1/p' | awk '{ print ($1 > 0) ? "yes" : "no" }')"
eq "...the drive issue's newest page is read three times: by the look, afresh before the round is posted (#7381) and after, not five" "3" "$(awk -F'\t' '$3 ~ /issues\/900\/comments\?per_page=100&page=2$/ && $5 == "call"' "$lk_dir/log" | wc -l | tr -d ' ')"
eq "...the drive issue and its comments are at most 8 calls of the look" "yes" "$(printf '%s\n' "$lk_out" | awk -F'\t' '$1 == "kind" && $2 == "the drive issue and its comments" { print ($3 <= 8) ? "yes" : "no" }')"
eq "...and the look still publishes its round and starts what was asked" "1 1" "$(grep -c '^published: Published the round on #900' "$lk_dir/out") $(grep -c '^start: 1 request' "$lk_dir/out")"
eq "...and leaves no kept answer behind" "0" "$(find "$lk_dir/home/.sipnship/look-cache" -mindepth 1 2>/dev/null | wc -l | tr -d ' ')"
eq "...a red change's comments are read once by the fix-owed look, not once a question" "1" "$(awk -F'\t' '$1 == "fix-owed" && $3 ~ /issues\/42\/comments/ && $5 == "call"' "$lk_dir/log" | wc -l | tr -d ' ')"
eq "a set drive token is the look's sign-in, and an unset one leaves the builder's" "tok|" "$(printf '#!/bin/sh\nprintf "%%s" "${GH_TOKEN:-}"\n' > "$lc_dir/tokgh"; chmod +x "$lc_dir/tokgh"; SIPNSHIP_DRIVE_TOKEN=tok SIPNSHIP_REAL_GH="$lc_dir/tokgh" sh "$root/scripts/drive/look-gh/gh" auth status; printf '|'; (unset SIPNSHIP_DRIVE_TOKEN GH_TOKEN; SIPNSHIP_REAL_GH="$lc_dir/tokgh" sh "$root/scripts/drive/look-gh/gh" auth status))"
. "$root/scripts/drive/look-kept-lib.sh"
eq "a kept answer is handed back only while the project has not moved, and not for long" "yes no no no" "$(printf 'a|b\t1000\nrows\n' > "$lc_dir/kept"; printf '%s %s %s %s' "$(look_kept_fresh "$lc_dir/kept" 'a|b' 1100)" "$(look_kept_fresh "$lc_dir/kept" 'a|c' 1100)" "$(look_kept_fresh "$lc_dir/kept" 'a|b' 9000)" "$(look_kept_fresh "$lc_dir/kept" '' 1100)")"
eq "a list asked since the same number of hours ago is the same request a look later" "yes" "$(k1=$(look_kept_key 1796000000 api 'repos/{owner}/{repo}/issues/comments?since=2026-11-28T08:00:07Z&per_page=100'); s=$(date -u -d '2026-11-28T08:00:07Z' +%s); k2=$(look_kept_key 1796001200 api "repos/{owner}/{repo}/issues/comments?since=$(date -u -d "@$((s + 1200))" +%Y-%m-%dT%H:%M:%SZ)&per_page=100"); [ "$k1" = "$k2" ] && echo yes)"
# recent_since starts its window at the top of an hour, so its age is some minutes past the window: either side of the half hour and of the hour it is still the same request.
eq "a window from the start of its hour is the same request past the half hour and into the next hour" "yes" "$(a=$(look_kept_key 1795998540 api 'repos/{owner}/{repo}/issues/comments?since=2026-11-29T08:00:00Z&per_page=100'); b=$(look_kept_key 1795998660 api 'repos/{owner}/{repo}/issues/comments?since=2026-11-29T08:00:00Z&per_page=100'); c=$(look_kept_key 1796000460 api 'repos/{owner}/{repo}/issues/comments?since=2026-11-29T09:00:00Z&per_page=100'); [ "$a" = "$b" ] && [ "$a" = "$c" ] && echo yes || echo "no: $a $b $c")"
eq "the sighting notes' read is the same request whatever time it reads from (#5702)" "yes" "$(k1=$(look_kept_key 1796000000 api 'repos/{owner}/{repo}/issues/comments?since=2026-10-01T08:00:00Z&sort=updated&direction=desc&per_page=100'); k2=$(look_kept_key 1796001200 api 'repos/{owner}/{repo}/issues/comments?since=2026-11-30T07:00:00Z&sort=updated&direction=desc&per_page=100'); [ "$k1" = "$k2" ] && echo yes)"
eq "a read a script asks to cache itself is the same request as the one without (#5993)" "yes" "$([ "$(look_key api --cache 60s 'repos/{owner}/{repo}/issues?state=open&per_page=100' --jq .x)" = "$(look_key api 'repos/{owner}/{repo}/issues?state=open&per_page=100')" ] && echo yes || echo no)"
# A window cut to the hour (recent_since) is the same request on both sides of a half hour and of an hour (#6015).
lk_win() { date -u -d "@$(( ($1 - 86400) / 3600 * 3600 ))" +%Y-%m-%dT%H:%M:%SZ; }
lk_k() { look_kept_key "$1" api "repos/{owner}/{repo}/issues/comments?since=$(lk_win "$1")&per_page=100"; }
lk_h=1795996800
eq "a window cut to the hour is the same request just before and just after a half hour, and an hour" "yes yes yes" "$([ "$(lk_k $((lk_h + 1790)))" = "$(lk_k $((lk_h + 1810)))" ] && echo yes || echo no) $([ "$(lk_k $((lk_h + 3590)))" = "$(lk_k $((lk_h + 3610)))" ] && echo yes || echo no) $([ "$(lk_k $((lk_h + 10)))" = "$(lk_k $((lk_h + 3500)))" ] && echo yes || echo no)"
eq "...and a longer window is still another request" "no" "$([ "$(lk_k $((lk_h + 10)))" = "$(look_kept_key $((lk_h + 10)) api "repos/{owner}/{repo}/issues/comments?since=$(lk_win $((lk_h + 10 - 7200)))&per_page=100")" ] && echo yes || echo no)"
# One look has one clock (#6956): a script cuts its window from one reading and the kept answer is named from a later one, so
# an hour turning between them named the same list by an hour more and read it again. The clock is fixed on each side here.
. "$root/scripts/drive/taken-lib.sh"
# lk_look BEGAN ASKED NAMED: the name a look begun at BEGAN gives the comment list whose window a script cuts at ASKED and which is named at NAMED.
lk_look() { mkdir -p "$lc_dir/clock"; echo "$1" > "$lc_dir/clock/now"; ( SIPNSHIP_LOOK_CACHE="$lc_dir/clock"; look_kept_key "$3" api "repos/{owner}/{repo}/issues/comments?since=$(recent_since "$2")&per_page=100" ); }
lk_one=$(lk_look $((lk_h + 10)) $((lk_h + 10)) $((lk_h + 10)))
eq "a look the hour turns in, between cutting the window and naming it, finds the answer the look before kept" "yes yes" "$([ "$(lk_look $((lk_h + 3590)) $((lk_h + 3590)) $((lk_h + 3610)))" = "$lk_one" ] && echo yes || echo no) $([ "$(lk_look $((lk_h + 3590)) $((lk_h + 3610)) $((lk_h + 3610)))" = "$lk_one" ] && echo yes || echo no)"
eq "...every script of one look asks from the same time, either side of the hour" "$(SIPNSHIP_LOOK_CACHE="$lc_dir/clock"; recent_since $((lk_h + 3590)))" "$(SIPNSHIP_LOOK_CACHE="$lc_dir/clock"; recent_since $((lk_h + 3610)))"
eq "...and a look keeps the time it began for them" "yes" "$( (unset SIPNSHIP_LOOK_CACHE; PATH="$fx/look-count:$PATH"; SIPNSHIP_HOME="$lc_dir/home-6956"; look_cache_begin "$root/scripts/drive"; lk_n=$(cat "$SIPNSHIP_LOOK_CACHE/now" 2>/dev/null); look_cache_end; case "$lk_n" in ''|*[!0-9]*) echo no ;; *) echo yes ;; esac) )"
# Two scripts of one look asking the same request at once: one real call, counted once (#6015).
pr_dir=$(mktemp -d); mkdir -p "$pr_dir/cache"
cat > "$pr_dir/gh" <<'FAKE'
#!/bin/sh
# A slow gh with gh's own cache: the answer is kept only when the call ends.
if [ -f "$XDG_CACHE_HOME/answer" ]; then echo cached >> "$PR_LOG"; cat "$XDG_CACHE_HOME/answer"; exit 0; fi
echo call >> "$PR_LOG"; sleep 2; mkdir -p "$XDG_CACHE_HOME"; echo rows > "$XDG_CACHE_HOME/answer"; echo rows
FAKE
chmod +x "$pr_dir/gh"
pr_gh() { LOOK_HOLD_SAY=1 PR_LOG="$pr_dir/log" SIPNSHIP_HOME="$pr_dir/home" LOOK_ACROSS=off SIPNSHIP_REAL_GH="$pr_dir/gh" SIPNSHIP_LOOK_CACHE="$pr_dir/cache" SIPNSHIP_LOOK_BUDGET_LIB="$root/hooks/scripts/budget-rest-lib.sh" SIPNSHIP_BUDGET_LOG="$pr_dir/budget" sh "$root/scripts/drive/look-gh/gh" "$@"; }
: > "$pr_dir/log"; : > "$pr_dir/budget"
for pr_i in 1 2 3 4; do ( pr_gh api 'repos/{owner}/{repo}/issues/7/comments?per_page=100' --jq ".[$pr_i]" > "$pr_dir/out$pr_i" 2>/dev/null ) & done; wait
eq "four reads of one request at once are one real call, counted once, and each is answered" "1 3 1 4" "$(grep -c '^call$' "$pr_dir/log") $(grep -c '^cached$' "$pr_dir/log") $(grep -c "${pr_tab:-	}drive\$" "$pr_dir/budget") $(cat "$pr_dir"/out[1-4] | grep -c '^rows$')"
eq "...and nothing is left held" "0" "$(find "$pr_dir/cache" -name '*.hold' | wc -l | tr -d ' ')"
eq "...and the ones that waited are noted for the look to say" "yes" "$(grep -q 'a read waited [0-9]*s for another script of this look' "$pr_dir/cache/waited" 2>/dev/null && echo yes || echo no)"
# A hold left by a holder that was stopped: an old one is taken over at once, one with no time inside after one wait.
pr_left() { pr_seen=$(find "$pr_dir/cache" -name 'seen-*' ! -name '*.hold' | head -n 1); rm -f "$pr_seen" "$pr_dir/cache"/b-*/answer; if [ -n "$1" ]; then echo "$1" > "$pr_seen.hold"; else : > "$pr_seen.hold"; fi; : > "$pr_dir/log"; : > "$pr_dir/budget"; }
pr_timed() { pr_s=$(date +%s); pr_gh api 'repos/{owner}/{repo}/issues/7/comments?per_page=100' > "$pr_dir/out1" 2>/dev/null; pr_e=$(date +%s); printf '%s %s %s %s' "$([ $((pr_e - pr_s)) -le "$1" ] && echo quick || echo "slow: $((pr_e - pr_s))s")" "$(grep -c '^call$' "$pr_dir/log")" "$(grep -c "drive\$" "$pr_dir/budget")" "$(find "$pr_dir/cache" -name '*.hold*' | wc -l | tr -d ' ')"; }
sed -i 's/sleep 2; //' "$pr_dir/gh"
pr_left "$(( $(date +%s) - 1000 ))"
eq "a hold left by a holder that was stopped costs the next read no wait (under two seconds), one call, and is gone afterwards" "quick 1 1 0" "$(pr_timed 2)"
pr_left ""
eq "...and one with no time inside costs the one wait, then is taken over and gone" "quick 1 1 0" "$(LOOK_HOLD_WAIT=1; export LOOK_HOLD_WAIT; pr_timed 4)"
rm -rf "$pr_dir"
# The same pass is noted once a day: the second says nothing new (#5668).
wp_dir=$(mktemp -d); mkdir -p "$wp_dir/bin" "$wp_dir/proj"; : > "$wp_dir/log"; cp "$fx/look-count/gh" "$wp_dir/bin/gh"; chmod +x "$wp_dir/bin/gh"
wp() ( cd "$wp_dir/proj" && HOME="$wp_dir" SIPNSHIP_HOME="$wp_dir/.sipnship" LOOK_LOG="$wp_dir/log" LOOK_FIXTURES="$fx/look-count" PATH="$wp_dir/bin:$PATH" sh "$root/scripts/drive/wake-passed.sh" "$1" garden-laptop 2>/dev/null )
wp_one=$(wp runner-wake-busy); wp_two=$(wp runner-wake-busy); wp_three=$(wp check-failed)
eq "a pass that says what the last note said is not posted again, a new one is" "1 1 1 2" "$(printf '%s\n' "$wp_one" | grep -c '^Recorded on #900') $(printf '%s\n' "$wp_two" | grep -c '^The last note on #900 already says this') $(printf '%s\n' "$wp_three" | grep -c '^Recorded on #900') $(awk -F'\t' '$2 == "POST" && $3 ~ /issues\/900\/comments/' "$wp_dir/log" | wc -l | tr -d ' ')"
# The look's own calls, counted by kind too (#3186), so Cost shows the drive beside check polling, the queue and
# the coordinator: a real call counted once, whatever --jq reads it with the second time; a write counted every
# time, never cached; the budget's own free reading never counted; nothing counted outside a look.
tab=$(printf '\t')
budget_log="$lc_dir/budget-history.txt"
lc_gh_budget() { SIPNSHIP_HOME="$lc_dir/home-gh" LOOK_LOG="$lc_dir/log" LOOK_FIXTURES="$fx/look-count" SIPNSHIP_REAL_GH="$fx/look-count/gh" SIPNSHIP_LOOK_CACHE="$lc_dir/cache3" SIPNSHIP_LOOK_BUDGET_LIB="$root/hooks/scripts/budget-rest-lib.sh" SIPNSHIP_BUDGET_LOG="$budget_log" sh "$root/scripts/drive/look-gh/gh" "$@"; }
mkdir -p "$lc_dir/cache3"
: > "$budget_log"
lc_gh_budget api 'repos/{owner}/{repo}/pulls/41' --jq '.head.ref' >/dev/null
lc_gh_budget api 'repos/{owner}/{repo}/pulls/41' --jq '.title' >/dev/null
eq "a real read is counted once by kind, whatever --jq reads it with the second time" "1" "$(grep -c "^C${tab}[0-9][0-9]*${tab}drive\$" "$budget_log")"
: > "$budget_log"
lc_gh_budget api -X POST 'repos/{owner}/{repo}/issues/900/comments' -f body=Proposed >/dev/null
lc_gh_budget api -X POST 'repos/{owner}/{repo}/issues/900/comments' -f body=Another >/dev/null
eq "a write is counted every time, never cached" "2" "$(grep -c "^C${tab}[0-9][0-9]*${tab}drive\$" "$budget_log")"
: > "$budget_log"
lc_gh_budget api rate_limit >/dev/null
lc_gh_budget api rate_limit >/dev/null
eq "the budget's own free reading is never counted" "0" "$(grep -c "^C${tab}[0-9][0-9]*${tab}drive\$" "$budget_log")"
: > "$budget_log"
(LOOK_ACROSS=off; export LOOK_ACROSS; lc_gh_budget api graphql -f query=x >/dev/null)
eq "the board's one GraphQL read is counted too" "1" "$(grep -c "^C${tab}[0-9][0-9]*${tab}drive\$" "$budget_log")"
: > "$budget_log"
LOOK_LOG="$lc_dir/log" SIPNSHIP_REAL_GH="$fx/look-count/gh" SIPNSHIP_LOOK_CACHE="$lc_dir/gone" SIPNSHIP_LOOK_BUDGET_LIB="$root/hooks/scripts/budget-rest-lib.sh" SIPNSHIP_BUDGET_LOG="$budget_log" sh "$root/scripts/drive/look-gh/gh" api 'repos/{owner}/{repo}/pulls/41' >/dev/null
eq "outside a look nothing is counted" "0" "$(grep -c "^C${tab}[0-9][0-9]*${tab}drive\$" "$budget_log")"
# The whole look above (lk_dir): every real call the stand-in made, but the budget's own free reading, is counted
# by kind in the look's own history file, which drive/spend-send.sh posts to the service next tick.
lk_budget="$lk_dir/home/.sipnship/gh-budget-history.txt"
lk_expected=$(awk -F'\t' '$5 == "call" && $3 != "rate_limit" { n++ } END { print n + 0 }' "$lk_dir/log")
eq "the whole look's own real calls are all counted by kind, as many as it made" "yes" "$([ "$lk_expected" -gt 0 ] && [ "$(grep -c "${tab}drive\$" "$lk_budget")" = "$lk_expected" ] && echo yes || echo "no: expected $lk_expected, counted $(grep -c "${tab}drive\$" "$lk_budget" 2>/dev/null)")"

# The same look taken again a wake later, over the same home folder: what did not change is not a call. Last, since
# it writes the first look's log afresh.
la_again=$(timeout 900 sh "$root/tests/look-count.sh" "$lk_dir" 2>/dev/null | sed -n 's/^calls: \([0-9]*\) .*/\1/p')
eq "a second look over an unchanged project makes fewer than 8 calls (measured 6, against 57 for a first look, #5668)" "yes" "$([ "${la_again:-99}" -lt 8 ] && echo yes || echo "no: ${la_again:-none}")"
eq "...and reads neither the board nor the open issue and comment lists" "0" "$(awk -F'\t' '$5 == "call" && $2 == "GET" && ($3 ~ /issues\/comments\?since=/ || $3 ~ /issues\?state=open&per_page=100$/) || $5 == "call" && $3 == "graphql"' "$lk_dir/log" | wc -l | tr -d ' ')"
eq "...and still publishes, asks for the same fix agent and starts what was asked" "1 1 1" "$(grep -c '^published: ' "$lk_dir/out") $(grep -c '^fix agents owed: 42' "$lk_dir/out") $(grep -c '^start: 1 request' "$lk_dir/out")"

# A finished run's jobs are read once and kept for the next look, whichever reader asks (#3870): one answer, filtered two ways.
rj_dir=$(mktemp -d); rj_calls="$rj_dir/calls"; : > "$rj_calls"
rj_out=$( (cd "$rj_dir" && . "$root/scripts/drive/plan-read-lib.sh"
  gh() { echo call >> "$rj_calls"; printf 'failure\ttests\nsuccess\tapp\ncancelled\tfull\n'; }
  run_failed_checks "$(printf '5001\tsha1\t100\n')"; main_finished_checks_jobs=$(run_jobs 5001); printf '%s\n' "$main_finished_checks_jobs" | awk -F'\t' -v a=200 '$1 == "failure" || $1 == "success" { print a "\t" $2 "\t" $1 }'
  run_failed_checks "$(printf '5001\tsha1\t100\n')" >/dev/null) )
eq "a run's jobs read for two readers and a later look are one call" "1" "$(wc -l < "$rj_calls" | tr -d ' ')"
eq "...and each reader still gets its own filter of the one answer" "sha1	100	tests|200	tests	failure|200	app	success" "$(printf '%s' "$rj_out" | tr '\n' '|')"
: > "$rj_calls"
eq "a failed read keeps nothing, so the next one asks again" "2" "$( (cd "$rj_dir" && . "$root/scripts/drive/plan-read-lib.sh"; gh() { echo call >> "$rj_calls"; return 1; }; run_jobs 6002 >/dev/null; run_jobs 6002 >/dev/null; wc -l < "$rj_calls" | tr -d ' ') )"
