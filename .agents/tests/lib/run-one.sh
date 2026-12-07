#!/bin/sh
# Kosucunun (run.sh) paralel isci betigi: tek bir statik testi veya kabul
# durumunu kosar ve sonuc satirini kendi dosyasina yazar. Sonuc dosyalari
# ayri oldugu icin isciler birbirini beklemez; run.sh hepsini sirayla
# birlestirir.
#
# Kullanim (proje kokunden):
#   run-one.sh <proje-koku> <cikti-dizini> static|<.agents/tests/static/x.sh>
#   run-one.sh <proje-koku> <cikti-dizini> case|<cases.tsv satir numarasi>
#
# Basarisiz statik testin ciktisi static-<ad>.log dosyasina yazilir; run.sh
# onu kosu bitince sirayla basar, paralel ciktilar birbirine karismaz.
set -u
project_root=$1
out=$2
item=$3
test_root="$project_root/.agents/tests"
mode=${item%%|*}
arg=${item#*|}

case "$mode" in
  static)
    name=$(basename -- "$arg")
    row="$out/static-$name.tsv"
    if output=$(sh "$arg" "$project_root" 2>&1); then
      printf 'static:%s\tPASS\tPASS\t%s\n' "$name" ".agents/tests/static/$name" > "$row"
    else
      code=$?
      printf 'static:%s\tFAIL\texit-%s\t%s\n' "$name" "$code" ".agents/tests/static/$name" > "$row"
      printf '%s\n' "$output" > "$out/static-$name.log"
    fi
    ;;
  case)
    line=$(sed -n "${arg}p" "$test_root/scenarios/cases.tsv")
    tab=$(printf '\t')
    IFS=$tab read -r id name fixture class profile expected <<EOF
$line
EOF
    [ -n "${id:-}" ] || { printf 'E_RUN_ONE_EMPTY_CASE %s\n' "$arg" >&2; exit 2; }
    case_row="$out/case-$id.tsv"
    row=''
    if row=$(sh "$test_root/lib/run-case.sh" "$project_root" "$id" "$test_root/fixtures/acceptance/$fixture" "$class" "$profile" "$expected"); then
      printf '%s\n' "$row" > "$case_row"
    else
      code=$?
      if [ -n "$row" ]; then printf '%s\n' "$row" > "$case_row"; else printf '%s\tFAIL\texit-%s\t%s\n' "$id" "$code" "$fixture" > "$case_row"; fi
    fi
    ;;
  *)
    printf 'E_RUN_ONE_MODE %s\n' "$item" >&2
    exit 2
    ;;
esac
exit 0
