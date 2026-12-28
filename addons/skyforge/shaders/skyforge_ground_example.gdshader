shader_type spatial;
// An example ground: dry desert soil in patches, with grit, small stones and a
// fine relief, that gets wet, holds puddles with rain ripples and takes snow,
// through skyforge_surface.gdshaderinc. Used by the demo scene.
#include "res://addons/skyforge/shaders/skyforge_surface.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(0.58, 0.45, 0.33, 1.0);
uniform vec4 dark_color : source_color = vec4(0.42, 0.32, 0.23, 1.0);
uniform float base_roughness = 0.97;
uniform float porosity = 0.8;
// Height of the bumps: 0 is a flat plane.
uniform float relief = 1.0;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Value noise with its gradient: xy is the slope, z the value.
vec3 noise_slope(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 du = 6.0 * f * (1.0 - f);
	float a = _sf_hash(i);
	float b = _sf_hash(i + vec2(1.0, 0.0));
	float c = _sf_hash(i + vec2(0.0, 1.0));
	float d = _sf_hash(i + vec2(1.0, 1.0));
	float k = a - b - c + d;
	return vec3(du.x * (b - a + k * u.y), du.y * (c - a + k * u.x), a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y);
}

void fragment() {
	vec2 p = world_position.xz;
	float dist = length(world_position - CAMERA_POSITION_WORLD);
	// Soil in patches tens of metres wide, darker where it is damp or stony.
	float patches = _sf_noise(p * 0.018) * 0.6 + _sf_noise(p * 0.07) * 0.3 + _sf_noise(p * 0.3) * 0.1;
	vec3 albedo = mix(dark_color.rgb, albedo_color.rgb, smoothstep(0.25, 0.75, patches));
	// Grit, fading out in the distance where it would only shimmer.
	float near = 1.0 - smoothstep(25.0, 140.0, dist);
	float grit = _sf_noise(p * 2.7) * 0.55 + _sf_noise(p * 9.0) * 0.45;
	albedo *= mix(1.0, 0.8 + 0.4 * grit, near);
	// Small stones: a few dark and pale ones in each square metre.
	vec2 cell = floor(p * 3.0);
	vec2 at = fract(p * 3.0) - 0.5 - (vec2(_sf_hash(cell + 1.3), _sf_hash(cell + 7.1)) - 0.5) * 0.6;
	float stone = smoothstep(0.16, 0.1, length(at) / mix(0.4, 1.0, _sf_hash(cell + 3.7))) * step(0.62, _sf_hash(cell + 9.2)) * near;
	albedo = mix(albedo, albedo * mix(0.55, 1.15, _sf_hash(cell + 4.4)), stone);
	// Relief: a ripple of bumps from metres down to centimetres.
	vec3 big = noise_slope(p * 0.45) * vec3(0.45, 0.45, 1.0);
	vec3 small = noise_slope(p * 2.3) * vec3(2.3, 2.3, 1.0);
	vec2 slope = (big.xy * 0.35 + small.xy * 0.04 * near) * relief;
	vec3 normal_map = normalize(vec3(-slope, 1.0)) * 0.5 + 0.5;
	float roughness = base_roughness - stone * 0.25;
	// Dry soil: dull, with almost no sheen even when seen at a low angle.
	float specular = 0.2;
	skyforge_weather(albedo, roughness, normal_map, specular, world_position, world_normal, TIME, porosity);
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	NORMAL_MAP = normal_map;
	SPECULAR = specular;
}
