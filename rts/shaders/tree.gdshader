shader_type spatial;
render_mode cull_disabled;
// الأشجار: خامة النموذج، تمايل خفيف مع الريح يزداد نحو القمة، وضباب الحرب
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(192.0, 192.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_normal = false;
uniform vec4 tint : source_color = vec4(1.0);
uniform float sway = 1.0;
uniform float height = 8.0;
varying vec3 wpos;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k = clamp((wpos.y - origin.y) / height, 0.0, 1.0);
	k *= k;
	float ph = origin.x * 0.13 + origin.z * 0.17;
	vec2 w = vec2(sin(TIME * 1.1 + ph), cos(TIME * 0.83 + ph * 1.3)) * 0.18 * sway * k;
	w += vec2(sin(TIME * 3.7 + wpos.x * 0.8 + wpos.y), 0.0) * 0.03 * sway * k;
	vec3 wv = wpos + vec3(w.x, 0.0, w.y);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wv, 1.0)).xyz;
}

void fragment() {
	vec4 a = texture(albedo_tex, UV) * tint;
	if (a.a < 0.4) {
		discard;
	}
	float f = texture(fog_tex, wpos.xz / map_size).r;
	// النماذج المولَّدة مشبعة الألوان: نخففها لتنسجم مع الأرض الواقعية
	float l = dot(a.rgb, vec3(0.3, 0.59, 0.11));
	vec3 c = mix(vec3(l), a.rgb, 0.72) * 0.68;
	ALBEDO = c * mix(0.06, 1.0, f);
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
}
