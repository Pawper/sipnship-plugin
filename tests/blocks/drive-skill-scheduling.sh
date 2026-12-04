section 'drive skill scheduling'
drive_sched=$(sed -n '/^## Scheduling/,$p' "$root/skills/project-drive/SKILL.md")
for w in desktop terminal scheduled; do
  eq "drive skill scheduling names the $w way" "1" "$(printf '%s\n' "$drive_sched" | grep -qi "$w" && echo 1 || echo 0)"
done

