shader_type spatial;
// One flat-shaded water hex of the table. The hexes are a MultiMesh, so MODEL_MATRIX tells each one apart: its
// position hashes to a slight colour variation. Every top vertex moves with a travelling wave (three sines in
// different directions plus a smooth per-vertex offset) whose phase is the vertex's WORLD position, so vertices
// that two hexes share move together and the facets tilt individually; the chamfer follows through the vertex
// alpha. The fragment shader takes the face normal from screen derivatives, so each triangle shades as one facet. INSTANCE_CUSTOM carries the coast: x is a bitmask of the hex edges
// that touch land (foam on those edges), y the shoal level (lighter, shallower water beside the island).
// `clock` is advanced by the board while animations run, so Animation Off (reduced motion) freezes the sea: the
// facets shimmer in steps (a facet changes shade a few times a minute, never a smooth fade), the swell rolls across
// the board as a slow travelling wave and a few facets next to land flash foam. No screen-space reads.
// Surf: on a coast hex a band of foam rolls from the middle of the hex to each land edge and breaks there, then the
// backwash fades the last row; one wave per `surf_period` seconds (about half the length of the wave loop in
// `atmosphere.gd`), staggered along the coast by a slow sine of the world position. The band steps row by row
// (`row_width` is the height of one grid row of the top mesh), so it follows the grid triangles, and the water
// lifts by `surf_lift` at the shore as the wave arrives. Everything comes from `clock`.
// The vertex colour holds a grey AO in red, the foam weight as (red - blue) * 2 and the bob weight in alpha.
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 deep_color : source_color = vec4(0.165, 0.4, 0.447, 1.0);
uniform vec4 crest_color : source_color = vec4(0.208, 0.478, 0.525, 1.0);
uniform vec4 shoal_color : source_color = vec4(0.28, 0.6, 0.6, 1.0);
uniform vec4 foam_color : source_color = vec4(0.88, 0.95, 0.92, 1.0);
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
uniform float surf_period = 5.03;
uniform float surf_lift = 0.012;
uniform float row_width = 0.2075;
uniform float hex_apothem = 0.83;

varying float variation;
varying float occlusion;
varying float foam_weight;
varying float shoal;
varying float land_edges;
varying vec2 hex_position;
varying flat float facet;
varying float surf_phase;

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

// Distance from `point` (hex-local) to the nearest land edge of the hex; large when the hex has none.
float shore_distance(vec2 point, float mask) {
	float nearest = 9.0;
	for (int edge = 0; edge < 6; edge++) {
		float angle = 1.0471976 * float(edge);
		float toward_land = mod(floor(mask / exp2(float(edge)) + 0.01), 2.0);
		float distance_to_edge = hex_apothem - dot(point, vec2(cos(angle), sin(angle)));
		nearest = min(nearest, mix(9.0, distance_to_edge, toward_land));
	}
	return nearest;
}

// Where in its cycle (0 to 1) the wave is here: the offset is a slow sine of the world position, so the crests
// along the coast are staggered and still continuous across hexes.
float surf_time(vec2 world) {
	return fract(clock / surf_period + 0.3 * sin(world.x * 0.5 + world.y * 0.35) + 1.0);
}

void vertex() {
	vec2 cell = MODEL_MATRIX[3].xz;
	variation = hash(floor(cell * 10.0));
	shoal = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	land_edges = INSTANCE_CUSTOM.x;
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX.y += wave(world) * wave_height * COLOR.a;
	VERTEX.y += shoal * shoal_lift * COLOR.a;
	surf_phase = surf_time(world);
	if (land_edges > 0.5) {
		float arrival = smoothstep(0.35, 0.65, surf_phase) * (1.0 - smoothstep(0.65, 0.9, surf_phase));
		float near_shore = 1.0 - smoothstep(0.0, 0.6, shore_distance(VERTEX.xz, land_edges));
		VERTEX.y += surf_lift * arrival * near_shore * COLOR.a;
	}
	occlusion = COLOR.r;
	foam_weight = (COLOR.r - COLOR.b) * 2.0;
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
		float row = floor(shore_distance(hex_position, land_edges) / row_width);
		// The front covers rows 4 to 0 in the first 65 percent of the cycle, then the backwash fades row 0.
		float front = floor(4.0 * (1.0 - min(surf_phase / 0.65, 1.0)) + 0.5);
		float backwash = 1.0 - smoothstep(0.65, 1.0, surf_phase);
		float band = step(abs(row - front - 0.5), 1.1) + 0.5 * step(abs(row - front - 2.0), 0.1);
		float broken = step(surf_phase, 0.65);
		float wash = (1.0 - broken) * step(row, 0.1) * backwash;
		foam = (band * broken + wash) * (0.6 + 0.4 * facet) * step(row, 4.1);
		// The static rim stays as a faint line on the foam ring.
		if (foam_weight > 0.05) {
			float sector = mod(floor(atan(hex_position.y, hex_position.x) / 1.0471976 + 0.5 + 6.0), 6.0);
			float toward_land = mod(floor(land_edges / exp2(sector) + 0.01), 2.0);
			foam = max(foam, toward_land * smoothstep(0.35, 0.75, foam_weight) * (0.1 + 0.15 * facet));
		}
	}
	// A few facets beside the coast catch the light in turn.
	float spark = shoal * step(0.9, facet) * step(0.0, sin(clock * 1.1 + facet * 90.0));
	ALBEDO = mix(color, foam_color.rgb, max(foam, spark * spark_range));
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
