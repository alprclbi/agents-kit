#!/bin/sh
set -eu
root=$1
. "$root/.agents/validators/sh/lib.sh"

fail=0
expect_readonly() {
  if ak_readonly_command "$1"; then :; else printf 'FAIL salt okunur sayilmali: %s\n' "$1" >&2; fail=1; fi
}
expect_mutating() {
  if ak_readonly_command "$1"; then printf 'FAIL mutasyon sayilmali: %s\n' "$1" >&2; fail=1; fi
}

expect_readonly 'git status --short'
expect_readonly 'git log --oneline'
expect_readonly 'git diff HEAD'
expect_readonly 'ls -la'
expect_readonly 'cat AGENTS.md'
expect_readonly 'echo test'
expect_readonly 'wc -l AGENTS.md'
expect_readonly 'pwd'

# Genisletilmis liste. rg adi testte bolunerek yazilir: posix-tools.sh
# test betiklerinde rg kullanimini yasaklar, burada yalniz metin.
rg_verb='r''g'
expect_readonly 'grep -rn TODO .agents'
expect_readonly "$rg_verb -n TODO skills"
expect_readonly 'find . -name *.md -type f'
expect_readonly 'jq .profile .agents/config.json'
expect_readonly 'git rev-parse --show-toplevel'
expect_readonly 'git log --oneline | head -5'
expect_readonly 'cat AGENTS.md | grep -n Talimat | wc -l'
expect_readonly "find . -name 'x y'"

expect_mutating 'git status > out.txt'
expect_mutating 'cat a.txt >> b.txt'
expect_mutating 'ls | tee x'
expect_mutating 'echo hi && rm -rf /'
expect_mutating 'echo $(rm x)'
expect_mutating 'rm -rf .agents'
expect_mutating 'git commit -m x'
expect_mutating 'git push'
expect_mutating 'sed -i s/a/b/ x'
expect_mutating 'cat < x'
expect_mutating 'echo ${HOME}'
expect_mutating ''

# Boru: tek bir yazan parca zinciri mutasyon yapar; bos parca reddedilir.
expect_mutating 'git log | xargs rm'
expect_mutating 'cat x | sh'
expect_mutating 'ls |'
expect_mutating '| ls'
expect_mutating 'ls || rm x'
# find ve rg komut calistirabilir veya silebilir; tirnakla gizlenemez.
expect_mutating 'find . -name x -delete'
expect_mutating 'find . -exec rm {} +'
expect_mutating "find . '-ex''ec' rm {} +"
expect_mutating 'find . -ex\ec rm {} +'
expect_mutating 'find . -fprint out.txt'
expect_mutating 'find . -okdir rm {} +'
expect_mutating "$rg_verb --pre ./run.sh x"
expect_mutating "$rg_verb --pre=./run.sh x"
# git: yalniz listedeki alt komutlar; --output dosyaya yazar.
expect_mutating 'git diff --output=x.patch'
expect_mutating 'git branch -D main'
# Satir sonu ikinci komuttur; parantez PowerShell alt ifadesidir.
expect_mutating 'ls
rm -rf x'
expect_mutating 'echo (Remove-Item x)'
expect_mutating 'echo @(Remove-Item x)'

# Teshis: dal/worktree durumu kapi kilitliyken de gorulebilmeli.
expect_readonly 'git branch'
expect_readonly 'git branch -a'
expect_readonly 'git branch --show-current'
expect_readonly 'git branch --list feat/*'
expect_readonly 'git branch -a | grep main'
expect_readonly 'git worktree list'
expect_readonly 'git -C sub status'
expect_readonly 'git remote -v'
expect_readonly 'git stash list'
# PowerShell okuma cmdlet'leri; ad buyuk/kucuk harf duyarsiz.
expect_readonly 'Get-Content AGENTS.md | Select-Object -First 5'
expect_readonly 'Get-ChildItem .agents'
expect_readonly 'get-content x'
expect_readonly 'Select-String -Path x -Pattern y'
expect_mutating 'git branch yeni'
expect_mutating 'git branch -m a b'
expect_mutating 'git worktree add ../x'
expect_mutating 'git -c core.pager=x log'
expect_mutating 'git stash pop'
expect_mutating 'sort -o x y'
expect_mutating 'sort -uo x y'
expect_mutating 'Get-ChildItem | Remove-Item'
expect_mutating 'Set-Content x y'
# Betik blogu izinli cmdlet argumaninda komut calistirabilir.
expect_mutating 'Select-Object @{e={Remove-Item x}}'

expect_mcp_readonly() {
  if ak_readonly_mcp_tool "$1"; then :; else printf 'FAIL salt okunur MCP sayilmali: %s\n' "$1" >&2; fail=1; fi
}
expect_mcp_mutating() {
  if ak_readonly_mcp_tool "$1"; then printf 'FAIL MCP mutasyon sayilmali: %s\n' "$1" >&2; fail=1; fi
}

# MCP: karar yalniz eylem fiilinden. Tanınmayan fiil ve bilesik eylem
# mutasyondur; "target" gibi icinde fiil gecen ad eslesmez.
mcp_cases='mcp__github__get_me:True
mcp__github__list_issues:True
mcp__Claude_Docs__read:True
mcp__github__search_code:True
mcp__linear__listIssues:True
mcp__plugin_design_figma__get_file:True
mcp__ccd_turn__update_plan:True
mcp__ccd_session__mark_chapter:True
mcp__ccd_view__show_pane:True
mcp__visualize__show_widget:True
mcp__claude-artifacts__guide:True
mcp__Claude_Browser__find:True
mcp__ccd_turn__update_planx:False
mcp__ccd_view__:False
mcp__github__create_issue:False
mcp__github__update_pull_request:False
mcp__hearthbot__reply:False
mcp__x__get_or_create_issue:False
mcp__x__read_and_delete:False
mcp__x__target_list:False
mcp__x__getter:False
mcp__x__listen:False
mcp__x__forget:False
mcp__get_items:False
Read:False
mcp__x__:False
:False'
for pair in $mcp_cases; do
  tool=${pair%:*}
  case "${pair##*:}" in True) expect_mcp_readonly "$tool" ;; *) expect_mcp_mutating "$tool" ;; esac
done

# PowerShell paritesi: ayni komut ayni sonucu vermeli.
ps_bin=$(command -v pwsh 2>/dev/null || command -v powershell 2>/dev/null || true)
if [ -n "$ps_bin" ]; then
  # PowerShell MSYS yolunu (/d/...) anlamaz; varsa Windows yoluna cevir.
  module="$root/.agents/validators/ps/AgentKit.psm1"
  if command -v cygpath >/dev/null 2>&1; then
    module=$(cygpath -w "$module")
  fi
  # Butun durumlar TEK PowerShell surecinde kosulur: surec acilisi durum
  # basina ~0,5 sn surer ve testi yarim dakikaya cikariyordu. Betik her
  # durum icin bir satir basar; beklenen degerlerle sirayla eslestirilir.
  ps_tmp=$(mktemp -d)
  trap 'rm -rf "$ps_tmp"' EXIT HUP INT TERM
  ps_script="$ps_tmp/cases.ps1"
  ps_expect="$ps_tmp/expect.tsv"
  printf "Import-Module '%s' -Force\n" "$module" > "$ps_script"
  : > "$ps_expect"
  # ps_case <cmdlet ve parametre> <deger> <beklenen> <etiket>
  ps_case() {
    quoted=$(printf '%s' "$2" | sed "s/'/''/g")
    printf "[string](%s '%s')\n" "$1" "$quoted" >> "$ps_script"
    printf '%s\t%s\t%s\n' "$3" "$4" "$2" >> "$ps_expect"
  }
  for pair in \
    'git status:True' \
    'git log --oneline:True' \
    'ls -la:True' \
    'cat AGENTS.md:True' \
    'echo test:True' \
    'pwd:True' \
    'grep -rn TODO .agents:True' \
    'r''g -n TODO skills:True' \
    'find . -name x -type f:True' \
    'jq .profile x.json:True' \
    'git rev-parse --show-toplevel:True' \
    'git log --oneline | head -5:True' \
    'cat x | grep y | wc -l:True' \
    'git status > x:False' \
    'ls | tee x:False' \
    'rm -rf x:False' \
    'git commit -m x:False' \
    'sed -i s/a/b/ x:False' \
    'git log | xargs rm:False' \
    'ls |:False' \
    'ls || rm x:False' \
    'find . -name x -delete:False' \
    'find . -exec rm {} +:False' \
    'find . -ex\ec rm {} +:False' \
    'r''g --pre ./run.sh x:False' \
    'git diff --output=x.patch:False' \
    'git branch -D main:False' \
    'echo (Remove-Item x):False' \
    'echo @(Remove-Item x):False' \
    'git branch:True' \
    'git branch -a:True' \
    'git branch --list feat/*:True' \
    'git worktree list:True' \
    'git -C sub status:True' \
    'git remote -v:True' \
    'Get-Content AGENTS.md | Select-Object -First 5:True' \
    'Get-ChildItem .agents:True' \
    'get-content x:True' \
    'git branch yeni:False' \
    'git -c core.pager=x log:False' \
    'git worktree add ../x:False' \
    'sort -o x y:False' \
    'sort -uo x y:False' \
    'Get-ChildItem | Remove-Item:False' \
    'Set-Content x y:False' \
    'Select-Object @{e={Remove-Item x}}:False'
  do
    ps_case 'Test-AgentKitReadOnlyCommand -Command' "${pair%:*}" "${pair##*:}" 'ps paritesi'
  done
  for pair in $mcp_cases; do
    ps_case 'Test-AgentKitReadOnlyMcpTool -Tool' "${pair%:*}" "${pair##*:}" 'ps MCP paritesi'
  done
  ps_script_arg=$ps_script
  if command -v cygpath >/dev/null 2>&1; then ps_script_arg=$(cygpath -w "$ps_script"); fi
  "$ps_bin" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$ps_script_arg" 2>/dev/null \
    | tr -d ' \r' > "$ps_tmp/got"
  expected_count=$(awk 'END {print NR}' "$ps_expect")
  got_count=$(awk 'END {print NR}' "$ps_tmp/got")
  [ "$expected_count" = "$got_count" ] || { printf 'FAIL ps paritesi: %s durum, %s sonuc\n' "$expected_count" "$got_count" >&2; fail=1; }
  mismatches=$(awk -F '\t' 'NR == FNR {got[FNR] = $0; next} got[FNR] != $1 {printf "FAIL %s [%s]: beklenen %s gelen %s\n", $2, $3, $1, got[FNR]}' "$ps_tmp/got" "$ps_expect")
  [ -z "$mismatches" ] || { printf '%s\n' "$mismatches" >&2; fail=1; }
else
  printf 'SKIP ps paritesi: PowerShell bulunamadi\n' >&2
fi

[ "$fail" -eq 0 ] || exit 1
printf 'PASS readonly-command siniflandirmasi\n'
