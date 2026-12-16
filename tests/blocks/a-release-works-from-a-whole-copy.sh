section 'a release works from a whole copy (4620)'
# A job that fetched only part of the repository leaves a partial copy in the runner's shared folder; a release
# that pushes from it goes back to the repository for a missing file and is refused. The release looks first, and
# says this case in its own words, never as a refused key or a protected branch. Maya's rooftop-garden app is the sample.
wc_whole="$root/../scripts/release-whole.sh"; wc_push="$root/../scripts/release-push.sh"; wc_red="$root/../scripts/release-red.sh"
if [ -f "$wc_whole" ] && [ -f "$wc_push" ] && [ -f "$wc_red" ]; then
wc_dir=$(mktemp -d); wc_src=$wc_dir/garden
(
  set -e
  git init -q -b main "$wc_src"
  git -C "$wc_src" config uploadpack.allowFilter true
  git -C "$wc_src" config uploadpack.allowAnySHA1InWant true
  mkdir -p "$wc_src/plugin"; printf 'tomatoes\n' > "$wc_src/plugin/beds.txt"; printf 'basil\n' > "$wc_src/plugin/herbs.txt"
  git -C "$wc_src" add -A
  git -C "$wc_src" -c user.name=Maya -c user.email=maya@example.com commit -q -m "Plant the first beds"
) >/dev/null 2>&1
git clone -q "file://$wc_src" "$wc_dir/whole" >/dev/null 2>&1
git clone -q --filter=blob:none --no-checkout "file://$wc_src" "$wc_dir/partial" >/dev/null 2>&1
wc_say() { ( sh "$wc_whole" "$1" 2>&1; echo "rc=$?" ); }
wc_a=$(wc_say "$wc_dir/whole")
eq "a whole copy is let through" "yes yes" "$(printf '%s\n' "$wc_a" | grep -q '^rc=0' && echo yes) $(printf '%s\n' "$wc_a" | grep -q 'is whole' && echo yes)"
wc_b=$(wc_say "$wc_dir/partial")
eq "a copy fetched in part stops the release, in plain words, before any push" "yes yes" "$(printf '%s\n' "$wc_b" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$wc_b" | grep -q 'only partly there' && echo yes)"
eq "and says the key and the branch are fine, never that they were refused" "yes 0" "$(printf '%s\n' "$wc_b" | grep -q 'publishing key and the branch are fine' && echo yes) $(printf '%s\n' "$wc_b" | grep -ci 'protected\|refused')"
# A copy that lost a file of plugin/ without being marked partial is caught by the missing file itself.
mkdir -p "$wc_dir/lost"; git init -q -b main "$wc_dir/lost" >/dev/null 2>&1
( cd "$wc_dir/lost" && mkdir plugin && printf 'sunflowers\n' > plugin/roof.txt && git add -A && git -c user.name=Maya -c user.email=maya@example.com commit -q -m "Add the roof" ) >/dev/null 2>&1
wc_loose=$(git -C "$wc_dir/lost" rev-parse HEAD:plugin/roof.txt)
rm -f "$wc_dir/lost/.git/objects/$(printf '%s' "$wc_loose" | cut -c1-2)/$(printf '%s' "$wc_loose" | cut -c3-)"
wc_d=$(wc_say "$wc_dir/lost")
eq "a copy missing a file of plugin/ stops the release too" "yes yes" "$(printf '%s\n' "$wc_d" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$wc_d" | grep -q 'only partly there' && echo yes)"
# The push's own refusal for this case names it, and never the key or a protected branch.
mkdir -p "$wc_dir/bin"
printf '#!/bin/sh\nif [ "$1" = push ]; then echo "fatal: unable to access x: 403" >&2; echo "fatal: could not fetch abc123 from promisor remote" >&2; exit 1; fi\nexec "$REAL_GIT" "$@"\n' > "$wc_dir/bin/git"
chmod +x "$wc_dir/bin/git"
wc_e=$( ( cd "$wc_dir/whole" && REAL_GIT=$(command -v git) PATH="$wc_dir/bin:$PATH" sh "$wc_push" --push-url "$wc_dir/no-such.git" --release HEAD --branch publish 2>&1; echo "rc=$?" ) )
eq "a push that needed a file the copy lacks says so in its own words" "yes yes 0" "$(printf '%s\n' "$wc_e" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$wc_e" | grep -q 'only partly there' && echo yes) $(printf '%s\n' "$wc_e" | grep -ci 'may be refused')"
# The issue the failed release opens says the same.
eq "the issue says the machine held only part of the repository, and the key is fine" "yes yes" "$( ( RELEASE_RED_SOURCE_ONLY=yes; . "$wc_red"; release_red_body plugin-v0.43.274 https://example.test/run/1 partial | grep -q 'held only part of the repository' && echo yes ) ) $( ( RELEASE_RED_SOURCE_ONLY=yes; . "$wc_red"; release_red_body plugin-v0.43.274 https://example.test/run/1 partial | grep -q 'publishing key is fine' && echo yes ) )"
eq "and it never asks for a new key" "0" "$( ( RELEASE_RED_SOURCE_ONLY=yes; . "$wc_red"; release_red_steps partial | grep -ci 'new fine-grained token' ) )"
rm -rf "$wc_dir"
fi
