#!/bin/sh
# Which packages a change can break (#7153). Sourced by scripts/ci/test-parts.sh, dispatched-part.sh and the queue's
# batch.sh; functions only.

# packages_reached PATHS: the packages under packages/ that a change of PATHS (one a line) can break, space separated:
# each one it touched and every package that uses one of those, through any number of steps. A package uses another when
# a code file of it, its package.json or its tsconfig.json quotes a relative path into the other ("../../core/...") or
# the other's package name. A use from a test (a *.test.* file, or one under the package's test folder) runs that
# package's tests but goes no further, and a changed test file (*.test.*) is imported by nobody, so it reaches its own
# package alone. "web" uses "core" whatever its files say (#5359). Read from PACKAGES_ROOT, else this checkout.
packages_reached() {
  pr_root=${PACKAGES_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}
  pr_dirs=""
  for pr_d in "$pr_root"/packages/*/; do
    [ -d "$pr_d" ] || continue
    pr_d=${pr_d%/}
    pr_dirs="$pr_dirs ${pr_d##*/}"
  done
  # "DIR NAME" for each package's own name, then one "USER KIND QUOTED" line for each different quoted path or name
  # (KIND "test" from a test). Made short here: the whole search is too long to hand to awk on any machine.
  pr_names=$(for pr_d in $pr_dirs; do
    pr_n=$(sed -n 's/^[[:space:]]*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$pr_root/packages/$pr_d/package.json" 2>/dev/null | head -n 1)
    [ -z "$pr_n" ] || printf '%s %s\n' "$pr_d" "$pr_n"
  done)
  pr_re="[\"'\`](\\.\\./)+(packages/)?[A-Za-z0-9_.-]+"
  for pr_n in $(printf '%s\n' "$pr_names" | cut -d' ' -f2); do pr_re="$pr_re|[\"'\`]$pr_n[\"'\`/]"; done
  pr_uses=""
  [ -z "$pr_dirs" ] || pr_uses=$(git -C "$pr_root" grep --untracked -oE -e "$pr_re" -- 'packages/*.ts' 'packages/*.tsx' 'packages/*.js' 'packages/*.jsx' 'packages/*.mjs' 'packages/*package.json' 'packages/*tsconfig.json' 2>/dev/null | awk '
    {
      at = index($0, ":"); if (!at) next
      file = substr($0, 1, at - 1); split(file, f, "/")
      print f[2], (f[3] == "test" || file ~ /\.test\.[a-z]+$/ ? "test" : "code"), substr($0, at + 2)
    }' | sort -u)
  printf '%s\n' "$1" | tr -d '\r' | tr '\\' '/' | PR_NAMES="$pr_names" PR_USES="$pr_uses" PR_DIRS="$pr_dirs" awk '
    function add(p) { if (!(p in hit)) { hit[p] = 1; order[++count] = p } }
    BEGIN {
      n = split(ENVIRON["PR_DIRS"], d, " "); for (i = 1; i <= n; i++) dir[d[i]] = 1
      n = split(ENVIRON["PR_NAMES"], l, "\n"); for (i = 1; i <= n; i++) if (split(l[i], w, " ") == 2) named[w[2]] = w[1]
      n = split(ENVIRON["PR_USES"], l, "\n")
      for (i = 1; i <= n; i++) {
        if (split(l[i], w, " ") != 3) continue
        user = w[1]; t = w[3]
        if (t ~ /^\.\.\//) { sub(/^(\.\.\/)+(packages\/)?/, "", t) }
        else { sub(/.$/, "", t); t = named[t] }
        if (!(t in dir) || t == user) continue
        if (w[2] == "test") reads[user SUBSEP t] = 1; else uses[user SUBSEP t] = 1
      }
    }
    /^packages\/[^\/]+\// {
      split($0, f, "/"); add(f[2])
      if ($0 !~ /\.test\.[a-z]+$/) spread[f[2]] = 1
    }
    END {
      if ("core" in hit) add("web")
      do {
        more = 0
        for (k in uses) { split(k, u, SUBSEP); if ((u[2] in spread) && !(u[1] in spread)) { spread[u[1]] = 1; add(u[1]); more = 1 } }
      } while (more)
      for (k in reads) { split(k, u, SUBSEP); if (u[2] in spread) add(u[1]) }
      out = ""; for (i = 1; i <= count; i++) out = out (out == "" ? "" : " ") order[i]
      print out
    }'
}

# package_classes PATHS: the classes those packages bring in beside the ones PATHS match: each reached package's name
# (the class of its test steps), and "own-web" for the web package, whose part a change's own run carries itself (#5359).
package_classes() {
  pk_out=""
  for pk_p in $(packages_reached "$1"); do
    [ "$pk_p" != web ] || pk_p=own-web
    pk_out="$pk_out $pk_p"
  done
  echo "${pk_out# }"
}
