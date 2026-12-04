class_name Store
extends RefCounted
## المشتريات داخل اللعبة: ما هو مجاني وما يُشترى، وحفظ المملوك على الجهاز.
## الشراء الفعلي يمر عبر إضافة Google Play Billing إن كانت موجودة (GodotGooglePlayBilling)،
## وإلا (على الحاسوب أو قبل تركيب الإضافة) يظهر أن المتجر غير متاح.

## معرّفات المنتجات: يجب أن تطابق المنتجات المُنشأة في Google Play Console
const PRODUCTS := {
	"armies": {"name": "الجيوش الثلاثة الإضافية", "desc": "سرب العقاب، درع البرق، الحرس الجبلي", "price": "$1.99"},
	"campaign": {"name": "الحملة كاملة", "desc": "كل مهمات حملة «عاصفة الحديد»", "price": "$1.99"},
	"no_ads": {"name": "إزالة الإعلانات", "desc": "تُخفى الإعلانات وتحصل على المكافآت مباشرة", "price": "$0.99"},
	"full": {"name": "اللعبة كاملة", "desc": "الجيوش الإضافية + الحملة كاملة + بلا إعلانات", "price": "$3.99"},
}
## الجيوش المجانية (بالترتيب في Data.FACTIONS): الصقر، الحديدي، الصحراء
const FREE_FACTIONS := 3
## عدد مهمات الحملة المجانية
const FREE_MISSIONS := 2
const PATH := "user://store.cfg"

static var _owned := {}
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for k in cf.get_section_keys("owned") if cf.has_section("owned") else []:
			_owned[k] = bool(cf.get_value("owned", k, false))
	# القفل يعمل فقط في نسخة المتجر (ميزة monetize تُضاف عند بناء AAB)، أو للاختبار بـ --store-locks.
	# نسخ APK المثبتة مباشرة تبقى مفتوحة بالكامل.
	if (not OS.has_feature("monetize") and not "--store-locks" in OS.get_cmdline_user_args()) \
			or "--unlock-all" in OS.get_cmdline_user_args():
		for k in PRODUCTS:
			_owned[k] = true


static func owns(product: String) -> bool:
	_load()
	return bool(_owned.get(product, false)) or bool(_owned.get("full", false))


static func grant(product: String) -> void:
	_load()
	_owned[product] = true
	var cf := ConfigFile.new()
	cf.load(PATH)
	cf.set_value("owned", product, true)
	cf.save(PATH)


static func enabled() -> bool:
	return OS.has_feature("monetize") or "--store-locks" in OS.get_cmdline_user_args()


static func faction_locked(i: int) -> bool:
	return i >= FREE_FACTIONS and not owns("armies")


static func mission_locked(i: int) -> bool:
	return i >= FREE_MISSIONS and not owns("campaign")


static func ads_removed() -> bool:
	return owns("no_ads")


static func billing_available() -> bool:
	return Engine.has_singleton("GodotGooglePlayBilling")


## يبدأ عملية الشراء عبر Google Play؛ cb(ok) تُستدعى عند النجاح أو الفشل.
## (ربط إضافة الدفع يُكمَل عند تركيبها: انظر docs/monetization.md)
static func purchase(product: String, cb: Callable) -> void:
	if not billing_available():
		cb.call(false)
		return
	cb.call(false)
