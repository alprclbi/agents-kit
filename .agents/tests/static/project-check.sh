#!/bin/sh
set -eu
root=$1
fail=0
validator="$root/.agents/validators/sh/agent-kit.sh"

# STOP HOOK PROJE KONTROLU (scripts/check.sh).
#
# Projede scripts/check.sh varsa Stop hook'u onu calistirir; duserse kapanis
# engellenir ve ajan ciktinin sonunu gorur. Uc ardisik basarisizliktan sonra
# kapanisa izin verilir (sonsuz dongu olmasin). Calisma agaci son gecen
# kosudan beri degismediyse kontrol yeniden kosmaz. Yalniz hook (json)
# kipinde ve ozyineleme korumasi yokken kosar.

tmp=$(mktemp -d "${TMPDIR:-/tmp}/akcheck.XXXXXX")
case "$tmp" in /*/*) ;; *) printf 'FAIL gecici dizin: %s\n' "$tmp" >&2; exit 1 ;; esac
cleanup() { case "$tmp" in /*/*) rm -rf -- "$tmp" ;; esac; }
trap cleanup EXIT HUP INT TERM

repo="$tmp/repo"
cp -R "$root/.agents/tests/fixtures/validator/solo-one-active/repo" "$repo"
mkdir -p "$repo/scripts"
# Kontrolun sonucu ve kac kez kostugu depo DISINDA tutulur; aksi halde
# kontrolun kendisi parmak izini degistirirdi.
cat > "$repo/scripts/check.sh" <<SCRIPT
#!/bin/sh
printf 'x\n' >> "$tmp/runs"
if [ "\$(cat "$tmp/mode")" = fail ]; then printf 'boom: test kirmizi\n' >&2; exit 1; fi
printf 'tamam\n'
SCRIPT
git -C "$repo" init -q
git -C "$repo" add -A
git -C "$repo" -c user.email=test@example.invalid -c user.name=test commit -q -m init

runs() { if [ -f "$tmp/runs" ]; then awk 'END {print NR}' "$tmp/runs"; else echo 0; fi; }
stop_json() { printf '{}' | env -u AGENTS_KIT_IN_PROJECT_CHECK sh "$validator" stop-check --root "$repo" --client claude --format json; }
check() {
  # $1 aciklama, $2 jq kosulu, $3 beklenen kosu sayisi
  out=$(stop_json) || { printf 'FAIL %s: dogrulayici hata verdi\n' "$1" >&2; fail=1; return 0; }
  printf '%s' "$out" | jq -e "$2" >/dev/null || { printf 'FAIL %s: %s\n' "$1" "$out" >&2; fail=1; }
  [ "$(runs)" -eq "$3" ] || { printf 'FAIL %s: kosu sayisi %s, beklenen %s\n' "$1" "$(runs)" "$3" >&2; fail=1; }
}
blocks='.decision == "block"'
continues='.continue == true and (has("decision") | not)'

# --- 1. Gecen kontrol: kapanis serbest ------------------------------------
printf 'pass\n' > "$tmp/mode"
check 'gecen kontrol' "$continues" 1
[ -f "$repo/.agents/runtime/project-check.pass" ] || { printf 'FAIL pass kaydi yazilmadi\n' >&2; fail=1; }

# --- 2. Agac degismedi: yeniden kosmaz ------------------------------------
check 'degismeyen agac' "$continues" 1

# --- 3. Degisiklik + dusen kontrol: engeller, ciktiyi verir ----------------
printf 'degisti\n' >> "$repo/AGENTS.md"
printf 'fail\n' > "$tmp/mode"
check 'dusen kontrol 1' "$blocks"' and (.reason | contains("deneme 1/3") and contains("boom: test kirmizi"))' 2
check 'dusen kontrol 2' "$blocks"' and (.reason | contains("deneme 2/3"))' 3

# --- 4. Ucuncu basarisizlik: kapanisa izin, uyariyla ------------------------
check 'uc deneme' "$continues"' and (.systemMessage | contains("üç denemede"))' 4
[ ! -f "$repo/.agents/runtime/project-check.tries" ] || { printf 'FAIL deneme sayaci sifirlanmadi\n' >&2; fail=1; }

# --- 5. Sayac sifirlandi: bir sonraki durus yine engeller ---------------
check 'sayac sifir' "$blocks"' and (.reason | contains("deneme 1/3"))' 5

# --- 6. Duzeltildi: gecer, sayac temizlenir -------------------------------
printf 'pass\n' > "$tmp/mode"
check 'duzeltildi' "$continues" 6
[ ! -f "$repo/.agents/runtime/project-check.tries" ] || { printf 'FAIL gecen kosu sayaci silmedi\n' >&2; fail=1; }

# --- 7. Metin kipi ve ozyineleme korumasi kosmaz --------------------------
printf 'yine\n' >> "$repo/AGENTS.md"
printf '{}' | env -u AGENTS_KIT_IN_PROJECT_CHECK sh "$validator" stop-check --root "$repo" --client claude >/dev/null 2>&1 || true
printf '{}' | AGENTS_KIT_IN_PROJECT_CHECK=1 sh "$validator" stop-check --root "$repo" --client claude --format json >/dev/null
[ "$(runs)" -eq 6 ] || { printf 'FAIL metin kipi veya ozyineleme korumasi kontrolu kosturdu\n' >&2; fail=1; }

# --- 8. scripts/check.sh yok: davranis eskisi gibi --------------------------
rm -f "$repo/scripts/check.sh"
check 'check.sh yok' '.continue == true and (has("decision") | not)' 6

# --- 9. PowerShell paritesi --------------------------------------------
ps_bin=$(command -v pwsh 2>/dev/null || command -v powershell 2>/dev/null || true)
if [ -n "$ps_bin" ]; then
  git -C "$repo" checkout -q -- scripts/check.sh AGENTS.md
  rm -f "$repo/.agents/runtime/project-check.pass" "$repo/.agents/runtime/project-check.tries"
  ps_entry="$root/.agents/validators/ps/agent-kit.ps1"
  ps_repo=$repo
  if command -v cygpath >/dev/null 2>&1; then ps_entry=$(cygpath -w "$ps_entry"); ps_repo=$(cygpath -w "$repo"); fi
  ps_json() { printf '{}' | env -u AGENTS_KIT_IN_PROJECT_CHECK "$ps_bin" -NoProfile -NonInteractive -File "$ps_entry" stop-check -Root "$ps_repo" -Client claude -Format json 2>/dev/null; }
  printf 'pass\n' > "$tmp/mode"
  ps_json | jq -e "$continues" >/dev/null || { printf 'FAIL ps paritesi: gecen kontrol\n' >&2; fail=1; }
  before=$(runs)
  ps_json | jq -e "$continues" >/dev/null || { printf 'FAIL ps paritesi: degismeyen agac\n' >&2; fail=1; }
  [ "$(runs)" -eq "$before" ] || { printf 'FAIL ps paritesi: degismeyen agacta yeniden kostu\n' >&2; fail=1; }
  printf 'degisti\n' >> "$repo/AGENTS.md"
  printf 'fail\n' > "$tmp/mode"
  ps_json | jq -e "$blocks"' and (.reason | contains("deneme 1/3") and contains("boom"))' >/dev/null || { printf 'FAIL ps paritesi: dusen kontrol\n' >&2; fail=1; }
  ps_json >/dev/null
  ps_json | jq -e "$continues"' and (.systemMessage | contains("üç denemede"))' >/dev/null || { printf 'FAIL ps paritesi: uc deneme\n' >&2; fail=1; }
else
  printf 'SKIP ps paritesi: PowerShell bulunamadi\n' >&2
fi

[ "$fail" -eq 0 ] || exit 1
printf 'PASS project-check\n'
