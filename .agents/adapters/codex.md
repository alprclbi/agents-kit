# Codex Adaptörü

Kanonik kurallar kök `AGENTS.md`, sözleşmeler ve `.agents/skills/` altındadır. `.codex/hooks.json` yalnız bu kuralları mekanik olarak çağırır; yeni yetki üretmez.

## Etkinleştirme ve güven

- Codex proje katmanını yalnız güvenilen projelerde yükler. `/hooks` ile üç hook'u ve tam komutlarını inceleyip güven kararını kullanıcı verir.
- Hook'lar varsayılan olarak etkindir; kuruluş politikası veya `[features] hooks = false` bunları kapatabilir. `kit-doctor` bunu düşürülmüş koruma olarak raporlar.
- Hook komutu yalnız doğrulayıcı betiği oturum `cwd`'sinden yukarı doğru arar ve `--discover-root` (Windows'ta `-DiscoverRoot`) ile çağırır. Kök çözümü doğrulayıcıdadır: önce Git kökü denenir, orada `.agents/config.json` yoksa `cwd`'den yukarı doğru birlikte bulunan `AGENTS.md` ve `.agents/config.json` işaretçileri aranır. Betik veya kök bulunamazsa komut açık hata ile durur (`AKE900`, çıkış 3). Proje `.codex` katmanının istemci tarafından keşfi ve trust kararı yine Codex yapılandırma kurallarına bağlıdır.
- `PreToolUse` yerel araç yollarını kapsayan bir guardrail'dir. Hosted araçlar ve istemcinin hook yolundan geçirmediği özel araçlar için tam güvenlik sınırı sayılmaz.

## İzin ve proje kontrolü

- Claude Code'un `deny`/`ask` izin kuralları Codex'te yoktur; oradaki karşılık sandbox ve onay politikasıdır. Kit `.codex/config.toml` dosyasına bu anahtarları yazmaz: değerler kullanıcının ve kuruluşun kararıdır, kullanıcı düzeyi yapılandırmada tutulur. Codex'te `AGENTS.md` §7 git kuralları metin olarak geçerlidir.
- `Stop` hook'u Claude ile aynı `scripts/check.sh` kontrolünü çalıştırır (ayrıntı: `claude.md`, Proje kontrolü). Windows'ta `sh` veya `bash` aranır; `%SystemRoot%` altındaki WSL girişi atlanır. Kabuk yoksa kontrol atlanır ve uyarı basılır.

## Tanılama

Codex eklentisi `hooks/codex.json` üzerinden üç hook'u kaydeder. Komutlar doğrulayıcıyı paket kökünden, proje bağlamını oturumun çalışma dizininden çözer. Windows'ta `commandWindows` PowerShell doğrulayıcısını çalıştırır. Agents Kit kurulu olmayan projelerde proje denetimi devreye girmez.

Codex'te `/hooks` ile kaynak, matcher, trust ve son durum incelenir. `kit-doctor` salt okunur depo tarafı kontrollerini tamamlar. Komutlar sohbet transcript'ini okumaz veya kalıcı log üretmez.

Kaynak: https://developers.openai.com/codex/hooks
