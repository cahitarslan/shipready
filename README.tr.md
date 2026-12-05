[English](README.md) | Türkçe

# shipready

shipready, her yeni yazılım projesini ilk commit'ten itibaren üretim kalitesinde başlatan ve
teslimden önce projeye bir puan veren, tekrar kullanılabilir bir başlangıç setidir.

Neden var: pahalı hataları tarayıcılar nadiren yakalar. İncelenmiş bir ödev API'sinde bulunan
tipik liste şöyleydi: ön yüz paketine gömülmüş, yazma yetkili bir API anahtarı; uygulama
ayarlarında ve compose dosyasında düz metin veritabanı şifresi; rate limiting yok; HTTPS ve HSTS
yok; güvenlik başlıkları yok; API dokümantasyonu her ortamda açık; kimlik statik API
anahtarlarına dayalı; bir işlemi kimin yaptığına dair kayıt yok. Buradaki cevap: varsayılanı
güvenli şablonlar, her kontrol için bir test ve sessizce atlanamayan kapılar.

## İki katman

| Katman | Yer | Ne |
| --- | --- | --- |
| 1. core | `core/` | Dilden bağımsız: gereksinimler, bitti tanımı, spec ve ADR şablonları, Claude Code ayarları ve hook'ları, güvenlik inceleme ajanı, git hook'ları, CI güvenlik iş akışı, preflight puanlaması. |
| 2. stack paketleri | `stacks/<ad>/` | Her teknoloji yığını için bir tane: her gereksinim için isimli bir test içeren güvenli proje şablonu ve bunu 1. katmana bağlayan `shipready.json`. Bkz. [stacks/README.md](stacks/README.md). |

Hazır stack paketleri:

| Paket | Yığın | Doküman |
| --- | --- | --- |
| `dotnet-react` | ASP.NET Core 10, EF Core, PostgreSQL 18, React 19 + TypeScript (Vite) | [stacks/dotnet-react/README.md](stacks/dotnet-react/README.md) |

## Tek komutla yeni proje oluşturmak

```powershell
pwsh scripts/new-project.ps1 -Path D:\Projects\my-app            # PowerShell 7
```

```bash
bash scripts/new-project.sh ~/projects/my-app                     # bash / Git Bash
```

Bu komut `dotnet-react` şablonunu kopyalar (başka bir paket için `-Stack` / `--stack`), core'u
ekler (`.shipready/`, `.claude/`, `lefthook.yml`, CI iş akışları, Dependabot), paketleri geri
yükler, git'e asla girmeyen yerel gizli değerleri üretir, `git init` ve `lefthook install`
çalıştırır ve ilk commit'i hook'lardan geçirerek yapar. Sonra:

```bash
cd my-app
docker compose up --build -d
pwsh .shipready/scripts/preflight.ps1
```

## core içinde ne var

| Yol | Amaç |
| --- | --- |
| `core/requirements.md` | OWASP ASVS 5.0.0 Seviye 2 ve üretime hazırlık maddelerinden türetilmiş 26 evet/hayır gereksinim (SR-01 ile SR-26 arası); her birinin makinece okunabilen bir Proof sütunu var. |
| `core/definition-of-done.md` | Her değişiklik ve teslim için kontrol listesi. |
| `core/SPEC.template.md`, `core/adr/0000-template.md` | Kısa spec ve karar kaydı şablonları. |
| `core/CLAUDE.template.md` | Claude Code için proje talimatları: komutlar ve pazarlık konusu olmayan kurallar. |
| `core/claude/settings.json` | Claude Code proje ayarları: `.env` ve gizli dosyalar için deny kuralları, her `git commit` komutunu gitleaks ile tarayan PreToolUse hook'u, build veya testler kırıkken bitirmeyi engelleyen Stop hook'u. |
| `core/claude/hooks/` | Ayarların kullandığı bash hook betikleri. |
| `core/claude/agents/security-reviewer.md` | Projeyi gereksinimlere göre dosya:satır kanıtıyla inceleyen, sadece okuyan (Read, Grep, Glob) alt ajan. |
| `core/lefthook.yml` | Git hook'ları: commit öncesi staged değişikliklerde gitleaks ile format ve lint, push öncesi testler. |
| `core/ci/` | Tekrar kullanılabilir GitHub Actions güvenlik iş akışı, tek zorunlu `ci-ok` işini içeren çağıran şablon ve Dependabot şablonu. |
| `core/scripts/preflight.ps1`, `core/scripts/preflight.sh` | Projeyi tarayıp her gereksinim için durum yazan `preflight-report.md` üreten tek komut. |
| `core/shipready.example.json` | Proje başına yapılandırma dosyası örneği. |

## Makinede gerekenler

- git, bash (Windows'ta Git Bash), `preflight.ps1` için PowerShell 7
- PATH üzerinde [gitleaks](https://github.com/gitleaks/gitleaks) ve [lefthook](https://github.com/evilmartians/lefthook)
  (Windows: `winget install --id Gitleaks.Gitleaks -e` ve `winget install --id evilmartians.lefthook -e`;
  sonra yeni bir terminal açın, çünkü winget PATH'i sadece yeni kabuklar için değiştirir)
- Docker: Semgrep, Trivy ve hadolint sabitlenmiş imajlar olarak çalışır; başka bir şey kurulmaz
- Bash betiklerinin `shipready.json` okuyabilmesi için jq, Python veya Node

## core'u stack paketi olmadan almak

Yeni projenin kök klasöründe, bu depo `$SHIPREADY` yolunda klonlanmışken (Windows'ta Git Bash):

```bash
mkdir -p .shipready .claude/hooks .claude/agents .github/workflows docs/adr
cp -r "$SHIPREADY/core/." .shipready/
cp "$SHIPREADY/core/claude/settings.json" .claude/settings.json
cp "$SHIPREADY/core/claude/hooks/"*.sh .claude/hooks/
cp "$SHIPREADY/core/claude/agents/security-reviewer.md" .claude/agents/
cp "$SHIPREADY/core/lefthook.yml" lefthook.yml
cp "$SHIPREADY/core/ci/shipready-security.yml" .github/workflows/shipready-security.yml
cp "$SHIPREADY/core/ci/ci.template.yml" .github/workflows/ci.yml
cp "$SHIPREADY/core/ci/dependabot.yml" .github/dependabot.yml
cp "$SHIPREADY/core/CLAUDE.template.md" CLAUDE.md
cp "$SHIPREADY/core/SPEC.template.md" SPEC.md
cp "$SHIPREADY/core/adr/0000-template.md" docs/adr/0000-template.md
cp "$SHIPREADY/core/shipready.example.json" shipready.json
lefthook install
```

Sonra:

1. `shipready.json` dosyasını düzenleyin: `commands` alanını doldurun, `test` ile kanıtlanan her
   gereksinimi `controls` altında isimli bir teste bağlayın, `notApplicable` gerekçelerini ve
   `manual` kanıtlarını yazın.
2. `CLAUDE.md` ve `SPEC.md` dosyalarını doldurun.
3. `preflight-report.md` dosyasını `.gitignore` içine ekleyin ya da teslim kanıtı olarak bilerek commit edin.
4. GitHub'da varsayılan dal için tek zorunlu durum kontrolü olarak `ci-ok` seçin.

Bir stack paketi varsa bunun yerine `scripts/new-project.*` kullanın; şablonda testler ve doldurulmuş bir `shipready.json` hazır gelir.

### Sonradan senkronize etmek

Sadece projenin özelleştirmemesi gereken dosyaları yeniden kopyalayın: `.shipready/`,
`.claude/hooks/`, `.claude/agents/security-reviewer.md` ve
`.github/workflows/shipready-security.yml`. Commit etmeden önce farkı `git diff` ile inceleyin.
`.claude/settings.json`, `lefthook.yml`, `ci.yml` ve `dependabot.yml` değişikliklerini elle
birleştirin, çünkü projeler bunları genişletir.

## preflight çalıştırmak

```powershell
pwsh .shipready/scripts/preflight.ps1                 # bulunduğunuz klasör
pwsh core/scripts/preflight.ps1 -Path D:\path\to\app  # bu depodan
```

```bash
bash .shipready/scripts/preflight.sh
bash core/scripts/preflight.sh /path/to/app
```

Preflight; çalışma ağacında ve tüm git geçmişinde gitleaks, Semgrep CE (`p/default`), Trivy fs
(HIGH ve CRITICAL açıklar ve yanlış yapılandırmalar), her Dockerfile için hadolint ve projenin
build, lint ve test komutlarını çalıştırır. Ardından puan tablosu ve her gereksinim için bir satır
içeren `preflight-report.md` yazar. Durumlar: **pass**, **fail**, **manual**, **not-applicable**
veya **could not run**, yanında kanıtıyla.

- Hiçbir aracın kanıtlayamadığı gereksinimler **manual** olarak raporlanır, asla pass olarak değil.
- Çalışamayan bir araç (örneğin Docker kapalıysa) **could not run** olarak raporlanır, asla pass olarak değil.
- Çıkış kodu: `0` hiç fail yok ve çalışamayan bir şey yok; `1` en az bir fail var; `2` fail yok ama çalışamayan bir şey var.

PowerShell ve bash sürümleri aynı kuralları uygular ve aynı rapor düzenini üretir.

## Neyi kanıtlar, neyi kanıtlamaz

Preflight ve CI dar şeyleri kanıtlar: tarayıcılar bildikleri bir kalıp bulmadı, proje komutları
geçti ve eşlenen isimde bir test yeşil bir test takımında var. Yetkilendirmenin doğru olduğunu,
bir iş işleminin atomik olduğunu, denetim kaydının doğru kişiyi yazdığını ya da bir testin
kontrolünü gerçekten sınadığını **kanıtlamaz**. Tarayıcılar, eksik bir nesne düzeyi yetki kontrolü
gibi tasarım hatalarını yakalamaz. Bunları stack paketinin getirdiği isimli testler,
`security-reviewer` ajanı ve `manual` satırlarının insan tarafından incelenmesi karşılar. Temiz bir
rapor bir taban çizgisidir, sertifika değildir.

## Sabitlenmiş araç sürümleri

| Araç | Sürüm | Sabitleme |
| --- | --- | --- |
| gitleaks (yerel) | 8.30.1 | winget `Gitleaks.Gitleaks` |
| lefthook (yerel) | 2.3.1 | winget `evilmartians.lefthook` |
| gitleaks (CI imajı) | v8.30.1 | `zricethezav/gitleaks@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f` |
| Semgrep CE | 1.188.0 | `semgrep/semgrep@sha256:6b9720fe4840fd9469f9189ce61a8cfa5ff6200c786e7ef5a822c3ec58f880c8` |
| Trivy | 0.69.3 | `aquasec/trivy@sha256:bcc376de8d77cfe086a917230e818dc9f8528e3c852f7b1aff648949b6258d1c` |
| hadolint | 2.15.1 | `hadolint/hadolint@sha256:32dac94127fd60b7b7e3fbfc65e1383b9b5e25c9bfd7b8536de7a539fe68a12d` |
| actions/checkout | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| aquasecurity/trivy-action | v0.35.0 | `57a97c7e7821a5776cebc9bb87c984fa69cba8f1` (Trivy v0.69.3 kurar) |

Trivy, Mart 2026'daki tedarik zinciri olayı nedeniyle bilerek 0.69.3 sürümünde tutuluyor.
Değiştirmeden önce duyuruları inceleyin. Preflight imaj sabitlemeleri `core/scripts/images.env`
içinde; bunları `core/ci/shipready-security.yml` ile uyumlu tutun.

## Stack paketi eklemek

`stacks/<ad>/` klasörünü oluşturun ve [stacks/README.md](stacks/README.md) içindeki sözleşmeyi
izleyin: güvenli bir şablon, `test` ile kanıtlanan her gereksinim için isimli bir test, bir
`shipready.json`, CI kurulum adımları, Dependabot girdileri ve her gereksinim kimliğini koda ve
teste eşleyen bir README.

## Lisans

[MIT](LICENSE), Cahit Arslan.
