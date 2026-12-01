shader_type spatial;
// أرض المعركة: رمل وحصى، بقع أرض جافة، طرق ترابية، صخور على المنحدرات، وضباب الحرب.
uniform sampler2D sand_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D dry_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D burn_d : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D mask_tex : filter_linear_mipmap;
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(192.0, 192.0);
uniform float rock_tint = 0.7;
uniform bool outside = false;   // أرض خارج حدود المعركة: بلا ضباب حرب
uniform vec3 ground_tint = vec3(1.0);
uniform vec3 dry_tint = vec3(1.0);

varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = wpos.xz;
	float n = texture(noise_tex, uv * 0.006).r;
	float n2 = texture(noise_tex, uv * 0.031 + vec2(0.3, 0.7)).r;

	vec3 sand = texture(sand_d, uv * 0.11).rgb;
	vec3 sand_far = texture(sand_d, uv * 0.023).rgb;
	sand = mix(sand, sand_far, 0.35);
	sand *= ground_tint;
	vec3 dry = texture(dry_d, uv * 0.075).rgb * dry_tint;
	vec3 col = mix(sand, dry, smoothstep(0.45, 0.68, n) * 0.85);
	vec3 nrm = texture(sand_n, uv * 0.11).rgb;

	// الطرق الترابية
	float road = texture(mask_tex, uv / map_size).r;
	road *= smoothstep(0.25, 0.55, road + (n2 - 0.5) * 0.4);
	col = mix(col, texture(road_d, uv * 0.13).rgb * vec3(0.95, 0.9, 0.85), road);
	nrm = mix(nrm, texture(road_n, uv * 0.13).rgb, road);

	// الصخور على المنحدرات والقمم
	float slope = 1.0 - wnorm.y;
	float rockw = clamp(smoothstep(0.18, 0.38, slope + (n2 - 0.5) * 0.12) + smoothstep(4.0, 8.0, wpos.y) * 0.6, 0.0, 1.0);
	vec2 ruv = abs(wnorm.x) > abs(wnorm.z) ? vec2(wpos.z, wpos.y) : vec2(wpos.x, wpos.y);
	ruv = mix(wpos.xz, ruv, smoothstep(0.2, 0.5, slope));
	vec3 rock = texture(rock_d, ruv * 0.09).rgb * rock_tint;
	col = mix(col, rock, rockw);
	nrm = mix(nrm, texture(rock_n, ruv * 0.09).rgb, rockw);

	vec4 f = texture(fog_tex, wpos.xz / map_size);
	// الأرض تحت حقول الموارد: تربة داكنة غنية
	vec3 burn = texture(burn_d, uv * 0.12).rgb;
	col = mix(col, burn * vec3(1.25, 1.05, 0.7), clamp(f.g * 1.8, 0.0, 0.8));

	// ضفاف رطبة داكنة قرب الماء
	col *= mix(0.55, 1.0, smoothstep(-1.6, -0.2, wpos.y));
	// تنوع لوني خفيف
	col *= 0.88 + 0.24 * n2;
	float vis = outside ? 0.78 : mix(0.05, 1.0, f.r);
	ALBEDO = col * vis;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
