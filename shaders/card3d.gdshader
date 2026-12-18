// Fake-3D card: rotates the card's 2D drawing in 3D space with perspective,
// adds directional lighting and a glossy sheen that slides as the card tilts.
// Used by CardView (one ShaderMaterial per card).
shader_type canvas_item;

uniform vec2 card_size = vec2(140.0, 210.0);
uniform float rot_y = 0.0;   // radians, turn around the vertical axis (flip)
uniform float rot_x = 0.0;   // radians, lean back / forward
uniform float perspective = 1100.0;
uniform float gloss = 0.13;
uniform float lift = 0.0;    // 0..1, brightens a lifted card slightly

varying vec2 local_uv;

void vertex() {
	local_uv = VERTEX / card_size;
	vec2 c = card_size * 0.5;
	vec3 p = vec3(VERTEX - c, 0.0);
	float cy = cos(rot_y);
	float sy = sin(rot_y);
	p = vec3(p.x * cy, p.y, p.x * sy);
	float cx = cos(rot_x);
	float sx = sin(rot_x);
	p = vec3(p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx);
	float k = perspective / (perspective + p.z);
	VERTEX = c + p.xy * k;
}

void fragment() {
	vec4 col = COLOR;
	// Light from the top-left: turning away from it darkens the card.
	float facing = abs(cos(rot_y)) * cos(rot_x);
	float light = mix(0.62, 1.0, facing) + lift * 0.06;
	// Sheen: a soft diagonal band that moves with the tilt, like a laminated card.
	float band = local_uv.x * 0.9 + local_uv.y * 0.55 - 0.35 + rot_y * 0.55 - rot_x * 0.35;
	float sheen = smoothstep(0.34, 0.42, band) * (1.0 - smoothstep(0.44, 0.56, band));
	sheen += 0.35 * smoothstep(0.0, 0.25, local_uv.y) * (1.0 - smoothstep(0.25, 0.5, local_uv.y)) * (1.0 - local_uv.x);
	// Fine paper grain so flat colors look printed, not digital.
	float grain = fract(sin(dot(floor(local_uv * card_size * 0.5), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
	col.rgb = col.rgb * light + vec3(sheen * gloss) + vec3(grain * 0.025);
	COLOR = vec4(col.rgb, col.a);
}
