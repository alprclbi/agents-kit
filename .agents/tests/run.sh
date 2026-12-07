#!/bin/sh
set -u

project_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
test_root="$project_root/.agents/tests"
results="$test_root/results/unix.tsv"
runtime_root="$project_root/.agents/runtime"
mkdir -p "$test_root/results" "$runtime_root"
run_tmp=$(mktemp -d "$runtime_root/test-run.XXXXXX") || {
  printf 'FAIL temporary results directory could not be created\n' >&2
  exit 3
}
results_tmp="$run_tmp/unix.tsv"
cleanup_results_tmp() {
  case ${run_tmp:-} in
    "$runtime_root"/test-run.*)
      for temp_file in "$run_tmp"/*.tsv "$run_tmp"/*.log; do
        [ ! -e "$temp_file" ] || rm -f -- "$temp_file"
      done
      rmdir -- "$run_tmp" 2>/dev/null || true
      ;;
  esac
  case ${isolated_home:-} in
    "$runtime_root"/test-home.*) rm -rf -- "$isolated_home" ;;
  esac
}
trap cleanup_results_tmp EXIT HUP INT TERM

# Dogrulayici artik kullanici Claude ve Codex yapilandirmasina da bakiyor. Sonuc
# gelistiricinin makinesinde plugin kurulu olup olmamasina gore degismesin diye
# butun kosum yalitilmis ve bos bir yapilandirma dizini kullanir. Tek tek
# kaynaklari sinayan test kendi degerini onune yazar.
isolated_home=$(mktemp -d "$runtime_root/test-home.XXXXXX") || {
  printf 'FAIL isolated Claude config directory could not be created\n' >&2
  exit 3
}
CLAUDE_CONFIG_DIR=$isolated_home
CODEX_HOME=$isolated_home
export CLAUDE_CONFIG_DIR CODEX_HOME

cd "$project_root" || exit 3

# Testler PARALEL kosulur. Her test kendi gecici dizinini kullanir ve sonuc
# satirini ayri dosyaya yazar (lib/run-one.sh). Windows'ta surec acmak pahali
# oldugu icin sirali kosu dakikalar suruyordu.
#
# Istisna: evals-contract.sh ve evals-stoppable.sh ayni
# .agents/evals/results kilidine ve STOP bayragina bakar; birbirleriyle
# ayni anda kosamazlar. Ikisi tek bir sirali grupta, digerleriyle paralel
# kosar.
#
# Is sayisi AGENTS_KIT_TEST_JOBS ile ayarlanir; varsayilan cekirdek sayisi,
# en fazla 8. 1 verilirse kosu siralidir.
jobs=${AGENTS_KIT_TEST_JOBS:-}
if [ -z "$jobs" ]; then
  jobs=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
  [ "$jobs" -le 8 ] 2>/dev/null || jobs=8
fi
case "$jobs" in ''|*[!0-9]*|0) printf 'FAIL AGENTS_KIT_TEST_JOBS gecersiz: %s\n' "$jobs" >&2; exit 3 ;; esac
worker="$test_root/lib/run-one.sh"
serial_group='evals-contract.sh evals-stoppable.sh'

(
  for name in $serial_group; do
    [ -f "$test_root/static/$name" ] && sh "$worker" "$project_root" "$run_tmp" "static|.agents/tests/static/$name"
  done
) &
serial_pid=$!

{
  for test in .agents/tests/static/*.sh; do
    case " $serial_group " in *" $(basename -- "$test") "*) continue ;; esac
    printf 'static|%s\n' "$test"
  done
  awk -F '\t' 'NR > 1 && NF && $1 != "" {print "case|" NR}' "$test_root/scenarios/cases.tsv"
} | xargs -P "$jobs" -I '{}' sh "$worker" "$project_root" "$run_tmp" '{}'
wait "$serial_pid"

# Basarisiz testlerin ciktisi kosu bitince, test adina gore sirayla.
for log_file in "$run_tmp"/static-*.log; do
  [ -f "$log_file" ] || continue
  cat -- "$log_file" >&2
done

expected_static=$(find "$test_root/static" -type f -name '*.sh' -print | awk 'NF {n++} END {print n+0}')
actual_static=$(find "$run_tmp" -type f -name 'static-*.tsv' -print | awk 'NF {n++} END {print n+0}')
[ "$actual_static" -eq "$expected_static" ] || { printf 'FAIL static result completeness expected=%s actual=%s\n' "$expected_static" "$actual_static" >&2; exit 2; }

expected_cases=$(awk -F '\t' 'NR > 1 && NF {n++} END {print n+0}' "$test_root/scenarios/cases.tsv")
actual_cases=$(find "$run_tmp" -type f -name 'case-*.tsv' -print | awk 'NF {n++} END {print n+0}')
[ "$actual_cases" -eq "$expected_cases" ] || { printf 'FAIL case result completeness expected=%s actual=%s\n' "$expected_cases" "$actual_cases" >&2; exit 2; }

{
  printf 'id\tstatus\tobserved\tevidence\n'
  for row_file in "$run_tmp"/static-*.tsv "$run_tmp"/case-*.tsv; do
    [ -f "$row_file" ] || continue
    cat -- "$row_file"
  done
} > "$results_tmp"

actual_rows=$(awk 'NR > 1 {n++} END {print n+0}' "$results_tmp")
expected_rows=$((expected_static + expected_cases))
[ "$actual_rows" -eq "$expected_rows" ] || { printf 'FAIL result completeness expected=%s actual=%s\n' "$expected_rows" "$actual_rows" >&2; exit 2; }

mv -- "$results_tmp" "$results"
cleanup_results_tmp
if [ -d "$run_tmp" ]; then
  printf 'FAIL temporary results directory could not be removed: %s\n' "$run_tmp" >&2
  exit 3
fi
run_tmp=''
results_tmp=''

if awk -F '\t' 'NR > 1 && ($2 == "FAIL" || $2 == "BLOCKED") { found=1 } END { exit !found }' "$results"; then
  printf 'FAIL acceptance; ayrıntı: %s\n' "$results" >&2
  exit 2
fi

awk -F '\t' 'NR > 1 {count[$2]++} END {printf "PASS acceptance"; for (key in count) printf " %s=%d", key, count[key]; printf "\n"}' "$results"
exit 0
