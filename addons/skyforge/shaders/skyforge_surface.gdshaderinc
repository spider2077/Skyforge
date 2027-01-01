// Skyforge surface weather: wet ground, puddles with rain ripples, and snow.
// Include it in a spatial shader and call skyforge_weather() at the end of
// fragment(), after your own ALBEDO, ROUGHNESS and NORMAL_MAP are set:
//
//   #include "res://addons/skyforge/shaders/skyforge_surface.gdshaderinc"
//   void fragment() {
//       ALBEDO = ...; ROUGHNESS = ...; NORMAL_MAP = ...;
//       skyforge_weather(ALBEDO, ROUGHNESS, NORMAL_MAP, SPECULAR,
//               (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz,
//               (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, TIME, 0.6);
//   }
//
// porosity: 0 for metal or glass (only a film of water), 1 for dirt or wood
// (darkens a lot when wet). Skyforge sets the globals every frame.

global uniform vec4 skyforge_wind;
global uniform float skyforge_wetness;
global uniform float skyforge_snow;
// Rain falling now, 0 to 1: the ground stays wet after it stops.
global uniform float skyforge_rain;

// A hash without sin(): sin of large world coordinates loses precision on
// the GPU and shows as square blocks far from the origin (Hoskins' hash12).
float _sf_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float _sf_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(_sf_hash(i), _sf_hash(i + vec2(1, 0)), f.x), mix(_sf_hash(i + vec2(0, 1)), _sf_hash(i + vec2(1, 1)), f.x), f.y);
}

// Expanding rings where drops land: a tangent-space normal offset. A drop
// lands in each cell once a cycle (about 1.1 s), or not, by a chance that
// grows with the rain: a few in drizzle, all in a downpour, none once the
// rain stops.
vec2 _sf_ripples(vec2 p, float time, float rain) {
	vec2 offset = vec2(0.0);
	float chance = clamp(rain * 1.5, 0.0, 1.0);
	if (chance <= 0.0) {
		return offset;
	}
	for (int layer = 0; layer < 2; layer++) {
		vec2 q = p * (3.0 + float(layer) * 1.7) + float(layer) * 7.3;
		vec2 cell = floor(q);
		vec2 f = fract(q);
		float h = _sf_hash(cell + float(layer) * 13.0);
		vec2 centre = vec2(_sf_hash(cell + 3.1), _sf_hash(cell + 5.7)) * 0.6 + 0.2;
		float cycle = time * 0.9 + h;
		float t = fract(cycle);
		// Whether this cycle's drop lands here, drawn afresh each cycle.
		float lands = step(_sf_hash(cell + vec2(floor(cycle) * 0.37, float(layer) * 29.0)), chance);
		vec2 d = f - centre;
		float r = length(d);
		float ring = sin((r - t * 0.45) * 60.0) * smoothstep(0.0, 0.05, t * 0.45 - r + 0.05) * (1.0 - t) * smoothstep(0.45, 0.0, r);
		offset += normalize(d + 1e-4) * ring * 0.5 * lands;
	}
	return offset;
}

void skyforge_weather(inout vec3 albedo, inout float roughness, inout vec3 normal_map, inout float specular,
		vec3 world_position, vec3 world_normal, float time, float porosity) {
	float up = clamp(world_normal.y, 0.0, 1.0);
	// Wet: darker and glossier; flat ground holds puddles in its low spots.
	float wet = clamp(skyforge_wetness, 0.0, 1.0);
	float puddle_mask = smoothstep(0.55, 0.75, _sf_noise(world_position.xz * 0.35) * 0.7 + _sf_noise(world_position.xz * 1.3) * 0.3);
	float puddle = puddle_mask * smoothstep(0.35, 0.9, wet) * smoothstep(0.92, 0.99, up);
	float film = wet * mix(0.35, 1.0, up);
	albedo *= mix(1.0, mix(0.85, 0.5, porosity), film);
	// Soaked ground is glossy but not a mirror: only puddles get that.
	roughness = mix(roughness, max(mix(0.55, 0.5, up), roughness * 0.55), film);
	albedo = mix(albedo, albedo * 0.35 + vec3(0.01), puddle);
	roughness = mix(roughness, 0.02, puddle);
	specular = mix(specular, 0.5, max(film, puddle));
	vec3 flat_normal = vec3(0.5, 0.5, 1.0);
	normal_map = mix(normal_map, flat_normal, puddle * 0.9);
	// Rain ripples in the puddles, as many as the rain brings: none once it
	// stops, though the ground stays wet for hours.
	vec2 ripple = _sf_ripples(world_position.xz, time, skyforge_rain) * puddle;
	normal_map.xy += ripple * 0.5;
	// Snow: settles on surfaces facing up, thinly at first. The wind drifts
	// it, so a light cover lies in patches metres wide, with bare ground
	// between, before it closes into one sheet.
	float snow = clamp(skyforge_snow, 0.0, 1.0);
	vec2 sp = world_position.xz;
	float drift = _sf_noise(sp * 0.05) * 0.5 + _sf_noise(sp * 0.23) * 0.3 + _sf_noise(sp * 0.9) * 0.2;
	float cover = smoothstep(0.35, 0.75, up + drift * 0.6 - (1.0 - snow) * 1.1);
	cover *= smoothstep(0.0, 0.15, snow);
	albedo = mix(albedo, vec3(0.86, 0.89, 0.93) * (0.94 + 0.08 * drift), cover);
	roughness = mix(roughness, 0.75, cover);
	// The ground's relief shows through a thin cover, less through a deep one.
	normal_map = mix(normal_map, flat_normal, cover * mix(0.3, 0.7, snow));
	specular = mix(specular, 0.35, cover);
}
