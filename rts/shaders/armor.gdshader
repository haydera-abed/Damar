shader_type spatial;
// درع عسكري للنماذج المبنية بالكود (الدفاعات): فولاذ بخامة حقيقية بإسقاط ثلاثي (بلا تمطيط)،
// تمويه ثلاثي الألوان بلون الجيش، طلاء مقشور يكشف المعدن، اتساخ وخطوط صدأ، وغبار على الأسطح العليا.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform vec3 paint = vec3(0.45, 0.44, 0.33);
uniform vec3 camo2 = vec3(0.32, 0.3, 0.22);
uniform vec3 camo3 = vec3(0.22, 0.2, 0.16);
uniform float camo_amt = 1.0;
uniform float tex_scale = 0.9;
uniform float metal = 0.35;
uniform float wear = 1.0;
uniform float seed = 0.0;
uniform bool height_dust = false;
varying float hgt;
varying vec3 lp;
varying vec3 ln;
varying vec3 wpos;

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	hgt = wpos.y - MODEL_MATRIX[3].y;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	return vnoise(p) * 0.55 + vnoise(p * 2.1 + 7.3) * 0.3 + vnoise(p * 4.3 + 3.1) * 0.15;
}

vec4 tri(sampler2D t, vec3 p, vec3 w) {
	return texture(t, p.zy) * w.x + texture(t, p.xz) * w.y + texture(t, p.xy) * w.z;
}

void fragment() {
	vec3 w = pow(abs(ln), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	vec3 p = lp * tex_scale;
	vec3 tx = tri(albedo_tex, p, w).rgb;
	float l = dot(tx, vec3(0.3, 0.59, 0.11));
	vec3 q = lp + vec3(seed * 3.7, seed * 1.3, seed * 2.9);
	// تمويه بقع متداخلة
	vec3 base = paint;
	base = mix(base, camo2, smoothstep(0.47, 0.53, fbm(q * 0.85)) * camo_amt);
	base = mix(base, camo3, smoothstep(0.6, 0.65, fbm(q * 1.25 + 17.0)) * camo_amt);
	vec3 col = base * (0.5 + l * 1.05);
	// طلاء مقشور يكشف المعدن
	float chip = smoothstep(0.7, 0.76, fbm(q * 7.0 + 5.0)) * wear;
	col = mix(col, vec3(0.3, 0.29, 0.28) * (0.7 + l), chip * 0.75);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// اتساخ: الأسطح السفلية أغمق، وخطوط صدأ ومطر عمودية على الجوانب
	float streak = fbm(vec3(q.x * 6.0, q.y * 0.5, q.z * 6.0));
	float side = 1.0 - abs(wn.y);
	float grime = (1.0 - smoothstep(-0.3, 0.5, wn.y)) * 0.3 + smoothstep(0.55, 0.78, streak) * 0.3 * side;
	col *= 1.0 - grime * wear;
	col = mix(col, vec3(0.38, 0.24, 0.14) * (0.6 + l), smoothstep(0.7, 0.85, streak) * side * 0.3 * wear);
	// غبار فاتح على الأسطح العليا
	col = mix(col, vec3(0.64, 0.57, 0.45) * (0.8 + l * 0.4), smoothstep(0.55, 0.95, wn.y) * 0.22 * wear);
	// إبراز الحواف البارزة (انحناء السطح) وغبار صحراوي يتدرّج من قاعدة المبنى
	float curv = clamp(length(fwidth(wn)) * 3.0, 0.0, 1.0);
	col *= 1.0 + curv * 0.2;
	if (height_dust) {
		float hd = hgt;
		float dn = fbm(wpos * 1.6);
		float dust = (1.0 - smoothstep(0.0, 1.4, hd - (dn - 0.5) * 0.8)) * 0.5 * wear;
		col = mix(col, vec3(0.7, 0.6, 0.46) * (0.82 + 0.35 * dn), clamp(dust, 0.0, 0.8));
	}
	ALBEDO = col;
	float r = tri(rough_tex, p, w).g;
	ROUGHNESS = clamp(mix(0.5, 0.92, r) - chip * 0.25, 0.3, 1.0);
	METALLIC = clamp(metal * (0.6 + chip), 0.0, 1.0) * 0.4;
	SPECULAR = 0.25;
	NORMAL_MAP = tri(normal_tex, p, w).rgb;
	NORMAL_MAP_DEPTH = 1.3;
}
