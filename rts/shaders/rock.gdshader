shader_type spatial;
// صخور الزينة: خامة صخرية بإسقاط ثلاثي المحاور + ضباب الحرب.
uniform sampler2D rock_d : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(192.0, 192.0);
uniform float tiling = 0.35;
varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 bw = pow(abs(wnorm), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 c = texture(rock_d, wpos.zy * tiling).rgb * bw.x + texture(rock_d, wpos.xz * tiling).rgb * bw.y + texture(rock_d, wpos.xy * tiling).rgb * bw.z;
	vec3 nm = texture(rock_n, wpos.zy * tiling).rgb * bw.x + texture(rock_n, wpos.xz * tiling).rgb * bw.y + texture(rock_n, wpos.xy * tiling).rgb * bw.z;
	float f = texture(fog_tex, wpos.xz / map_size).r;
	ALBEDO = c * COLOR.rgb * 0.62 * mix(0.05, 1.0, f);
	NORMAL_MAP = nm;
	ROUGHNESS = 0.9;
}
