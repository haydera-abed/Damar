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
| WWSaveLoad | 12 | 0 | ✅ مكتملة |
| WWMath | 30 | 5 | |
| WWLib | 50 | 30 | |
| Compression | 9 | 2 | |
| GameEngine (منطق اللعبة) | 207 | 374 | |
| WW3D2 (الرسوميات) | 33 | 76 | يعتمد على DirectX 8 |
| GameEngineDevice | 20 | 82 | DirectX / Win32 / Miles |
| WWAudio | 0 | 19 | Miles Sound System |

المجموع: 367 ملفاً يُترجم من أصل 977.

## الخطوات التالية

1. إكمال المكتبات الأساسية و GameEngine (أخطاء C++ قديمة، ورموز لوحة المفاتيح `DIK_*`).
2. استبعاد GameSpy (خدمة متوقفة) و WOL Browser.
3. طبقة منصة بـ SDL: النوافذ، الإدخال، الملفات، الوقت.
4. استبدال DirectX 8 بـ OpenGL ES في `WW3D2`.
5. الصوت: Miles ← OpenAL/miniaudio، والفيديو: Bink ← FFmpeg.
6. بناء ARM64 عبر Android NDK والتحكم باللمس.
