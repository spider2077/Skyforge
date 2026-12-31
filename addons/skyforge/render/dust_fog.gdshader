shader_type fog;
// Skyforge: the billows of a dust storm and the patches and wisps of a fog,
// drawn in the volumetric fog.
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
//
// A fog's share moves here too (fog_density): patches of thicker and thinner
// fog that drift with the wind and change shape as they go, and flat wisps
// low down, up to a little above the eye (Skyforge does not know the
// ground). Each is the difference of two reads of the shape noise, the
// second 1.37 times the size of the first across but as tall, and
// neither drifts up or down: on every level both read the same slice of the
// noise, so the difference is as often above zero as below, and the fog's
// mean density and light on every level are those of the even fog. A patch
// is shaded as a billow is: a thick one scatters less light for its density,
// and the fog under a thick patch, a step towards the light, lies in its
// shadow.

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
// The size of a billow, in metres. Skyforge wraps the drift at whole
// repeats of the billows at the size the material sets, or at this default,
// which it keeps as _BILLOW_SIZE (keep the two in step; _DUST_DRIFT_BILLOWS).
uniform float billow_size : hint_range(2.0, 100.0) = 14.0;
// How strongly the billows are shaded and lumped: 0 is an even fog.
uniform float contrast : hint_range(0.0, 2.0) = 1.0;
// The mean extinction of the fog's share, per metre.
uniform float fog_density : hint_range(0.0, 0.1, 0.0001) = 0.0;
// How strongly the fog is lumped into patches and wisps: 0 is an even fog.
uniform float fog_contrast : hint_range(0.0, 2.0) = 1.0;
// How far the wind has carried each read of the fog's patches and wisps, in
// metres, kept within the read's size: the noise repeats there, so the wrap
// does not show.
uniform vec3 fog_patch_drift = vec3(0.0);
uniform vec3 fog_patch_drift_b = vec3(0.0);
uniform vec3 fog_wisp_drift = vec3(0.0);
uniform vec3 fog_wisp_drift_b = vec3(0.0);
// The size of each read, one repeat of the noise, in metres (set from
// skyforge.gd, _FOG_PATCH_SIZE and the rest).
uniform vec3 fog_patch_size = vec3(96.0, 36.0, 96.0);
uniform vec3 fog_patch_size_b = vec3(131.5, 36.0, 131.5);
uniform vec3 fog_wisp_size = vec3(44.0, 6.0, 44.0);
uniform vec3 fog_wisp_size_b = vec3(60.3, 6.0, 60.3);

// How sharply the fog parts into patches: the difference of the two reads is
// scaled by this, then softly clipped.
const float FOG_PATCH_GAIN = 2.4;
// How far the patches swing about the mean: at 0.75 the thick ones hold 1.75
// times the mean density and the thin ones 0.25 times.
const float FOG_PATCH_DEPTH = 0.75;
// The share of a patch's extra density that scatters light: below 1, thick
// patches are darker inside and thin ones lighter.
const float FOG_PATCH_LIGHT = 0.7;
// How dark the fog lies in the shadow of a thick patch a step towards the
// light, and that step in metres.
const float FOG_SHADOW = 0.5;
const float FOG_SHADOW_STEP = 8.0;
// The wisps: how sharply they part, how far they swing, and how high above
// the eye they have faded out, in metres.
const float FOG_WISP_GAIN = 2.6;
const float FOG_WISP_DEPTH = 0.6;
const float FOG_WISP_TOP = 4.0;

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

// An S-curve through zero, flat at -1 and 1. It is odd, and the difference
// of two like reads is as often above zero as below, so it keeps the mean of
// zero.
float soft_clip(float x) {
	float s = clamp(x, -1.0, 1.0);
	return s * (1.5 - 0.5 * s * s);
}

// The fog's patches at a point, from -FOG_PATCH_DEPTH (thin) to
// FOG_PATCH_DEPTH (thick), with a mean of zero on every level.
float fog_lumps(vec3 at) {
	float a = textureLod(billow_shape, (at - fog_patch_drift) / fog_patch_size, 0.0).r;
	float b = textureLod(billow_shape, (at - fog_patch_drift_b) / fog_patch_size_b, 0.0).r;
	return FOG_PATCH_DEPTH * soft_clip((a - b) * FOG_PATCH_GAIN * fog_contrast);
}

// The wisps the same way: smaller, flatter and quicker, and never sharper
// than at fog_contrast 1.
float fog_wisps(vec3 at) {
	float a = textureLod(billow_shape, (at - fog_wisp_drift) / fog_wisp_size, 0.0).r;
	float b = textureLod(billow_shape, (at - fog_wisp_drift_b) / fog_wisp_size_b, 0.0).r;
	return FOG_WISP_DEPTH * soft_clip((a - b) * FOG_WISP_GAIN * min(fog_contrast, 1.0));
}

void fog() {
	// The extinction here and the light it scatters, per metre: the dust's
	// share, then the fog's.
	float amount = 0.0;
	vec3 scatter = vec3(0.0);
	if (density > 0.0) {
		vec2 here = billows(WORLD_POSITION);
		vec2 ahead = billows(WORLD_POSITION + light_direction * billow_size * 0.4);
		// Lit where the dust here is thicker than the dust a step towards the
		// light: the face of a billow. Where the dust ahead is thicker, this
		// point lies in its shadow.
		float lit = clamp(0.5 + (here.y - ahead.y) * 6.0, 0.0, 1.0);
		// Less light gets deep into a big billow: its core is darker.
		float core = clamp((here.x - 0.5) * 6.0, -1.0, 1.0);
		// Near the ground the light has come down through the most dust: the
		// low air is the darkest, the storm lighter higher up.
		float rise = smoothstep(-2.0, 40.0, WORLD_POSITION.y - eye_height) - 0.5;
		float shade = max(1.0 + contrast * ((lit - 0.5) * 1.4 - core * 0.4 + rise * 0.2), 0.05);
		// The big billows hold more dust than the air between them.
		float thick = clamp(1.0 + (here.x - 0.5) * 2.0 * contrast, 0.3, 2.0);
		amount += density * thick;
		scatter += albedo.rgb * (shade * density * thick);
	}
	if (fog_density > 0.0) {
		// Thick and thin patches; a thick one a step towards the light shades
		// the fog below it.
		float lump = fog_lumps(WORLD_POSITION);
		float shadow = fog_lumps(WORLD_POSITION + light_direction * FOG_SHADOW_STEP);
		// Wisps low down: in full from a metre below the eye, faded out by
		// FOG_WISP_TOP above it.
		float above = WORLD_POSITION.y - eye_height;
		float wisps = 1.0;
		if (above < FOG_WISP_TOP) {
			wisps += (1.0 - smoothstep(-1.0, FOG_WISP_TOP, above)) * fog_wisps(WORLD_POSITION);
		}
		amount += fog_density * (1.0 + lump) * wisps;
		scatter += albedo.rgb * (fog_density * (1.0 + FOG_PATCH_LIGHT * lump - FOG_SHADOW * shadow) * wisps);
	}

	// Godot keeps the density of fog volumes in steps of 1/1024 and the light
	// they scatter in steps of 1/2047 (blue 1/1023), rounded down. A storm's
	// dust is some 14 steps deep and its blue light about one step, a fog as
	// deep, and the mist in rain or snow one to six steps, so plain rounding
	// would lose a little of the dust and much of its blue, and much of a
	// mist. A random offset for each froxel and frame rounds up or down in the
	// right share; the fog's history and its march along each ray average the
	// grain away.
	vec3 seed = WORLD_POSITION * 7.13 + fract(TIME * 7.3) * 61.0;
	float steps = floor(amount * 1024.0 + hash13(seed));
	// A little over the step, so that a single step stays above Godot's
	// cut-off of 0.001.
	float stored = (steps + 0.05) / 1024.0;
	DENSITY = stored;
	vec3 grain = hash13(seed + vec3(19.19, 7.7, 3.3)) / vec3(2047.0, 2047.0, 1023.0);
	ALBEDO = (scatter / max(amount, 0.000001) * (steps / 1024.0) + grain) / stored;
}
