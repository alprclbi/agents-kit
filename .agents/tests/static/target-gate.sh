#!/bin/sh
# Kapi hedef dosyaya, is kaydi muafiyetine ve salt okunur MCP listesine gore
# karar verir. Sozlesme: .agents/contracts/tool-gate.md
#
# Fixture: team profili, 123 src/shared/** sahibi, 456 src/shared/api/**
# sahibi; ikisi ayrica test-db kaynagini paylasir.
set -eu
root=$1
cd "$root"
entry=.agents/validators/sh/agent-kit.sh
repo=$(CDPATH= cd -- .agents/tests/fixtures/validator/team-multiple-active/repo && pwd -P)

fail=0
decision_sh() {
  printf '%s' "$1" | sh "$entry" pre-tool-use --root "$repo" --client claude --work-id 123 --format json \
    | jq -r 'if .hookSpecificOutput.permissionDecision == "deny" then "deny" elif ((.hookSpecificOutput.additionalContext // "") | contains("AKE202")) then "warn" else "allow" end'
}
input_for() {
  jq -cn --arg tool "$1" --arg path "$2" '{tool_name:$tool, tool_input:{file_path:$path}}'
}

# arac|hedef (fixture kokune goreli; @ kok disi mutlak)|beklenen
cases='Write|src/other/x.ts|warn
Edit|src/shared/z.ts|warn
Edit|src/shared/api/y.ts|deny
Write|.agents/changes/active/123/outcome.md|allow
Write|.agents/changes/active/456/work.json|allow
Write|.agents/runtime/current-work|allow
Write|.agents/changes/../../src/shared/api/q.ts|deny
Write|@/kok-disi/x.md|warn'

ps_bin=$(command -v pwsh 2>/dev/null || command -v powershell 2>/dev/null || true)
ps_entry=.agents/validators/ps/agent-kit.ps1
ps_repo=$repo
if [ -n "$ps_bin" ] && command -v cygpath >/dev/null 2>&1; then
  ps_entry=$(cygpath -w "$ps_entry")
  ps_repo=$(cygpath -w "$repo")
fi
decision_ps() {
  printf '%s' "$1" | "$ps_bin" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$ps_entry" pre-tool-use -Root "$ps_repo" -Client claude -WorkId 123 -Format json 2>/dev/null \
    | tr -d '\r' \
    | jq -r 'if .hookSpecificOutput.permissionDecision == "deny" then "deny" elif ((.hookSpecificOutput.additionalContext // "") | contains("AKE202")) then "warn" else "allow" end'
}

while IFS='|' read -r tool target want; do
  [ -n "$tool" ] || continue
  case "$target" in
    @*) path=${target#@} ;;
    *) path="$repo/$target" ;;
  esac
  got=$(decision_sh "$(input_for "$tool" "$path")")
  [ "$got" = "$want" ] || { printf 'FAIL sh %s %s: beklenen %s gelen %s\n' "$tool" "$target" "$want" "$got" >&2; fail=1; }
  if [ -n "$ps_bin" ]; then
    case "$target" in @*) ps_path=$path ;; *) ps_path="$ps_repo/$target" ;; esac
    got=$(decision_ps "$(input_for "$tool" "$ps_path")")
    [ "$got" = "$want" ] || { printf 'FAIL ps %s %s: beklenen %s gelen %s\n' "$tool" "$target" "$want" "$got" >&2; fail=1; }
  fi
done <<EOF
$cases
EOF

# Hedefi bilinmeyen arac eskisi gibi her cakismada engellenir.
for tool in mcp__baska__yaz apply_patch; do
  got=$(decision_sh "{\"tool_name\":\"$tool\",\"tool_input\":{}}")
  [ "$got" = deny ] || { printf 'FAIL sh %s: beklenen deny gelen %s\n' "$tool" "$got" >&2; fail=1; }
done

# Salt okunur MCP araclari kapiya takilmaz.
for tool in mcp__ccd_turn__update_plan mcp__ccd_view__show_pane mcp__claude-artifacts__read_artifact mcp__Claude_Browser__get_page_text; do
  got=$(decision_sh "{\"tool_name\":\"$tool\",\"tool_input\":{}}")
  [ "$got" = allow ] || { printf 'FAIL sh %s: beklenen allow gelen %s\n' "$tool" "$got" >&2; fail=1; }
  if [ -n "$ps_bin" ]; then
    got=$(decision_ps "{\"tool_name\":\"$tool\",\"tool_input\":{}}")
    [ "$got" = allow ] || { printf 'FAIL ps %s: beklenen allow gelen %s\n' "$tool" "$got" >&2; fail=1; }
  fi
done

[ -n "$ps_bin" ] || printf 'SKIP ps paritesi: PowerShell bulunamadi\n' >&2
[ "$fail" -eq 0 ] || exit 1
printf 'PASS target-gate hedef yol ve MCP karari\n'
