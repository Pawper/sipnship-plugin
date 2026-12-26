section 'held changes are worked out again only when something changed'
# ahead_held_changes reads the open changes each time and works out which are held only when a read differs, so a hold
# added while a batch is being put together is still seen (Maya's rooftop-garden app).
hc_d=$(mktemp -d)
hc_do() {
  ( . "$root/templates/scripts/ci/queue/ahead-blocks.sh"; flaky_dir=$hc_d
    gh() { cat "$hc_d/rows"; }
    held_reason() { echo x >> "$hc_d/worked"; case "$1" in *queue:hold*) echo held ;; esac; }
    ahead_held_changes "$1" )
}
hc_u=$(printf '\037')
printf '7%sabc%squeue:hold%sbeds\n8%sdef%s%spath\n' "$hc_u" "$hc_u" "$hc_u" "$hc_u" "$hc_u" "$hc_u" > "$hc_d/rows"; : > "$hc_d/worked"
eq "the held one is told, not to itself, and the second asker works nothing out again" "7 abc||2" \
  "$(hc_do 8 | tr '\t' ' ')|$(hc_do 7)|$(grep -c . "$hc_d/worked")"
printf '7%sabc%squeue:hold%sbeds\n8%sdef%squeue:hold%spath\n' "$hc_u" "$hc_u" "$hc_u" "$hc_u" "$hc_u" "$hc_u" > "$hc_d/rows"
eq "a hold added since is seen at the next ask" "8 def" "$(hc_do 7 | tr '\t' ' ')"
eq "the repository and the template work it out alike" "same" "$(cmp -s "$root/../scripts/ci/queue/ahead-blocks.sh" "$root/templates/scripts/ci/queue/ahead-blocks.sh" && echo same)"
rm -rf "$hc_d"
