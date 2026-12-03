shader_type spatial;
// واقعية المباني والأبراج (نماذج بخامة لونية):
// - تمويه الجيش ولون الفريق (كما في camo.gdshader)
// - فصل المواد من ألوان الخامة: الأجزاء الداكنة غير المشبعة تصبح معدناً داكناً (Gunmetal)،
//   والداكنة المائلة للزرقة تصبح زجاجاً عاكساً
// - تغميق الفجوات من خريطة النتوءات (Cavity) وتفتيح خفيف للحواف البارزة (من انحناء السطح)
// - غبار صحراوي يتدرّج حسب الارتفاع عن أسفل النموذج ويتجمّع على الأسطح العليا
// - تنويع الخشونة لكسر المظهر البلاستيكي
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 base_col : source_color = vec4(1.0);
uniform vec3 camo = vec3(1.0);
uniform float strength = 0.5;
uniform float sat = 1.0;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform bool has_rough = false;
uniform vec3 team = vec3(1.0);
uniform int team_mode = 0;
uniform vec2 yr = vec2(-1.0, 1.0);
uniform vec2 xr = vec2(-1.0, 1.0);
uniform vec3 dust_col : source_color = vec3(0.70, 0.60, 0.46);
uniform float dust_height = 1.2;
uniform float dust_amt = 0.2;
uniform float cavity_amt = 0.4;
uniform float edge_amt = 0.12;
varying vec3 lp;
varying vec3 wpos;
varying float hgt;

void vertex() {
	lp = VERTEX;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// الارتفاع بالمتر عن أسفل النموذج (yr = مدى ارتفاع الشبكة المحلي)
	hgt = (VERTEX.y - yr.x) * length(MODEL_MATRIX[0].xyz);    // المقياس الأفقي: الانهيار (ضغط عمودي) لا يغطي المبنى بالغبار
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

float band(float x, float c, float w) {
	return 1.0 - smoothstep(w, w + 0.035, abs(x - c));
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * base_col.rgb;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	float mx = max(c.r, max(c.g, c.b));
	float mn = min(c.r, min(c.g, c.b));
	float s = (mx - mn) / max(mx, 0.001);
	c = max(mix(vec3(l), c, sat), vec3(0.0));
	vec3 col = mix(c, clamp(l * camo * 1.7, 0.0, 1.0), strength);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (team_mode > 0) {
		float hy = clamp((lp.y - yr.x) / max(yr.y - yr.x, 0.001), 0.0, 1.0);
		float hx = clamp((lp.x - xr.x) / max(xr.y - xr.x, 0.001), 0.0, 1.0);
		float side = 1.0 - smoothstep(0.35, 0.6, abs(wn.y));
		float m;
		if (team_mode == 3) {
			// المباني: شريط لون الفريق مدهون حول الجدران قرب الأسفل
			m = side * smoothstep(0.1, 0.13, hy) * (1.0 - smoothstep(0.19, 0.22, hy));
		} else if (team_mode == 2) {
			m = side * smoothstep(0.2, 0.32, hy) * (1.0 - smoothstep(0.78, 0.9, hy));
		} else {
			float stripe = smoothstep(0.38, 0.44, hy) * (1.0 - smoothstep(0.62, 0.68, hy));
			float seg = step(0.18, fract(hx * 3.0));
			m = side * stripe * seg * smoothstep(0.08, 0.14, hx) * (1.0 - smoothstep(0.88, 0.94, hx));
		}
		m *= smoothstep(0.07, 0.16, l);
		col = mix(col, team * (0.3 + l * 1.25), m * 0.9);
	}
	// فصل المواد: معدن داكن وزجاج
	float metal = (1.0 - smoothstep(0.1, 0.22, s)) * (1.0 - smoothstep(0.16, 0.3, l));
	float glass = step(c.r + 0.03, c.b) * (1.0 - smoothstep(0.2, 0.38, l)) * smoothstep(0.08, 0.2, s);
	col = mix(col, vec3(0.15, 0.16, 0.17) * (0.7 + l * 1.8), metal * 0.65);
	col = mix(col, vec3(0.08, 0.12, 0.15), glass * 0.6);
	// الفجوات من خريطة النتوءات، والحواف البارزة من انحناء السطح
	vec3 nm = has_normal ? texture(normal_tex, UV).rgb : vec3(0.5, 0.5, 1.0);
	float flatness = nm.z * 2.0 - 1.0;
	float cavity = 1.0 - smoothstep(0.7, 0.97, flatness);
	col *= 1.0 - cavity * cavity_amt;
	float curv = clamp(length(fwidth(wn)) * 3.0, 0.0, 1.0);
	col *= 1.0 + curv * edge_amt * (1.0 - cavity);
	// غبار صحراوي حسب الارتفاع وعلى الأسطح العليا
	float n = vnoise(wpos * 1.7) * 0.6 + vnoise(wpos * 5.3) * 0.4;
	float h = hgt;
	float dust = (1.0 - smoothstep(0.0, dust_height, h - (n - 0.5) * 0.8)) * dust_amt;
	dust += smoothstep(0.8, 1.0, wn.y) * 0.08 * n;
	dust = clamp(dust, 0.0, 0.85) * (1.0 - glass);
	col = mix(col, dust_col * (0.82 + 0.35 * n), dust);
	ALBEDO = col;
	float r = has_rough ? clamp(texture(rough_tex, UV).g, 0.45, 1.0) : 0.86;
	r *= 0.86 + 0.28 * n;
	r = mix(r, 0.5, metal * 0.6);
	r = mix(r, 0.12, glass);
	ROUGHNESS = clamp(mix(r, 0.97, dust), 0.08, 1.0);
	METALLIC = clamp(0.05 + metal * 0.25 + glass * 0.2, 0.0, 1.0) * (1.0 - dust);
	SPECULAR = mix(0.25, 0.5, glass);
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
