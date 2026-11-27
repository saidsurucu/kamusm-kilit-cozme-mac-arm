#!/bin/bash
#
# build.sh — KamuSM Kilit Çözme Uygulaması için native Apple Silicon (arm64) .app üretir.
#
# Kaynak: https://www.kamusm.gov.tr/downloads/jars/KamuSMKilitCozmeUygulamasi.jnlp
#   Java Web Start uygulaması; JWS Java 11+'da kaldırıldığı için Mac'te açılamıyor.
#   Çözüm: ana jar + main-class'ı jpackage ile arm64 **Java 11** runtime'ı GÖMÜLEREK
#   çift-tıkla açılan native .app'e paketle (e-Devlet E-İmza paketleyicisiyle aynı yöntem).
#
# Neden Java 11 (Java 8 değil):
#   - Java 11 = otomatik HiDPI (JEP 263) → Retina'da KESKİN metin (Java 8 arm64 Swing bulanık).
#     Ayrıca Info.plist'e NSHighResolutionCapable=true yazılır.
#   - KamuSMKilitCozmeUygulamasi.jar = Java 8 bytecode (Build-Jdk-Spec 1.8) → Java 11'de çalışır.
#
# Kart erişimi:
#   - Kilit çözme (PIN/PUK) AKİS kartına **javax.smartcardio** (PC/SC, APDU) ile gider
#     (tubitak.akis.cif CommandTransmitterPCSC); JDK'nın smartcardio'su arm64 Zulu'da
#     native'dir. macOS'ta PCSC kütüphanesi varsayılan yolda bulunamayabildiği için
#     -Dsun.security.smartcardio.library=<PCSC.framework> verilir (UDE'deki gibi).
#   - Bazı işlemler JDK'nın SunPKCS11'ini (jdk.crypto.cryptoki) kullanır; jar manifest'i
#     bunun için Add-Opens/Add-Exports ister. Manifest bayrakları yalnız `java -jar`'da
#     geçerli olduğundan aynıları --java-options olarak açıkça verilir.
#   - Jar'daki native kütüphaneler (JNA 4.x darwin, sqlite-jdbc 3.7.2) arm64 içermez ama
#     uygulama kodu bunları KULLANMAZ (bytecode taramasıyla doğrulandı) → swap gerekmez,
#     jar DEĞİŞTİRİLMEZ; resmî BILGEMCO imzası korunur.
#
# Tam JRE şart (jlink-strip DEĞİL): smartcardio/pkcs11/crypto provider'ları için
#   --runtime-image <tam arm64 Zulu 11>.
#
# Engeller ve çözümleri:
#   1) JWS (jnlp) doğrudan açılmıyor -> jpackage in-process JVM'li native launcher
#   2) Java 8 arm64 Retina yok      -> Java 11 runtime gömülür
#   3) manifest Add-Opens/Exports   -> --java-options ile açıkça verilir
#   4) PCSC bulunamıyor             -> sun.security.smartcardio.library = PCSC.framework
#   5) JNLP ikon taşımıyor          -> assets/app-icon.svg (özgün) → .icns
#   + ASCII executable adı (codesign Türkçe karakterle bozuluyor) + ad-hoc imza
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD="$ROOT/build"
DOWNLOADS="$ROOT/downloads"

APP_NAME="KamuSM Kilit Çözme"        # görünen ad (Türkçe)
APP="$BUILD/$APP_NAME.app"
ASCII_NAME="KamuSMKilitCozme"        # executable/CFBundleExecutable (ASCII şart, codesign)
BUNDLE_ID="tr.gov.kamusm.smartcardunlock"
MAIN_CLASS="tr.gov.kamusm.smartcardunlock.KamusmSmartCardUnlocking"
MAIN_JAR="KamuSMKilitCozmeUygulamasi.jar"
# Görünen ürün sürümü (JNLP <jar version="2.3.3"> + uygulamanın açılış log'u
# "Uygulama versiyonu= 2.3.3").
APP_VERSION="${APP_VERSION:-2.3.3}"

CODEBASE="https://www.kamusm.gov.tr/downloads/jars"
JAR_URL="${JAR_URL:-$CODEBASE/$MAIN_JAR}"
JAR_FILE="$DOWNLOADS/$MAIN_JAR"
ICON_SRC="$ROOT/assets/app-icon.png"     # 1024x1024, assets/app-icon.svg'den
ICNS="$BUILD/$ASCII_NAME.icns"

# Gömülecek arm64 Java 11 (runtime). 'jdk' hedefi Azul Zulu 11'i kurar.
JDK11_DEST="$HOME/Library/Java/JavaVirtualMachines/zulu-11-arm64.jdk"
# jpackage için 17+ JDK. 'jpackage-jdk' Zulu 21 kurar.
JDK21_DEST="$HOME/Library/Java/JavaVirtualMachines/zulu-21-arm64.jdk"

PCSC_LIB="/System/Library/Frameworks/PCSC.framework/Versions/A/PCSC"

c_ok()   { printf '\033[32m✓\033[0m %s\n' "$*"; }
c_info() { printf '\033[36m▸\033[0m %s\n' "$*"; }
c_warn() { printf '\033[33m!\033[0m %s\n' "$*"; }
c_err()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; }
die()    { c_err "$*"; exit 1; }

# Gerçekten istenen major sürüm mü (java_home yanlış sürüm döndürebiliyor)
jhome() {  # $1=major  $2=hedef .jdk
	if [ -x "$2/Contents/Home/bin/java" ]; then echo "$2/Contents/Home"; return 0; fi
	local h; h="$(/usr/libexec/java_home -v "$1" -a arm64 2>/dev/null || true)"
	if [ -n "$h" ] && "$h/bin/java" -version 2>&1 | grep -q "version \"$1"; then echo "$h"; fi
	return 0
}
jdk11_home() { jhome 11 "$JDK11_DEST"; }

find_jpackage() {
	local v jh
	for v in 25 24 23 22 21 20 19 18 17; do
		jh="$(/usr/libexec/java_home -v "$v" -a arm64 2>/dev/null || true)"
		[ -n "$jh" ] && [ -x "$jh/bin/jpackage" ] && { echo "$jh/bin/jpackage"; return 0; }
	done
	local home
	for home in $(/usr/libexec/java_home -V 2>&1 | grep -oE '/[^ ]+/Contents/Home' | sort -u); do
		[ -x "$home/bin/jpackage" ] && { echo "$home/bin/jpackage"; return 0; }
	done
	return 1
}

install_zulu() {  # $1=java_version  $2=hedef .jdk
	c_info "Azul Zulu $1 (aarch64) indiriliyor…"
	local url
	url="$(curl -s "https://api.azul.com/metadata/v1/zulu/packages/?java_version=$1&os=macos&arch=aarch64&archive_type=tar.gz&java_package_type=jdk&javafx_bundled=false&latest=true&release_status=ga&availability_types=CA&page=1&page_size=1" \
		| /usr/bin/python3 -c 'import sys,json;d=json.load(sys.stdin);print(d[0]["download_url"])')"
	[ -n "$url" ] || die "Zulu $1 URL'si alınamadı."
	mkdir -p "$DOWNLOADS"; local tmp="$DOWNLOADS/zulu$1.tgz"
	curl -fSL --retry 5 -o "$tmp" "$url"
	gzip -t "$tmp" 2>/dev/null || die "Zulu $1 indirme bozuk."
	local stage; stage="$(mktemp -d)"; tar xzf "$tmp" -C "$stage"
	local b; b="$(find "$stage" -maxdepth 1 -type d -name 'zulu*' | head -1)"
	[ -n "$b" ] || die "Zulu $1 arşiv yapısı farklı."
	mkdir -p "$(dirname "$2")"; rm -rf "$2"; mv "$b" "$2"; rm -rf "$stage"
}

# ----- Hedefler -----

check_deps() {
	c_info "Ön koşullar denetleniyor…"
	local t
	for t in curl unzip codesign plutil sips iconutil; do
		command -v "$t" >/dev/null 2>&1 || die "Gerekli araç yok: $t"
	done
	c_ok "Araçlar mevcut"
	local ok=0
	[ -n "$(jdk11_home)" ] && c_ok "arm64 Java 11 (runtime): $(jdk11_home)" || { c_warn "arm64 Java 11 YOK → scripts/build.sh jdk"; ok=1; }
	if jp="$(find_jpackage)"; then c_ok "jpackage: $jp"; else c_warn "jpackage'lı 17+ JDK YOK → scripts/build.sh jpackage-jdk"; ok=1; fi
	return $ok
}

jdk() {
	[ -n "$(jdk11_home)" ] && { c_ok "arm64 Java 11 zaten kurulu."; return 0; }
	install_zulu 11 "$JDK11_DEST"
	[ -n "$(jdk11_home)" ] && c_ok "Kuruldu: $JDK11_DEST" || die "Java 11 kurulum sonrası görünmüyor."
}

jpackage_jdk() {
	find_jpackage >/dev/null 2>&1 && { c_ok "jpackage zaten var."; return 0; }
	install_zulu 21 "$JDK21_DEST"
	find_jpackage >/dev/null 2>&1 && c_ok "jpackage hazır." || die "jpackage bulunamadı."
}

download() {
	c_info "$MAIN_JAR indiriliyor (codebase: $CODEBASE)…"
	mkdir -p "$DOWNLOADS" "$BUILD"
	# Her build'de sunucudaki güncel jar'ı al (yeni sürüm çıktıysa otomatik gelsin);
	# sunucudaki dosya önbellektekinden yeni değilse curl -z ile yeniden indirilmez.
	if [ -s "$JAR_FILE" ]; then
		rm -f "$JAR_FILE.new"
		curl -fsSL --retry 3 -z "$JAR_FILE" -o "$JAR_FILE.new" "$JAR_URL" || die "İndirme başarısız: $JAR_URL"
		if [ -s "$JAR_FILE.new" ]; then mv "$JAR_FILE.new" "$JAR_FILE"; c_ok "Sunucuda daha yeni jar vardı, güncellendi."
		else rm -f "$JAR_FILE.new"; c_ok "Önbellekteki jar güncel: $JAR_FILE ($(du -h "$JAR_FILE" | cut -f1))"; fi
	else
		curl -fL --retry 3 -o "$JAR_FILE" "$JAR_URL" || die "İndirme başarısız: $JAR_URL"
	fi
	# Doğrula: main-class + resmî imza dosyaları
	# (içeriği önce değişkene al; grep -q erken çıkıp pipefail'i tetiklemesin)
	local mf list
	mf="$(unzip -p "$JAR_FILE" META-INF/MANIFEST.MF)" || die "jar okunamadı (bozuk indirme?)."
	[[ "$mf" == *"$MAIN_CLASS"* ]] || die "Main-Class bulunamadı (bozuk jar?)."
	list="$(unzip -l "$JAR_FILE")"
	[[ "$list" == *"META-INF/BILGEMCO.SF"* ]] || c_warn "Resmî imza dosyası (BILGEMCO.SF) yok — jar beklenenden farklı."
	c_ok "jar doğrulandı (main-class mevcut)"
}

icns() {
	[ -s "$ICON_SRC" ] || die "İkon yok: $ICON_SRC  (scripts/build.sh assets)"
	c_info ".icns üretiliyor (assets/app-icon.png)…"
	mkdir -p "$BUILD"
	local set; set="$BUILD/$ASCII_NAME.iconset"; rm -rf "$set"; mkdir -p "$set"
	local s d
	for s in 16 32 128 256 512; do
		sips -z "$s" "$s" "$ICON_SRC" --out "$set/icon_${s}x${s}.png" >/dev/null
		d=$((s*2))
		sips -z "$d" "$d" "$ICON_SRC" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
	done
	iconutil -c icns "$set" -o "$ICNS" || die "iconutil başarısız."
	rm -rf "$set"
	c_ok ".icns üretildi: $ICNS"
}

package() {
	[ -s "$JAR_FILE" ] || die "Önce 'download' çalıştır."
	[ -s "$ICNS" ] || icns
	local jp; jp="$(find_jpackage)" || die "jpackage yok → scripts/build.sh jpackage-jdk"
	local rt; rt="$(jdk11_home)"; [ -n "$rt" ] || die "Java 11 yok → scripts/build.sh jdk"
	[ -f "$rt/lib/jli/libjli.dylib" ] || die "Java 11 runtime layout farklı: $rt"

	c_info "jpackage girdisi hazırlanıyor…"
	local in="$BUILD/_input"; rm -rf "$in"; mkdir -p "$in"
	cp "$JAR_FILE" "$in/"

	c_info "jpackage ile .app paketleniyor (Java 11 gömülü, v$APP_VERSION)…"
	rm -rf "$APP" "$BUILD/$ASCII_NAME.app"
	"$jp" --type app-image --name "$ASCII_NAME" --app-version "$APP_VERSION" \
		--input "$in" --main-jar "$MAIN_JAR" --main-class "$MAIN_CLASS" \
		--runtime-image "$rt" \
		--java-options "-Dsun.security.smartcardio.library=$PCSC_LIB" \
		--java-options '--add-opens=java.base/java.security=ALL-UNNAMED' \
		--java-options '--add-opens=java.base/java.security.util=ALL-UNNAMED' \
		--java-options '--add-exports=jdk.crypto.cryptoki/sun.security.pkcs11=ALL-UNNAMED' \
		--java-options '--add-exports=jdk.crypto.cryptoki/sun.security.pkcs11.wrapper=ALL-UNNAMED' \
		--java-options '-Xms256m' \
		--icon "$ICNS" \
		--mac-package-identifier "$BUNDLE_ID" \
		--dest "$BUILD" 2>&1 | grep -viE 'NoSuchElement|No value' || true
	[ -d "$BUILD/$ASCII_NAME.app" ] || die "jpackage .app üretemedi."

	local plist="$BUILD/$ASCII_NAME.app/Contents/Info.plist"
	plutil -replace CFBundleName -string "$APP_NAME" "$plist"
	plutil -replace CFBundleDisplayName -string "$APP_NAME" "$plist" 2>/dev/null \
		|| plutil -insert CFBundleDisplayName -string "$APP_NAME" "$plist"
	# Retina keskinlik (JEP 263 + bu bayrak)
	plutil -replace NSHighResolutionCapable -bool true "$plist"
	mv "$BUILD/$ASCII_NAME.app" "$APP"
	c_ok "Paketlendi: $APP ($(du -sh "$APP" | cut -f1))"
}

sign() {
	[ -d "$APP" ] || die "Önce 'package' çalıştır."
	c_info "ad-hoc imzalanıyor…"
	find "$APP" -name '._*' -delete 2>/dev/null || true
	codesign --force -s - --identifier "$BUNDLE_ID" "$APP"
	codesign --verify --strict "$APP" 2>/dev/null && c_ok "İmza geçerli (adhoc, strict)" || die "İmza doğrulanamadı."
}

run() {
	[ -d "$APP" ] || die "Önce 'all' çalıştır."
	c_info "Açılıyor: $APP"
	open "$APP"
}

# İkon + DMG arka planı svg kaynaklarından üretilir (depoda hazır PNG/TIFF'ler var;
# yalnız svg'yi düzenlerseniz gerekir). rsvg-convert: brew install librsvg ; tiffutil: macOS.
assets() {
	command -v rsvg-convert >/dev/null || die "rsvg-convert yok → brew install librsvg"
	command -v tiffutil >/dev/null || die "tiffutil yok (macOS yerleşik olmalı)"
	c_info "Uygulama ikonu üretiliyor (svg → 1024 png)…"
	rsvg-convert -w 1024 -h 1024 "$ROOT/assets/app-icon.svg" -o "$ICON_SRC"
	c_info "DMG arka planı üretiliyor (svg → png 1x/2x → tiff)…"
	local svg="$ROOT/assets/dmg-background.svg"
	rsvg-convert -w 660  -h 440 "$svg" -o "$ROOT/assets/dmg-background.png"
	rsvg-convert -w 1320 -h 880 "$svg" -o "$ROOT/assets/dmg-background@2x.png"
	tiffutil -cathidpicheck "$ROOT/assets/dmg-background.png" "$ROOT/assets/dmg-background@2x.png" \
		-out "$ROOT/assets/dmg-background.tiff" >/dev/null
	c_ok "assets/app-icon.png + assets/dmg-background.tiff"
}

# Sürükle-bırak yerleşimli .dmg üret (arka plan: assets/dmg-background.tiff).
# İkon konumları arka plandaki boş yuvalarla eşleşir: uygulama (170,220), Applications (490,220).
# DMG_OUT ile çıktı yolu özelleştirilebilir.
dmg() {
	[ -d "$APP" ] || die "Önce 'package' (+ 'sign') çalıştır."
	command -v create-dmg >/dev/null || die "create-dmg yok → brew install create-dmg"
	local bg="$ROOT/assets/dmg-background.tiff"
	[ -f "$bg" ] || assets
	local out="${DMG_OUT:-$BUILD/$ASCII_NAME-arm64.dmg}"
	rm -f "$out"
	c_info "DMG üretiliyor (sürükle-bırak yerleşimi)…"
	create-dmg \
		--volname "$APP_NAME" \
		--background "$bg" \
		--window-pos 200 120 \
		--window-size 660 440 \
		--icon-size 120 \
		--icon "$APP_NAME.app" 170 220 \
		--app-drop-link 490 220 \
		--hide-extension "$APP_NAME.app" \
		--no-internet-enable \
		"$out" "$APP" \
		|| die "create-dmg başarısız."
	[ -f "$out" ] || die "DMG üretilemedi."
	c_ok "DMG: $out ($(du -sh "$out" | cut -f1))"
}

all() {
	check_deps || die "Ön koşul eksik (jdk / jpackage-jdk)."
	download; icns; package; sign
	echo
	c_ok "BİTTİ → $APP"
	c_info "Çalıştır: open \"$APP\"   |   Kur: /Applications'a sürükle"
	c_warn "Kilit çözme ancak gerçek kart + kart okuyucu ile test edilebilir."
}

clean()     { c_info "build/ temizleniyor…"; rm -rf "$BUILD"; c_ok "temiz"; }
distclean() { c_info "build/ + downloads/ temizleniyor…"; rm -rf "$BUILD" "$DOWNLOADS"; c_ok "temiz"; }

help() {
	cat <<EOF
build.sh — KamuSM Kilit Çözme native arm64 .app üretici (Java 11 gömülü)

Hedefler:
  all          Tüm hattı çalıştır (varsayılan): download → icns → package → sign
  check-deps   Araç + arm64 Java 11 + jpackage denetimi
  jdk          Gömülecek arm64 Java 11 yoksa Azul Zulu 11 kur
  jpackage-jdk jpackage'lı 17+ JDK yoksa Azul Zulu 21 kur
  download     $MAIN_JAR indir/güncelle + doğrula
  icns         .icns ikon üret (assets/app-icon.png)
  package      jpackage ile .app üret (Java 11 gömülü)
  sign         ad-hoc codesign
  run          üretilen .app'i aç
  assets       ikon + DMG arka planını svg'den üret (rsvg-convert + tiffutil)
  dmg          sürükle-bırak yerleşimli .dmg üret (create-dmg; DMG_OUT ile ad)
  clean / distclean

Ortam: JAR_URL (kaynak), APP_VERSION (vars: $APP_VERSION)
EOF
}

case "${1:-all}" in
	all) all ;; check-deps) check_deps ;; jdk) jdk ;; jpackage-jdk) jpackage_jdk ;;
	download) download ;; icns) icns ;; package) package ;; sign) sign ;; run) run ;;
	assets) assets ;; dmg) dmg ;;
	clean) clean ;; distclean) distclean ;;
	help|-h|--help) help ;;
	*) die "Bilinmeyen hedef: $1  (scripts/build.sh help)" ;;
esac
