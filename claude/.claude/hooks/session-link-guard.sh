#!/usr/bin/env bash
# PreToolUse/Bash guard: refuse to publish or commit a link to a claude.ai session.
#
# Applies to commands that put text in a PR, issue, release or commit: the
# command line itself (--body, -m, heredocs) and any file it hands over
# (--body-file, -F, --file, --input, field=@path). Other commands pass, so
# searching for the pattern is still possible.
#
# Emits permissionDecision "deny", not "ask": there is no case for approving it.
set -uo pipefail

PATTERN='claude\.ai/(code/session_|chat/)'

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' 2>/dev/null <<<"$input") || exit 0
[ -n "$cmd" ] || exit 0
cwd=$(jq -r '.cwd // empty' 2>/dev/null <<<"$input")
cwd=${cwd:-$PWD}

boundary='(^|[^[:alnum:]_-])'
publishes=0
grep -Eq "${boundary}gh[[:space:]]+(pr|issue)[[:space:]]+(create|edit|comment|review)([[:space:]]|\$)" <<<"$cmd" && publishes=1
grep -Eq "${boundary}gh[[:space:]]+(api|release)([[:space:]]|\$)" <<<"$cmd" && publishes=1
grep -Eq "${boundary}git([[:space:]]+-C[[:space:]]+[^[:space:]]+)*[[:space:]]+(commit|merge|tag|notes)([[:space:]]|\$)" <<<"$cmd" && publishes=1
[ "$publishes" = 1 ] || exit 0

deny() {
  jq -nc --arg reason "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

if grep -Eq "$PATTERN" <<<"$cmd"; then
  deny "The command contains a link to a claude.ai session. Remove it: session links never go in PRs, issues or commits."
fi

# Files the command passes on: the value after a file flag, or an @path field.
files=()
take_next=0
for word in $cmd; do
  word=${word%\"}; word=${word#\"}; word=${word%\'}; word=${word#\'}
  if [ "$take_next" = 1 ]; then
    # gh api's -F takes key=value, where the value may be @path.
    case "$word" in *=@*) files+=("${word#*=@}") ;; *) files+=("$word") ;; esac
    take_next=0
    continue
  fi
  case "$word" in
    --body-file=*|--file=*|--input=*|--notes-file=*) files+=("${word#*=}") ;;
    --body-file|-F|--file|--input|--notes-file) take_next=1 ;;
    *=@*) files+=("${word#*=@}") ;;
    @*) files+=("${word#@}") ;;
  esac
done

for f in "${files[@]}"; do
  [ "$f" = "-" ] && continue
  case "$f" in /*) path=$f ;; ~/*) path=$HOME/${f#\~/} ;; *) path=$cwd/$f ;; esac
  if [ -f "$path" ] && grep -Eq "$PATTERN" "$path"; then
    deny "$f contains a link to a claude.ai session. Remove it before posting or committing: session links never go in PRs, issues or commits."
  fi
done

exit 0
