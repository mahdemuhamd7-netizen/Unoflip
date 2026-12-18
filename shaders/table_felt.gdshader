// Card table seen at an angle: felt with fibre grain under a soft spotlight,
// a darker edge, and a polished wooden rim. side_blend (0 light .. 1 dark)
// turns the green felt into a deep violet for the dark side.
shader_type canvas_item;

uniform float side_blend = 0.0;
uniform vec2 rect_size = vec2(1920.0, 1080.0);
uniform vec2 center = vec2(0.5, 0.6);
uniform vec2 radii = vec2(0.5, 0.56);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 px = UV * rect_size;
	vec2 c = center * rect_size;
	vec2 d = (px - c) / (radii * rect_size);
	float r = length(d);

	vec3 felt_light = vec3(0.05, 0.30, 0.21);
	vec3 felt_dark = vec3(0.17, 0.05, 0.29);
	vec3 felt = mix(felt_light, felt_dark, side_blend);
	float fibre = noise(px * 0.9) * 0.05 + noise(px * 0.22) * 0.05 + noise(px * 0.035) * 0.06;
	float spot = 1.15 - smoothstep(0.0, 1.05, length(d * vec2(1.0, 1.3) + vec2(0.0, 0.15))) * 0.6;
	vec3 col = felt * (spot + fibre);
	col *= 1.0 - smoothstep(0.82, 1.0, r) * 0.4; // felt darkens toward the rim

	// Wooden (light side) / lacquered (dark side) rim.
	float rim_in = smoothstep(0.995, 1.005, r);
	vec3 wood = mix(vec3(0.36, 0.19, 0.08), vec3(0.10, 0.08, 0.15), side_blend);
	float grain = noise(vec2(atan(d.y, d.x) * 60.0, r * 400.0)) * 0.25;
	vec3 rim = wood * (0.75 + grain + 0.5 * (1.0 - smoothstep(-1.0, 0.2, d.y)));
	rim += vec3(1.0) * 0.18 * (1.0 - smoothstep(0.0, 0.025, abs(r - 1.02))) * (0.6 - 0.4 * d.y);
	col = mix(col, rim, rim_in);

	float alpha = 1.0 - smoothstep(1.075, 1.095, r);
	// Soft shadow the table casts outside its rim.
	float outer_shadow = (1.0 - smoothstep(1.09, 1.2, r)) * (1.0 - alpha);
	COLOR = vec4(mix(vec3(0.0), col, alpha), max(alpha, outer_shadow * 0.45));
}
