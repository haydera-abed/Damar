shader_type spatial;
// دمج المباني مع الأرض: شبكة رقيقة تتبع ارتفاع الأرض حول القاعدة.
// mode 0: تدرّج ترابي وحصى وإطباق محيطي (ظل خفيف) عند حافة القاعدة، بحافة خارجية غير منتظمة تذوب في الرمل
// mode 1: آثار عجلات/جنازير خفيفة (أمام مصنع المركبات) تتلاشى مع الابتعاد
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform sampler2D dirt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grav_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform int mode = 0;
uniform vec2 half_size = vec2(4.0, 4.0);
uniform float margin = 2.4;
uniform bool round_shape = false;
uniform float seed = 0.0;
uniform vec3 tint = vec3(0.52, 0.42, 0.31);
uniform float strength = 0.9;
uniform float track_len = 9.0;
varying vec3 wp;
varying vec2 lp;

void vertex() {
	lp = VERTEX.xz;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.55 + vnoise(p * 2.13 + 5.2) * 0.3 + vnoise(p * 4.7 + 1.7) * 0.15;
}

void fragment() {
	vec2 sp = wp.xz + vec2(seed * 13.1, seed * 7.7);
	vec3 dirt = texture(dirt_tex, wp.xz * 0.32).rgb * tint * 1.15;
	vec3 grav = texture(grav_tex, wp.xz * 0.55).rgb * vec3(0.72, 0.66, 0.6);
	float n = fbm(sp * 0.55);
	float n2 = vnoise(sp * 3.3);
	float a;
	vec3 col;
	if (mode == 0) {
		// المسافة من حافة القاعدة (سالبة داخلها)
		float d;
		if (round_shape) {
			d = length(lp) - half_size.x;
		} else {
			vec2 q = abs(lp) - half_size;
			d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
		}
		float edge = margin * (0.5 + 0.75 * n);
		a = 1.0 - smoothstep(edge * 0.25, edge, d);
		col = mix(dirt, grav, smoothstep(0.38, 0.68, n2) * 0.7);
		// بقع غبار فاتحة متفرقة
		col = mix(col, vec3(0.78, 0.7, 0.56), smoothstep(0.62, 0.8, fbm(sp * 1.4 + 3.0)) * 0.35);
		// إطباق محيطي: أغمق ملاصقاً للقاعدة ثم يخف بسرعة
		float ao = 1.0 - 0.62 * exp(-max(d, 0.0) * 1.9);
		col *= ao;
		a = max(a, (1.0 - ao) * 1.4);
	} else {
		// آثار جنزيرين متوازيين بنقوش عرضية، تتلاشى بعيداً عن المصنع
		float tx = abs(abs(lp.x) - 0.95);
		float band = 1.0 - smoothstep(0.22, 0.34, tx);
		float tread = 0.55 + 0.45 * step(0.45, fract(abs(lp.y) * 3.2 + n * 0.3));
		float along = clamp(abs(lp.y) / track_len, 0.0, 1.0);
		a = band * tread * (1.0 - smoothstep(0.35, 1.0, along)) * smoothstep(0.0, 0.08, along);
		a *= 0.55 + 0.45 * n;
		col = dirt * 0.5;
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0) * strength;
	ROUGHNESS = 0.96;
	SPECULAR = 0.2;
	NORMAL_MAP = texture(dirt_nor, wp.xz * 0.32).rgb;
}
