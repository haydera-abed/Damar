shader_type spatial;
render_mode cull_disabled;
// خصلات عشب تتمايل مع الريح؛ اللون من كل نسخة (COLOR) مع تدرّج أغمق عند القاعدة
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform float sway = 0.12;
varying vec3 tint;

void vertex() {
	tint = COLOR.rgb;
	float h = 1.0 - UV.y;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(TIME * 1.7 + wp.x * 0.35 + wp.z * 0.27) + 0.4 * sin(TIME * 3.1 + wp.x * 0.9);
	VERTEX.x += w * sway * h * h;
	VERTEX.z += w * sway * 0.6 * h * h;
	// إضاءة مثل الأرض تحتها حتى لا تبدو الخصلات داكنة
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec4 t = texture(tex, UV);
	if (t.a < 0.45) {
		discard;
	}
	float h = 1.0 - UV.y;
	ALBEDO = t.rgb * tint * (0.7 + 0.4 * h);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	BACKLIGHT = tint * 0.25;
}
