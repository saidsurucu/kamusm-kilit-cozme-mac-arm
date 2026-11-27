# KamuSM Kilit Çözme — Native Apple Silicon (arm64) .app

[KamuSM Kilit Çözme Uygulaması](https://kamusm.bilgem.tubitak.gov.tr) (Kamu
Sertifikasyon Merkezi), kilitlenen e-imza kartının PIN'ini çözmek için kullanılan
bir Java Web Start (JNLP) uygulamasıdır. Java Web Start, Java 11+ ile
kaldırıldığından uygulama modern Mac'lerde kolayca açılamıyor. Bu depo,
uygulamayı **gömülü arm64 Java 11 runtime'ı** ile **çift tıklayıp açabileceğiniz
native bir `.app`'e** paketler — Rosetta gerektirmez, ayrıca Java kurmanıza gerek
kalmaz.

> ⚠️ **Bu depo KamuSM Kilit Çözme uygulamasının kaynak kodunu içermez.** Tamamen
> bağımsız, **gayriresmî** bir Mac **paketleyicisidir**: hiçbir kamu kurumu
> tarafından geliştirilmemiş/onaylanmamıştır. Burada bulunan yalnızca paketleme
> ve build betikleridir; resmî `KamuSMKilitCozmeUygulamasi.jar` build sırasında
> kamusm.gov.tr'den **siz** indirir ve native `.app`'i **siz** üretirsiniz.
> "Olduğu gibi" sunulur.

> 🧪 **Durum:** Uygulama Apple Silicon'da native arm64 açılıyor (sürüm ve
> internet denetimi geçiyor, ana pencere Retina'da keskin). Gerçek kartla kilit
> çözme akışı henüz **test edilmedi**.

> 📦 **Hazır (paketlenmiş) uygulama dağıtılmaz.** Uygulamayı **kendiniz derleyip
> paketlersiniz**. Aşağıdaki tek satır derlemeyi olabildiğince kolaylaştırır.

---

# 👩‍⚖️ Kolay kurulum — tek satır

Programcı olmanıza gerek yok. **Terminal** uygulamasını açın (klavyede
`Command (⌘) + Boşluk`'a basıp açılan kutuya **Terminal** yazın ve **Enter**'a
basın), ardından aşağıdaki **tek satırı** kopyalayıp yapıştırın ve **Enter**'a
basın:

```bash
curl -fsSL https://raw.githubusercontent.com/saidsurucu/kamusm-kilit-cozme-mac-arm/main/kur.sh | bash
```

> Terminal'iniz Rosetta (x86_64) modunda açılmışsa betik bunu algılayıp kendini
> otomatik olarak arm64'e geçirir.

Bu komut gerisini sizin için yapar:

- Gerekiyorsa **geliştirici araçlarını** (Xcode komut satırı araçları) kurar — bir
  pencere açılırsa yalnızca **"Yükle"**ye basıp bitmesini bekleyin, betik
  kendiliğinden devam eder.
- **Kaynak kodu** `~/kamusm-kilit-cozme-mac-arm` klasörüne indirir (zaten varsa
  en güncel sürüme günceller).
- Gereken **Java** sürümlerini otomatik indirir.
- Resmî `KamuSMKilitCozmeUygulamasi.jar`'ı kamusm.gov.tr'den indirir, uygulamayı
  **paketler + imzalar** ve doğrudan **/Applications** klasörüne kurar.

İlk derleme internet hızınıza göre birkaç dakika sürebilir (jar ~40 MB).

Bittiğinde uygulama **Launchpad** ve **Applications** klasöründe **"KamuSM Kilit
Çözme"** adıyla hazırdır. (Kendiniz derleyip imzaladığınız için macOS
"geliştirici doğrulanamadı" uyarısı **çıkmaz**.)

**Yeni sürüm çıktığında yukarıdaki tek satırı yeniden çalıştırmanız yeterli.**
Build, sunucudaki jar daha yeniyse onu otomatik indirir.

---

## Kart okunmuyorsa: Apple Silicon (arm64) AKİS sürücüsü

Kilit çözme, karta PC/SC (macOS'un yerleşik akıllı kart altyapısı) üzerinden
erişir. Kartınız/okuyucunuz algılanmıyorsa TÜBİTAK AKİS'in **Apple Silicon**
paketini kurun:

1. [TÜBİTAK BİLGEM AKİS — Destek/İndirme](https://akiskart.bilgem.tubitak.gov.tr/tr/destek/)
   sayfasından **"Mac OS Arm (Apple Silicon)"** başlığı altındaki paketi indirin
   (**"Mac OS Intel" paketini değil**).
2. `.pkg`'a çift tıklayıp kurun, uygulamayı kapatıp yeniden açın.

Teyit (çıktıda `arm64` geçmeli):

```bash
lipo -archs /usr/local/lib/libakisp11.dylib
```

---

# 🛠️ Mühendisler için — Teknik ayrıntı

Gereksinimler kendiliğinden kurulur (Azul Zulu 11 + 21). Apple Silicon Mac'te:

```bash
make all          # download → icns → package → sign
make run          # üretilen .app'i aç
make dmg          # sürükle-bırak yerleşimli .dmg (brew install create-dmg)
```

Tek tek hedefler için `make help`.

### Nasıl çalışır

- `jpackage --type app-image` + `--runtime-image <tam arm64 Zulu 11>` ile
  uygulama ve **gömülü Java 11 runtime** tek bir native `.app`'e paketlenir.
  Tam JRE şarttır (jlink-strip değil): smartcardio/pkcs11/crypto gerekir.
- **Retina:** Java 11 otomatik HiDPI (JEP 263) + `Info.plist`'te
  `NSHighResolutionCapable=true`. (arm64 Java 8 Swing'i bulanık çizer.) Jar
  Java 8 bytecode'dur ve Java 11'de çalışır.
- **Kart erişimi:** kilit çözme APDU'ları `javax.smartcardio` ile gider
  (`tubitak.akis.cif` `CommandTransmitterPCSC`). JDK'nın smartcardio'su arm64
  Zulu'da native'dir; macOS'ta PCSC kütüphanesi için
  `-Dsun.security.smartcardio.library=/System/Library/Frameworks/PCSC.framework/Versions/A/PCSC`
  verilir.
- **Manifest bayrakları:** jar manifest'i SunPKCS11 için `Add-Opens`
  (`java.security`, `java.security.util`) ve `Add-Exports`
  (`jdk.crypto.cryptoki/sun.security.pkcs11[.wrapper]`) ister. Bunlar yalnız
  `java -jar` ile okunduğundan `--java-options` olarak açıkça verilir.
- **Jar değiştirilmez:** jar'daki native kütüphaneler (JNA 4.x `darwin`,
  sqlite-jdbc 3.7.2) arm64 içermez, ama uygulama kodu bunları kullanmaz (bytecode
  taramasıyla doğrulandı). Bu yüzden UDE'deki gibi native-swap ya da e-Devlet
  E-İmza'daki gibi bytecode yaması **gerekmez**; resmî `BILGEMCO` imzası korunur.
- **İkon:** JNLP bir uygulama ikonu taşımıyor (sitede yalnız 32 px favicon var);
  `.icns`, depodaki özgün `assets/app-icon.svg`'den üretilir.
- **codesign + Türkçe karakter:** executable ASCII tutulur (`KamuSMKilitCozme`),
  görünen ad `CFBundleName`/`CFBundleDisplayName` ile Türkçe yapılır. Ad-hoc imza.

### JNLP gerçekleri (kaynak)

| Alan | Değer |
|------|-------|
| codebase | `https://www.kamusm.gov.tr/downloads/jars/` |
| ana jar | `KamuSMKilitCozmeUygulamasi.jar` (~40 MB, self-contained, imzalı) |
| sürüm | 2.3.3 |
| main-class | `tr.gov.kamusm.smartcardunlock.KamusmSmartCardUnlocking` |
| j2se | 1.8+ · initial-heap 256m · all-permissions |

---

## CI build (isteğe bağlı)

`.github/workflows/release.yml` elle tetiklenir (`workflow_dispatch`): macos-14
(arm64) runner'da `.app` üretir ve mimariyi + imzayı doğrular. Kişisel kullanım /
derleme doğrulaması içindir; bu depo hazır paket dağıtmaz.
