section 'a closes pass that could not read the open changes says it could not check (#7204)'
# Maya's rooftop-garden app. The list of open changes could not be read; the pass must not say every one names an issue.
cp_w=$(mktemp -d); mkdir -p "$cp_w/bin"
cat > "$cp_w/bin/gh" <<'GHEOF'
#!/bin/sh
[ "${GH_FAKE:-}" = ok ] && exit 0
echo "HTTP 502" >&2; exit 1
GHEOF
chmod +x "$cp_w/bin/gh"
cp_bad=$(cd "$cp_w" && PATH="$cp_w/bin:$PATH" CLOSES_PASS_SCRATCH="$cp_w/s" sh "$root/scripts/drive/closes-pass.sh" 2>&1)
eq "a failed read says the pass could not check" "1" "$(printf '%s\n' "$cp_bad" | grep -c 'could not check')"
eq "and never says every change names an issue" "0" "$(printf '%s\n' "$cp_bad" | grep -c 'every open pull request names')"
cp_ok=$(cd "$cp_w" && GH_FAKE=ok PATH="$cp_w/bin:$PATH" CLOSES_PASS_SCRATCH="$cp_w/s" sh "$root/scripts/drive/closes-pass.sh" 2>&1)
eq "an empty list that was read says every change names an issue" "1" "$(printf '%s\n' "$cp_ok" | grep -c 'every open pull request names')"
rm -rf "$cp_w"
