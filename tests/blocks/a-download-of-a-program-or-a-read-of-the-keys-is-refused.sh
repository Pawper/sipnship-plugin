section 'a download of a program or a read of the keys is refused'
guard() { printf '%s' "$1" | node "$root/hooks/node/guards.js" >/dev/null 2>&1; echo $?; }
if command -v node >/dev/null 2>&1; then
  eq "a release archive is refused" 2 "$(guard 'curl -sSL https://github.com/maya/tool/releases/download/v2/tool_windows.zip -o tool.zip')"
  eq "a program named by its output is refused" 2 "$(guard 'curl -L -o server.exe "https://example.com/api/download?os=windows"')"
  eq "a release file with no ending is refused" 2 "$(guard 'wget https://github.com/maya/tool/releases/latest/download/tool-linux')"
  eq "PowerShell's own download is refused" 2 "$(guard 'powershell -NoProfile -Command "Invoke-WebRequest https://example.com/jq.exe -OutFile jq.exe"')"
  eq "gh release download is refused" 2 "$(guard 'gh release download v1')"
  eq "with the builder's yes, allowed" 0 "$(guard 'DOWNLOAD_OK=1 curl -LO https://example.com/a.zip')"
  eq "asking for headers only is fine" 0 "$(guard 'curl -I https://example.com/a.zip')"
  eq "this computer's own server is fine" 0 "$(guard 'curl -s http://127.0.0.1:8787/a.zip -o a.zip')"
  eq "reading an API is fine" 0 "$(guard 'curl -s https://api.github.com/repos/maya/garden')"
  eq "a checksum list is fine" 0 "$(guard 'curl -sL https://github.com/maya/tool/releases/download/v1/checksums.txt')"
  eq "the words in a message are fine" 0 "$(guard 'git commit -m "curl https://example.com/a.zip"')"

  eq "printing the keys file is refused" 2 "$(guard 'cat .env')"
  eq "a named one too" 2 "$(guard 'Get-Content ./app/.env.local')"
  eq "a search that prints lines is refused" 2 "$(guard 'grep DATABASE .env')"
  eq "the example file is fine" 0 "$(guard 'cat .env.example')"
  eq "searching for the name is fine" 0 "$(guard 'grep -rn ".env" src')"
  eq "a search that only answers yes is fine" 0 "$(guard 'grep -q DATABASE_URL .env')"
  eq "writing to it is fine" 0 "$(guard 'cat .env.example > .env')"
  eq "copying it is fine" 0 "$(guard 'cp .env ../wt/.env')"
  eq "loading it is fine" 0 "$(guard '. ./.env')"
  eq "pressing the keys page's button is refused" 2 "$(guard 'curl -X POST http://127.0.0.1:51234/0123456789abcdef0123456789abcdef')"
fi
