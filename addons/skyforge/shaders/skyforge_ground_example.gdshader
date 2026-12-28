shader_type spatial;
// An example ground that gets wet, holds puddles with rain ripples and takes
// snow, through skyforge_surface.gdshaderinc. Used by the demo scene.
#include "res://addons/skyforge/shaders/skyforge_surface.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(0.62, 0.48, 0.34, 1.0);
uniform float base_roughness = 0.92;
uniform float porosity = 0.8;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 albedo = albedo_color.rgb * (0.85 + 0.3 * _sf_noise(world_position.xz * 0.6));
	float roughness = base_roughness;
	vec3 normal_map = vec3(0.5, 0.5, 1.0);
	float specular = 0.5;
	skyforge_weather(albedo, roughness, normal_map, specular, world_position, world_normal, TIME, porosity);
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	NORMAL_MAP = normal_map;
	SPECULAR = specular;
}
