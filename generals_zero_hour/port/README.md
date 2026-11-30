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

## الحالة الحالية (عدد الملفات التي تُترجم)

| المكتبة | نجح | فشل | ملاحظة |
|---|---|---|---|
| GZH_COMPAT | 2 | 0 | ✅ بدائل Win32 الفعلية + نصوص 16-bit (`wide16`) |
| WWSaveLoad | 12 | 0 | ✅ مكتملة |
| WWMath | 34 | 1 | |
| WWLib | 66 | 14 | معظم الباقي DirectDraw/COM/Windows فقط |
| Compression | 9 | 2 | تحتاج zlib و LZH-Light (غير موجودتين في المستودع) |
| GameEngine (منطق اللعبة) | 526 | 27 | 95%؛ 13 من الباقي تشير إلى GameSpy |
| WW3D2 (الرسوميات) | — | — | يعتمد على DirectX 8 |
| GameEngineDevice | — | — | DirectX / Win32 / Miles |
| WWAudio | 0 | 19 | Miles Sound System |

المجموع: 738 ملفاً يُترجم.

## النصوص العريضة (WideChar)

خارج Windows صار `WideChar` = `char16_t` (2 بايت) ليطابق ملفات اللعبة. الأداة
`fix_wide_literals.py` حوّلت `L"..."` إلى `WSTR("...")` (يصبح `L"..."` على Windows و `u"..."`
على غيره). `compat/wide16.*` يوفر دوال `wcs*` و `swprintf` بسلوك MSVC (`%s` = نص عريض)،
وتحويل UTF-8 ↔ UTF-16. لهما اختبارات في البناء اليدوي (انظر سجل العمل).

## الخطوات التالية

1. إكمال المكتبات الأساسية و GameEngine: الأخطاء الباقية معظمها استدعاءات Windows حقيقية
   (Winsock، البحث عن الملفات، معلومات النظام) وملفات أساسية ما زالت تشير إلى GameSpy.
2. فصل GameSpy عن الملفات الأساسية (GameEngine.cpp، Recorder.cpp، القوائم) ببدائل فارغة.
3. طبقة منصة بـ SDL: النوافذ، الإدخال، الملفات، الوقت.
4. استبدال DirectX 8 بـ OpenGL ES في `WW3D2`.
5. الصوت: Miles ← OpenAL/miniaudio، والفيديو: Bink ← FFmpeg.
6. بناء ARM64 عبر Android NDK والتحكم باللمس.
