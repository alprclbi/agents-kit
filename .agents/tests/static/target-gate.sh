#!/bin/sh
# Kapi hedef dosyaya, is kaydi muafiyetine ve salt okunur MCP listesine gore
# karar verir. Sozlesme: .agents/contracts/tool-gate.md
#
# Fixture: team profili, 123 src/shared/** sahibi, 456 src/shared/api/**
# sahibi; ikisi ayrica test-db kaynagini paylasir.
#
# Her kanca cagrisi ayri bir surec (PowerShell'de ~1 sn). Durumlar arka
# planda birlikte kosulur, sonuclar dosyadan sirayla karsilastirilir.
set -eu
root=$1
cd "$root"
entry=.agents/validators/sh/agent-kit.sh
repo=$(CDPATH= cd -- .agents/tests/fixtures/validator/team-multiple-active/repo && pwd -P)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

ps_bin=$(command -v pwsh 2>/dev/null || command -v powershell 2>/dev/null || true)
ps_entry=.agents/validators/ps/agent-kit.ps1
ps_repo=$repo
if [ -n "$ps_bin" ] && command -v cygpath >/dev/null 2>&1; then
  ps_entry=$(cygpath -w "$ps_entry")
  ps_repo=$(cygpath -w "$repo")
fi

classify='if .hookSpecificOutput.permissionDecision == "deny" then "deny" elif ((.hookSpecificOutput.additionalContext // "") | contains("AKE202")) then "warn" else "allow" end'
decision_sh() {
  printf '%s' "$1" | sh "$entry" pre-tool-use --root "$repo" --client claude --work-id 123 --format json | jq -r "$classify"
}
decision_ps() {
  printf '%s' "$1" | "$ps_bin" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$ps_entry" pre-tool-use -Root "$ps_repo" -Client claude -WorkId 123 -Format json 2>/dev/null \
    | tr -d '\r' | jq -r "$classify"
}
input_for() {
  jq -cn --arg tool "$1" --arg path "$2" '{tool_name:$tool, tool_input:{file_path:$path}}'
}

# Her durum: <etiket>\t<beklenen> satiri expect dosyasina, sonuc ayni
# sira numarasiyla got.<n> dosyasina yazilir.
n=0
: > "$tmp/expect"
launch() { # launch <etiket> <beklenen> <kabuk: sh|ps> <girdi>
  n=$((n + 1))
  printf '%s\t%s\n' "$1" "$2" >> "$tmp/expect"
  if [ "$3" = ps ]; then
    decision_ps "$4" > "$tmp/got.$n" 2>/dev/null &
  else
    decision_sh "$4" > "$tmp/got.$n" 2>/dev/null &
  fi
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

while IFS='|' read -r tool target want; do
  [ -n "$tool" ] || continue
  case "$target" in
    @*) path=${target#@}; ps_path=$path ;;
    *) path="$repo/$target"; ps_path="$ps_repo/$target" ;;
  esac
  launch "sh $tool $target" "$want" sh "$(input_for "$tool" "$path")"
  [ -z "$ps_bin" ] || launch "ps $tool $target" "$want" ps "$(input_for "$tool" "$ps_path")"
done <<EOF
$cases
EOF

# Hedefi bilinmeyen arac eskisi gibi her cakismada engellenir.
for tool in mcp__baska__yaz apply_patch; do
  launch "sh $tool" deny sh "{\"tool_name\":\"$tool\",\"tool_input\":{}}"
done

# Salt okunur MCP araclari kapiya takilmaz.
for tool in mcp__ccd_turn__update_plan mcp__ccd_view__show_pane mcp__claude-artifacts__read_artifact mcp__Claude_Browser__get_page_text; do
  launch "sh $tool" allow sh "{\"tool_name\":\"$tool\",\"tool_input\":{}}"
  [ -z "$ps_bin" ] || launch "ps $tool" allow ps "{\"tool_name\":\"$tool\",\"tool_input\":{}}"
done

wait

fail=0
i=0
while IFS="$(printf '\t')" read -r label want; do
  i=$((i + 1))
  got=$(cat "$tmp/got.$i" 2>/dev/null || true)
  [ "$got" = "$want" ] || { printf 'FAIL %s: beklenen %s gelen %s\n' "$label" "$want" "$got" >&2; fail=1; }
done < "$tmp/expect"
[ "$i" -eq "$n" ] || { printf 'FAIL target-gate: %s durum, %s sonuc\n' "$n" "$i" >&2; fail=1; }

[ -n "$ps_bin" ] || printf 'SKIP ps paritesi: PowerShell bulunamadi\n' >&2
[ "$fail" -eq 0 ] || exit 1
printf 'PASS target-gate hedef yol ve MCP karari\n'
