# Generals Zero Hour: نقل الكود إلى Linux ثم Android

هذا المجلد يحتوي على أدوات وطبقة توافق لبناء `GeneralsMD` (Zero Hour) بمترجمات حديثة
(GCC/Clang) خارج Windows، كخطوة أولى نحو نسخة Android. كل تعديل على الكود الأصلي
محاط بـ `#ifdef _WIN32` أو معلَّم بتعليق `GZH_PORT` حتى يبقى بناء Windows كما هو.

## البناء

```bash
cmake -S generals_zero_hour/port -B build -G Ninja -DGZH_BUILD_DEVICE=ON
ninja -C build -k 0      # -k 0: تابع رغم الأخطاء لرؤية الصورة كاملة
```

## الملفات

| الملف | الوظيفة |
|---|---|
| `CMakeLists.txt` | مشروع CMake للمكتبات الأساسية ومحرك اللعبة |
| `sources.cmake` | قوائم الملفات، مولَّدة من ملفات `.dsp` الأصلية بواسطة `dsp2cmake.py` |
| `dsp2cmake.py` | يحوّل مشاريع Visual C++ 6 إلى قوائم CMake |
| `fix_includes.py` | يصحح مسارات `#include` (الشرطة المائلة وحالة الأحرف) لأن Linux/Android حساسان لها |
| `fix_enums.py` | يضيف `: int` للـ enum المعرّفة مسبقاً (امتداد خاص بـ MSVC) |
| `compat/` | ملفات بديلة لـ `windows.h` وأخواتها: أنواع Win32، دوال CRT، عمليات ذرية |

## ما تم إصلاحه في الكود الأصلي

- مسارات `#include` في 653 ملفاً (حالة الأحرف و `\`).
- ماكرو `min`/`max` في `BaseType.h` ← دوال قوالب.
- أنواع `bittype.h`: `long` حجمه 64-bit على Linux/Android، فصارت `uint32`/`sint32` بحجم ثابت.
- كود Assembly للمعالج x86 ← C++ عادي: `fast_float2long_round`، `fast_float_trunc`، قفل
  `FastCriticalSectionClass`، وحساب `CRC` (نفس النتيجة بالضبط، وهذا مهم لتزامن اللعب الجماعي).
- `hash_map` ← `std::unordered_map`، مع تجزئة `AsciiString` حسب المحتوى كما كان في STLport.
- 63 enum معرّف مسبقاً، وأخطاء القوالب (`typename`، أعضاء الصنف الأب).

## الحالة الحالية

كل المكتبات الأساسية تُترجم بالكامل بمترجم GCC على Linux:

| المكتبة | الملفات |
|---|---|
| GameEngine (منطق اللعبة + واجهة اللعب عبر الإنترنت دون اتصال) | ✅ 566 |
| WWLib | ✅ 72 (مستبعد منها أجزاء DirectDraw/COM/Windows) |
| WWMath / WWDebug / WWUtil / WWSaveLoad | ✅ كاملة |
| WWDownload (تنزيل التحديثات عبر FTP) | ✅ 4 |
| Compression | ✅ 11 (zlib من النظام؛ LZH-Light غير متوفرة) |
| GZH_COMPAT | ✅ بدائل Win32 و wide16 و GameSpy-offline و IME و stack dump |

**اختبار الربط:** عند ربط كل هذه المكتبات معاً تبقى 131 دالة ناقصة، كلها من أجزاء لم تُبنَ بعد:
طبقة الرسوميات/الجهاز (`WW3D2` و `GameEngineDevice`: مفاتيح الخرائط `TheKey_*`، ذاكرة WW3D،
`MapObject`، الظلال، السماء...) ونقطة بداية البرنامج (`WinMain.cpp`: `CreateGameEngine`، النافذة).

## طبقة المنصة (SDL2)

`platform/` تحل محل `Main/WinMain.cpp`:
- `sdl_main.cpp`: نقطة البداية `main()`؛ خيارات `-gamedir <مجلد اللعبة>` و `-headless`
  (أو متغيرا البيئة `GZH_GAMEDIR` و `GZH_HEADLESS`)، ثم `GameMain()` كما في الأصل.
- `SDLPlatform.*`: النافذة وحلقة أحداث SDL (الخروج، التركيز، انتقال تطبيق أندرويد للخلفية).
- `sdl_os.cpp`: رسائل التحذير عبر SDL، ومدير أقراص بلا محركات (النسخ المثبتة لا تحتاج قرصاً).

البناء يحتاج `libsdl2-dev` على Linux (و SDL2 من مصدره في مشروع أندرويد).

## الرسوميات: DirectX 8 عبر DXVK (Vulkan)

اخترنا DXVK Native (رخصة zlib) لترجمة DirectX 8 إلى Vulkan؛ هاتف الهدف (Galaxy S24 Ultra،
Adreno 750) يدعم Vulkan 1.3 الذي يتطلبه DXVK. DXVK وحدة فرعية (git submodule) في
`port/external/dxvk` مثبّتة على الإصدار المختبَر:

```bash
port/build_dxvk.sh                     # يجهّز الوحدة الفرعية ويبني DXVK
cmake -S port -B build -G Ninja -DGZH_BUILD_DEVICE=ON -DGZH_USE_DXVK=ON
```

`compat/windows.h` و `objbase.h` و `ocidl.h` تمرّر إلى ملفات DXVK (COM و IUnknown)، و
`win32_compat.h` يبني فوق أنواع DXVK الأساسية بدل تكرارها. دوال D3DX المساعدة (تحميل
الخامات، المصفوفات...) ليست جزءاً من DXVK وستُكتب في `compat/`.

## الصوت

مدير الصوت الأصلي (`MilesAudioManager.cpp`) يُبنى كما هو، و `compat/mss/` تجيب عن
استدعاءاته بدل مكتبة Miles (غير منشورة): مازج على صوت SDL (حجم، توزيع يمين/يسار، سرعة،
تكرار، صوت ثلاثي الأبعاد مع التلاشي بالمسافة)، فك ترميز WAV (PCM و IMA ADPCM) مكتوب
للمنفذ، و MP3 للموسيقى والكلام عبر minimp3 (CC0، وحدة فرعية في `external/minimp3`).
`GZH_SILENT=1` يشغّل اللعبة بلا صوت. غير منفّذ: المرشحات (صدى/تأخير) وتعدد السماعات.

## النصوص العريضة (WideChar)

خارج Windows صار `WideChar` = `char16_t` (2 بايت) ليطابق ملفات اللعبة. الأداة
`fix_wide_literals.py` حوّلت `L"..."` إلى `WSTR("...")` (يصبح `L"..."` على Windows و `u"..."`
على غيره). `compat/wide16.*` يوفر دوال `wcs*` و `swprintf` بسلوك MSVC (`%s` = نص عريض)،
وتحويل UTF-8 ↔ UTF-16. لهما اختبارات في البناء اليدوي (انظر سجل العمل).

## الـ Shaders (DirectX 8)

`compat/d3dx8_asm.*` مترجم لغة تجميع shaders في DirectX 8 (vs.1.0-1.1 و ps.1.0-1.4) يحل محل
`D3DXAssembleShader`، مع معالج `#define` و `#include` و `#ifdef`. ينتج نفس رموز D3D8 التي يقرؤها
DXVK. يستعمله الماء (ثلاثة pixel shaders تُترجم أثناء التشغيل)، ومعه أداة سطر أوامر:

```bash
build/gzh_shader_asm GeneralsMD/Code/.../Shaders/terrain.nvp            # يطبع الرموز
build/gzh_shader_asm -DDO_WATER_ALPHA_TEXTURE wave.nvv wave.vso         # يكتب ملفاً ثنائياً
```

كل ملفات الـ shaders الثلاثين في الكود (`.nvp` و `.nvv` و `.vsh` و `.psh`) تُترجم وينشئها DXVK بنجاح
(`gzh_render_test out.bmp <ملفات>`). ملفات `.pso/.vso` الجاهزة في بيانات اللعبة يقرؤها DXVK مباشرة.

## مشهد الاختبار (بلا ملفات اللعبة)

`tests/render_test.cpp` (الهدف `gzh_render_test`) يمرّ بالمسار الكامل: WW3D2 ← DXVK ← Vulkan ←
نافذة SDL، ويرسم مربعاً ملوناً وخامة شطرنج ونصاً بخط FreeType ومستطيلاً بـ vertex و pixel shader، ثم يحفظ الإطار في ملف BMP.
يعمل دون معالج رسوميات عبر lavapipe:

```bash
VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a build/gzh_render_test out.bmp
```

## الخطوات التالية

1. ~~إكمال المكتبات الأساسية~~ ✅ و ~~فصل GameSpy~~ ✅
3. طبقة منصة بـ SDL: النوافذ، الإدخال، الملفات، الوقت.
4. استبدال DirectX 8 بـ OpenGL ES في `WW3D2`.
5. الصوت: Miles ← OpenAL/miniaudio، والفيديو: Bink ← FFmpeg.
6. بناء ARM64 عبر Android NDK والتحكم باللمس.
