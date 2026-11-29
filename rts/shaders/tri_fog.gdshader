shader_type spatial;
// مادة بخامة حقيقية (إسقاط ثلاثي المحاور) ملوّنة بلون كل نسخة + ضباب الحرب — لصناديق الإمداد.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(192.0, 192.0);
uniform float tiling = 0.9;
varying vec3 lpos;
varying vec3 lnorm;
varying vec3 wpos;

void vertex() {
	lpos = VERTEX;
	lnorm = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 bw = pow(abs(lnorm), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 p = lpos * tiling + 0.5;
	vec3 c = texture(albedo_tex, p.zy).rgb * bw.x + texture(albedo_tex, p.xz).rgb * bw.y + texture(albedo_tex, p.xy).rgb * bw.z;
	vec3 nm = texture(normal_tex, p.zy).rgb * bw.x + texture(normal_tex, p.xz).rgb * bw.y + texture(normal_tex, p.xy).rgb * bw.z;
	float f = texture(fog_tex, wpos.xz / map_size).r;
	ALBEDO = c * COLOR.rgb * 1.6 * mix(0.05, 1.0, f);
	NORMAL_MAP = nm;
	ROUGHNESS = 0.75;
	METALLIC = 0.2;
}
