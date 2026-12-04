section 'json_field'
eq "reads a string field" "ls -la" "$(json_field '{"tool_input":{"command":"ls -la"}}' command)"
eq "undoes escapes" 'echo "hi" && cat a\b' "$(json_field '{"command":"echo \"hi\" && cat a\\b"}' command)"
eq "turns \\n into a newline" "a
b" "$(json_field '{"command":"a\nb"}' command)"
eq "missing key prints nothing" "" "$(json_field '{"x":"y"}' command)"
eq "skips spaces around the colon" "p" "$(json_field '{ "file_path" : "p" }' file_path)"

