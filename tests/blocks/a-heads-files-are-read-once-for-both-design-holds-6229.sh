section 'a change'"'"'s files are read once for the batch check and the design hold (6229)'
# Maya's rooftop-garden app: the watering-schedule change is checked twice in a round for a design to read; the second
# check takes the first's answer. gh is a stand-in that counts its calls.
fd_q="$root/templates/scripts/ci/queue"; fd_dir=$(mktemp -d)
fd_do() {
  ( . "$fd_q/held.sh"; flaky_dir=$fd_dir; calls="$fd_dir/calls"
    pr_field() { [ "$2" = 2 ] && printf '%s\n' "${fd_sha-abc123}"; }
    gh() { echo x >> "$calls"; printf 'specs/watering/spec.md\036+Water the beds at dawn\n'; }
    eval "$1" )
}
eq "the second read of the same head is answered from the first" "1" \
  "$(fd_do 'pr_design_files 7 >/dev/null; pr_design_files 7 >/dev/null; wc -l < "$calls" | tr -d " "')"
rm -f "$fd_dir/calls" "$fd_dir"/design-files-*
eq "a new head is read again" "2" \
  "$(fd_do 'pr_design_files 7 >/dev/null; fd_sha=def456; pr_design_files 7 >/dev/null; wc -l < "$calls" | tr -d " "')"
rm -f "$fd_dir/calls" "$fd_dir"/design-files-*
eq "a head the round has not read is never kept" "2" \
  "$(fd_sha= fd_do 'pr_design_files 7 >/dev/null; pr_design_files 7 >/dev/null; wc -l < "$calls" | tr -d " "')"
eq "the batch check and the design hold both ask it" "1 1" \
  "$(grep -c 'pr_design_files "' "$fd_q/batch-held.sh") $(grep -c 'pr_design_files "' "$fd_q/held.sh")"
rm -rf "$fd_dir"
