shader_type spatial;
// Soft accent rim drawn over an object that the player can use. Additive, never writes depth,
// so it works as a material_overlay on any mesh.
render_mode unshaded, blend_add, cull_back, depth_draw_never;

uniform vec4 rim_color : source_color = vec4(0.30, 0.55, 1.0, 1.0);
uniform float strength : hint_range(0.0, 2.0) = 1.0;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.0);
	ALBEDO = rim_color.rgb * (rim * 1.8 + 0.12) * strength;
	ALPHA = clamp(rim * 1.2 + 0.08, 0.0, 1.0) * strength;
}
