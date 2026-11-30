shader_type spatial;
render_mode cull_disabled;
// علم من قماش يرفرف: موجة تكبر كلما ابتعدنا عن السارية، مع تظليل للطيّات
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform float phase = 0.0;
uniform float amp = 0.14;
uniform float speed = 5.0;
uniform float freq = 4.0;
varying float fold;

void vertex() {
	float k = UV.x;
	float a = TIME * speed + VERTEX.x * freq + phase;
	float w = sin(a) + 0.35 * sin(a * 2.3 + 1.7);
	VERTEX.z += w * amp * k;
	VERTEX.y -= k * k * amp * 0.5;
	float dz = (cos(a) + 0.8 * cos(a * 2.3 + 1.7)) * amp * k * freq;
	NORMAL = normalize(vec3(-dz, 0.0, 1.0));
	fold = cos(a);
}

void fragment() {
	vec3 c = texture(tex, UV).rgb;
	ALBEDO = c * (0.82 + 0.18 * fold);
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
	BACKLIGHT = c * 0.25;
}
