section 'the hermes drive skill starts everything ready and asks only on a conflict'
hd_skill="$root/skills/hermes-project-drive/SKILL.md"
for w in 'Starting everything' 'claim.sh' 'chosen apart' 'share areas' 'decision is needed' 'red pull request'; do
  eq "the hermes drive skill says: $w" "1" "$(grep -qi "$w" "$hd_skill" && echo 1 || echo 0)"
done
eq "the hermes drive skill never names a command that does not exist" "0" "$(grep -c 'worktrees.sh open' "$hd_skill")"
# The Hermes plugin brings the drive skill itself, and shows as "SipNShip".
hd_py=""
for hd_p in python3 python py; do "$hd_p" -c 'pass' >/dev/null 2>&1 && { hd_py=$hd_p; break; }; done
if [ -z "$hd_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  hd_cases="$root/tests/hermes-skill-cases.py"; ! command -v cygpath >/dev/null 2>&1 || hd_cases=$(cygpath -m "$hd_cases")
  eq "the Hermes plugin brings the drive skill to the builder's Hermes, never to the profile for rounds, and shows as SipNShip" \
    "listed=ok rounds-none=ok older-hermes=ok label=ok command=ok runs=ok" "$("$hd_py" "$hd_cases" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi
