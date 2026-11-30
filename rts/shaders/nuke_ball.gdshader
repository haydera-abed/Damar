shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never;
// كرة النار النووية: سطح يغلي بالضوضاء، يبرد من الأبيض إلى البرتقالي ثم دخان داكن
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float heat = 1.0;
uniform float alpha = 1.0;
uniform float disp = 0.3;
varying vec3 lp;

float tri(vec3 p) {
	return (texture(noise_tex, p.xy).r + texture(noise_tex, p.yz).r + texture(noise_tex, p.zx).r) / 3.0;
}

void vertex() {
	lp = VERTEX;
	float n = tri(VERTEX * 0.6 + vec3(0.0, -TIME * 0.08, TIME * 0.03));
	VERTEX += NORMAL * (n - 0.5) * disp * 2.0;
}

void fragment() {
	float n = tri(lp * 0.9 + vec3(TIME * 0.05, -TIME * 0.12, 0.0));
	float n2 = tri(lp * 2.3 + vec3(0.0, -TIME * 0.2, TIME * 0.1));
	float h = clamp(heat * 1.3 + (n - 0.5) * 0.9 + (n2 - 0.5) * 0.45 - 0.15, 0.0, 1.0);
	vec3 smoke = vec3(0.17, 0.14, 0.12) * (0.6 + n * 0.8);
	vec3 c = mix(smoke, vec3(0.55, 0.08, 0.0), smoothstep(0.05, 0.3, h));
	c = mix(c, vec3(1.0, 0.45, 0.05), smoothstep(0.3, 0.6, h));
	c = mix(c, vec3(1.0, 0.9, 0.62), smoothstep(0.6, 0.9, h));
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	ALBEDO = c * (1.0 + h * 2.5);
	ALPHA = alpha * clamp(1.0 - fres * 0.55, 0.0, 1.0);
}
