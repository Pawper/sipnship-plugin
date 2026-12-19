#!/bin/sh
# A sandbox for code an agent wrote: the tests SipNShip runs on a helper's work copy start here where the machine can
# make one (Linux, WSL), so they cannot read this account's sign-ins or files, reach a network, or outlive the step.
#
#   box.sh can-box                   says nothing and returns 0 when a sandbox can start here; else prints why (a word from
#                                    the list below) and returns 1
#   box.sh box WORK NM CMD ARGS...   runs CMD in the sandbox with WORK as its only writable folder; NM (or nothing, as "")
#                                    is a folder of installed packages laid over WORK/node_modules without being written to
#
# Used by run-tests.js and failing-first.js (through box.js), one implementation for both. What the sandbox can see is exactly:
#   read-only     /usr (and /bin, /lib, /lib64 as links into it), the loader's cache, and the node program: its whole install
#                 folder only when that is a node install of its own (never the home folder, a folder above it, or a prefix
#                 like ~/.local), else the one program file at /node-bin/node
#   its own       /work (WORK) and nothing above it; and in-memory /tmp and /home/agent, which go with it
#   the packages  NM, laid over /work/node_modules as a throwaway overlay: reads see them, what is written goes to memory
#   nothing else  no /sys, no /run, no home folder, no other project; /proc and /dev are its own
#   no sign-in    the environment is cleared (--clearenv) and a few things put back: PATH, an empty HOME, TMPDIR and the git
#                 settings below. No token, no GH_*, no npm, cloud or ssh setting exists in it
#   no network    a new network namespace with nothing in it: no interface but a down loopback
#   git           the settings of git and its hooks are turned off by the environment, which a repository's own config cannot undo
#   time          one limit for the whole step (BOX_SECONDS, else PROOF_SECONDS, else 420): then it is killed, exit status 124
#   no leftovers  the sandbox has its own process space: when its first process ends, whatever it started is ended with it
# Where no sandbox can start, the caller is told why and says so in its result; nothing here pretends.
#
# BOX_WHY=<reason> makes can-box answer with that reason (a test's way to stand for a machine without a sandbox).

REASONS=' not-linux no-sandbox no-timeout cannot-start unfinished '

in_list() { case "$2" in *" $1 "*) return 0 ;; esac; return 1; }

# Says why a sandbox cannot start here (a reason from the list), and returns 1; says nothing and returns 0 when one can.
can_box() {
  if [ -n "${BOX_WHY:-}" ]; then
    if in_list "$BOX_WHY" "$REASONS"; then echo "$BOX_WHY"; else echo unfinished; fi
    return 1
  fi
  [ "$(uname -s 2>/dev/null)" = Linux ] || { echo not-linux; return 1; }
  command -v bwrap >/dev/null 2>&1 || { echo no-sandbox; return 1; }
  command -v timeout >/dev/null 2>&1 || { echo no-timeout; return 1; }
  cb_true=$(command -v true)
  bwrap --ro-bind / / --unshare-all --die-with-parent --clearenv -- "$cb_true" >/dev/null 2>&1 || { echo cannot-start; return 1; }
  return 0
}

# Whether a folder is a node install it is safe to show the sandbox whole: not / or /usr, not the home folder or a folder the
# home folder is inside of, and shaped like an install (bin/node, lib and include/node, as every release and every version
# manager's folder has them; a prefix like ~/.local that only holds a node program or global packages does not).
node_install() {
  case "$1" in /|/usr|/usr/*) return 1 ;; esac
  case "${HOME%/}/" in "${1%/}/"*) return 1 ;; esac
  [ -x "$1/bin/node" ] && [ -d "$1/lib" ] && [ -d "$1/include/node" ]
}

# box WORK NM CMD ARGS: CMD in the sandbox, in /work (WORK), with NM's packages laid over /work/node_modules when NM is given.
box() {
  b_work=$1; b_nm=$2; shift 2
  b_node=$(command -v node 2>/dev/null || true)
  b_nodedir=
  b_nodefile=
  if [ -n "$b_node" ]; then
    b_node=$(readlink -f "$b_node")
    case "$b_node" in
      /usr/*) ;; # already under the read-only /usr
      *)
        b_nodedir=$(dirname "$(dirname "$b_node")")
        # The folder is bound only when it is a node install of its own. A node in ~/bin or ~/.local/bin would otherwise
        # bring the home folder, or the folder of whatever else lives beside it, into the sandbox. Anything else gets the
        # one program file, bound at /node-bin/node: nothing beside it is visible.
        if node_install "$b_nodedir"; then :; else b_nodedir=; b_nodefile=$b_node; fi
        ;;
    esac
  fi
  b_path=/usr/bin:/bin
  [ -z "$b_nodedir" ] || b_path="$b_nodedir/bin:$b_path"
  [ -z "$b_nodefile" ] || b_path="/node-bin:$b_path"
  # Built from the end: what comes last is put on first.
  set -- --chdir /work \
    --setenv PATH "$b_path" --setenv HOME /home/agent --setenv TMPDIR /tmp --setenv LANG C.UTF-8 --setenv NO_COLOR 1 --setenv CI 1 \
    --setenv GIT_CONFIG_NOSYSTEM 1 --setenv GIT_CONFIG_GLOBAL /dev/null --setenv GIT_CONFIG_SYSTEM /dev/null --setenv GIT_TERMINAL_PROMPT 0 \
    --setenv GIT_CONFIG_COUNT 3 \
    --setenv GIT_CONFIG_KEY_0 core.hooksPath --setenv GIT_CONFIG_VALUE_0 /dev/null \
    --setenv GIT_CONFIG_KEY_1 core.fsmonitor --setenv GIT_CONFIG_VALUE_1 false \
    --setenv GIT_CONFIG_KEY_2 credential.helper --setenv GIT_CONFIG_VALUE_2 '' \
    -- "$@"
  [ -z "$b_nm" ] || set -- --overlay-src "$b_nm" --tmp-overlay /work/node_modules "$@"
  set -- --bind "$b_work" /work "$@"
  [ -z "$b_nodedir" ] || set -- --ro-bind "$b_nodedir" "$b_nodedir" "$@"
  [ -z "$b_nodefile" ] || set -- --ro-bind "$b_nodefile" /node-bin/node "$@"
  set -- --unshare-all --die-with-parent --new-session --clearenv \
    --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib64 /lib64 \
    --proc /proc --dev /dev --tmpfs /tmp --tmpfs /home/agent "$@"
  [ ! -f /etc/ld.so.cache ] || set -- --ro-bind /etc/ld.so.cache /etc/ld.so.cache "$@"
  timeout -k 5 "${BOX_SECONDS:-${PROOF_SECONDS:-420}}" bwrap "$@"
}

case "${1:-}" in
  can-box) can_box ;;
  box) shift; box "$@" ;;
  *) echo "usage: box.sh can-box | box WORK NM CMD ARGS..." >&2; exit 2 ;;
esac
