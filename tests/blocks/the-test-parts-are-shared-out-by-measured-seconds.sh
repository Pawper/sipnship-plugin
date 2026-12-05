section 'the test parts are shared out by measured seconds'
so_d=$(mktemp -d)
printf '# parts\nbeds a\nbeds b\nbeds c\nbeds d\nwet e\n' > "$so_d/parts.txt"
printf '!parts plugin beds=cd plugin && sh tests/run.sh --part beds; wet=cd plugin && sh tests/run.sh --part wet\n' > "$so_d/classes.txt"
printf '2024-01-01T00:00:00.1Z time  a: 40s (limit 60s)\ntime  b: 10s (limit 60s)\ntime  c: 30s (limit 60s)\ntime  d: 20s (limit 60s)\ntime  e: 1s (limit 60s)\n' > "$so_d/log"
if command -v node >/dev/null 2>&1; then
  node "$root/tests/share-out.mjs" read "$so_d/log" > "$so_d/seconds.txt"
  eq "the times are read from a run's own lines, longest first" "40 a" "$(head -n 1 "$so_d/seconds.txt" | tr -d '\r')"
  printf 'a | b\n' > "$so_d/together.txt"
  so_out=$(node "$root/tests/share-out.mjs" share --seconds "$so_d/seconds.txt" --parts "$so_d/parts.txt" --classes "$so_d/classes.txt" --together "$so_d/together.txt" --pin none --write)
  eq "the jobs come out within a block of an even share" "beds=51 wet=50" "$(printf '%s\n' "$so_out" | sed -n 's/^!length //p' | tr -d '\r')"
  eq "a block that leans on a neighbour stays with it" "yes" "$([ "$(grep -E ' a$' "$so_d/parts.txt" | cut -d' ' -f1)" = "$(grep -E ' b$' "$so_d/parts.txt" | cut -d' ' -f1)" ] && echo yes || echo no)"
  eq "every block is still in a part" "5" "$(grep -vc '^#' "$so_d/parts.txt")"
fi
