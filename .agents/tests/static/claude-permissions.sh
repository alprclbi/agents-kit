#!/bin/sh
set -eu
root=$1
cd "$root"
fail=0

# CLAUDE IZIN KURALLARI.
#
# Sert kurallar metinde degil istemcinin izin katmaninda durur: deny kurali
# istem olmadan engeller, ask kurali kullaniciya sorar. Kanonik liste
# .agents/templates/project/claude-permissions.json; init ve update onu
# projenin .claude/settings.json dosyasina ekleyerek birlestirir. Kitin
# kendi ayari da bu listeyi tasimali, yoksa kurulum yuku listeden kopar.

template=.agents/templates/project/claude-permissions.json
settings=.claude/settings.json
[ -f "$template" ] || { printf 'FAIL kanonik izin listesi yok: %s\n' "$template" >&2; exit 1; }
jq -e '.permissions.deny | type == "array" and length > 0' "$template" >/dev/null \
  || { printf 'FAIL kanonik listede deny yok\n' >&2; fail=1; }

for kind in deny ask; do
  missing=$(jq -rn --slurpfile t "$template" --slurpfile s "$settings" \
    "(\$t[0].permissions.$kind // []) - (\$s[0].permissions.$kind // []) | .[]")
  [ -z "$missing" ] || { printf 'FAIL %s icinde eksik %s kurali:\n%s\n' "$settings" "$kind" "$missing" >&2; fail=1; }
done

# Korunan yollar deny DEGIL ask olmali: deny, kullanicinin istedigi
# guncellemeyi ve ajanin yeni kabul testi yazmasini da imkansiz kilar.
for path in '/.claude/settings.json' '/scripts/check.sh' '/tests/acceptance/**'; do
  jq -e --arg r "Edit($path)" '.permissions.ask | index($r) != null' "$template" >/dev/null \
    || { printf 'FAIL ask listesinde yok: Edit(%s)\n' "$path" >&2; fail=1; }
  if jq -e --arg r "Edit($path)" '.permissions.deny | index($r) != null' "$template" >/dev/null; then
    printf 'FAIL korunan yol deny listesinde: Edit(%s)\n' "$path" >&2; fail=1
  fi
done

# Sir dosyasi okuma ve geri alinamayan git komutlari deny listesinde.
for rule in 'Read(./.env)' 'Bash(git reset --hard*)' 'Bash(git push --force*)' 'Bash(gh pr merge*)'; do
  jq -e --arg r "$rule" '.permissions.deny | index($r) != null' "$template" >/dev/null \
    || { printf 'FAIL deny listesinde yok: %s\n' "$rule" >&2; fail=1; }
done

# init ve update skill'leri birlestirme kuralini anlatmali.
for skill in skills/init/SKILL.md skills/update/SKILL.md; do
  grep -Fq 'claude-permissions.json' "$skill" \
    || { printf 'FAIL %s izin birlestirmesini anlatmiyor\n' "$skill" >&2; fail=1; }
done

[ "$fail" -eq 0 ] || exit 1
printf 'PASS claude-permissions\n'
