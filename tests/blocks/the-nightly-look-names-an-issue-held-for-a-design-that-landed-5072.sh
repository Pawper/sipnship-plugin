section 'the nightly look names an issue still held for a design that has landed or closed (#5072)'
# Maya's rooftop-garden app: three builds were held for the read of a design. The queue frees one the moment its design lands and
# marks that it said so; one it never freed, or whose design was closed, is a hold whose cause ended, and the audit names it.
sh_dir=$(mktemp -d)
cat > "$sh_dir/gh" <<'EOF_FAKE_GH'
#!/bin/sh
case "$*" in
  *"repos/maya/garden/issues?"*"state:ready"*|*"labels=state:ready"*) echo 91; echo 92; echo 93; echo 94 ;;
  *"issues/91/comments"*) echo "Held: this build waits on the read of its design (pull request #301)." ;;
  *"issues/92/comments"*) printf 'Held: this build waits on the read of its design (pull request #302).\nNo longer held.\n<!-- sipnship-design-free-302 -->\n' ;;
  *"issues/93/comments"*) echo "Held: this build waits on the read of its design (pull request #303)." ;;
  *"issues/94/comments"*) echo "Held: this build waits on the read of its design (pull request #304)." ;;
  *"pulls/301"*) echo merged ;;
  *"pulls/302"*) echo merged ;;
  *"pulls/303"*) echo closed ;;
  *"pulls/304"*) echo open ;;
esac
exit 0
EOF_FAKE_GH
chmod +x "$sh_dir/gh"
sh_out=$(PATH="$sh_dir:$PATH" GH_REPO=maya/garden sh "$root/templates/scripts/ci/stale-hold-audit.sh")
eq "a build whose design landed and was never freed is named, and one whose design was closed too" "#91 still waits on the read of its design (pull request #301), which has landed.|#93 still waits on the read of its design (pull request #303), which was closed without landing." "$(printf '%s' "$sh_out" | tr '\n' '|' | sed 's/|$//')"
eq "a build the queue already freed, and one whose design is still open, are left alone" "0" "$(printf '%s\n' "$sh_out" | grep -c -E '#9[24]')"
eq "no project named: nothing said, no failure" "0" "$(PATH="$sh_dir:$PATH" GH_REPO= sh "$root/templates/scripts/ci/stale-hold-audit.sh" | wc -c | tr -d ' ')"
eq "the nightly audit carries it, and the project's own copy is the shipped one" "2 1" "$(grep -c 'stale-hold-audit.sh' "$root/templates/.github/workflows/audit.yml") $(cmp -s "$root/templates/scripts/ci/stale-hold-audit.sh" "$root/../scripts/ci/stale-hold-audit.sh" && echo 1 || echo 0)"
rm -rf "$sh_dir"
