shader_type spatial;
// Matte clay for every piece of the clay kit. The vertex colour is the sRGB albedo with the ambient
// occlusion baked in (ClayBuilder), `tint` recolours white seat pieces, a faint fingerprint ridge pattern
// breaks up the flat colour, and a rim term keeps pieces readable against terrain: a light edge on dark
// pieces (Crimson, Cobalt, Plum), a dark edge on light ones (Rose), the outline rule of visual-style.md
// without a hull. Plain Lambert lighting, so it runs the same in Compatibility and Forward+.
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 rim_color : source_color = vec4(0.96, 0.94, 0.89, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.0;
uniform float rim_power : hint_range(0.5, 8.0) = 2.2;
uniform float fingerprint_strength : hint_range(0.0, 0.3) = 0.035;
uniform float fingerprint_scale = 46.0;
// Forward+ takes vertex colours as linear, Compatibility converts them itself; ClayMaterials sets this.
uniform bool convert_vertex_color = false;
// 1 turns the albedo to a dimmed grey (a card that cannot be paid); ClayMaterials.stock_greyed sets it.
uniform float grey : hint_range(0.0, 1.0) = 0.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.92;

varying vec3 local_position;

vec3 srgb_to_linear(vec3 color) {
	return mix(pow((color + vec3(0.055)) / 1.055, vec3(2.4)), color / 12.92, lessThan(color, vec3(0.04045)));
}

float hash3(vec3 cell) {
	cell = fract(cell * 0.3183099 + vec3(0.71, 0.113, 0.419));
	cell *= 17.0;
	return fract(cell.x * cell.y * cell.z * (cell.x + cell.y + cell.z));
}

float value_noise(vec3 point) {
	vec3 cell = floor(point);
	vec3 blend = fract(point);
	blend = blend * blend * (3.0 - 2.0 * blend);
	float x00 = mix(hash3(cell), hash3(cell + vec3(1.0, 0.0, 0.0)), blend.x);
	float x10 = mix(hash3(cell + vec3(0.0, 1.0, 0.0)), hash3(cell + vec3(1.0, 1.0, 0.0)), blend.x);
	float x01 = mix(hash3(cell + vec3(0.0, 0.0, 1.0)), hash3(cell + vec3(1.0, 0.0, 1.0)), blend.x);
	float x11 = mix(hash3(cell + vec3(0.0, 1.0, 1.0)), hash3(cell + vec3(1.0, 1.0, 1.0)), blend.x);
	return mix(mix(x00, x10, blend.y), mix(x01, x11, blend.y), blend.z);
}

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	vec3 vertex_albedo = convert_vertex_color ? srgb_to_linear(COLOR.rgb) : COLOR.rgb;
	vec3 albedo = vertex_albedo * tint.rgb;
	// Curved ridges like a thumb pressed into clay: sin of a warped noise field.
	float warp = value_noise(local_position * fingerprint_scale * 0.35) * 4.0;
	float phase = value_noise(local_position * fingerprint_scale * 0.18) * 22.0 + warp;
	// Ridges closer than about two pixels alias into a shimmer when the camera moves, so they fade out by screen size.
	float ridge_fade = 1.0 - smoothstep(1.0, 2.5, fwidth(phase));
	float ridge = sin(phase) * 0.5 * ridge_fade;
	albedo *= 1.0 + ridge * fingerprint_strength;
	float edge = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	float rim = edge * rim_strength;
	albedo = mix(albedo, rim_color.rgb, rim);
	albedo = mix(albedo, vec3(dot(albedo, vec3(0.3, 0.59, 0.11))) * 0.6, grey);
	ALBEDO = albedo;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.12;
	// A little emission so a light rim stays visible in shade; a dark rim must not glow.
	EMISSION = rim_color.rgb * rim * 0.25 * step(0.4, dot(rim_color.rgb, vec3(0.33)));
}
