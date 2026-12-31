section 'a placeholder design path is never read as an area (drive, #7067)'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/disjoint-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
# Maya's rooftop-garden app: two ready issues each say their design comes first, at the placeholder path as written.
pp_a=$(body_paths 'The design comes first, at specs/NNN-name, then the bed board.')
pp_b=$(body_paths 'Write the watering story at specs/NNN-name/plan.md before building.')
eq "the placeholder names no path" "" "$pp_a"
eq "the placeholder with a file under it names no path" "" "$pp_b"
eq "a real folder is still read as the folder" "specs/031-beds/" "$(body_paths 'See specs/031-beds for the design.')"
pp_t=$(printf '\t')
pp_units=$(plan_units "$(printf '1\tShow the last watering\t\n2\tTint the beds\t\n')" "")
eq "two issues that share only the placeholder are not one unit" "2" "$(printf '%s\n' "$pp_units" | grep -c '^unit')"
pp_real=$(plan_units "$(printf '1\tShow the last watering\tspecs/031-beds/\n2\tTint the beds\tspecs/031-beds/\n')" "")
eq "two issues on one real folder are still one unit" "1" "$(printf '%s\n' "$pp_real" | grep -c "^unit${pp_t}1 2${pp_t}")"
