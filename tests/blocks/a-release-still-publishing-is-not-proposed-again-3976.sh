section 'a release is not proposed while the last one is still publishing (3976)'
# Maya's rooftop-garden app is the sample: the release that just landed is still publishing, so what it carries is not new.
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/release-lib.sh"
rp_dir=$(mktemp -d)
(
  cd "$rp_dir" || exit 1
  git init -q . && git config user.email t@t && git config user.name t
  mkdir -p plugin/.claude-plugin
  bump() { printf '{\n  "version": "%s"\n}\n' "$1" > plugin/.claude-plugin/plugin.json; git add -A && git commit -q -m "Release the plugin as $1"; }
  change() { echo "$1" > "plugin/$1.txt"; git add -A && git commit -q -m "$2"; }
  bump 0.1.0; git branch -M main
  change a "water the beds (#1)"
  bump 0.1.1
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='v0.1.0' PLUGIN_PUBLISHING='plugin-v0.1.1' plugin_unreleased_count 2>/dev/null)" > c_ing
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='v0.1.0' PLUGIN_PUBLISHING='' plugin_unreleased_count 2>/dev/null)" > c_not
  change b "plant the herbs (#2)"
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='v0.1.0' PLUGIN_PUBLISHING='v0.1.1' plugin_unreleased_count 2>/dev/null)" > c_after
)
eq "nothing is new while the newest release is still publishing" "0" "$(cat "$rp_dir/c_ing")"
eq "the same release not publishing counts its change as unreleased" "1" "$(cat "$rp_dir/c_not")"
eq "one plugin change after the release being published makes one" "1" "$(cat "$rp_dir/c_after")"
rm -rf "$rp_dir"
