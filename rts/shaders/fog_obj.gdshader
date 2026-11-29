shader_type spatial;
// للصخور والأشجار وبلورات الموارد: تُعتّم بضباب الحرب حسب موقعها.
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(192.0, 192.0);
uniform vec4 base_color : source_color = vec4(1.0);
uniform float emission_strength = 0.0;
uniform float roughness = 0.85;
uniform float metallic = 0.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float f = texture(fog_tex, wpos.xz / map_size).r;
	float vis = mix(0.06, 1.0, f);
	vec3 c = base_color.rgb * pow(COLOR.rgb, vec3(2.2));
	ALBEDO = c * vis;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	EMISSION = c * emission_strength * vis;
}
