# Kapı Sözleşmesi

Kapının kapsadığı araç adlarının ve salt okunur kabuk kalıplarının tek doğruluk kaynağı. Matcher taşıyan her dosya bu listeyi eksiksiz içerir; `.agents/tests/static/tool-gate.sh` bunu her koşuda doğrular.

## Kapsanan araçlar

| Araç | Neden |
| --- | --- |
| Bash | Kabuk; komut salt okunur değilse yazar |
| PowerShell | Kabuk; Windows'ta Bash ile aynı yetkiye sahip |
| Write | Dosya yazar |
| Edit | Dosya yazar |
| MultiEdit | Dosya yazar |
| NotebookEdit | Dosya yazar |
| mcp__.* | Harici sistem; yetkisi bilinmez, kapsam dışı bırakılamaz. Salt okunur eylemler aşağıda |

## Salt okunur kabuk kalıpları

Kabuk araçlarında komut aşağıdaki kalıplardan birine uyuyorsa salt okunur sayılır ve kapı uygulanmaz. Liste dardır; tanınmayan her komut mutasyon sayılır.

Amaç kapıyı gevşetmek değil: engellenen kullanıcının durumu görüp çözebilmesi. Tanı komutları da kapanırsa kapı kendi kendini kilitler.

| Kalıp | Örnek |
| --- | --- |
| `git status` | `git status --short` |
| `git log` | `git log --oneline` |
| `git diff` | `git diff HEAD` |
| `git show` | `git show 6e03b01` |
| `git rev-parse` | `git rev-parse --show-toplevel` |
| `ls` | `ls -la` |
| `cat` | `cat AGENTS.md` |
| `head` | `head -20 x` |
| `tail` | `tail -5 x` |
| `wc` | `wc -l x` |
| `pwd` | `pwd` |
| `echo` | `echo test` |
| `grep` | `grep -rn TODO src` |
| `rg` | `rg -n TODO src` |
| `find` | `find . -name '*.md'` |
| `jq` | `jq .profile .agents/config.json` |
| `egrep`, `fgrep`, `cut` | `cut -f1 x` |
| `sort` | `sort x` |
| `git ls-files`, `git blame`, `git describe` | `git ls-files src` |
| `git worktree list` | `git worktree list` |
| `git stash list`, `git stash show` | `git stash list` |
| `git remote` | `git remote -v`, `git remote get-url origin` |
| `git branch` (yalnız listeleme) | `git branch -a`, `git branch --show-current`, `git branch --list 'feat/*'` |
| PowerShell okuma cmdlet'leri | `Get-Content x`, `Get-ChildItem`, `Select-Object -First 5` |

PowerShell cmdlet'leri: `Get-Content` (`gc`), `Get-ChildItem` (`gci`, `dir`), `Get-Item`, `Get-Location`, `Test-Path`, `Resolve-Path`, `Select-Object` (`select`), `Select-String` (`sls`), `Measure-Object` (`measure`), `Sort-Object`, `Format-Table` (`ft`), `Format-List` (`fl`), `Out-String`. Komut adı büyük/küçük harf duyarsızdır; seçenekler duyarlıdır.

`git` genel seçeneklerinden yalnız `-C <dizin>` ve `--no-pager` geçer. `-c` pager veya diff aracı üzerinden komut çalıştırabilir. `git branch` ancak konumsal argüman yoksa ya da liste kipini açan bir seçenek (`--list`, `-l`, `--contains`, `--merged`, `--no-merged`, `--points-at`) varsa salt okunurdur; `git branch ad` dal oluşturur.

### Boru hatları

`|` ile bağlanan zincir yalnız **her parçası** yukarıdaki kalıplardan birine uyuyorsa salt okunurdur: `git log --oneline | head -5` geçer, `git log | xargs rm` ve `cat x | sh` mutasyondur. Boş parça (`ls |`) reddedilir.

### Kalıp içi yasaklar

Bazı salt okunur araçlar bayrakla yazabilir veya komut çalıştırabilir. Bu bayraklar tırnak ve ters bölü silindikten sonra aranır; `'-ex''ec'` yazımı kabukta `-exec` olarak çalıştığı için gizlenemez.

| Araç | Mutasyon sayılan bayrak | Neden |
| --- | --- | --- |
| `find` | `-exec`, `-execdir`, `-ok`, `-okdir`, `-delete`, `-fprint*`, `-fls` | Komut çalıştırır, siler veya dosyaya yazar |
| `rg` | `--pre`, `--pre-glob` | Her dosya için keyfi komut çalıştırır |
| `git` | `--output` | diff/log çıktısını dosyaya yazar |
| `sort` | `-o`, `--output`, `--compress-program` | Dosyaya yazar veya komut çalıştırır |

## Her zaman mutasyon sayılan işaretler

Kalıp eşleşse bile şu işaretlerden biri varsa komut mutasyondur:

`>` `>>` `<` `||` `&` `&&` `;` `` ` `` `$(` `${` `(` `{` satır sonu

Yönlendirme dosyaya yazar, zincirleme ikinci bir komut çalıştırır, satır sonu yeni bir komut başlatır, değişken genişletmesi komutu çalışma anında değiştirir ve parantez PowerShell'de alt ifade çalıştırır (`echo (Remove-Item x)` silmeyi çalıştırır). Betik bloğu (`{ }`) izinli bir cmdlet'in argümanında komut çalıştırabilir (`Select-Object @{e={Remove-Item x}}`). Hiçbiri kalıpla güvenli biçimde ayrıştırılamaz, bu yüzden hepsi fail-closed kabul edilir. Tek `|` bu listede değildir; yukarıdaki boru hattı kuralına tabidir.

## Salt okunur MCP araçları

MCP aracı matcher'dan çıkarılmaz; kapı her çağrıda çalışır ve yalnız adı `mcp__<sunucu>__<eylem>` biçimindeki aracın eylem fiiline bakar. Eylem aşağıdaki fiillerden biriyse araç salt okunur sayılır. Tanınmayan her fiil mutasyondur.

| Fiil | Eşleşen | Eşleşmeyen |
| --- | --- | --- |
| `get` | `get`, `get_me`, `getFile` | `getter`, `target_list` |
| `list` | `list`, `list_issues`, `listIssues` | `listen` |
| `read` | `read`, `read_file` | `ready` |
| `search` | `search`, `search_code` | `searchable` |

Fiil, eylemin başında durmalı ve ardından ya hiçbir şey, ya `_`, ya da büyük harf gelmeli. İçinde `_and_` veya `_or_` geçen bileşik eylem (`get_or_create_issue`) her zaman mutasyondur.

Sınıflandırma yalnız ada dayanır; sunucunun aracı gerçekten salt okunur uygulayıp uygulamadığını doğrulamaz. Okuma adı taşıyıp yazan bir araç kapıyı geçer. Bu kabul edilen risktir: alternatif, her okuma çağrısında uyarı veya `team` profilinde ret üretmekti.

### Arayüz araçları

Fiil kuralına uymayan ama proje dosyasına dokunmayan istemci araçları adlarıyla açık listededir. Listede olmasalar kapı her görev listesi güncellemesini de reddeder.

| Araç | Neden |
| --- | --- |
| `mcp__ccd_turn__update_plan` | İstemci görev listesi |
| `mcp__ccd_session__mark_chapter` | Oturum bölüm işareti |
| `mcp__ccd_view__*` | Pano gösterme/kapatma |
| `mcp__visualize__read_me`, `mcp__visualize__show_widget` | Sohbet içi görsel |
| `mcp__claude-artifacts__guide`, `mcp__claude-artifacts__describe_capabilities` | Yapıt rehberi okuma |
| `mcp__Claude_Browser__find`, `mcp__Claude_Browser__tabs_context`, `mcp__Claude_Browser__preview_logs` | Tarayıcı okuma |

## Hedef dosya ve iş kaydı muafiyeti

`Write`, `Edit`, `MultiEdit` ve `NotebookEdit` için hedef yol (`file_path`, `notebook_path`) proje köküne göre çözülür.

- `.agents/changes/**` ve `.agents/runtime/**` yazımları kapıdan muaftır. Sahiplik ve aktif iş sorunları yalnız bu dosyalar düzenlenerek çözülür; kapsanırlarsa kapı kendi kendini kilitler.
- `AKE202` yalnız hedef dosya, çakışan diğer işin sahip olduğu yolun altındaysa engeller. Diğer durumda çakışma uyarı olarak gösterilir.
- Kaynak, port ve migration çakışmaları dosya yoluna bağlanamaz; hedefi bilinen yazımda uyarıdır.
- Proje dışındaki hedef sahiplik yollarıyla çakışamaz.
- `..` veya `.` parçası içeren ya da çözülemeyen yol bilinmeyen hedef sayılır.
- Hedefi bilinmeyen araçlarda (kabuk, MCP, `apply_patch`) her çakışma eskisi gibi engeller.
