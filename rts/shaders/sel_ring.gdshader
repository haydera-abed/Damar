shader_type spatial;
// دائرة/مربع تحديد متوهج بنعومة وينبض: حلقة رئيسية ناعمة الحواف + هالة خارجية خافتة + نبضة تتمدد للخارج
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 col : source_color = vec4(0.3, 1.0, 0.45, 1.0);
uniform int shape = 0;            // 0 دائرة، 1 مربع بزوايا مستديرة
uniform vec2 half_size = vec2(1.0, 1.0);   // نصف الأبعاد بالمتر (الدائرة: x = نصف القطر)
uniform float width = 0.12;
uniform float intensity = 1.6;
uniform bool pulse_on = true;    // false: حلقة الفريق الثابتة تحت الوحدات
varying vec2 lp;

void vertex() {
	lp = VERTEX.xz;
}

float sd(vec2 p) {
	if (shape == 0) {
		return length(p) - half_size.x;
	}
	float r = 0.35;
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	float d = sd(lp);
	float pulse = pulse_on ? 0.5 + 0.5 * sin(TIME * 3.0) : 0.6;
	float core = 1.0 - smoothstep(width * 0.25, width, abs(d));
	float halo = exp(-abs(d) / (width * 1.8)) * 0.22;
	// موجة تخرج من الحلقة وتتلاشى
	float ph = fract(TIME * 0.8);
	float wave = pulse_on ? (1.0 - smoothstep(0.0, width * 1.2, abs(d - ph * 0.6))) * (1.0 - ph) * 0.22 * step(0.0, d) : 0.0;
	float a = (core * (0.75 + 0.25 * pulse) + halo * (0.6 + 0.4 * pulse) + wave) * col.a;
	ALBEDO = col.rgb * mix(1.0, intensity, core);
	ALPHA = clamp(a, 0.0, 1.0);
}
