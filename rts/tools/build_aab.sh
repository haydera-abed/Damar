#!/bin/bash
# يبني حزمة AAB لمتجر Google Play (بناء Gradle) موقّعة بمفتاح الرفع.
# المتطلبات: Android SDK (platforms;android-36 و build-tools;36.1.0)، قالب البناء في android/build،
# وملف المفتاح. كلمة المرور تُمرَّر بمتغير بيئة ولا تُحفظ في المستودع.
#
#   GODOT=/path/to/godot KEYSTORE=/path/release.p12 KEY_ALIAS=damar KEY_PASS=... \
#     tools/build_aab.sh out/damar.aab
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?usage: build_aab.sh out.aab}"
: "${GODOT:?set GODOT}" "${KEYSTORE:?set KEYSTORE}" "${KEY_ALIAS:?set KEY_ALIAS}" "${KEY_PASS:?set KEY_PASS}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/android-sdk}"
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$KEYSTORE"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$KEY_ALIAS"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$KEY_PASS"
# تفعيل بناء Gradle وصيغة AAB مؤقتاً فقط، ثم إعادة الإعدادات كما كانت
BAK=$(mktemp)
cp export_presets.cfg "$BAK"
trap 'cp "$BAK" export_presets.cfg; rm -f "$BAK"' EXIT
sed -i 's/gradle_build\/use_gradle_build=false/gradle_build\/use_gradle_build=true/; s/gradle_build\/export_format=0/gradle_build\/export_format=1/' export_presets.cfg
# الأقفال المدفوعة تُفعَّل فقط بـ MONETIZE=1، وبعد تركيب إضافة الدفع (وإلا يُقفل محتوى لا يمكن شراؤه)
if [ "${MONETIZE:-0}" = "1" ]; then
	sed -i 's/^custom_features=""/custom_features="monetize"/' export_presets.cfg
	grep -q 'custom_features="monetize"' export_presets.cfg || { echo "custom_features not set"; exit 1; }
fi
# Maven Central قد يرفض مؤقتاً بكثرة الطلبات (429): نعيد المحاولة
for i in 1 2 3; do
	rm -f "$OUT"
	"$GODOT" --headless --path . --export-release "Android" "$OUT" > /tmp/damar_aab.log 2>&1 || true
	[ -f "$OUT" ] && break
	grep -q "429" /tmp/damar_aab.log || break
	sleep 60
done
[ -f "$OUT" ] || { grep -i "What went wrong" -A6 /tmp/damar_aab.log; exit 1; }
jarsigner -verify "$OUT" 2>/dev/null | grep -q "jar verified" && echo "OK: $OUT"
