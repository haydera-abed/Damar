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
uniform bool hq = true;
uniform float cloud_shadow = 0.28;   // قوة ظلال السحب المتحركة (0 = بلا سحب)         // الجودة المنخفضة: بلا إخفاء التكرار (عينات أقل)

// إخفاء تكرار الخامة: عينتان بإزاحة ودوران مختلفين تمتزجان حسب ضوضاء كبيرة
vec3 tex_nt(sampler2D t, vec2 uv, float k) {
	vec3 a = texture(t, uv).rgb;
	if (!hq) return a;
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv + vec2(0.37, 0.71);
	vec3 b = texture(t, uv2).rgb;
	return mix(a, b, smoothstep(0.35, 0.65, k));
}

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

	// ضوضاء كبيرة جداً لتنوّع الأرض على مستوى الخريطة
	float big = texture(noise_tex, uv * 0.0021 + vec2(0.61, 0.13)).r;
	vec3 sand = tex_nt(sand_d, uv * 0.11, n);
	vec3 sand_far = tex_nt(sand_d, uv * 0.023, n2);
	sand = mix(sand, sand_far, 0.35);
	sand *= ground_tint;
	// الأرض المشققة في بقع متفرقة فقط (كانت تغطي مساحات واسعة وتتكرر بوضوح)
	vec3 dry = tex_nt(dry_d, uv * 0.075, big) * dry_tint;
	float dryw = smoothstep(0.52, 0.74, n * 0.75 + big * 0.35) * 0.8;
	vec3 col = mix(sand, dry, dryw);
	// حصى وفتات صخري عند أقدام المنحدرات
	float slope0 = 1.0 - wnorm.y;
	float scree = smoothstep(0.05, 0.16, slope0 + (n2 - 0.5) * 0.08) * (1.0 - smoothstep(0.2, 0.32, slope0));
	scree = max(scree, smoothstep(0.62, 0.8, n2 * 0.6 + big * 0.5) * 0.45);
	vec3 grav = texture(road_d, uv * 0.21 + vec2(0.5)).rgb * vec3(0.92, 0.88, 0.84);
	col = mix(col, grav, scree * 0.7);
	vec3 nrm = texture(sand_n, uv * 0.11).rgb;
	// تموجات رمل تصنعها الرياح في المناطق الرملية المفتوحة
	float ripw = smoothstep(0.5, 0.7, big) * (1.0 - dryw) * (1.0 - scree);
	if (hq && ripw > 0.01) {
		float ph = dot(uv, vec2(0.93, 0.37)) * 2.3 + n2 * 9.0 + n * 14.0;
		float rp = sin(ph);
		col *= 1.0 + rp * 0.07 * ripw;
		nrm.xy += vec2(0.93, 0.37) * cos(ph) * 0.25 * ripw;
	}
	// بقع تربة داكنة متفرقة
	float soil = smoothstep(0.66, 0.82, 1.0 - big + (n2 - 0.5) * 0.3);
	col = mix(col, col * vec3(0.78, 0.72, 0.66), soil * 0.6);

	// الطرق الترابية
	float road = texture(mask_tex, uv / map_size).r;
	road *= smoothstep(0.25, 0.55, road + (n2 - 0.5) * 0.4);
	col = mix(col, texture(road_d, uv * 0.13).rgb * vec3(0.95, 0.9, 0.85), road);
	nrm = mix(nrm, texture(road_n, uv * 0.13).rgb, road);

	// الصخور على المنحدرات والقمم
	float slope = 1.0 - wnorm.y;
	float rockw = clamp(smoothstep(0.18, 0.38, slope + (n2 - 0.5) * 0.12) + smoothstep(4.0, 8.0, wpos.y) * 0.6, 0.0, 1.0);
	vec3 rock;
	vec3 rnrm;
	if (hq) {
		// إسقاط ثلاثي المحاور ممزوج: بلا خطوط ممطوطة متعرجة على المنحدرات
		vec3 bw = pow(abs(wnorm), vec3(4.0));
		bw /= (bw.x + bw.y + bw.z);
		vec2 ux = wpos.zy * 0.09, uy = wpos.xz * 0.09, uz = wpos.xy * 0.09;
		rock = texture(rock_d, ux).rgb * bw.x + texture(rock_d, uy).rgb * bw.y + texture(rock_d, uz).rgb * bw.z;
		rnrm = texture(rock_n, ux).rgb * bw.x + texture(rock_n, uy).rgb * bw.y + texture(rock_n, uz).rgb * bw.z;
	} else {
		vec2 ruv = abs(wnorm.x) > abs(wnorm.z) ? vec2(wpos.z, wpos.y) : vec2(wpos.x, wpos.y);
		ruv = mix(wpos.xz, ruv, smoothstep(0.2, 0.5, slope));
		rock = texture(rock_d, ruv * 0.09).rgb;
		rnrm = texture(rock_n, ruv * 0.09).rgb;
	}
	rock *= rock_tint;
	col = mix(col, rock, rockw);
	nrm = mix(nrm, rnrm, rockw);

	vec4 f = texture(fog_tex, wpos.xz / map_size);
	// الأرض تحت حقول الموارد: تربة داكنة غنية
	vec3 burn = texture(burn_d, uv * 0.12).rgb;
	col = mix(col, burn * vec3(1.25, 1.05, 0.7), clamp(f.g * 1.8, 0.0, 0.8));

	// ضفاف رطبة داكنة قرب الماء
	col *= mix(0.55, 1.0, smoothstep(-1.6, -0.2, wpos.y));
	// تنوع لوني: مناطق كبيرة أفتح/أدفأ وأخرى أغمق/أبرد، والمرتفعات أفتح قليلاً من المنخفضات
	col *= 0.9 + 0.2 * n2;
	col *= mix(vec3(0.9, 0.9, 0.95), vec3(1.07, 1.03, 0.95), big);
	col *= 0.94 + 0.08 * smoothstep(-0.5, 3.0, wpos.y);
	// ظلال سحب كبيرة تنجرف ببطء فوق الخريطة
	if (cloud_shadow > 0.0) {
		vec2 cuv = uv * 0.0032 + TIME * vec2(0.0019, 0.0008);
		float cl = texture(noise_tex, cuv).r * 0.7 + texture(noise_tex, cuv * 2.3 + vec2(0.4)).r * 0.3;
		col *= 1.0 - cloud_shadow * smoothstep(0.5, 0.68, cl);
	}
	float vis = outside ? 0.78 : mix(0.05, 1.0, f.r);
	ALBEDO = col * vis;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
