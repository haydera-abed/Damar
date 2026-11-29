shader_type spatial;
// تمويه الجيش: يحوّل لون خامة النموذج نحو لون الجيش مع إبقاء تفاصيلها (الإضاءة والظلال المرسومة)
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 base_col : source_color = vec4(1.0);
uniform vec3 camo = vec3(1.0);
uniform float strength = 0.5;
uniform float sat = 1.0;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform bool has_rough = false;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * base_col.rgb;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = max(mix(vec3(l), c, sat), vec3(0.0));
	ALBEDO = mix(c, clamp(l * camo * 1.7, 0.0, 1.0), strength);
	ROUGHNESS = has_rough ? clamp(texture(rough_tex, UV).g * 0.95, 0.45, 1.0) : 0.88;
	METALLIC = 0.12;
	SPECULAR = 0.3;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
