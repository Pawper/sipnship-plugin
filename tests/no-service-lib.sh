#!/bin/sh
# No test run reaches the SipNShip service (#5850): test blocks post sample
# rounds and notes, and the service is called with curl, which a stand-in gh
# never sees. Sourced by tests/run.sh; a block that names a sign-in of its own
# sets it after this, and stands in curl itself.

# suite_no_service DIR: forgets every sign-in the environment holds, and puts a
# guard curl under DIR first on the path: a call to the service is written down
# in DIR/.sent and refused, never sent; any other call runs the real curl.
suite_no_service() {
  unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN SIPNSHIP_REPO_TOKEN SIPNSHIP_REPO_ID SIPNSHIP_URL
  if [ ! -x "$1/no-service-bin/curl" ]; then
    ns_curl=$(command -v curl) || return 0
    mkdir -p "$1/no-service-bin"
    cat > "$1/no-service-bin/curl" <<NSEOF
#!/bin/sh
for a in "\$@"; do
  case "\$a" in
    https://sipnship.dev*|https://*.sipnship.dev*) printf '%s\n' "\$a" >> '$1/.sent'; exit 7 ;;
  esac
done
exec '$ns_curl' "\$@"
NSEOF
    chmod +x "$1/no-service-bin/curl"
  fi
  case ":$PATH:" in *":$1/no-service-bin:"*) ;; *) PATH="$1/no-service-bin:$PATH"; export PATH ;; esac
}
