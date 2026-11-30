shader_type spatial;
// تمويه الجيش: يحوّل لون خامة النموذج نحو لون الجيش مع إبقاء تفاصيلها (الإضاءة والظلال المرسومة)
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 base_col : source_color = vec4(1.0);
uniform vec3 camo = vec3(1.0);
uniform float strength = 0.5;
uniform float sat = 1.0;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform bool has_rough = false;
// لون الفريق على أجزاء من المركبة (كما في الألعاب الكلاسيكية):
// mode 0: بلا، 1: شريطان عرضيان على الجزء العلوي، 2: الجزء كله (البرج)
uniform vec3 team = vec3(1.0);
uniform int team_mode = 0;
uniform vec2 yr = vec2(-1.0, 1.0);
uniform vec2 xr = vec2(-1.0, 1.0);
varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

float band(float x, float c, float w) {
	return 1.0 - smoothstep(w, w + 0.035, abs(x - c));
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * base_col.rgb;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = max(mix(vec3(l), c, sat), vec3(0.0));
	vec3 col = mix(c, clamp(l * camo * 1.7, 0.0, 1.0), strength);
	if (team_mode > 0) {
		float hy = clamp((lp.y - yr.x) / max(yr.y - yr.x, 0.001), 0.0, 1.0);
		float hx = clamp((lp.x - xr.x) / max(xr.y - xr.x, 0.001), 0.0, 1.0);
		float m;
		if (team_mode == 2) {
			m = smoothstep(0.15, 0.35, hy);
		} else {
			m = smoothstep(0.5, 0.62, hy) * max(band(hx, 0.36, 0.07), band(hx, 0.7, 0.07));
		}
		// لا نلوّن الأجزاء الداكنة جداً (إطارات، جنازير، زجاج)
		m *= smoothstep(0.07, 0.16, l);
		vec3 paint = team * (0.3 + l * 1.25);
		col = mix(col, paint, m * 0.88);
	}
	ALBEDO = col;
	ROUGHNESS = has_rough ? clamp(texture(rough_tex, UV).g * 0.95, 0.45, 1.0) : 0.88;
	METALLIC = 0.12;
	SPECULAR = 0.3;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
