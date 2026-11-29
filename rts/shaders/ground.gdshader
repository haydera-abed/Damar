shader_type spatial;
// أرض المعركة: رمل وعشب بضجيج، تلوين تحت الموارد، وضباب الحرب.
uniform sampler2D fog_tex : filter_linear;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 map_size = vec2(192.0, 192.0);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz / map_size;
	float n = texture(noise_tex, wpos.xz * 0.012).r;
	float n2 = texture(noise_tex, wpos.xz * 0.09 + vec2(0.37, 0.71)).r;
	float n3 = texture(noise_tex, wpos.xz * 0.45).r;
	vec3 sand = vec3(0.66, 0.58, 0.43);
	vec3 grass = vec3(0.40, 0.47, 0.27);
	vec3 dirt = vec3(0.52, 0.42, 0.31);
	vec3 col = mix(sand, grass, smoothstep(0.42, 0.66, n));
	col = mix(col, dirt, smoothstep(0.55, 0.85, n2) * 0.55);
	col *= 0.86 + 0.28 * n3;
	vec4 f = texture(fog_tex, uv);
	col = mix(col, vec3(0.62, 0.48, 0.22), clamp(f.g * 1.6, 0.0, 0.75));
	col = pow(col, vec3(2.2)); // sRGB -> linear
	// حافة الخريطة
	vec2 e = min(uv, 1.0 - uv);
	float edge = smoothstep(0.0, 0.012, min(e.x, e.y));
	float vis = mix(0.06, 1.0, f.r);
	ALBEDO = col * vis * mix(0.3, 1.0, edge);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
