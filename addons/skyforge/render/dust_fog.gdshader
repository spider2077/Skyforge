shader_type fog;
// Skyforge: the billows of a dust storm, drawn in the volumetric fog.
//
// A dust storm rolls in billows: lumps of dust lit on their tops and on the
// side of the sun, dark beneath and in their cores. Godot lights each bit of
// volumetric fog alone and casts no shadow of the fog on itself, so an even
// wall of dust, or lumps of density alone, look the same flat orange
// everywhere: deep in thick dust the eye sees the light the dust gets, not
// how thick it is. So the shading is baked in here. Each point reads the
// dust a short step towards the light; where that dust is thicker than its
// own, the point lies in its shadow, and where it is thinner, the point is
// on a lit face.
//
// Skyforge (skyforge.gd, _update_billows) moves the dust's share of the
// environment's volumetric fog into this volume, which covers the whole
// world, with the same mean density and colour: the sight distance and the
// mean light of a storm stay as they were. The noise is the clouds' own.

// Big rounded lumps (Perlin), and cells for the smaller billows on them.
uniform sampler3D billow_shape : repeat_enable, filter_linear;
uniform sampler3D billow_detail : repeat_enable, filter_linear;
// The mean extinction of the dust, per metre.
uniform float density : hint_range(0.0, 0.1, 0.0001) = 0.0;
// The colour of the dust: the volumetric fog's albedo.
uniform vec4 albedo : source_color = vec4(1.0);
// How far the wind has carried the dust, in metres.
uniform vec3 drift = vec3(0.0);
// Towards the light, mostly up: the bright sky above, tilted to the sun.
uniform vec3 light_direction = vec3(0.0, 1.0, 0.0);
// The height of the eye in metres. Skyforge does not know the ground; the
// eye is mostly near it.
uniform float eye_height = 0.0;
// The size of a billow, in metres.
uniform float billow_size : hint_range(2.0, 100.0) = 14.0;
// How strongly the billows are shaded and lumped: 0 is an even fog.
uniform float contrast : hint_range(0.0, 2.0) = 1.0;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// x: the big lumps; y: the big lumps with the smaller ones on them. The small
// ones run a little ahead in the wind, so the billows roll and change shape
// instead of sliding by as one block, and all of them rise slowly.
vec2 billows(vec3 at) {
	float big = textureLod(billow_shape, (at - drift) / (billow_size * 6.0), 0.0).r;
	float lumps = 1.0 - textureLod(billow_detail, (at - drift * 1.35) / (billow_size * 2.5), 0.0).r;
	return vec2(big, big * 0.6 + lumps * 0.4);
}

void fog() {
	vec2 here = billows(WORLD_POSITION);
	vec2 ahead = billows(WORLD_POSITION + light_direction * billow_size * 0.4);
	// Lit where the dust here is thicker than the dust a step towards the
	// light: the face of a billow. Where the dust ahead is thicker, this point
	// lies in its shadow.
	float lit = clamp(0.5 + (here.y - ahead.y) * 6.0, 0.0, 1.0);
	// Less light gets deep into a big billow: its core is darker.
	float core = clamp((here.x - 0.5) * 6.0, -1.0, 1.0);
	// Near the ground the light has come down through the most dust: the low
	// air is the darkest, the storm lighter higher up.
	float rise = smoothstep(-2.0, 40.0, WORLD_POSITION.y - eye_height) - 0.5;
	float shade = max(1.0 + contrast * ((lit - 0.5) * 1.4 - core * 0.4 + rise * 0.2), 0.05);
	// The big billows hold more dust than the air between them.
	float thick = clamp(1.0 + (here.x - 0.5) * 2.0 * contrast, 0.3, 2.0);

	// Godot keeps the density of fog volumes in steps of 1/1024 and the light
	// they scatter in steps of 1/2047 (blue 1/1023), rounded down. A storm's
	// dust is some 14 steps deep and its blue light about one step, so plain
	// rounding would lose a little of the dust and much of its blue. A random
	// offset for each froxel and frame rounds up or down in the right share;
	// the fog's history and its march along each ray average the grain away.
	vec3 seed = WORLD_POSITION * 7.13 + fract(TIME * 7.3) * 61.0;
	float steps = floor(density * thick * 1024.0 + hash13(seed));
	// A little over the step, so that a single step stays above Godot's
	// cut-off of 0.001.
	float stored = (steps + 0.05) / 1024.0;
	DENSITY = stored;
	vec3 grain = hash13(seed + vec3(19.19, 7.7, 3.3)) / vec3(2047.0, 2047.0, 1023.0);
	ALBEDO = (albedo.rgb * shade * (steps / 1024.0) + grain) / stored;
}
