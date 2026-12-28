shader_type sky;
render_mode use_half_res_pass, use_quarter_res_pass;
// Skyforge sky. Everything is made here, or from noise textures generated in
// code at start: no image files.
//
// Passes:
// - quarter resolution: the atmosphere, ray-marched over a spherical planet
//   with Rayleigh, Mie and ozone, the planet's shadow and a multiple-scattering
//   share (the same model as core/atmosphere_model.gd on the CPU);
// - half resolution: the clouds, a ray-marched volume (Perlin-Worley shape,
//   eroded by detail noise, skewed by the wind), lit with Beer's law over a
//   cone of light samples, multiple-scattering octaves, a two-lobe phase for
//   the silver lining, sky and ground ambient, and aerial perspective; above
//   them a thin cirrus layer, and below them rain shafts in the distance;
//   towering storm clouds with anvils rise out of the layer, marched again
//   above it;
// - full resolution: sun disk with limb darkening, moon with its phase, stars
//   that twinkle, the Milky Way, then clouds, overcast, dust and lightning;
// - the radiance cubemap: the atmosphere plus one cheap cloud sample, for the
//   scene's ambient light and reflections.
// Skyforge (skyforge.gd) sets every uniform.

uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_direction = vec3(0.0, -1.0, 0.0);
uniform float moon_illumination : hint_range(0.0, 1.0) = 1.0;
// Sun illuminance: scales the whole daylight sky.
uniform float sun_illuminance = 30.0;
// Moonlight as a share of sunlight (artistic: real is about 2.5e-6).
uniform float moon_share = 0.003;
// Light of the sun after the air at the camera (its color), from the CPU.
uniform vec3 sun_transmittance = vec3(1.0);
uniform float mie_scale = 1.0;
uniform float ozone_scale = 1.0;
uniform float altitude = 800.0;
uniform int atmosphere_steps = 16;
uniform float sun_size = 0.0093;
uniform float moon_size = 0.0091;
uniform vec4 ground_albedo : source_color = vec4(0.42, 0.33, 0.24, 1.0);
uniform vec4 night_color : source_color = vec4(0.0035, 0.0055, 0.013, 1.0);
uniform float star_brightness = 1.0;
uniform float exposure = 1.0;
// Sky radiance at the zenith and the horizon now, from the CPU (cloud ambient).
uniform vec3 sky_zenith = vec3(0.1, 0.2, 0.4);
uniform vec3 sky_horizon = vec3(0.3, 0.35, 0.4);

// Clouds.
uniform sampler3D cloud_shape : repeat_enable, filter_linear;
uniform sampler3D cloud_detail : repeat_enable, filter_linear;
uniform sampler2D cloud_map : repeat_enable, filter_linear;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.3;
uniform float cloud_density : hint_range(0.0, 1.0) = 0.5;
// 1 heaped cumulus, 0 a flat layer.
uniform float cloud_puff : hint_range(0.0, 1.0) = 1.0;
uniform float cloud_bottom = 1500.0;
uniform float cloud_top = 4500.0;
// Drift with the wind (x, z) and slow change of shape (y), in metres.
uniform vec3 cloud_offset = vec3(0.0);
uniform vec2 wind_direction = vec2(1.0, 0.0);
uniform int cloud_steps = 64;
uniform int cloud_light_steps = 6;
uniform float cloud_far = 45000.0;

// Weather.
uniform float dust : hint_range(0.0, 1.0) = 0.0;
uniform vec4 dust_color : source_color = vec4(0.62, 0.44, 0.27, 1.0);
uniform float flash = 0.0;
uniform vec3 flash_direction = vec3(0.0, 0.5, -1.0);
uniform float haze : hint_range(0.0, 1.0) = 0.2;
// High ice cloud, metres up, and how much of it there is.
uniform float cirrus : hint_range(0.0, 1.0) = 0.2;
uniform float cirrus_height = 9500.0;
// How dark the cloud deck is with storm (0 none, 1 a thunderstorm): deep
// cloud shuts out sun and sky. Snow clouds stay paler (set by Skyforge).
uniform float storm : hint_range(0.0, 1.0) = 0.0;
// Towering storm clouds (cumulonimbus): how many, and the highest tops.
uniform float towers : hint_range(0.0, 1.0) = 0.0;
uniform float tower_top = 13000.0;
// Crepuscular rays: cloud shadows in the air (quality setting).
uniform bool crepuscular = true;
// A rainbow, 0 to 1: Skyforge sets it when the sun comes out after rain.
uniform float rainbow : hint_range(0.0, 1.0) = 0.0;
// Rain falling from the cloud base: grey shafts in the distance.
uniform float rain : hint_range(0.0, 1.0) = 0.0;

const vec3 UP = vec3(0.0, 1.0, 0.0);
const float PLANET_R = 6360e3;
const float ATMO_R = 6460e3;
const vec3 RAYLEIGH_BETA = vec3(5.802e-6, 13.558e-6, 33.1e-6);
const float MIE_SCATTER = 3.996e-6;
const float MIE_ABSORB = 4.4e-6;
const vec3 OZONE_BETA = vec3(0.650e-6, 1.881e-6, 0.085e-6);
const float MULTI_SCATTER = 0.25;

// --- helpers ------------------------------------------------------------------

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453123);
}

// Interleaved gradient noise: an even, low-discrepancy dither for ray starts.
float ign(vec2 pixel) {
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

float remap(float v, float a, float b, float c, float d) {
	return c + (v - a) / max(b - a, 1e-4) * (d - c);
}

float hg(float c, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * PI * pow(1.0 + g2 - 2.0 * g * c, 1.5));
}

float cornette_shanks(float c, float g) {
	float g2 = g * g;
	return 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + c * c) / ((2.0 + g2) * pow(1.0 + g2 - 2.0 * g * c, 1.5));
}

// --- atmosphere ---------------------------------------------------------------

vec3 densities(float h) {
	return vec3(exp(-h / 8000.0), exp(-h / 1200.0), max(0.0, 1.0 - abs(h - 25000.0) / 15000.0));
}

vec3 extinction(vec3 d) {
	return RAYLEIGH_BETA * d.x + vec3((MIE_SCATTER + MIE_ABSORB) * mie_scale * d.y) + OZONE_BETA * ozone_scale * d.z;
}

float exit_distance(vec3 o, vec3 d, float r) {
	float b = dot(o, d);
	float c = dot(o, o) - r * r;
	float disc = b * b - c;
	return disc < 0.0 ? -1.0 : -b + sqrt(disc);
}

float hit_distance(vec3 o, vec3 d, float r) {
	float b = dot(o, d);
	float c = dot(o, o) - r * r;
	float disc = b * b - c;
	if (disc < 0.0) {
		return -1.0;
	}
	float t = -b - sqrt(disc);
	return t > 0.0 ? t : -1.0;
}

float earth_shadow(vec3 p, vec3 s) {
	float b = dot(p, s);
	if (b >= 0.0) {
		return 1.0;
	}
	float closest = sqrt(max(dot(p, p) - b * b, 0.0));
	return smoothstep(PLANET_R - 3000.0, PLANET_R + 3000.0, closest);
}

// The Chapman function times exp(-h): the air column along a ray from
// height h (in scale heights, X the planet radius in them) at cos zenith mu,
// relative to the vertical column at sea level (Schueler's approximation).
float chapman(float X, float h, float mu) {
	float c = sqrt(PI * 0.5 * (X + h));
	if (mu >= 0.0) {
		return c / ((c - 1.0) * mu + 1.0) * exp(-h);
	}
	// Below the horizontal: twice the column from the tangent point, less
	// the part behind the start.
	float x0 = sqrt(1.0 - mu * mu) * (X + h);
	return 2.0 * sqrt(PI * 0.5 * x0) * exp(X - x0) - c / ((c - 1.0) * -mu + 1.0) * exp(-h);
}

// Light from s reaching p through the air: analytic, no loop. Rayleigh and
// Mie from the Chapman function; ozone, a thin shell at 25 km, from the slant
// of the ray where it crosses the shell.
vec3 light_transmittance(vec3 p, vec3 s) {
	float shadow = earth_shadow(p, s);
	if (shadow <= 0.0) {
		return vec3(0.0);
	}
	float r = length(p);
	float h = r - PLANET_R;
	float mu = dot(p, s) / r;
	float depth_r = 8000.0 * chapman(PLANET_R / 8000.0, h / 8000.0, mu);
	float depth_m = 1200.0 * chapman(PLANET_R / 1200.0, h / 1200.0, mu);
	float shell = r / (PLANET_R + 25000.0);
	float mu_o = sqrt(max(1.0 - shell * shell * (1.0 - mu * mu), 0.0));
	float depth_o = h < 25000.0 ? 15000.0 / max(mu_o, 0.07) : 15000.0 * clamp(1.0 - (h - 25000.0) / 15000.0, 0.0, 1.0) / max(mu, 0.07);
	vec3 depth = RAYLEIGH_BETA * depth_r + vec3((MIE_SCATTER + MIE_ABSORB) * mie_scale * depth_m) + OZONE_BETA * ozone_scale * depth_o;
	return exp(-depth) * shadow;
}

// Cloud shadow on the air at a world point, towards the light s: one cheap
// look at the cloud layer (coverage map and shape noise, no erosion). It
// gives the crepuscular rays: shafts of lit air between cloud shadows.
float cloud_shadow(vec3 wp, vec3 s) {
	if (s.y < 0.02 || wp.y > cloud_top || cloud_coverage < 0.02) {
		return 1.0;
	}
	float mid = mix(cloud_bottom, cloud_top, 0.3);
	float k = max(mid - wp.y, 0.0) / s.y;
	vec3 q = wp + s * k + cloud_offset;
	float map = texture(cloud_map, q.xz * 0.00003).r;
	float local_cover = clamp(cloud_coverage * 1.25 * (0.7 + map * 1.1), 0.0, 1.0);
	float shape = texture(cloud_shape, q * 0.00011).r;
	float d = clamp(remap(shape, 1.0 - local_cover, 1.0, 0.0, 1.0), 0.0, 1.0);
	return mix(1.0, exp(-d * (2.0 + 10.0 * cloud_density)), 0.8);
}

// Crepuscular rays: the share of the hazy low air along the eye's ray, out
// to 60 km, that the sun lights past the clouds. 1 is no shadow.
float sun_shafts(vec3 camera, vec3 eye, vec3 s) {
	if (!crepuscular || s.y < 0.01 || cloud_coverage < 0.02) {
		return 1.0;
	}
	float lit = 0.0;
	float weight = 0.0;
	const int STEPS = 16;
	for (int i = 0; i < STEPS; i++) {
		float t = 60000.0 * pow((float(i) + 0.5) / float(STEPS), 1.6);
		vec3 wp = camera + eye * t;
		if (wp.y > cloud_bottom || wp.y < -50.0) {
			break;
		}
		// Haze lies low: its density falls off over about 1.2 km.
		float w = exp(-max(wp.y, 0.0) / 1200.0);
		lit += cloud_shadow(wp, s) * w;
		weight += w;
	}
	return weight > 0.0 ? lit / weight : 1.0;
}

// Radiance of the clear sky along eye, lit by a light at s of illuminance e.
vec3 atmosphere(vec3 eye, vec3 s, float e, float camera_y, int steps) {
	vec3 origin = vec3(0.0, PLANET_R + altitude + max(camera_y, 0.0), 0.0);
	float t_max = exit_distance(origin, eye, ATMO_R);
	float ground = hit_distance(origin, eye, PLANET_R);
	if (ground > 0.0) {
		t_max = ground;
	}
	float c = dot(eye, s);
	float phase_r = 3.0 / (16.0 * PI) * (1.0 + c * c);
	float phase_m = cornette_shanks(c, 0.8);
	vec3 depth = vec3(0.0);
	vec3 light = vec3(0.0);
	float previous = 0.0;
	for (int i = 0; i < steps; i++) {
		float f = (float(i) + 1.0) / float(steps);
		float t = t_max * f * f;
		float dt = t - previous;
		vec3 p = origin + eye * (previous + dt * 0.5);
		previous = t;
		vec3 d = densities(length(p) - PLANET_R);
		vec3 ext = extinction(d);
		depth += ext * (dt * 0.5);
		vec3 rayleigh = RAYLEIGH_BETA * d.x;
		vec3 mie = vec3(MIE_SCATTER * mie_scale * d.y);
		vec3 scatter = rayleigh * phase_r + mie * phase_m;
		vec3 multiple = (rayleigh + mie) * (MULTI_SCATTER / (4.0 * PI));
		light += exp(-depth) * light_transmittance(p, s) * (scatter + multiple) * dt;
		depth += ext * (dt * 0.5);
	}
	// Ground seen below the horizon: lit by the sun through the air.
	if (ground > 0.0) {
		vec3 p = origin + eye * ground;
		vec3 up = normalize(p);
		vec3 lit = light_transmittance(p, s) * max(dot(up, s), 0.0) / PI;
		light += exp(-depth) * ground_albedo.rgb * lit;
	}
	return light * e;
}

// The clear sky: by the sun, or by the moon once the sun is far down.
// steps: the atmosphere's view samples (fewer for the ambient cubemap).
vec3 clear_sky(vec3 eye, vec3 sun, vec3 moon, vec3 camera, bool shafts, int steps) {
	vec3 sky = vec3(0.0);
	if (sun.y > -0.3) {
		vec3 by_sun = atmosphere(eye, sun, sun_illuminance, camera.y, steps);
		if (shafts) {
			// Most of the sky's light near the horizon and towards the sun comes
			// from the low haze, so its shadows show there most.
			float share = 0.45 * mix(0.4, 1.0, smoothstep(0.0, 1.0, dot(eye, sun))) * (1.0 - smoothstep(0.1, 0.5, eye.y));
			// Not in the last degrees above the horizon: there the ray runs
			// tens of km through the haze and the far cloud shadows show as
			// hard blocks.
			share *= smoothstep(0.0, 0.05, eye.y);
			by_sun *= mix(1.0, sun_shafts(camera, eye, sun), share);
		}
		sky += by_sun;
	}
	if (sun.y < -0.15 && moon.y > -0.1) {
		float moon_e = sun_illuminance * moon_share * moon_illumination * smoothstep(-0.15, -0.3, sun.y);
		sky += atmosphere(eye, moon, moon_e, camera.y, max(steps / 2, 6));
	}
	float horizon_glow = pow(1.0 - clamp(eye.y, 0.0, 1.0), 3.0);
	return sky + night_color.rgb * (1.0 + horizon_glow * 1.5);
}

// --- clouds -------------------------------------------------------------------

float height_fraction(vec3 p) {
	return clamp((p.y - cloud_bottom) / (cloud_top - cloud_bottom), 0.0, 1.0);
}

// Storm towers: one at most in each cell of a coarse grid, a column that
// widens as it climbs and spreads into an anvil downwind at the top.
const float TOWER_CELL = 22000.0;
const float TOWER_FAR = 100000.0;

// q: the drifting noise position; y: the real height in metres.
float tower_density(vec3 q, float y, float shape) {
	if (towers < 0.01 || y < cloud_bottom) {
		return 0.0;
	}
	vec2 cell = floor(q.xz / TOWER_CELL);
	vec3 h = hash33(vec3(cell, 7.0));
	if (h.x > towers * 0.9) {
		return 0.0;
	}
	float top = mix(tower_top * 0.7, tower_top, h.y);
	float ht = (y - cloud_bottom) / (top - cloud_bottom);
	if (ht > 1.0) {
		return 0.0;
	}
	vec2 centre = (cell + 0.32 + 0.36 * h.yz) * TOWER_CELL;
	float radius = mix(2200.0, 3800.0, h.z);
	vec2 wind = wind_direction;
	vec2 anvil_centre = centre + wind * radius * 1.4;
	float anvil_r = radius * 2.6;
	// Far from both column and anvil: nothing to sample.
	if (length(q.xz - centre) > radius * 1.6 && length(q.xz - anvil_centre) > anvil_r * 1.1) {
		return 0.0;
	}
	// Cauliflower: big turrets from the shape noise, smaller ones on top.
	float turrets = texture(cloud_shape, q * 0.00032 + h * 3.0).r;
	float bump = (shape - 0.5) * radius * 0.5 + (turrets - 0.5) * radius * 0.45;
	// The column leans downwind as it climbs, widest in the middle.
	vec2 axis = centre + wind * ht * ht * radius * 0.8;
	float column_r = radius * (0.7 + 0.45 * sin(ht * PI * 0.9));
	float dist = length(q.xz - axis) + bump;
	float column = smoothstep(column_r, column_r * 0.88, dist);
	column *= smoothstep(0.0, 0.02, ht) * smoothstep(0.9, 0.8, ht);
	// The anvil: a flat, wide sheet under the top, spread downwind, its edge
	// thinning out.
	float anvil = smoothstep(anvil_r, anvil_r * 0.7, length(q.xz - anvil_centre) + bump * 0.5);
	anvil *= smoothstep(0.76, 0.84, ht) * smoothstep(1.0, 0.93, ht + (turrets - 0.5) * 0.08);
	// The overshooting dome above the column.
	float dome_r = column_r * 0.75 * sqrt(max(1.0 - (ht - 0.8) / 0.2, 0.0));
	float dome = smoothstep(dome_r, dome_r * 0.85, dist) * step(0.8, ht);
	return clamp(max(max(column, anvil * 0.8), dome), 0.0, 1.0) * smoothstep(0.0, 0.3, towers * 2.0);
}

// Density at a point (metres, world space). detail false skips the erosion
// (light rays); layer false leaves out the layer, only the storm towers.
float cloud_density_at(vec3 p, bool detail, bool layer) {
	float h = height_fraction(p);
	// Cumulus: round base, towers tapering up. A flat layer: a band low down.
	float cumulus = smoothstep(0.0, 0.08, h) * smoothstep(1.0, 0.45, h);
	float stratus = smoothstep(0.0, 0.05, h) * smoothstep(0.32, 0.12, h);
	float profile = mix(stratus, cumulus, cloud_puff);
	// The tops lean downwind.
	vec3 q = p + cloud_offset + vec3(wind_direction.x, 0.0, wind_direction.y) * h * 900.0;
	float map = texture(cloud_map, q.xz * 0.00003).r;
	float local_cover = clamp(cloud_coverage * 1.25 * (0.7 + map * 1.1), 0.0, 1.0);
	vec4 shape_sample = texture(cloud_shape, q * 0.00011);
	float worley = 1.0 - texture(cloud_detail, q * 0.00007).r;
	float base = remap(shape_sample.r, worley * 0.45 - 0.1, 1.0, 0.0, 1.0);
	base = clamp(base, 0.0, 1.0) * profile;
	float d = clamp(remap(base, 1.0 - local_cover, 1.0, 0.0, 1.0), 0.0, 1.0);
	// Under thick cover a deck of stratus closes the gaps: one lumpy sheet
	// low down, the towers rising out of it; its underside is dark and uneven.
	// Its top rises and falls over a few kilometres, so its thickness, and the
	// light that comes through, vary.
	float swell = texture(cloud_shape, vec3(q.x, 0.0, q.z) * 0.000035 + 0.3).r;
	float deck_top = mix(0.08, 0.5, smoothstep(0.3, 0.7, swell));
	float deck_profile = smoothstep(0.0, 0.05, h) * smoothstep(deck_top, deck_top * 0.4, h);
	float lumps = clamp(remap(shape_sample.r, 0.25, 0.75, 0.3, 1.0), 0.0, 1.0);
	d = max(d, smoothstep(0.7, 1.0, cloud_coverage) * deck_profile * lumps * (0.5 + 0.5 * cloud_density));
	// Anvils: storm cloud spreads out near the top.
	d = max(d, cloud_density * cloud_density * smoothstep(0.8, 0.95, h) * smoothstep(1.0, 0.96, h) * map * cloud_puff * step(0.9, cloud_coverage));
	// Only the layer lives between cloud_bottom and cloud_top; towers rise out.
	d *= step(p.y, cloud_top) * step(cloud_bottom, p.y) * (layer ? 1.0 : 0.0);
	d = max(d, tower_density(q, p.y, shape_sample.r));
	if (d <= 0.0) {
		return 0.0;
	}
	if (detail) {
		vec3 curl = vec3(texture(cloud_shape, q * 0.0007).gb - 0.5, 0.0).xzy * 250.0;
		float fine = texture(cloud_detail, (q + curl) * 0.0012).r;
		// Wispy at the bottom, billowy at the top.
		float erode = mix(1.0 - fine, fine, clamp(h * 4.0, 0.0, 1.0)) * 0.45;
		// Towers keep firmer edges than fair-weather cumulus.
		erode *= p.y > cloud_top ? 0.7 : 1.0;
		d = clamp(remap(d, erode, 1.0, 0.0, 1.0), 0.0, 1.0);
	}
	return d * (0.4 + 1.8 * cloud_density);
}

// Ray-marched clouds: rgb is the light they send to the eye, a is how much
// they hide what lies behind (1 - transmittance).
// The march covers heights bottom to top and distances t_start to t_end;
// layer false marches only the storm towers.
vec4 march_clouds(vec3 origin, vec3 eye, vec3 light_dir, vec3 light_color, float jitter, float bottom, float top,
		int steps, float t_start, float t_end, bool layer) {
	if (eye.y < 0.01 || (cloud_coverage < 0.005 && towers < 0.01)) {
		return vec4(0.0);
	}
	float t0 = max((bottom - origin.y) / eye.y, t_start);
	float t1 = min((top - origin.y) / eye.y, t_end);
	if (t1 <= t0) {
		return vec4(0.0);
	}
	// Empty-space skipping: long steps through clear air, then short ones
	// from just before the first cloud met, back to long after a stretch of
	// clear air again. The loop budget is twice the step count.
	float coarse = (t1 - t0) / float(steps);
	float fine_len = clamp(coarse * 0.25, 40.0, 250.0);
	float step_len = coarse;
	float t = t0 + coarse * jitter;
	int empty_run = 0;
	float transmittance = 1.0;
	vec3 light = vec3(0.0);
	float c = dot(eye, light_dir);
	// Strong forward scattering (silver lining) plus a little backscatter.
	float phase0 = mix(hg(c, 0.65), hg(c, -0.3), 0.25);
	float phase1 = mix(hg(c, 0.32), hg(c, -0.15), 0.25);
	float phase2 = mix(hg(c, 0.16), hg(c, -0.08), 0.25);
	// A storm cloud is far taller than the slab marched here: less light
	// reaches its underside, from the sun and from the sky.
	float storm_depth = mix(1.0, 0.4, storm);
	light_color *= storm_depth;
	vec3 ground_ambient = sky_horizon * ground_albedo.rgb * 0.6;
	// Extinction per metre at density 1. Cumulus is dense (visibility inside
	// some 30 m), which gives the crisp, sunlit edges; the light march keeps
	// the gentler value, standing in for the light that scatters many times.
	const float SIGMA = 0.024;
	const float SIGMA_LIGHT = 0.012;
	float first_hit = -1.0;
	for (int i = 0; i < steps * 2; i++) {
		if (t > t1) {
			break;
		}
		vec3 p = origin + eye * t;
		// The earth curves away: far cloud sits lower, and far storm bases
		// sink below the horizon instead of standing on it.
		p.y += t * t * (0.5 / PLANET_R);
		if (step_len > fine_len) {
			// Coarse: a cheap look; on a hit, step back and go fine.
			if (cloud_density_at(p, false, layer) > 0.0) {
				t = max(t - step_len, t0) + fine_len * jitter;
				step_len = fine_len;
				empty_run = 0;
			} else {
				t += step_len;
			}
			continue;
		}
		// Level of detail: the fine erosion only within 30 km.
		float d = cloud_density_at(p, t < 30000.0, layer);
		empty_run = d > 0.002 ? 0 : empty_run + 1;
		if (empty_run > 10 && coarse > fine_len) {
			step_len = coarse;
		}
		if (d > 0.002) {
			if (first_hit < 0.0) {
				first_hit = t;
			}
			// Light towards the sun: a cone of samples, each twice as far.
			// Past 20 km half the samples, starting further out, to the same reach.
			int light_n = t > 20000.0 ? max(cloud_light_steps / 2, 2) : cloud_light_steps;
			float depth = 0.0;
			float reach = 40.0 * pow(2.0, float(cloud_light_steps - light_n));
			float travelled = reach - 40.0;
			depth = d * travelled;
			for (int j = 0; j < light_n; j++) {
				travelled += reach;
				depth += cloud_density_at(p + light_dir * (travelled - reach * 0.5), j < 2, true) * reach;
				reach *= 2.0;
			}
			float od = depth * SIGMA_LIGHT;
			// Multiple scattering in three octaves (Wrenninge): less extinction,
			// less energy, a wider phase each time.
			float sun_light = exp(-od) * phase0 + 0.5 * exp(-od * 0.5) * phase1 + 0.25 * exp(-od * 0.25) * phase2;
			float powder = 1.0 - exp(-od * 2.0);
			sun_light *= mix(1.0, powder, 0.35 * (1.0 - c) * 0.5) * 4.0 * PI;
			// Light diffused through the whole cloud: in a thick deck it falls
			// off slowly with the depth above, so thin patches glow and thick
			// ones go dark (the uneven underside of overcast and storm).
			// With the sun low the light crosses the deck sideways, a far longer
			// path: little of it gets through.
			sun_light += 1.3 * exp(-od * 0.1) * smoothstep(0.6, 1.0, cloud_coverage) * mix(0.25, 1.0, smoothstep(0.05, 0.35, light_dir.y));
			float h = height_fraction(p);
			// Ambient: sky light from above, ground light from below, less deep inside.
			vec3 ambient = mix(ground_ambient, sky_zenith, h * 0.8 + 0.2) * exp(-d * 0.6) * storm_depth;
			// Deep in a thick deck the sky's light is shut out from above too.
			ambient *= mix(1.0, exp(-od * 0.065), smoothstep(0.6, 1.0, cloud_coverage));
			// Above the layer (the storm towers) the shadow side gets less sky.
			float ambient_share = p.y > cloud_top ? 0.3 : 0.25 + 0.35 * h;
			vec3 scattered = light_color * sun_light + ambient * ambient_share;
			float sigma = d * SIGMA;
			float absorb = exp(-sigma * step_len);
			// Energy-conserving integration over the step (Hillaire 2015).
			light += transmittance * scattered * (1.0 - absorb);
			transmittance *= absorb;
			if (transmittance < 0.01) {
				break;
			}
		}
		t += step_len;
	}
	float alpha = 1.0 - transmittance;
	// Aerial perspective: distant clouds sink into the air before them.
	float distance = first_hit > 0.0 ? first_hit : t0;
	// The air before them hides them into the sky that lies behind (at sunset
	// the glow, not one horizon colour), so they fade out, never darken.
	float air = 1.0 - exp(-distance * (1.0 + 2.0 * haze) / 60000.0);
	light = mix(light, sky_horizon * alpha, air * 0.35) * (1.0 - air * 0.75);
	alpha *= 1.0 - air * 0.75;
	float fade = 1.0 - smoothstep(t_end * 0.7, t_end, distance);
	// Right at the horizon the cloud fades into the low haze, with no edge.
	fade *= smoothstep(0.01, 0.04, eye.y);
	return vec4(light * fade, alpha * fade);
}

// Cirrus: a thin sheet far above, streaked along the wind and torn by a
// warped noise; lit mostly by forward scattering, so it glows near the sun and
// turns gold and pink at sunset.
vec4 cirrus_layer(vec3 origin, vec3 eye, vec3 light_dir, vec3 light_color) {
	if (eye.y < 0.015 || cirrus < 0.005) {
		return vec4(0.0);
	}
	float t = (cirrus_height - origin.y) / eye.y;
	vec2 p = origin.xz + eye.xz * t + cloud_offset.xz * 1.6;
	// Fibres (mares' tails): stretched along the wind, but curled by two
	// octaves of warp, so no streak runs straight (a straight one would read
	// as a contrail, out of place in the 1880s).
	vec2 along = normalize(wind_direction + vec2(1e-4));
	vec2 q = vec2(dot(p, along) * 0.5, dot(p, vec2(-along.y, along.x)));
	vec2 warp = vec2(texture(cloud_map, q * 0.000018).r, texture(cloud_map, q * 0.000018 + 0.5).r) - 0.5;
	q += warp * 8000.0;
	vec2 curl = vec2(texture(cloud_map, q * 0.00009 + 0.21).r, texture(cloud_map, q * 0.00009 + 0.73).r) - 0.5;
	q += curl * 1400.0;
	float big = texture(cloud_map, q * 0.000045).r;
	float fine = texture(cloud_map, q * 0.00022 + cloud_offset.y * 0.00001).r;
	float hair = texture(cloud_map, vec2(q.x * 0.00045, q.y * 0.0012)).r;
	// Patchy: tufts that fray out, not even lines.
	float d = smoothstep(0.66 - cirrus * 0.22, 0.86, big * 0.65 + fine * 0.35) * mix(0.3, 1.0, smoothstep(0.35, 0.7, hair));
	d = smoothstep(0.0, 0.6, d) * (0.6 + cirrus * 0.4);
	// With much cirrus a thin, even veil (cirrostratus) spreads between the
	// streaks: the sheet that carries halos, ahead of a front.
	float veil = smoothstep(0.45, 0.9, cirrus) * 0.4 * (0.6 + 0.4 * big);
	d = max(d, veil);
	float c = dot(eye, light_dir);
	float phase = mix(hg(c, 0.75), hg(c, 0.1), 0.6) * 4.0 * PI;
	vec3 light = light_color * phase * 0.5 + sky_zenith * 0.8;
	// Ice crystals: the 22 degree halo, red on its inner edge, and sun dogs on
	// it level with a low sun.
	float angle = degrees(acos(clamp(c, -1.0, 1.0)));
	float ring = exp(-pow((angle - 22.4) / 0.9, 2.0));
	vec3 ring_color = vec3(1.0, 0.75, 0.55) * smoothstep(21.4, 22.2, angle) + vec3(0.3, 0.45, 0.6) * smoothstep(22.6, 24.0, angle) * exp(-(angle - 22.6) * 0.4);
	vec3 halo = (vec3(0.9, 0.6, 0.4) * ring + ring_color * 0.35 * ring) * 0.9;
	float elevation = asin(clamp(light_dir.y, -1.0, 1.0));
	if (elevation > 0.0 && elevation < radians(40.0)) {
		float cos_phi = (cos(radians(22.4)) - pow(sin(elevation), 2.0)) / pow(cos(elevation), 2.0);
		float phi = acos(clamp(cos_phi, -1.0, 1.0));
		vec2 flat_sun = normalize(light_dir.xz);
		for (int side = -1; side <= 1; side += 2) {
			float a = phi * float(side);
			vec2 dir2 = vec2(flat_sun.x * cos(a) - flat_sun.y * sin(a), flat_sun.x * sin(a) + flat_sun.y * cos(a));
			vec3 dog = normalize(vec3(dir2.x * cos(elevation), sin(elevation), dir2.y * cos(elevation)));
			float off = degrees(acos(clamp(dot(eye, dog), -1.0, 1.0)));
			// Brightest on the sun's side, a short tail outward.
			float spot = exp(-pow(off / 1.1, 2.0)) * 3.0 * smoothstep(40.0, 15.0, degrees(elevation));
			halo += mix(vec3(1.0, 0.55, 0.35), vec3(0.75, 0.85, 1.0), smoothstep(0.0, 1.6, off)) * spot;
		}
	}
	light += light_color * halo * 0.45;
	float fade = smoothstep(0.015, 0.12, eye.y);
	float a = d * 0.55 * fade;
	return vec4(light * a, a);
}

// Rain shafts: grey curtains hanging from the cloud base where it rains, seen
// in the distance below the clouds. A few samples along the ray, under the base.
vec4 rain_shafts(vec3 origin, vec3 eye, vec3 light_color, float jitter) {
	if ((rain < 0.01 && towers < 0.01) || eye.y < -0.02 || eye.y > 0.35) {
		return vec4(0.0);
	}
	float transmittance = 1.0;
	vec3 light = vec3(0.0);
	vec3 veil = (sky_horizon * 0.55 + light_color * 0.02);
	float near = 1500.0;
	// Storm towers rain far away: look further when there are any.
	float far = towers > 0.01 ? 70000.0 : 30000.0;
	int STEPS = towers > 0.01 ? 20 : 10;
	for (int i = 0; i < STEPS; i++) {
		float f = (float(i) + jitter) / float(STEPS);
		float t = near * pow(far / near, f);
		vec3 p = origin + eye * t;
		p.y += t * t * (0.5 / PLANET_R);
		if (p.y > cloud_bottom) {
			break;
		}
		vec3 q = p + cloud_offset;
		// Rain falls where the cloud is thick: the same coverage map.
		float map = texture(cloud_map, q.xz * 0.00003).r;
		float shaft = smoothstep(0.5, 0.75, map * (0.6 + cloud_coverage * 0.5));
		// Streaky, falling, and leaning with the wind.
		vec2 s = q.xz + vec2(wind_direction.x, wind_direction.y) * (cloud_bottom - p.y) * 0.35;
		float streak = texture(cloud_map, vec2(s.x * 0.0009 + s.y * 0.0003, p.y * 0.00002)).r;
		float density = shaft * rain;
		// Every storm tower rains from its base, wherever the weather is.
		float under_tower = tower_density(vec3(q.x, 0.0, q.z), cloud_bottom + 300.0, 0.5);
		density = max(density, smoothstep(0.0, 0.7, under_tower) * 0.9);
		density *= mix(0.6, 1.0, streak) * 0.00012;
		// Soft where it leaves the cloud base, and lost in the haze far off:
		// no hard-edged curtains standing on the horizon.
		density *= smoothstep(0.0, 900.0, cloud_bottom - p.y);
		density *= exp(-t * (1.0 + haze) / 30000.0);
		float step_len = t * (pow(far / near, 1.0 / float(STEPS)) - 1.0);
		float absorb = exp(-density * step_len);
		light += transmittance * veil * (1.0 - absorb);
		transmittance *= absorb;
	}
	return vec4(light, 1.0 - transmittance);
}

// The colors of a rainbow band across u 0 (violet, inner) to 1 (red, outer).
vec3 rainbow_color(float u) {
	if (u < 0.0 || u > 1.0) {
		return vec3(0.0);
	}
	vec3 c = vec3(smoothstep(0.35, 0.85, u) + 0.35 * smoothstep(0.2, 0.0, u),
			1.0 - abs(u - 0.55) * 2.4,
			smoothstep(0.62, 0.15, u));
	return clamp(c, 0.0, 1.0) * sin(u * PI);
}

// --- sky ----------------------------------------------------------------------

void sky() {
	vec3 eye = EYEDIR;
	vec3 sun = normalize(sun_direction);
	vec3 moon = normalize(moon_direction);
	float moon_up = smoothstep(-0.05, 0.1, moon.y);
	float daylight = smoothstep(-0.12, 0.25, sun.y);
	float darkness = 1.0 - smoothstep(-0.2, 0.02, sun.y);
	bool moonlit = sun.y < -0.1;
	vec3 light_dir = moonlit ? moon : normalize(vec3(sun.x, max(sun.y, 0.02), sun.z));
	vec3 light_color = moonlit
			? vec3(0.55, 0.62, 0.8) * sun_illuminance * moon_share * moon_illumination * moon_up * 0.06
			: sun_transmittance * sun_illuminance * 0.09;

	if (AT_QUARTER_RES_PASS) {
		COLOR = clear_sky(eye, sun, moon, POSITION, crepuscular, atmosphere_steps);
		ALPHA = 1.0;
	} else if (AT_HALF_RES_PASS) {
		// A static white-noise dither: interleaved gradient noise draws
		// diagonal stripes without a temporal filter to hide them.
		float jitter = hash13(vec3(FRAGCOORD.xy, 3.7));
		vec4 clouds = march_clouds(POSITION, eye, light_dir, light_color, jitter, cloud_bottom, cloud_top, cloud_steps, 0.0, cloud_far, true);
		// The storm towers beyond the layer: above it, and past its far end
		// out to TOWER_FAR, where only towers are big enough to see.
		if (towers > 0.01 && clouds.a < 0.98 && eye.y > 0.01) {
			float layer_end = min(max((cloud_top - POSITION.y) / eye.y, 0.0), cloud_far);
			vec4 tall = march_clouds(POSITION, eye, light_dir, light_color, jitter, cloud_bottom, tower_top,
					max(cloud_steps / 2, 16), layer_end, TOWER_FAR, false);
			clouds.rgb += tall.rgb * (1.0 - clouds.a);
			clouds.a += tall.a * (1.0 - clouds.a);
		}
		// Cirrus lies behind the clouds; the rain shafts hang in front of the
		// far ones.
		vec4 high = cirrus_layer(POSITION, eye, light_dir, light_color) * (1.0 - smoothstep(0.55, 0.95, cloud_coverage));
		clouds.rgb += high.rgb * (1.0 - clouds.a);
		clouds.a += high.a * (1.0 - clouds.a);
		vec4 shafts = rain_shafts(POSITION, eye, light_color, jitter);
		clouds.rgb = clouds.rgb * (1.0 - shafts.a) + shafts.rgb;
		clouds.a = clouds.a + shafts.a * (1.0 - clouds.a);
		// Lightning lights the clouds from inside.
		float toward_flash = pow(max(dot(eye, normalize(flash_direction)), 0.0), 4.0);
		clouds.rgb += vec3(0.75, 0.8, 1.0) * flash * (0.3 + 2.0 * toward_flash) * clouds.a * 3.0;
		COLOR = clouds.rgb;
		ALPHA = clouds.a;
	} else {
		vec3 color;
		vec3 over = vec3(0.0);
		float cover = 0.0;
		if (AT_CUBEMAP_PASS) {
			// The ambient cubemap is blurred anyway: 8 view samples are enough.
			color = clear_sky(eye, sun, moon, POSITION, false, 8);
			if (eye.y > 0.02) {
				vec3 p = POSITION + eye * ((cloud_bottom + cloud_top) * 0.45 - POSITION.y) / eye.y;
				float d = cloud_density_at(p, false, true);
				cover = clamp(d * 1.2, 0.0, 1.0) * (1.0 - smoothstep(cloud_far * 0.5, cloud_far, length(p.xz - POSITION.xz)));
				over = (sky_zenith * 1.1 + light_color * 0.35) * cover;
			}
		} else {
			color = QUARTER_RES_COLOR.rgb;
			// Stars: a hashed grid, few bright and many faint, twinkling low down.
			vec3 sp = eye * 340.0;
			vec3 cell = floor(sp);
			vec3 h = hash33(cell);
			float dist = length(sp - (cell + 0.25 + 0.5 * h));
			float magnitude = pow(h.z, 6.0);
			float star = step(0.955, hash13(cell + 17.0)) * smoothstep(0.3, 0.0, dist) * (0.15 + magnitude * 8.0);
			float twinkle = 1.0 - (1.0 - eye.y) * 0.5 * (0.5 + 0.5 * sin(TIME * (2.0 + h.y * 5.0) + h.x * 40.0));
			vec3 tint = mix(vec3(1.0, 0.8, 0.62), vec3(0.72, 0.84, 1.0), h.x);
			vec3 band_axis = normalize(vec3(0.35, 0.25, 0.9));
			float band = exp(-pow(dot(eye, band_axis) / 0.2, 2.0));
			float milky_noise = texture(cloud_shape, eye * 1.7).r;
			float lanes = texture(cloud_detail, eye * 4.0).r;
			vec3 milky = vec3(0.010, 0.011, 0.016) * band * smoothstep(0.3, 0.8, milky_noise) * mix(0.3, 1.0, smoothstep(0.2, 0.65, lanes)) * 2.5;
			float clear_night = (1.0 - moon_illumination * moon_up * 0.6) * (1.0 - dust) * (1.0 - haze * 0.5);
			vec3 sky_transmit = exp(-RAYLEIGH_BETA * 8000.0 / max(eye.y + 0.05, 0.05));
			color += (star * twinkle * tint * star_brightness + milky) * darkness * clear_night * sky_transmit * smoothstep(0.0, 0.2, eye.y);
			// The moon: a lit sphere with the sun's phase, maria and earthshine.
			float cos_moon = dot(eye, moon);
			if (cos_moon > cos(moon_size)) {
				vec3 offset = (eye - moon * cos_moon) / sin(moon_size);
				float r2 = dot(offset, offset);
				if (r2 < 1.0) {
					vec3 normal = normalize(offset - moon * sqrt(1.0 - r2));
					float lit = smoothstep(-0.05, 0.12, dot(normal, sun));
					float maria = 0.62 + 0.38 * smoothstep(0.35, 0.65, texture(cloud_map, offset.xy * 0.22 + 0.37).r);
					float limb = mix(0.75, 1.0, sqrt(1.0 - r2));
					float edge = smoothstep(1.0, 0.9, r2);
					vec3 moon_disk = vec3(0.98, 0.95, 0.9) * (lit * 1.6 * limb + 0.012) * maria;
					color = mix(color, moon_disk + color, edge * (1.0 - dust * 0.8) * smoothstep(-0.02, 0.03, eye.y));
				}
			}
			// The sun's disk, with limb darkening, colored by the air.
			float cos_sun = dot(eye, sun);
			float r = clamp(acos(clamp(cos_sun, -1.0, 1.0)) / sun_size, 0.0, 2.0);
			if (r < 1.0) {
				float mu = sqrt(1.0 - r * r);
				vec3 limb = pow(vec3(mu), vec3(0.48, 0.58, 0.72));
				float thick_cloud = smoothstep(0.5, 0.95, cloud_coverage) * smoothstep(0.3, 0.8, cloud_density);
				color += sun_transmittance * limb * sun_illuminance * 20.0 * smoothstep(1.0, 0.9, r) * (1.0 - dust * 0.95) * (1.0 - thick_cloud);
			}
			vec4 clouds = HALF_RES_COLOR;
			over = clouds.rgb;
			cover = clouds.a;
		}
		// The moon's halo in the air.
		color += vec3(0.6, 0.7, 0.9) * (pow(max(dot(eye, moon), 0.0), 900.0) * 0.08 + pow(max(dot(eye, moon), 0.0), 60.0) * 0.006) * moon_illumination * moon_up * darkness;
		float above = smoothstep(-0.04, 0.05, eye.y);
		// Overcast: a grey sky behind and between the ray-marched cloud, dark in
		// a storm. It goes behind the clouds, so their bases still show.
		float grey = smoothstep(0.55, 1.0, cloud_coverage) * cloud_density;
		vec3 overcast = (sky_zenith * 0.6 + sky_horizon * 0.5 + light_color * 0.05) * (0.65 + 0.35 * eye.y) * 0.55 * mix(1.0, 0.3, storm);
		color = mix(color, overcast, grey * 0.9 * above);
		color = color * (1.0 - cover) + over;
		// A rainbow in the rain lit by the sun behind the eye: the primary at
		// 42 degrees from the antisolar point, red outside; the fainter
		// secondary at 51, reversed; the sky brighter inside the primary and
		// darker between the two (Alexander's band).
		if (rainbow > 0.001 && sun.y > -0.02 && !AT_CUBEMAP_PASS) {
			float a = degrees(acos(clamp(dot(eye, -sun), -1.0, 1.0)));
			float u1 = (a - 40.6) / 1.9;
			float u2 = (53.6 - a) / 3.0;
			vec3 bow = rainbow_color(u1) + rainbow_color(u2) * 0.4;
			float inside = smoothstep(41.0, 30.0, a) * 0.12;
			float band = smoothstep(42.5, 43.5, a) * smoothstep(50.5, 49.5, a);
			vec3 light_now = sun_transmittance * sun_illuminance * 0.08;
			float show = rainbow * smoothstep(-0.02, 0.04, eye.y);
			color = color * mix(1.0, 0.88, band * show) + (bow + inside) * light_now * show;
		}
		// Under thick cloud the clouds themselves are darker than open sky.
		color = mix(color, overcast, grey * 0.35 * above * cover);
		// Dust: ochre everywhere, glowing towards the sun.
		float sun_glow = pow(max(dot(eye, sun), 0.0), 8.0);
		vec3 dust_sky = dust_color.rgb * (length(sky_horizon) * 0.9 + 0.002) * (0.75 + 1.2 * sun_glow * daylight);
		color = mix(color, dust_sky, clamp(dust * (0.75 + 0.25 * (1.0 - eye.y)), 0.0, 1.0));
		// Lightning: the whole sky lights up for a moment.
		color += vec3(0.55, 0.6, 0.75) * flash * (0.12 + 0.6 * pow(max(dot(eye, normalize(flash_direction)), 0.0), 2.0));
		COLOR = color * exposure;
	}
}
