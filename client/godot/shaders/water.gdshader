shader_type spatial;
// One flat-shaded water hex of the table. The hexes are a MultiMesh, so MODEL_MATRIX tells each one apart: its
// position hashes to a slight colour variation. Every top vertex moves with a travelling wave (three sines in
// different directions plus a smooth per-vertex offset) whose phase is the vertex's WORLD position, so vertices
// that two hexes share move together and the facets tilt individually; the chamfer follows through the vertex
// alpha. The fragment shader takes the face normal from screen derivatives, so each triangle shades as one facet. INSTANCE_CUSTOM carries the coast: x is a bitmask of the hex edges
// that touch land (a foam line runs along those edges), y the shoal level (lighter, shallower water beside the island).
// `clock` is advanced by the board while animations run, so Animation Off (reduced motion) freezes the sea: the
// facets shimmer in steps (a facet changes shade a few times a minute, never a smooth fade), the swell rolls across
// the board as a slow travelling wave and a few facets next to land flash foam. The shore foam is one thin hard-edged line per land edge, worked out from the
// distance to that edge's line, so it runs on across neighbouring hexes. Only derivatives, no screen-space reads.
// The vertex colour holds a grey AO in red and the bob weight in alpha.
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 deep_color : source_color = vec4(0.165, 0.4, 0.447, 1.0);
uniform vec4 crest_color : source_color = vec4(0.208, 0.478, 0.525, 1.0);
uniform vec4 shoal_color : source_color = vec4(0.28, 0.6, 0.6, 1.0);
uniform vec4 foam_color : source_color = vec4(0.957, 0.98, 0.973, 1.0);
uniform float clock = 0.0;
// Peak height of the wave (sum of the three sines) and how fast it travels.
uniform float wave_height = 0.016;
uniform float wave_speed = 0.9;
// Steps per unit of shimmer and its strength.
uniform float shimmer_steps = 2.0;
uniform float shimmer_range = 0.07;
uniform float spark_range = 0.35;
// How much a facet's own hash lightens or darkens it (one shade per triangle, continuous across hexes).
uniform float facet_range = 0.06;
// How much the facets' tilt away from level is exaggerated in the lighting.
uniform float tilt_gain = 3.0;
uniform float shoal_lift = 0.008;
// Shore line, measured from the edge of the flat top (apothem less bevel): it breathes between `line_near` (at the land) and `line_far` out, one breath per `line_period` seconds.
uniform float apothem = 0.83;
uniform float line_near = 0.02;
uniform float line_far = 0.08;
uniform float line_width = 0.025;
uniform float line_period = 5.0;

varying float variation;
varying float occlusion;
varying float shoal;
varying float land_edges;
varying vec2 hex_position;
varying vec2 world_position;
varying flat float facet;

float hash(vec2 point) {
	return fract(sin(dot(point, vec2(127.1, 311.7))) * 43758.5453);
}

// Three travelling sines (weights sum to 1) and a smooth per-vertex phase offset, all from the world position.
float wave(vec2 world) {
	float offset = 1.2 * sin(world.x * 17.3 + world.y * 11.1);
	float first = sin(dot(world, vec2(0.9, 0.4)) * 5.0 + clock * wave_speed + offset);
	float second = sin(dot(world, vec2(-0.3, 0.95)) * 6.5 - clock * wave_speed * 1.3 + offset * 0.7);
	float third = sin(dot(world, vec2(0.6, -0.8)) * 8.5 + clock * wave_speed * 0.8 + offset * 1.3);
	return first * 0.45 + second * 0.35 + third * 0.2;
}

void vertex() {
	vec2 cell = MODEL_MATRIX[3].xz;
	variation = hash(floor(cell * 10.0));
	shoal = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	land_edges = INSTANCE_CUSTOM.x;
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX.y += wave(world) * wave_height * COLOR.a;
	VERTEX.y += shoal * shoal_lift * COLOR.a;
	occlusion = COLOR.r;
	world_position = world;
	hex_position = VERTEX.xz;
	facet = hash(floor((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz * 37.0));
}

void fragment() {
	vec3 flat_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	// The wave is only a few hundredths of a hex high, so its tilt is exaggerated until the light catches each facet.
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(up + (flat_normal - up) * tilt_gain);
	vec3 color = mix(deep_color.rgb, crest_color.rgb, variation * 0.7);
	color = mix(color, shoal_color.rgb, shoal * 0.75);
	color *= 1.0 + (facet - 0.5) * facet_range;
	float shimmer = floor(sin(clock * 0.6 + facet * 6.2831) * shimmer_steps + 0.5) / shimmer_steps;
	color *= 1.0 + shimmer * shimmer_range;
	color *= mix(1.0, occlusion, 0.8);
	float foam = 0.0;
	if (land_edges > 0.5) {
		float edge_distance = 1e3;
		for (int side = 0; side < 6; side++) {
			if (mod(floor(land_edges / exp2(float(side)) + 0.01), 2.0) < 0.5) {
				continue;
			}
			float angle = 1.0471976 * float(side);
			edge_distance = min(edge_distance, apothem - dot(hex_position, vec2(cos(angle), sin(angle))));
		}
		// The phase drifts with the world position so the coast does not pulse in lockstep.
		float breath = 0.5 + 0.5 * sin(clock * 6.2831853 / line_period + dot(world_position, vec2(0.7, 0.45)));
		float offset = mix(line_near, line_far, breath);
		float fade = 1.0 - 0.7 * breath;
		float smoothing = max(fwidth(edge_distance), 1e-4);
		float main_line = clamp((line_width * 0.5 - abs(edge_distance - offset)) / smoothing + 0.5, 0.0, 1.0);
		float outer_line = clamp((line_width * 0.5 - abs(edge_distance - offset - 0.07)) / smoothing + 0.5, 0.0, 1.0);
		foam = max(main_line * fade, outer_line * fade * 0.35);
	}
	// A few facets beside the coast catch the light in turn.
	float spark = shoal * step(0.9, facet) * step(0.0, sin(clock * 1.1 + facet * 90.0));
	ALBEDO = mix(color, foam_color.rgb, max(foam, spark * spark_range));
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
