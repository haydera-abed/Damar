shader_type spatial;
render_mode cull_disabled;
// ماء النهر: لون عميق، تموجات متحركة، لمعان، وضباب الحرب
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(192.0, 192.0);
varying vec3 wpos;

float wave(vec2 p, float t) {
	return sin(p.x * 0.35 + t * 1.3) * 0.5 + sin(p.y * 0.42 - t * 1.1) * 0.5 + sin((p.x + p.y) * 0.8 + t * 2.0) * 0.25;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME;
	float e = 0.2;
	float h = wave(wpos.xz, t);
	float hx = wave(wpos.xz + vec2(e, 0.0), t) - h;
	float hz = wave(wpos.xz + vec2(0.0, e), t) - h;
	vec3 n = normalize(vec3(-hx * 0.6, 1.0, -hz * 0.6));
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
	float f = texture(fog_tex, wpos.xz / map_size).r;
	vec3 deep = vec3(0.05, 0.16, 0.18);
	vec3 shallow = vec3(0.16, 0.3, 0.26);
	ALBEDO = mix(deep, shallow, 0.5 + 0.5 * h * 0.3) * mix(0.05, 1.0, f);
	ROUGHNESS = 0.08;
	METALLIC = 0.0;
	SPECULAR = 0.7;
	ALPHA = 0.86;
}
