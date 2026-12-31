section 'the queue notices a newer release'
# Spec 048, "Noticing": the drain's ten-minute look reads the release the project is on and the newest one, and says
# when they differ. It comes before the checkout, so a project with nothing open is looked at too.
nr_wf="$root/templates/.github/workflows/queue-drain.yml"
nr_dir="$(mktemp -d)"
awk '/^      - name: Notice a newer release/ { f = 1; next } f && /^        run: \|/ { r = 1; next } r && !/^          / { exit } r { print substr($0, 11) }' "$nr_wf" > "$nr_dir/step.sh"
eq "the step comes before the checkout" "yes" "$(awk '/^      - name: Notice a newer release/ { n = NR } /uses: actions\/checkout@/ && !c { c = NR } END { print (n && c && n < c) ? "yes" : "no" }' "$nr_wf")"
eq "it runs on the ten-minute schedule and the service's clock only" "1" "$(grep -c "if: .*github.event.schedule != '7 \*/2 \* \* \*') || inputs.scheduled == 'true' }}" "$nr_wf")"
cat > "$nr_dir/gh" <<'FX'
#!/bin/sh
case "$2" in
  */contents/*) [ -n "$NR_ON" ] || { echo '{"message":"Not Found"}'; exit 1; }; printf '%s\r\n' "$NR_ON" ;;
  */matching-refs/tags/v) [ -n "$NR_NEW" ] || { echo '{"message":"Not Found"}'; exit 1; }; printf 'refs/tags/v%s\n' $NR_NEW ;;
esac
FX
chmod +x "$nr_dir/gh"
nr_run() {
  : > "$nr_dir/out"
  nr_rc=0
  nr_said=$(PATH="$nr_dir:$PATH" NR_ON="$1" NR_NEW="$2" GH_REPO=maya/rooftop-garden GITHUB_OUTPUT="$nr_dir/out" bash --noprofile --norc -eo pipefail "$nr_dir/step.sh" 2>&1) || nr_rc=$?
  printf '%s|%s|%s' "$nr_rc" "$nr_said" "$(cat "$nr_dir/out")"
}
eq "a newer release is said and handed on" "0|A newer release is out: 0.43.100. This project is on 0.43.99.|newer=0.43.100" "$(nr_run 0.43.99 "0.43.100 0.43.99 0.43.9")"
eq "the newest release hands nothing on" "0|This project is on 0.43.100; no newer release is out.|" "$(nr_run 0.43.100 0.43.100)"
eq "an older published release is not a newer one" "0|This project is on 0.43.101; no newer release is out.|" "$(nr_run 0.43.101 0.43.100)"
eq "a project with no record ends green and hands nothing on" "0|No release is recorded for this project yet, or it could not be read.|" "$(nr_run '' 0.43.100)"
eq "a newest release that cannot be read ends green" "0|The newest release could not be read.|" "$(nr_run 0.43.99 '')"
rm -rf "$nr_dir"
