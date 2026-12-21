#!/bin/sh
set -eu
root=$1
fail=0
validator="$root/.agents/validators/sh/agent-kit.sh"
ps_entry="$root/.agents/validators/ps/agent-kit.ps1"
ps_bin=$(command -v pwsh 2>/dev/null || command -v powershell 2>/dev/null || true)
if [ -n "$ps_bin" ] && command -v cygpath >/dev/null 2>&1; then ps_entry=$(cygpath -w "$ps_entry"); fi

# Git bagli worktree'yi ayni gecici alan icinde tutar.
tmp_base=$(CDPATH= cd -- "${TMPDIR:-/tmp}" && pwd -P)
tmp=$(mktemp -d "$tmp_base/akfresh.XXXXXX")
case "$tmp" in "$tmp_base"/akfresh.*) ;; *) printf 'FAIL gecici dizin: %s\n' "$tmp" >&2; exit 1 ;; esac
cleanup() {
  resolved=$(CDPATH= cd -- "$tmp" 2>/dev/null && pwd -P) || return 0
  [ "$resolved" != "$tmp" ] || rm -rf -- "$tmp"
}
trap cleanup EXIT HUP INT TERM

repo="$tmp/repo"
cp -R "$root/.agents/tests/fixtures/validator/solo-one-active/repo" "$repo"
printf 'build/\n' > "$repo/.gitignore"
mkdir -p "$repo/src/solo" "$repo/.agents/changes/active/456"
printf 'ilk\n' > "$repo/src/solo/izlenen.txt"
status="$repo/.agents/changes/active/123/status.md"
work="$repo/.agents/changes/active/123/work.json"
jq '.git = {branch: "faz-1a"}' "$work" > "$tmp/work.json"
cp "$tmp/work.json" "$work"
jq '.id = "456" | .git.branch = "paralel-is" | .ownership.paths = ["src/diger/"]
    | .artifacts.status = ".agents/changes/active/456/status.md"' "$work" > "$repo/.agents/changes/active/456/work.json"
cp "$status" "$repo/.agents/changes/active/456/status.md"
git -C "$repo" init -q -b faz-1a
git -C "$repo" config core.autocrlf false
git -C "$repo" add -A
git -C "$repo" -c user.email=test@example.invalid -c user.name=test commit -q -m init
touch -t 202001010000 "$status" "$repo/.agents/changes/active/456/status.md"

assert_result() {
  if ! printf '%s\n' "$1" | jq -e --arg id "$3" --arg path "$4" '
      .continue == true and (has("decision") | not) and
      ((.systemMessage // "") | if $path == "" then (contains("AKW301") | not)
        else contains("AKW301") and contains($id + " (" + $path + ")") end)' >/dev/null; then
    printf 'FAIL %s: %s\n' "$2" "$1" >&2
    fail=1
  fi
}

check_stop() {
  check_root=$1 check_label=$2 check_id=${3:-} check_path=${4:-} check_work=${5:-}
  set --
  if [ -n "$check_work" ]; then set -- --work-id "$check_work"; fi
  if output=$(printf '{}' | sh "$validator" stop-check --root "$check_root" --client claude --format json "$@"); then
    assert_result "$output" "sh: $check_label" "$check_id" "$check_path"
  else
    printf 'FAIL sh: %s (doğrulayıcı hatası)\n' "$check_label" >&2
    fail=1
  fi
  if [ -n "$ps_bin" ]; then
    ps_root=$check_root
    if command -v cygpath >/dev/null 2>&1; then ps_root=$(cygpath -w "$ps_root"); fi
    set --
    if [ -n "$check_work" ]; then set -- -WorkId "$check_work"; fi
    if output=$(printf '{}' | "$ps_bin" -NoProfile -NonInteractive -File "$ps_entry" stop-check -Root "$ps_root" -Client codex -Format json "$@"); then
      assert_result "$output" "PowerShell: $check_label" "$check_id" "$check_path"
    else
      printf 'FAIL PowerShell: %s (doğrulayıcı hatası)\n' "$check_label" >&2
      fail=1
    fi
  fi
}

check_stop "$repo" 'temiz çalışma ağacı'

mkdir -p "$repo/src/diger" "$repo/src/solo-komsu"
printf 'x\n' > "$repo/src/diger/paralel.txt"
printf 'x\n' > "$repo/src/solo-komsu/ilgisi-yok.txt"
printf 'x\n' >> "$repo/AGENTS.md"
check_stop "$repo" 'aynı klasörde diğer işin ve kapsam dışı dosyaların değişiklikleri'
check_stop "$repo" 'aynı klasörde açıkça seçilen aktif iş' '' '' 123
check_stop "$repo" 'aynı klasörde açıkça seçilen diğer iş' 456 src/diger/paralel.txt 456

printf 'x\n' > "$repo/src/solo/yeni.txt"
check_stop "$repo" 'aktif işin izlenmeyen dosyası' 123 src/solo/yeni.txt

jq '.profile = "team"' "$repo/.agents/config.json" > "$tmp/config.json"
cp "$tmp/config.json" "$repo/.agents/config.json"
check_stop "$repo" 'team profilinde kapanışı engellemeyen uyarı' 123 src/solo/yeni.txt
git -C "$repo" checkout -q -- .agents/config.json

touch "$status"
check_stop "$repo" 'checkpoint güncel'

rm -f "$repo/src/solo/yeni.txt"
touch -t 202001010000 "$status"
mkdir -p "$repo/build"
printf 'x\n' > "$repo/build/cikti.txt"
printf 'x\n' > "$repo/.agents/changes/active/123/notes.md"
check_stop "$repo" 'iş kaydı ve ignore edilen dosyalar'

printf 'x\n' >> "$repo/src/solo/izlenen.txt"
check_stop "$repo" 'aktif işin izlenen dosyası' 123 src/solo/izlenen.txt
jq '.ownership.paths = ["src/solo/izlenen.txt"]' "$work" > "$tmp/work.json"
cp "$tmp/work.json" "$work"
check_stop "$repo" 'tek dosya sahipliği' 123 src/solo/izlenen.txt

jq 'del(.ownership)' "$work" > "$tmp/work.json"
cp "$tmp/work.json" "$work"
check_stop "$repo" 'sahiplik bilgisi olmayan eski kayıt'
git -C "$repo" checkout -q -- .agents/changes/active/123/work.json src/solo/izlenen.txt

linked="$tmp/linked"
git -C "$repo" worktree add -q -b paralel-is "$linked"
touch -t 202001010000 "$linked/.agents/changes/active/123/status.md" "$linked/.agents/changes/active/456/status.md"
printf 'x\n' >> "$linked/src/solo/izlenen.txt"
check_stop "$repo" 'aktif işin yolu başka worktree içinde değişti'
check_stop "$linked" 'bağlı worktree içinde diğer işe ait dosya değişti'

jq '.status = "done"' "$linked/.agents/changes/active/456/work.json" > "$tmp/done.json"
cp "$tmp/done.json" "$linked/.agents/changes/active/456/work.json"
check_stop "$linked" 'başka dalda tek aktif işe geri düşülmesi'
git -C "$linked" checkout -q --detach
check_stop "$linked" 'dalı olmayan worktree içinde başka dala bağlı iş'
git -C "$linked" checkout -q paralel-is
git -C "$linked" checkout -q -- .agents/changes/active/456/work.json

mkdir -p "$linked/src/diger"
printf 'x\n' > "$linked/src/diger/yeni.txt"
check_stop "$linked" 'bağlı worktree dalına ait değişiklik' 456 src/diger/yeni.txt
check_stop "$repo" 'bağlı worktree değişikliklerinin ana klasöre etkisi'

cp -R "$root/.agents/tests/fixtures/validator/solo-one-active/repo" "$tmp/gitsiz"
touch -t 202001010000 "$tmp/gitsiz/.agents/changes/active/123/status.md"
mkdir -p "$tmp/gitsiz/src/solo"
printf 'x\n' > "$tmp/gitsiz/src/solo/yeni.txt"
check_stop "$tmp/gitsiz" 'Git deposu olmayan klasör'

if [ -z "$ps_bin" ]; then printf 'SKIP ps paritesi: PowerShell bulunamadı\n' >&2; fi
[ "$fail" -eq 0 ] || exit 1
printf 'PASS status-freshness\n'
