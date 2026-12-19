section 'the hermes drive skill starts everything ready and asks only on a conflict'
hd_skill="$root/skills/hermes-project-drive/SKILL.md"
for w in 'Starting everything' 'claim.sh' 'chosen apart' 'share areas' 'decision is needed' 'red pull request'; do
  eq "the hermes drive skill says: $w" "1" "$(grep -qi "$w" "$hd_skill" && echo 1 || echo 0)"
done
eq "the hermes drive skill never names a command that does not exist" "0" "$(grep -c 'worktrees.sh open' "$hd_skill")"
