shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// قبة التكاثف حول الانفجار النووي: حافة بيضاء شفافة تتمدد بسرعة
uniform float alpha = 0.5;

void fragment() {
	float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	ALBEDO = vec3(0.95, 0.95, 0.92);
	ALPHA = f * alpha;
}
