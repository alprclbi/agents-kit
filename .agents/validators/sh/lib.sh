#!/bin/sh

ak_find_root() {
  start=$1
  current=$(CDPATH= cd -- "$start" 2>/dev/null && pwd -P) || return 3
  while :; do
    if [ -f "$current/AGENTS.md" ] && [ -f "$current/.agents/config.json" ]; then
      printf '%s\n' "$current"
      return 0
    fi
    [ "$current" != / ] || return 3
    current=$(dirname -- "$current")
  done
}

# Hook girisleri icin kok kesfi. Once Git koku denenir ve orada iskele
# varsa o secilir; yoksa ak_find_root ile cwd'den yukari isaretci aranir.
# Codex hook komutlari bu mantigi uc hook x iki kabukta alti kez satir ici
# tasiyordu; hata alti yerde ayri ayri duzeltilmek zorundaydi.
# ps/AgentKit.psm1 Resolve-AgentKitDiscoveredRoot ile PARITE.
ak_discover_root() {
  ak_discover_start=$1
  ak_discover_git=$(CDPATH= cd -- "$ak_discover_start" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || ak_discover_git=''
  if [ -n "$ak_discover_git" ] && [ -f "$ak_discover_git/.agents/config.json" ]; then
    CDPATH= cd -- "$ak_discover_git" 2>/dev/null && pwd -P && return 0
  fi
  ak_find_root "$ak_discover_start"
}

ak_json_get() {
  file=$1
  expression=$2
  if command -v jq >/dev/null 2>&1; then
    jq -r "$expression // empty" "$file"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys
value=json.load(open(sys.argv[1],encoding="utf-8"))
for part in sys.argv[2].lstrip(".").split("."):
    if not part: continue
    if not isinstance(value,dict) or part not in value: sys.exit(0)
    value=value[part]
if value is None: sys.exit(0)
if isinstance(value,bool): print(str(value).lower())
elif isinstance(value,(dict,list)): print(json.dumps(value,ensure_ascii=False,separators=(",",":")))
else: print(value)' "$file" "$expression"
  elif command -v node >/dev/null 2>&1; then
    node -e 'const fs=require("fs"); let v=JSON.parse(fs.readFileSync(process.argv[1],"utf8")); for(const p of process.argv[2].replace(/^\./,"").split(".")){if(!p)continue;if(v===null||typeof v!=="object"||!(p in v))process.exit(0);v=v[p]} if(v!==null)process.stdout.write(typeof v==="object"?JSON.stringify(v):String(v));' "$file" "$expression"
  else
    printf 'AKE901 JSON ayrıştırıcı bulunamadı\n' >&2
    return 3
  fi
}

ak_json_quote() {
  value=$1
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$value" | jq -Rsa .
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; print(json.dumps(sys.argv[1],ensure_ascii=False))' "$value"
  elif command -v node >/dev/null 2>&1; then
    node -e 'process.stdout.write(JSON.stringify(process.argv[1]))' "$value"
  else
    printf 'AKE901 JSON ayrıştırıcı bulunamadı\n' >&2
    return 3
  fi
}

ak_json_array_from_lines() {
  if command -v jq >/dev/null 2>&1; then
    jq -sc .
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; print(json.dumps([json.loads(line) for line in sys.stdin if line.strip()],ensure_ascii=False,separators=(",",":")))'
  elif command -v node >/dev/null 2>&1; then
    node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.stdout.write(JSON.stringify(s.split(/\r?\n/).filter(Boolean).map(JSON.parse))))'
  else
    printf 'AKE901 JSON ayrıştırıcı bulunamadı\n' >&2
    return 3
  fi
}

ak_diag() {
  code=$1 severity=$2 blocking=$3 message=$4 path=$5 remediation=$6
  q_code=$(ak_json_quote "$code")
  q_severity=$(ak_json_quote "$severity")
  q_message=$(ak_json_quote "$message")
  if [ -n "$path" ]; then q_path=$(ak_json_quote "$path"); else q_path=null; fi
  if [ -n "$remediation" ]; then q_remediation=$(ak_json_quote "$remediation"); else q_remediation=null; fi
  printf '{"code":%s,"severity":%s,"blocking":%s,"message":%s,"path":%s,"remediation":%s}\n' "$q_code" "$q_severity" "$blocking" "$q_message" "$q_path" "$q_remediation"
}

ak_active_status() {
  case "$1" in draft|ready|in_progress|blocked|review) return 0 ;; *) return 1 ;; esac
}

ak_list_active_work() {
  root=$1
  active_root="$root/.agents/changes/active"
  [ -d "$active_root" ] || return 0
  for file in "$active_root"/*/work.json; do
    [ -f "$file" ] || continue
    status=$(ak_json_get "$file" '.status') || exit $?
    if ak_active_status "$status"; then
      id=$(ak_json_get "$file" '.id') || exit $?
      [ -n "$id" ] && printf '%s\t%s\n' "$id" "$file"
    fi
  done
}

# Salt okunur kabuk komutu siniflandirmasi. Fail-closed: taninmayan her
# komut mutasyondur. Sozlesme: .agents/contracts/tool-gate.md
#
# Amac kapiyi gevsetmek degil: engellenen kullanicinin durumu gorup
# cozebilmesi. Tani komutlari da kapanirsa kapi kendi kendini kilitler.
#
# Boru hatti yalniz HER parcasi salt okunursa salt okunurdur; tee, xargs,
# sh gibi yazabilen bir parca butun zinciri mutasyon yapar. Satir sonu
# ikinci bir komut demektir; parantez PowerShell'de alt ifade calistirir.
ak_readonly_command() {
  ak_ro_text=$1
  [ -n "$ak_ro_text" ] || return 1
  ak_ro_newline='
'
  ak_ro_cr=$(printf '\r')
  case "$ak_ro_text" in
    *'>'*|*'<'*|*'||'*|*'&'*|*';'*|*'`'*|*'$('*|*'${'*|*'('*|*'{'*|*"$ak_ro_newline"*|*"$ak_ro_cr"*) return 1 ;;
  esac
  ak_ro_rest=$ak_ro_text
  while :; do
    ak_readonly_segment "${ak_ro_rest%%|*}" || return 1
    case "$ak_ro_rest" in
      *'|'*) ak_ro_rest=${ak_ro_rest#*|} ;;
      *) return 0 ;;
    esac
  done
}

# Tek bir boru parcasi. Bayrak kontrolu tirnak ve ters bolu silinmis metin
# uzerinde yapilir: kabuk '-ex''ec' yazimini -exec olarak calistirir.
# Komut adi buyuk/kucuk harf duyarsizdir (PowerShell cmdlet'leri);
# secenekler duyarlidir.
ak_readonly_segment() {
  ak_ro_segment=$1
  ak_ro_plain=$(printf '%s' "$ak_ro_segment" | tr -d "'\"\\\\")
  ak_ro_verb=$(printf '%s' "$ak_ro_segment" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')
  [ -n "$ak_ro_verb" ] || return 1
  case "$ak_ro_verb" in
    ls|cat|head|tail|wc|pwd|echo|grep|egrep|fgrep|jq|cut) return 0 ;;
    get-content|gc|get-childitem|gci|dir|get-item|get-location|test-path|resolve-path) return 0 ;;
    select-object|select|select-string|sls|measure-object|measure|sort-object) return 0 ;;
    format-table|ft|format-list|fl|out-string) return 0 ;;
    rg)
      # --pre her dosya icin keyfi bir komut calistirir.
      case "$ak_ro_plain" in *--pre*) return 1 ;; esac
      return 0
      ;;
    find)
      case "$ak_ro_plain" in *-exec*|*-ok*|*-delete*|*-fprint*|*-fls*) return 1 ;; esac
      return 0
      ;;
    sort)
      # -o ve --output dosyaya yazar; --compress-program komut calistirir.
      set -f
      # shellcheck disable=SC2086
      set -- $ak_ro_plain
      set +f
      shift
      for ak_ro_arg in "$@"; do
        case "$ak_ro_arg" in --output*|--compress-program*|-o*|-[!-]*o*) return 1 ;; esac
      done
      return 0
      ;;
    git)
      # --output diff/log ciktisini dosyaya yazar.
      case "$ak_ro_plain" in *--output*) return 1 ;; esac
      set -f
      # shellcheck disable=SC2086
      set -- $ak_ro_plain
      set +f
      shift
      ak_readonly_git "$@"
      return $?
      ;;
    *) return 1 ;;
  esac
}

# git yalniz okuyan alt komutlarla kabul edilir. Genel secenekten yalniz
# -C ve --no-pager gecer: -c ile pager veya diff araci komut calistirabilir.
ak_readonly_git() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -C) [ "$#" -ge 2 ] || return 1; shift 2 ;;
      --no-pager) shift ;;
      -*) return 1 ;;
      *) break ;;
    esac
  done
  [ "$#" -gt 0 ] || return 1
  ak_ro_sub=$1
  shift
  case "$ak_ro_sub" in
    status|log|diff|show|rev-parse|ls-files|blame|describe) return 0 ;;
    worktree)
      if [ "$#" -ge 1 ] && [ "$1" = list ]; then return 0; fi
      return 1
      ;;
    stash)
      if [ "$#" -ge 1 ] && { [ "$1" = list ] || [ "$1" = show ]; }; then return 0; fi
      return 1
      ;;
    remote)
      [ "$#" -gt 0 ] || return 0
      case "$1" in
        -v|--verbose) [ "$#" -eq 1 ] || return 1; return 0 ;;
        get-url|show) return 0 ;;
        *) return 1 ;;
      esac
      ;;
    branch) ak_readonly_git_branch "$@"; return $? ;;
    *) return 1 ;;
  esac
}

# `git branch ad` dal olusturur. Konumsal arguman yalniz liste kipini acan
# bir secenekle birlikte (desen veya commit olarak) kabul edilir.
ak_readonly_git_branch() {
  ak_ro_list=false
  ak_ro_positional=false
  for ak_ro_arg in "$@"; do
    case "$ak_ro_arg" in
      -l|--list|--contains|--no-contains|--merged|--no-merged|--points-at) ak_ro_list=true ;;
      --contains=*|--no-contains=*|--merged=*|--no-merged=*|--points-at=*) ak_ro_list=true ;;
      -a|--all|-r|--remotes|-v|-vv|--verbose|--show-current|-i|--ignore-case) ;;
      --color|--color=*|--no-color|--column|--column=*|--no-column|--sort=*|--format=*|--abbrev=*|--no-abbrev|--omit-empty) ;;
      -*) return 1 ;;
      *) ak_ro_positional=true ;;
    esac
  done
  if [ "$ak_ro_positional" = true ] && [ "$ak_ro_list" != true ]; then return 1; fi
  return 0
}

# Kit bu projede kurulu mu? Plugin kullanici seviyesinde etkinlestirildiginde
# hooks/hooks.json HER projede calisir, yalniz iskelenin bulundugu projede
# degil. Kurulu olmayan projede dogrulayicinin yapacagi is yoktur: hicbir
# cikti vermeden cekilir.
#
# Isaret olarak config.json secilir cunku ak_profile'in okudugu dosya odur;
# daha gevsek bir isaret (ornegin yalniz .agents/ dizini) kapiyi gercek
# ihtiyactan genis acar ve kitin kurulu oldugu projede denetimi sessizce
# dusurebilir.
ak_kit_installed() {
  [ -f "$1/.agents/config.json" ]
}

# Profil yalniz BEYANDAN cozulur. Aktif is sayisi burada hic okunmaz:
# tek gelistirici on isi acik tutup ayri oturumlarda yurutebilir ve bu
# onu ekip yapmaz. Sayimdan cikarim yapmak kullaniciyi kilitliyordu.
#
# high-assurance ve auto kaldirildi; eski degerler reddedilmez, sirasiyla
# team ve solo olarak calisir ve AKW102 ile uyarilir.
# Salt okunur MCP araci siniflandirmasi. Ad mcp__<sunucu>__<eylem>
# bicimindedir; karar yalniz eylem parcasinin fiilinden verilir:
# get, list, read, search. Alt cizgi veya buyuk harfle ayrilmis fiil
# sayilir (get_me, listIssues); "target" gibi rastlanti eslesmez. Bilesik
# eylem (get_or_create, read_and_delete) mutasyondur. Fail-closed: taninmayan
# her MCP araci mutasyondur. Ayni sozlesme Test-AgentKitReadOnlyMcpTool
# (AgentKit.psm1) icinde; parite testi readonly-command.sh icinde.
#
# Fiil kuralina uymayan ama proje dosyasina dokunmayan istemci arayuzu
# araclari (gorev listesi, pano, bolum isareti) adlariyla acik listededir;
# yoksa kapi her gorev listesi guncellemesini de reddeder.
ak_readonly_mcp_tool() {
  tool=$1
  case "$tool" in
    mcp__ccd_turn__update_plan|mcp__ccd_session__mark_chapter|mcp__ccd_view__?*) return 0 ;;
    mcp__visualize__read_me|mcp__visualize__show_widget) return 0 ;;
    mcp__claude-artifacts__guide|mcp__claude-artifacts__describe_capabilities) return 0 ;;
    mcp__Claude_Browser__find|mcp__Claude_Browser__tabs_context|mcp__Claude_Browser__preview_logs) return 0 ;;
  esac
  case "$tool" in mcp__?*__?*) ;; *) return 1 ;; esac
  action=${tool##*__}
  case "$action" in *_and_*|*_or_*) return 1 ;; esac
  case "$action" in
    get|list|read|search) return 0 ;;
    get_?*|list_?*|read_?*|search_?*) return 0 ;;
    get[[:upper:]]*|list[[:upper:]]*|read[[:upper:]]*|search[[:upper:]]*) return 0 ;;
    *) return 1 ;;
  esac
}

ak_profile() {
  root=$1
  configured=$(ak_json_get "$root/.agents/config.json" '.profile') || return $?
  base=solo
  case "$configured" in
    solo|team) base=$configured ;;
    high-assurance) base=team ;;
    *) base=solo ;;
  esac
  # work.json yalniz SIKILASTIRABILIR: solo -> team. Ters yon kabul edilmez.
  if [ "$base" = solo ]; then
    set +e
    resolved=$(ak_resolve_work_id "$root" "${2:-}" "${3:-}" 2>/dev/null)
    set -e
    if [ -n "$resolved" ]; then
      work_file="$root/.agents/changes/active/$resolved/work.json"
      if [ -f "$work_file" ]; then
        work_profile=$(ak_json_get "$work_file" '.profile' 2>/dev/null) || work_profile=''
        case "$work_profile" in team|high-assurance) base=team ;; esac
      fi
    fi
  fi
  printf '%s\n' "$base"
}

# Cozum sirasi: acik work-id -> isaretci dosyasi -> branch -> tek aktif is.
#
# Hook ayri surecte calisir ve sohbetteki niyeti goremez; on is acikken
# hangisinde olundugunu ancak isaretci dosyasi soyler.
#
# Cikti tek satir, sekmeyle ayrilmis: <id>\t<kaynak>\t<bayat-isaretci>
# Cozulemedigi durumda id bostur ama kaynak ve bayat bilgisi yine basilir;
# komut ikamesi alt kabukta calistigi icin degisken ile bildirilemez.
# Kaynak degerleri: explicit, pointer, branch, single, none.
ak_resolve_work() {
  root=$1 branch=${2:-} explicit_id=${3:-}
  stale=''
  active=$(ak_list_active_work "$root") || return $?
  if [ -n "$explicit_id" ]; then
    matches=$(printf '%s\n' "$active" | awk -F '\t' -v id="$explicit_id" '$1==id')
    if [ "$(printf '%s\n' "$matches" | awk 'NF {n++} END {print n+0}')" -eq 1 ]; then
      printf '%s\texplicit\t\n' "$explicit_id"
      return 0
    fi
    printf '\tnone\t\n'
    return 1
  fi
  pointer_file="$root/.agents/runtime/current-work"
  if [ -f "$pointer_file" ]; then
    pointer_id=$(tr -d ' \r\n' < "$pointer_file")
    if [ -n "$pointer_id" ]; then
      pointer_match=$(printf '%s\n' "$active" | awk -F '\t' -v id="$pointer_id" '$1==id')
      if [ "$(printf '%s\n' "$pointer_match" | awk 'NF {n++} END {print n+0}')" -eq 1 ]; then
        printf '%s\tpointer\t\n' "$pointer_id"
        return 0
      fi
      # Bayat isaretci: sessizce yanlis ise yazma, cagirana bildir.
      stale=$pointer_id
    fi
  fi
  if [ -n "$branch" ]; then
    branch_matches=''
    while IFS="$(printf '\t')" read -r id file; do
      [ -n "$id" ] || continue
      work_branch=$(ak_json_get "$file" '.git.branch') || return $?
      [ "$work_branch" = "$branch" ] && branch_matches="${branch_matches}${id}\n"
    done <<EOF
$active
EOF
    count=$(printf '%b' "$branch_matches" | awk 'NF {n++} END {print n+0}')
    if [ "$count" -eq 1 ]; then
      printf '%s\tbranch\t%s\n' "$(printf '%b' "$branch_matches" | awk 'NF && !seen {print; seen=1}')" "$stale"
      return 0
    fi
    if [ "$count" -gt 1 ]; then
      printf '\tnone\t%s\n' "$stale"
      return 2
    fi
  fi
  count=$(printf '%s\n' "$active" | awk 'NF {n++} END {print n+0}')
  if [ "$count" -eq 1 ]; then
    printf '%s\tsingle\t%s\n' "$(printf '%s\n' "$active" | awk -F '\t' 'NF && !seen {print $1; seen=1}')" "$stale"
    return 0
  fi
  printf '\tnone\t%s\n' "$stale"
  [ "$count" -eq 0 ] && return 1
  return 2
}

# Yalniz work-id isteyen cagiranlar icin ince sarmalayici.
ak_resolve_work_id() {
  ak_resolve_work "$@" | awk -F '\t' 'NR==1 {print $1}'
}

# Markdown bolumunun ilk anlamli satiri. Bolum "## <baslik>" satiriyla
# baslar, sonraki "## " ile biter; bos satir ve alt baslik atlanir, madde
# isareti silinir. Bolum yoksa veya bossa hicbir sey basmaz.
ak_md_section_first() {
  awk -v heading="## $2" '
    { sub(/\r$/, "") }
    $0 == heading { inside = 1; next }
    inside && /^## / { exit }
    inside && $0 !~ /^[[:space:]]*$/ && $0 !~ /^#/ {
      sub(/^[[:space:]]*[-*][[:space:]]+/, "")
      print
      exit
    }
  ' "$1"
}

# Kabul kriterleri bolumundeki isaretlenmemis maddeler ("- [ ] ...").
ak_md_open_criteria() {
  awk '
    { sub(/\r$/, "") }
    $0 == "## Kabul kriterleri" { inside = 1; next }
    inside && /^## / { exit }
    inside && /^[[:space:]]*[-*][[:space:]]+\[[[:space:]]\][[:space:]]*/ {
      sub(/^[[:space:]]*[-*][[:space:]]+\[[[:space:]]\][[:space:]]*/, "")
      print
    }
  ' "$1"
}

# Oturum basi "nerede kalmistik" ozeti: asama, son checkpoint, siradaki
# adim ve acik kabul olcutleri tek blokta. Kaynak yalniz is kaydidir;
# tahmin uretmez, eksik alan "kayıtlı değil" yazar. Spec yolu proje
# disina cikiyorsa okunmaz. ps/AgentKit.psm1 Get-AgentKitWorkSummary ile
# METIN PARITESI tasir.
ak_work_summary() {
  sum_root=$1 sum_id=$2
  sum_dir="$sum_root/.agents/changes/active/$sum_id"
  sum_phase='' sum_next=''
  if [ -f "$sum_dir/status.md" ]; then
    sum_phase=$(ak_md_section_first "$sum_dir/status.md" 'Mevcut aşama')
    sum_next=$(ak_md_section_first "$sum_dir/status.md" 'Sıradaki en küçük güvenli adım')
  fi
  sum_updated=$(ak_json_get "$sum_dir/work.json" '.updatedAt' 2>/dev/null) || sum_updated=''
  sum_spec=$(ak_json_get "$sum_dir/work.json" '.artifacts.spec' 2>/dev/null) || sum_spec=''
  case "$sum_spec" in /*|*..*|*'\'*|[A-Za-z]:*) sum_spec='' ;; esac
  printf 'Özet:\n'
  printf -- '- Aşama: %s\n' "${sum_phase:-kayıtlı değil}"
  printf -- '- Son checkpoint: %s\n' "${sum_updated:-kayıtlı değil}"
  printf -- '- Sıradaki adım: %s\n' "${sum_next:-kayıtlı değil}"
  if [ -n "$sum_spec" ] && [ -f "$sum_root/$sum_spec" ]; then
    sum_open=$(ak_md_open_criteria "$sum_root/$sum_spec")
    sum_count=$(printf '%s' "$sum_open" | awk 'NF {n++} END {print n+0}')
    printf -- '- Açık kabul ölçütü: %s\n' "$sum_count"
    printf '%s\n' "$sum_open" | awk 'NF && n < 5 {print "  - " $0; n++}'
    [ "$sum_count" -le 5 ] || printf '  - (+%s daha)\n' "$((sum_count - 5))"
  else
    printf -- '- Açık kabul ölçütü: spec kayıtlı değil\n'
  fi
}

ak_instruction_budget() {
  root=$1 cwd=$2 explicit_limit=${3:-}
  root=$(CDPATH= cd -- "$root" && pwd -P) || return 3
  cwd=$(CDPATH= cd -- "$cwd" && pwd -P) || return 3
  case "$cwd" in "$root"|"$root"/*) ;; *) return 3 ;; esac
  total=0
  current=$root
  while :; do
    instruction=''
    [ ! -f "$current/AGENTS.override.md" ] || instruction="$current/AGENTS.override.md"
    [ -n "$instruction" ] || { [ ! -f "$current/AGENTS.md" ] || instruction="$current/AGENTS.md"; }
    if [ -n "$instruction" ]; then
      size=$(wc -c < "$instruction" | tr -d ' ')
      total=$((total + size))
    fi
    [ "$current" != "$cwd" ] || break
    remainder=${cwd#"$current"/}
    component=${remainder%%/*}
    current="$current/$component"
  done
  if [ -n "$explicit_limit" ]; then
    limit=$explicit_limit source=explicit
  elif [ -f "$root/.codex/config.toml" ]; then
    limit=$(sed -n 's/^[[:space:]]*project_doc_max_bytes[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$root/.codex/config.toml" | tail -n 1)
    if [ -n "$limit" ]; then source=project; else limit=$(ak_json_get "$root/.agents/config.json" '.instructionBudgets.codexDefaultProjectDocMaxBytes'); source=reference; fi
  else
    limit=$(ak_json_get "$root/.agents/config.json" '.instructionBudgets.codexDefaultProjectDocMaxBytes')
    source=reference
  fi
  printf '%s\t%s\t%s\n' "$total" "$limit" "$source"
}

ak_limit_utf8() {
  text=$1 max=$2
  if command -v jq >/dev/null 2>&1; then
    jq -nr --arg text "$text" --argjson max "$max" '$text[0:$max]'
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys; print(sys.argv[1][:int(sys.argv[2])],end="")' "$text" "$max"
  elif command -v node >/dev/null 2>&1; then
    node -e 'process.stdout.write(Array.from(process.argv[1]).slice(0,Number(process.argv[2])).join(""))' "$text" "$max"
  else
    return 3
  fi
}

# Degisken adlari cagiranin left/right degiskenlerini ezmesin diye onekli.
ak_path_overlap() {
  ak_po_left=$(printf '%s\n' "$1" | sed 's:/\*\*$::')
  ak_po_right=$(printf '%s\n' "$2" | sed 's:/\*\*$::')
  [ "$ak_po_left" = "$ak_po_right" ] && return 0
  case "$ak_po_left/" in "$ak_po_right/"*) return 0 ;; esac
  case "$ak_po_right/" in "$ak_po_left/"*) return 0 ;; esac
  return 1
}

# Ucuncu arguman (hedef) verilirse yalniz o dosyayi kapsayan cakisma
# basilir: hedef, diger isin cakisan yolunun altinda olmalidir. Kaynak,
# port ve migration cakismalari dosya yoluna baglanamaz; hedefli sorguda
# atlanir ve cagiran onlari uyari olarak gosterir.
ak_detect_conflicts() {
  root=$1 selected_id=$2 conflict_target=${3:-}
  command -v jq >/dev/null 2>&1 || return 0
  selected_file=$(ak_list_active_work "$root" | awk -F '\t' -v id="$selected_id" '$1==id && !seen {print $2; seen=1}')
  [ -n "$selected_file" ] || return 0
  while IFS="$(printf '\t')" read -r other_id other_file; do
    [ -n "$other_id" ] || continue
    [ "$other_id" != "$selected_id" ] || continue
    for section in resources ports migrations; do
      [ -z "$conflict_target" ] || continue
      left_values=$(jq -r ".ownership.$section[]?" "$selected_file")
      right_values=$(jq -r ".ownership.$section[]?" "$other_file")
      for left in $left_values; do
        printf '%s\n' "$right_values" | grep -Fx "$left" >/dev/null && { printf '%s:%s:%s\n' "$other_id" "$section" "$left"; return 0; }
      done
    done
    while IFS= read -r left; do
      [ -n "$left" ] || continue
      while IFS= read -r right; do
        [ -n "$right" ] || continue
        ak_path_overlap "$left" "$right" || continue
        if [ -n "$conflict_target" ]; then ak_path_overlap "$conflict_target" "$right" || continue; fi
        printf '%s:paths:%s|%s\n' "$other_id" "$left" "$right"
        return 0
      done <<EOT
$(jq -r '.ownership.paths[]?' "$other_file")
EOT
    done <<EOT
$(jq -r '.ownership.paths[]?' "$selected_file")
EOT
  done <<EOT
$(ak_list_active_work "$root")
EOT
}

# Yazma aracinin hedef yolunu proje kokune gore goreli yapar.
# Cikis: 0 = kok icinde (goreli yol basilir), 1 = kok disinda,
# 2 = guvenle cozulemedi. `..` veya `.` parcasi iceren yol cozulmez:
# metin uzerinde normalize etmek kok disina ya da muaf alana kacisa izin verir.
# Resolve-AgentKitTarget (AgentKit.psm1) ile PARITE; test target-gate.sh.
ak_relative_target() {
  ak_rt_root=$(ak_normalize_path "$1")
  ak_rt_target=$(ak_normalize_path "$2")
  [ -n "$ak_rt_target" ] || return 2
  case "/$ak_rt_target/" in */../*|*/./*) return 2 ;; esac
  case "$ak_rt_target" in /*) ;; *) ak_rt_target="$ak_rt_root/$ak_rt_target" ;; esac
  case "$ak_rt_target" in
    "$ak_rt_root"/*) printf '%s\n' "${ak_rt_target#"$ak_rt_root"/}"; return 0 ;;
  esac
  # Windows dosya sistemi buyuk/kucuk harf duyarsizdir.
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*)
      ak_rt_root_l=$(printf '%s' "$ak_rt_root" | tr '[:upper:]' '[:lower:]')
      ak_rt_target_l=$(printf '%s' "$ak_rt_target" | tr '[:upper:]' '[:lower:]')
      case "$ak_rt_target_l" in
        "$ak_rt_root_l"/*) printf '%s\n' "$ak_rt_target" | cut -c "$(( ${#ak_rt_root} + 2 ))-"; return 0 ;;
      esac
      ;;
  esac
  return 1
}

# Ters bolu -> bolu, `D:` -> `/d`, tekrarlanan ve sondaki bolu atilir.
ak_normalize_path() {
  printf '%s\n' "$1" | awk '{
    gsub(/\\/, "/")
    if (match($0, /^[A-Za-z]:/)) $0 = "/" tolower(substr($0, 1, 1)) substr($0, 3)
    gsub(/\/+/, "/")
    if (length($0) > 1) sub(/\/$/, "")
    print
  }'
}

# Is kaydi ve calisma alani yazimlari kapidan muaftir: sahiplik ve aktif is
# sorunlari yalniz bu dosyalar duzenlenerek cozulur. Kapsanirlarsa kapi
# kendi kendini kilitler.
ak_work_record_path() {
  case "$1" in .agents/changes/?*|.agents/runtime/?*) return 0 ;; *) return 1 ;; esac
}


# --- Claude hook kaynagi -------------------------------------------------
#
# AKW401 "hook yok" demeden once hook'un gelebilecegi her kaynak taranir.
# Kit 1.2.0 ile hook'lar plugin paketiyle geliyor: goc edilmis bir projede
# .claude/settings.json bos kalir ama mekanik koruma calisir. Yalniz proje
# dosyasina bakmak o projelerin hepsinde yanlis uyari uretir.

ak_claude_config_dir() {
  if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then printf '%s\n' "$CLAUDE_CONFIG_DIR"; return 0; fi
  [ -n "${HOME:-}" ] || return 1
  printf '%s/.claude\n' "$HOME"
}

# Bos nesne yapilandirma degildir: "hooks": {} hicbir hook yuklemez.
ak_claude_settings_hooks() {
  ak_settings_file=$1
  [ -f "$ak_settings_file" ] || return 1
  ak_settings_hooks=$(ak_json_get "$ak_settings_file" '.hooks') || return 1
  ak_settings_hooks=$(printf '%s' "$ak_settings_hooks" | tr -d ' \t\r\n')
  case "$ak_settings_hooks" in ''|'{}'|'[]'|null) return 1 ;; *) return 0 ;; esac
}

# Ilk arguman installed_plugins.json, kalanlar enabledPlugins tasiyabilecek
# ayar dosyalari ARTAN oncelik sirasinda: kullanici, proje, proje yerel.
# Ayni anahtar icin son dosya kazanir; Claude Code ayar onceligi de boyle
# calisir. Birlesim almak yanlis olurdu: kullanici acmis ama proje kapatmissa
# o projede hook yuklenmez. Etkinlik kontrolu atlanamaz; kurulu ama kapali bir
# plugin hic hook yuklemez ve sessiz kalmak korumayi oldugundan genis gosterir.
ak_claude_enabled_plugin_paths() {
  if command -v jq >/dev/null 2>&1; then
    jq -rs '
      (.[0].plugins // {}) as $installed
      | (reduce .[1:][] as $settings ({}; . + ($settings.enabledPlugins // {}))) as $merged
      | [$merged | to_entries[] | select(.value == true) | .key] as $enabled
      | $installed | to_entries[]
      | select(.key as $key | $enabled | index($key))
      | .value
      | (if type == "array" then .[] else . end)
      | select(type == "object" and .installPath != null)
      | .installPath
    ' "$@"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys
def load(path):
    try:
        with open(path,encoding="utf-8") as handle: return json.load(handle)
    except Exception: return None
installed=(load(sys.argv[1]) or {}).get("plugins") or {}
merged={}
for path in sys.argv[2:]:
    settings=load(path) or {}
    merged.update(settings.get("enabledPlugins") or {})
enabled=set(key for key,value in merged.items() if value is True)
for key,value in installed.items():
    if key not in enabled: continue
    for entry in (value if isinstance(value,list) else [value]):
        if isinstance(entry,dict) and entry.get("installPath"): print(entry["installPath"])' "$@"
  elif command -v node >/dev/null 2>&1; then
    node -e 'const fs=require("fs");
const load=p=>{try{return JSON.parse(fs.readFileSync(p,"utf8"))}catch(e){return null}};
const installed=(load(process.argv[1])||{}).plugins||{};
const merged={};
for(const p of process.argv.slice(2)){const s=load(p)||{};Object.assign(merged,s.enabledPlugins||{})}
const enabled=new Set(Object.entries(merged).filter(([,v])=>v===true).map(([k])=>k));
for(const[k,v] of Object.entries(installed)){if(!enabled.has(k))continue;for(const e of (Array.isArray(v)?v:[v]))if(e&&typeof e==="object"&&e.installPath)console.log(e.installPath)}' "$@"
  else
    printf 'AKE901 JSON ayrıştırıcı bulunamadı\n' >&2
    return 3
  fi
}

# Windows'ta jq (ve bazi awk yapilari) stdout'a CRLF yazar. Yola yapisan
# \r sessizce "dosya yok" sonucu uretir; hata yalniz POSIX kabuklarinda
# gorunur cunku Git Bash'in bash'i CR'i yutuyor. Bu yuzden kabuga donen
# her yol listesi tr -d ile temizlenir.
ak_claude_plugin_hooks() {
  ak_hook_root=$1
  ak_hook_config=$2
  ak_hook_installed="$ak_hook_config/plugins/installed_plugins.json"
  [ -f "$ak_hook_installed" ] || return 1
  set -- "$ak_hook_installed"
  for ak_hook_settings in "$ak_hook_config/settings.json" "$ak_hook_root/.claude/settings.json" "$ak_hook_root/.claude/settings.local.json"; do
    if [ -f "$ak_hook_settings" ]; then set -- "$@" "$ak_hook_settings"; fi
  done
  [ "$#" -gt 1 ] || return 1
  ak_hook_paths=$(ak_claude_enabled_plugin_paths "$@" 2>/dev/null | tr -d '\r') || return 1
  [ -n "$ak_hook_paths" ] || return 1
  ak_hook_ifs=$IFS
  IFS='
'
  ak_hook_found=1
  for ak_hook_package in $ak_hook_paths; do
    [ -n "$ak_hook_package" ] || continue
    if [ -f "$ak_hook_package/hooks/hooks.json" ]; then ak_hook_found=0; break; fi
  done
  IFS=$ak_hook_ifs
  return $ak_hook_found
}

ak_claude_hooks_active() {
  ak_active_root=$1
  ak_claude_settings_hooks "$ak_active_root/.claude/settings.json" && return 0
  ak_claude_settings_hooks "$ak_active_root/.claude/settings.local.json" && return 0
  ak_active_config=$(ak_claude_config_dir 2>/dev/null) || ak_active_config=''
  [ -n "$ak_active_config" ] || return 1
  ak_claude_settings_hooks "$ak_active_config/settings.json" && return 0
  ak_claude_plugin_hooks "$ak_active_root" "$ak_active_config" && return 0
  return 1
}

# --- Codex hook kaynagi --------------------------------------------------
#
# Claude tarafiyla ayni hata sinifi: yalniz <proje>/.codex/hooks.json dosyasina
# bakmak, plugin ile kurulmus projelerde yanlis uyari uretir. Codex'in kayit
# yeri JSON degil TOML'dur ve kurulu plugin listesi tutan bir dosya yoktur;
# tek otorite <CODEX_HOME>/config.toml dosyasidir.

ak_codex_home() {
  if [ -n "${CODEX_HOME:-}" ]; then printf '%s\n' "$CODEX_HOME"; return 0; fi
  [ -n "${HOME:-}" ] || return 1
  printf '%s/.codex\n' "$HOME"
}

# [plugins."ad@market"] bloklarindan enabled = true olanlarin anahtarlarini
# basar. Tam TOML ayristirmaya gerek yok: Codex bu bloklari bolum basligi
# olarak yazar ve anahtar @ tasidigi icin daima tirnaklidir. Alt bolum
# ([plugins."ad@market".policy]) kasitla eslesmez; oradaki enabled baska
# seyi anlatir.
ak_codex_enabled_plugins() {
  ak_codex_config=$1
  [ -f "$ak_codex_config" ] || return 0
  awk '
    /^[[:space:]]*\[/ {
      current = ""
      header = $0
      if (header ~ /^[[:space:]]*\[plugins\."[^"]+"\][[:space:]]*$/) {
        sub(/^[[:space:]]*\[plugins\."/, "", header)
        sub(/"\][[:space:]]*$/, "", header)
        current = header
      }
      next
    }
    current != "" && $0 ~ /^[[:space:]]*enabled[[:space:]]*=[[:space:]]*true[[:space:]]*(#.*)?$/ { print current }
  ' "$ak_codex_config"
}

# Codex hook'u kaydedip kullanici guvendiyse config.toml icine
# [hooks.state."<anahtar>:<dosya>:<olay>:i:j"] yazar. Bu kayit paket
# yerlesiminden bagimsiz ve guven duzeyinde bir kanittir.
ak_codex_hook_state() {
  ak_state_config=$1
  ak_state_key=$2
  [ -f "$ak_state_config" ] || return 1
  grep -F "[hooks.state.\"$ak_state_key:" "$ak_state_config" >/dev/null 2>&1
}

ak_codex_plugin_hooks() {
  ak_codex_dir=$1
  ak_codex_file="$ak_codex_dir/config.toml"
  [ -f "$ak_codex_file" ] || return 1
  ak_codex_keys=$(ak_codex_enabled_plugins "$ak_codex_file" | tr -d '\r') || return 1
  [ -n "$ak_codex_keys" ] || return 1
  ak_codex_ifs=$IFS
  IFS='
'
  ak_codex_found=1
  for ak_codex_key in $ak_codex_keys; do
    [ -n "$ak_codex_key" ] || continue
    if ak_codex_hook_state "$ak_codex_file" "$ak_codex_key"; then ak_codex_found=0; break; fi
    ak_codex_name=${ak_codex_key%@*}
    ak_codex_market=${ak_codex_key#*@}
    [ "$ak_codex_name" != "$ak_codex_key" ] || continue
    for ak_codex_package in "$ak_codex_dir/plugins/cache/$ak_codex_market/$ak_codex_name"/*; do
      [ -f "$ak_codex_package/hooks/hooks.json" ] || continue
      ak_codex_found=0
      break
    done
    [ "$ak_codex_found" = 1 ] || break
  done
  IFS=$ak_codex_ifs
  return $ak_codex_found
}

ak_codex_hooks_active() {
  ak_codex_project=$1
  [ ! -f "$ak_codex_project/.codex/hooks.json" ] || return 0
  ak_codex_home_dir=$(ak_codex_home 2>/dev/null) || ak_codex_home_dir=''
  [ -n "$ak_codex_home_dir" ] || return 1
  [ ! -f "$ak_codex_home_dir/hooks.json" ] || return 0
  ak_codex_plugin_hooks "$ak_codex_home_dir" && return 0
  return 1
}
