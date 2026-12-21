# Değişiklik Günlüğü

Halka açık sürümlerin kaydı. Biçim [Keep a Changelog](https://keepachangelog.com/tr/1.1.0/) esaslıdır; sürümleme [SemVer](https://semver.org/lang/tr/).

Kapalı geliştirme dönemine ait mühendislik günlüğü [`.agents/CHANGELOG.md`](.agents/CHANGELOG.md) dosyasındadır; oradaki sürüm numaraları bu halka açık seriden bağımsızdır.

## [Yayınlanmadı]

## [1.3.2] - 2026-12-21

### Düzeltildi

- **AKW301 yalnızca aktif işin dosyalarını denetler.** Aynı çalışma klasöründeki ilgisiz değişiklikler ve başka dala ait worktree’lerdeki değişiklikler kapanış uyarısı üretmez. Uyarı, iş kaydındaki `ownership.paths` kapsamı boşsa gösterilmez.

## [1.3.1] - 2026-12-20

### Düzeltildi

- **Codex eklenti hook'ları Windows'ta çalışıyor.** Codex'e özgü hook tanımı, Windows'ta PowerShell doğrulayıcısını UTF-8 ile çağırıyor. Alt dizinden başlatılan oturumlarda proje kökü bulunuyor ve Agents Kit kurulu olmayan dizinlerde proje kontrolü devreye girmiyor. Claude Code kendi hook tanımını kullanıyor.

## [1.3.0] - 2026-12-18

Küçük sürüm. Claude Code ekibinin "Rethinking Claude Code best practices" yazısındaki ilkeler kite uygulandı: sert kurallar metinden mekanizmaya taşındı, talimat dosyası kısaldı, kalan kurallar gerekçesini taşıyor.

### Eklendi

- **Stop hook'u proje kontrolünü çalıştırıyor.** Projede `scripts/check.sh` varsa her kapanışta koşar. Düşerse kapanış engellenir (`decision: "block"`) ve ajan çıktının son 60 satırını görüp düzeltmeye devam eder. Üç ardışık başarısızlıktan sonra sonsuz döngü olmasın diye kapanışa uyarıyla izin verilir. Son geçen koşudan beri çalışma ağacı değişmediyse kontrol yeniden koşmaz; yalnız soru cevaplanan turlar beklemez. Yalnız hook kipinde koşar; `AGENTS_KIT_IN_PROJECT_CHECK` iç içe çağrıyı keser. sh ve PowerShell doğrulayıcıları aynı davranır. Stop hook zaman aşımı 15 sn'den 300 sn'ye çıktı.
- **Claude Code izin kuralları.** `.agents/templates/project/claude-permissions.json` kanonik liste. `deny`: `.env` ailesini okuma ve geri alınamayan git komutları (`reset --hard`, `clean`, `restore`, `checkout --`, `stash drop`, force-push, `--no-verify`, PR birleştirme). `ask`: korumanın kendisi (`.claude/settings.json`, `scripts/check.sh`, `tests/acceptance/**`, `.github/workflows/**`). `init` ve `update` listeyi projenin `.claude/settings.json` dosyasına ekleyerek birleştirir; kullanıcının girdisine dokunmaz. Korunan yollar `deny` değil `ask`: `deny` kullanıcının istediği güncellemeyi ve ajanın yeni kabul testi yazmasını da imkânsız kılardı.
- **Şablonlar.** `templates/project/check.sh.example` (tam kontrol komutu), `templates/project/REVIEW.md.example` (taze inceleyici için kurallar), `templates/github/project-check.example.yml` (her PR'da `scripts/check.sh`, yol filtresi yok). `project.md` şablonunda tam kontrol komutu ve kabul testi yolu alanları.

### Değişti

- **`AGENTS.md` kısaldı.** Modelin zaten yaptığı veya başka bir kuralın kapsadığı beş satır çıktı (uzun işte ilerleme bildirimi, §8'deki en az ayrıcalık, bağlayıcı, birincil kaynak ve araç çıktısı satırları). Tam metinleri `.agents/rule-inventory.md` içinde. §5'e `scripts/check.sh` kuralı eklendi; §5 test, §6 onay ve §7 git kuralları gerekçesini ("çünkü") taşıyor.
- **`CLAUDE.md` artık `.agents/config.json` import etmiyor.** Profili SessionStart hook'u basıyor, `AGENTS.md` de dosyayı okumayı söylüyor. `/context` ipucu `AGENT-KIT-START.md` dosyasına taşındı.
- **GitHub şablonları korumayı koruyor.** `CODEOWNERS.example` `.github/`, `.claude/`, `.codex/`, `scripts/check.sh` ve `tests/acceptance/` yollarını ekledi. `ruleset.example.json` artık `project-check` işini adıyla zorunlu tutuyor, kod sahibi onayı istiyor, yeni push'ta eski onayı düşürüyor ve açık inceleme yorumu bırakmıyor; `enforcement` yine `disabled`.

### Notlar

- Codex'te `deny`/`ask` karşılığı yok. Sandbox ve onay politikası kullanıcının kararıdır; kit `.codex/config.toml` dosyasına yazmaz. Codex'te §7 git kuralları metin olarak geçerlidir.
- Doğrulayıcının kendi iç hatalarında çıkış kodu 3 değişmedi.

## [1.2.1] - 2026-12-08

Yama sürümü. Eski kurulumdan göç artık plugin'i projede kapalı bırakmıyor; test paketi paralel koşuyor.

### Düzeltildi

- **Eski kurulumdan göç plugin'i projede kapalı bırakmıyor.** Dosya tabanlı eski kurulum, hook'lar iki kez çalışmasın diye `.claude/settings.json` içine `"agents-kit@agents-kit": false` yazıyordu. `init` göçü hook bloğunu çıkarıp bu girdiyi bırakıyordu; sonuçta projede hiç hook çalışmıyor ve arayüzdeki "Etkinleştir" düğmesi etkisiz kalıyordu (proje ayarı kullanıcı ayarını ezer). Göç artık bu girdiyi de kaldırıyor.

### Değişti

- **Test paketi paralel koşuyor.** `run.sh` statik testleri ve kabul durumlarını aynı anda çalıştırıyor (`AGENTS_KIT_TEST_JOBS`, varsayılan çekirdek sayısı, en fazla 8). Parite testleri PowerShell'i durum başına değil tek süreçte açıyor. Windows'ta tam koşu yaklaşık 5 dk 50 sn'den 1 dk 15 sn'ye indi.

## [1.2.0] - 2026-12-08

Küçük sürüm. Mutasyon kapısı artık kendini kilitlemiyor: hedef dosyaya bakıyor, iş kaydı yazımlarını serbest bırakıyor ve tanı komutlarını daha geniş tanıyor.

### Düzeltildi

- **`AKE202` artık hedef dosyaya bakıyor.** Önceden iki aktif işin herhangi bir yolu çakışınca projedeki her yazma reddediliyordu, çakışmayla ilgisi olmayan dosyalar da. `team` profilinde `Write`/`Edit` artık yalnız hedef dosya diğer işin çakışan yolunun altındaysa engelleniyor; diğer durumda çakışma uyarı olarak gösteriliyor. Hedefi bilinmeyen araçlarda (kabuk, MCP, `apply_patch`) davranış değişmedi.
- **Kapı kendi kendini kilitlemiyor.** Sahipliği çözmenin tek yolu `work.json` düzenlemek ya da `close-work` ile işi kapatmaktı, ama bu yazımlar da reddediliyordu. `.agents/changes/**` ve `.agents/runtime/**` yazımları artık kapıdan muaf; `start-work` da `team` profilinde iş kaydını engellenmeden oluşturuyor. `..` içeren yol muafiyeti kullanamaz.
- **İstemci arayüzü araçları kapıya takılmıyor.** `update_plan` (görev listesi), `mark_chapter`, pano gösterme ve sohbet içi görsel gibi fiil kuralına uymayan araçlar adlarıyla açık listeye alındı.

### Değişti

- **Salt okunur komut listesi genişledi.** `git branch` (yalnız listeleme), `git worktree list`, `git stash list/show`, `git remote -v`, `git ls-files`, `git blame`, `git describe`, `git -C <dizin>`, `egrep`, `fgrep`, `cut`, `sort` ve PowerShell okuma cmdlet'leri (`Get-Content`, `Get-ChildItem`, `Select-Object`, `Select-String` ve diğerleri) artık kapıdan geçiyor. `git branch ad`, `git -c`, `sort -o` ve betik bloğu (`{ }`) içeren komut mutasyon sayılır.

## [1.1.0] - 2026-10-13

Küçük sürüm. `solo` profilde gereksiz `AKE203` uyarısı susturuldu; oturum başı özeti, kayıt güncelliği uyarısı, `update` önizlemesi ve Codex eval desteği eklendi.

### Değişti

- **`solo` profilde aktif iş kaydı yokken `AKE203` uyarısı artık basılmıyor.** `solo` için aktif iş zorunlu değil; uyarı her araç çağrısında gürültü üretiyordu. `team` profilindeki engelleme (deny) aynen duruyor.
- **Salt okunur MCP araçları mutasyon kapısından geçiyor.** Adı `mcp__<sunucu>__<eylem>` olan araçta eylem `get`, `list`, `read` veya `search` fiiliyle başlıyorsa araç okuma sayılır; `team` profilinde aktif iş yokken de reddedilmez. Bileşik eylem (`get_or_create_*`) ve tanınmayan her fiil mutasyon kalır. Kural `.agents/contracts/tool-gate.md` içinde.
- **`kit-doctor` eksik plugin paketini adıyla bildiriyor.** Plugin kökünde `.agents/validators/` yoksa sonuç `SKIP` değil Blocker'dır.
- **Salt okunur komut listesi genişledi.** `grep`, `rg`, `find`, `jq` ve `git rev-parse` artık kapıdan geçiyor. Her parçası salt okunur olan boru zincirleri (`git log --oneline | head -5`) de geçiyor; yazabilen tek bir parça (`| xargs rm`, `| sh`) zinciri mutasyon yapar. `find -exec/-delete`, `rg --pre` ve `git --output` tırnakla gizlense bile mutasyon sayılır.
- **Codex hook'larında kök çözümü doğrulayıcıya taşındı.** `.codex/hooks.json` içinde üç hook × iki kabukta altı kez yazılı kök bulma döngüsü yerine dosya yalnız doğrulayıcıyı bulup `--discover-root` (Windows'ta `-DiscoverRoot`) ile çağırıyor. Davranış aynı: önce Git kökü, sonra `AGENTS.md` + `.agents/config.json` araması.

### Eklendi

- **Stop hook'u kayıt güncelliğini denetliyor (`AKW301`).** Aktif iş varken çalışma ağacında `status.md` dosyasından daha yeni bir değişiklik varsa oturum kapanışında uyarı basılır ve `checkpoint-work` önerilir. Kaynak git'tir (değişmiş ve izlenmeyen, ignore dışı dosyalar); iş kaydı ve runtime sayılmaz. Hiçbir profilde kapanışı engellemez. Kapanış uyarıları artık kodun yanında mesajın kendisini de taşıyor.
- **`update` için önizleme modu.** `/agents-kit:update önizle` her iskele yolunu `yaz`, `yedekle+yaz`, `ekle`, `kaldır`, `yedeğe taşı`, `import bloğu` veya `atla` olarak tabloyla gösterir ve hiçbir şey yazmaz. Varsayılan davranış değişmedi: `update` soru sormadan uygular.
- **Eval harness Codex'i de ölçüyor.** `run.sh --client codex` aynı kolları ve görevleri `codex exec --json` ile koşar; `clients/codex.sh` Claude ile aynı normalize satırı üretir. Codex maliyet raporlamadığı için bütçe kapısı koşu başı tahmini kullanır; tur sınırı ve izin listesi Codex'te uygulanmaz (`.agents/evals/README.md`).
- **Oturum başında "nerede kalmıştık" özeti.** Aktif iş çözüldüğünde oturum bağlamı `Özet:` bloğuyla açılır: `status.md` içindeki mevcut aşama ve sıradaki adım, `work.json` `updatedAt` değeri ve spec'teki işaretlenmemiş kabul kriterleri (en çok beş). Eksik alan `kayıtlı değil` yazar; tahmin üretilmez. Spec yolu proje dışına çıkıyorsa okunmaz. `checkpoint-work` artık `updatedAt` alanını da güncelliyor.

### Düzeltildi

- **`AKW102` ve `AKW103` politika kodu kataloğunda.** İki doğrulayıcı da bu kodları üretiyordu ama `policy-codes.json` tanımıyordu. Yeni statik test üretilen her kodun katalogda olduğunu denetliyor.
- **Windows'ta Codex oturum bağlamı boş gidiyordu.** `agent-kit.ps1 session-context -Format text` bağlam metni yerine nesne basıyordu; PowerShell bunu tabloya çevirip hook'a boş satır gönderiyordu. Artık metnin kendisi basılıyor (sh ile aynı).
- **Satır sonuyla zincirlenen komut ve PowerShell alt ifadesi artık salt okunur sayılmıyor.** `ls` ardından yeni satırda `rm -rf x` ya da `echo (Remove-Item x)` önceden ilk kelimeye bakılarak geçiyordu.

## [1.0.1] - 2026-09-16

Yama sürümü. Kit kurulu olmayan projelerde hook'lar artık sessiz.

### Düzeltildi

- **Kit kurulu olmayan projelerde hook'lar artık sessizce geçiyor.** Plugin kullanıcı kapsamında etkinleştirildiğinde `hooks/hooks.json` her projede çalışır. `pre-tool-use` ve `stop-check`, `.agents/config.json` yokluğunu denetlemeden profil okuduğu için iskelesi olmayan projede 2 ile düşüyor ve istemci her mutasyon aracında hook hatası gösteriyordu. Üç giriş noktası da artık kapıdan geçiyor: çıktı yok, çıkış 0.

### Değişti

- **Oturum başındaki `Iskele: yok` satırı kaldırıldı.** Kit kurulu olmayan projede oturum bağlamı hiçbir şey basmaz. Keşif yolu `/agents-kit:init` komutunun her projede görünür olmasıdır. JSON biçiminde sözleşme korunur, `context` boş döner.

## [1.0.0] - 2026-09-14

İlk halka açık sürüm.

### Ne var

- **Kural çekirdeği.** `AGENTS.md` her oturumda yüklenir. Koşullu playbook'lar yalnız tetiklendiklerinde okunur.
- **Kalıcı iş kaydı.** Her iş `.agents/changes/active/<iş-adı>/` altında spec, plan, durum ve kanıt dosyalarıyla tutulur. Oturum kapansa da kayıt diskte kalır.
- **Hook denetimi.** `PreToolUse` iş kaydı kapılarını denetler. `team` profilinde sahiplik çakışması ve eksik iş kaydı engellenir; `solo` profilinde uyarı kalır. Salt okunur tanı komutları her zaman geçer.
- **On komut.** İş başlatma, devam, checkpoint, kapanış, arşiv; kurulum, güncelleme, kaldırma, tanı ve çıktı yönlendirme.
- **İki katmanlı kurulum.** Araçlar plugin'den gelir ve tek komutla bütün projelerde güncellenir; kurallar projenin içinde durur ve proje başına güncellenir.
- **Claude Code ve Codex desteği.** İkisine de bağımlı değil; hook'lar her iki istemcinin kendi mekanizmasıyla çalışır.
- **Çevrimdışı kurulum.** `install.sh` ve `install.ps1` ağ kullanmadan kurar.

### Notlar

- Sürüm numarası halka açılıştan önce `1.0.0`'a sıfırlandı. Önceki seri depo kapalıyken çıkarıldı, hiç halka açık olmadı ve release'leri kaldırıldı.
- Kitin kendi kodu ağa çıkmaz. Plugin paketini indiren istemcidir.
- Kit kendi başına commit, push, PR veya issue oluşturmaz.
