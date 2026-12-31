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
// By moonlight, the light diffused through broken cloud: real cloud passes
// light on through kilometres of itself (diffusion), which the light march's
// octaves lose in thick cloud. Night photographs show moonlit cumulus a soft
// blue-grey all through, with bright rims towards the moon; 0 leaves the
// bodies dark. Artistic in strength, like moon_share; nothing by day, and
// overcast decks keep their own diffused light.
uniform float moon_cloud_glow = 0.2;
// Light of the sun after the air at the camera (its color), from the CPU.
uniform vec3 sun_transmittance = vec3(1.0);
uniform float mie_scale = 1.0;
uniform float ozone_scale = 1.0;
uniform float altitude = 800.0;
uniform int atmosphere_steps = 16;
uniform float sun_size = 0.0093;
uniform float moon_size = 0.0091;
uniform vec4 ground_albedo : source_color = vec4(0.42, 0.33, 0.24, 1.0);
// The night sky's own glow (airglow, starlight, the far towns), as linear
// radiance like the rest of the sky. Skyforge hands it over as a Vector4,
// which Godot passes as it is: a Color would be read as sRGB, with or
// without a colour hint, and darkened more than tenfold.
uniform vec4 night_color = vec4(0.0035, 0.0055, 0.013, 1.0);
uniform float star_brightness = 1.0;
// The Milky Way's brightness: 1 as long exposures show it under a dark sky,
// its brightest star clouds several times the night's glow; lower for a sky
// lit by towns, or for the fainter band the eye sees.
uniform float milky_way_brightness = 1.0;
// From world space to the turning sky's own: x towards right ascension 0h,
// y towards 6h, z the celestial north pole. The stars and the Milky Way are
// fixed in it, so they wheel about the pole through the night.
uniform mat3 star_frame = mat3(1.0);
// Aurora, 0 to 1: curtains of light in the dark sky.
uniform float aurora : hint_range(0.0, 1.0) = 0.0;
uniform float exposure = 1.0;
// A polarizing filter on the camera, 0 to 1: the clear sky 90 degrees from the
// sun is strongly polarized and the filter darkens it to a deep blue; near the
// sun, near the horizon and in haze little changes. Only what the eye sees:
// the light the sky throws on the scene stays the same.
uniform float polarizer : hint_range(0.0, 1.0) = 0.0;
// Sky radiance at the zenith and the horizon now, from the CPU (cloud ambient).
uniform vec3 sky_zenith = vec3(0.1, 0.2, 0.4);
uniform vec3 sky_horizon = vec3(0.3, 0.35, 0.4);

// Clouds.
uniform sampler3D cloud_shape : repeat_enable, filter_linear;
uniform sampler3D cloud_detail : repeat_enable, filter_linear;
uniform sampler2D cloud_map : repeat_enable, filter_linear;
// The same map with mipmaps, for the cirrus: its fine fibres would shimmer
// far off without them. (Not for the marches: a loop that may break has no
// screen derivatives to pick a mipmap by.)
uniform sampler2D cirrus_map : repeat_enable, filter_linear_mipmap;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.3;
uniform float cloud_density : hint_range(0.0, 1.0) = 0.5;
// 1 heaped cumulus, 0 a flat layer.
uniform float cloud_puff : hint_range(0.0, 1.0) = 1.0;
uniform float cloud_bottom = 1500.0;
uniform float cloud_top = 4500.0;
// The cloud noise is read at p + cloud_offset (metres), so a cloud is drawn
// at its place in the noise less the offset. Skyforge moves x and z against
// the wind aloft (wind_direction, below), so the clouds drift with it, and y
// down, so the noise rises through them and they boil up as they change. It
// wraps y at 100 km, a whole number of periods of every noise that reads it,
// so nothing steps there and y stays small.
uniform vec3 cloud_offset = vec3(0.0);
// The wind at the clouds' height, a unit vector on the ground plane: the
// clouds drift and lean, the storm towers' anvils reach and the far rain
// slants along it. Skyforge veers it with the hour, as it veers the wind
// near the ground, but gives it none of that wind's gusts.
uniform vec2 wind_direction = vec2(1.0, 0.0);
// The clouds' lives (Skyforge builds and sets these; see cloud_life_at()).
// Where its life is high a cumulus forms and grows; where it falls the cloud
// thins and evaporates; each place has its own times, a few minutes long.
uniform sampler3D cloud_life : repeat_enable, filter_linear;
// x: the time in loops of the life (0 to 1, wrapping); y: the texture's mean
// and z: one over its spread, which turn a texel into a life of mean 0 and
// spread 1; w: how far the tops lag the base, in loops a layer height.
uniform vec4 cloud_life_time = vec4(0.0, 0.5, 6.0, 0.0);
// How the life moves the cloud shape: x the gain (0: no life), y and z the
// scale and offset that keep the shape's mean and spread, and with them the
// mean cover; w how much wispier a dying cloud gets.
uniform vec4 cloud_life_mix = vec4(0.0, 1.0, 0.0, 0.0);
uniform int cloud_steps = 64;
uniform int cloud_light_steps = 6;
// How far fair-weather cumulus reach, and the cheap stand-ins for the cloud
// layer: its shadows in the air and the ambient cubemap's clouds. Under
// broken or thick cloud the layer's own march, and the check for cloud
// before the sun, run on to its horizon (layer_reach).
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
// How rough the underside of rain and storm cloud is, 0 to 1: lobes and
// rolls on its base, lit unevenly from the sun's side. Artistic in strength,
// tuned by eye against storm photographs; 0 turns it off (set by Skyforge).
uniform float storm_relief : hint_range(0.0, 1.0) = 1.0;
// Towering storm clouds (cumulonimbus): how many, and the highest tops.
uniform float towers : hint_range(0.0, 1.0) = 0.0;
uniform float tower_top = 13000.0;
// The storm towers' clock, in tower lives at pace 1 (0 to TOWER_LOOP, it
// wraps): each tower is born, grows, spreads its anvil and decays on it.
uniform float tower_clock = 0.0;
// Crepuscular rays: cloud shadows in the air (quality setting).
uniform bool crepuscular = true;
// A rainbow, 0 to 1: Skyforge sets it when the sun comes out after rain.
uniform float rainbow : hint_range(0.0, 1.0) = 0.0;
// Rain falling from the cloud base: grey shafts in the distance.
uniform float rain : hint_range(0.0, 1.0) = 0.0;
// Snowfall, 0 to 1, and how much far snow showers darken the low sky in
// moderate snow (a look).
uniform float snowfall : hint_range(0.0, 1.0) = 0.0;
uniform float snow_band : hint_range(0.0, 1.0) = 0.6;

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

// Length of the ray from p along s inside the sphere of radius r.
float inside_sphere(vec3 p, vec3 s, float r) {
	float b = dot(p, s);
	float disc = b * b - (dot(p, p) - r * r);
	if (disc <= 0.0) {
		return 0.0;
	}
	float q = sqrt(disc);
	return max(-b + q - max(-b - q, 0.0), 0.0);
}

// The ozone along a ray, in metres of the layer at its peak density: the
// layer from 10 to 40 km as a shell of half that density. Light that grazes
// the earth in twilight crosses hundreds of kilometres of it, and the ozone
// takes out its orange and green: the blue and violet of the blue hour.
float ozone_path(vec3 p, vec3 s) {
	return 0.5 * (inside_sphere(p, s, PLANET_R + 40000.0) - inside_sphere(p, s, PLANET_R + 10000.0));
}

// Light from s reaching p through the air: analytic, no loop. Rayleigh and
// Mie from the Chapman function; ozone from the ray's path through its layer.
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
	float depth_o = ozone_path(p, s);
	vec3 depth = RAYLEIGH_BETA * depth_r + vec3((MIE_SCATTER + MIE_ABSORB) * mie_scale * depth_m) + OZONE_BETA * ozone_scale * depth_o;
	return exp(-depth) * shadow;
}

// The crepuscular rays (cloud shadows in the air) and the sun behind cloud
// come after the clouds, whose density they look up.

// The residual twilight once the sun is down: blue light scattered many times
// high in the air, through the ozone, which the single scattering above
// misses. It keeps the blue hour blue and fades out by full night (sun 18
// degrees down). The script adds the same to its zenith and horizon.
vec3 twilight_glow(float sun_y) {
	float t = smoothstep(-0.31, -0.05, sun_y);
	return vec3(0.0006, 0.0016, 0.0068) * t * t;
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
// shaded: the sunlight that cloud shadows keep from the eye's ray, from
// sun_shafts(); zero for none.
// steps: the atmosphere's view samples (fewer for the ambient cubemap).
vec3 clear_sky(vec3 eye, vec3 sun, vec3 moon, vec3 camera, vec3 shaded, int steps) {
	vec3 sky = vec3(0.0);
	if (sun.y > -0.3) {
		vec3 by_sun = atmosphere(eye, sun, sun_illuminance, camera.y, steps);
		// Not in the last degrees above the horizon: there the ray runs tens
		// of km under the clouds and the far shadows show as hard blocks. The
		// shafts' march is finer than the sky's: never take off more than the
		// sky holds.
		by_sun = max(by_sun - shaded * sun_illuminance * smoothstep(0.0, 0.05, eye.y), by_sun * 0.1);
		sky += by_sun;
	}
	if (sun.y < -0.15 && moon.y > -0.1) {
		// Faded out as the moon goes down, before the gate: cut off there, the
		// warm glow low round a moon some 6 degrees down went out in one frame.
		float moon_e = sun_illuminance * moon_share * moon_illumination * smoothstep(-0.15, -0.3, sun.y)
				* smoothstep(-0.1, -0.06, moon.y);
		vec3 by_moon = atmosphere(eye, moon, moon_e, camera.y, max(steps / 2, 6));
		// The moonlit sky is the day's blue, far darker, and night photographs
		// show it a deep blue: tinted with the moonlight's blue (the clouds get
		// the same), at the same luminance. Greyed, over the near-grey night
		// glow, it would read teal. Skyforge adds the same to its zenith and
		// horizon.
		sky += by_moon * vec3(0.92, 1.0, 1.22);
	}
	float horizon_glow = pow(1.0 - clamp(eye.y, 0.0, 1.0), 3.0);
	return sky + night_color.rgb * (1.0 + horizon_glow * 1.5) + twilight_glow(sun.y) * (0.75 + 0.25 * max(eye.y, 0.0));
}

// --- clouds -------------------------------------------------------------------

float height_fraction(vec3 p) {
	return clamp((p.y - cloud_bottom) / (cloud_top - cloud_bottom), 0.0, 1.0);
}

// Storm towers (cumulonimbus): one at most in each cell of a coarse grid. A
// lumpy column of turrets, leaning downwind as it climbs and flaring out at
// the top into the anvil: a wine glass whose underside slopes up, its top flat
// under the tropopause, fanning out far downwind and a little upwind, thinning
// to a fibrous edge torn into strands; an overshooting dome above the updraft.
//
// On a stormy day (towers above 0.5) they grow towards supercells, the biggest
// most: an updraft over 10 km wide, a top pushing higher, an anvil fanning out
// some 45 km downwind and overhanging the updraft upwind, and a broad, flat
// base low down, reaching downwind over the rain.
const float TOWER_CELL = 60000.0;
const float TOWER_FAR = 110000.0;
// A tower's life, in fractions of it: grown by TOWER_GROWN, decaying from
// TOWER_DECAY.x, gone by TOWER_DECAY.y. TOWER_LOOP: the clock's wrap, in
// lives at pace 1; a multiple of 4, so every pace comes round whole (keep in
// step with Skyforge's _TOWER_LOOP).
const float TOWER_GROWN = 0.25;
const vec2 TOWER_DECAY = vec2(0.65, 0.97);
const float TOWER_LOOP = 16.0;

// The tower of one cell, if it has one. q: the drifting noise position; y: the
// real height in metres. Its centre lies at least 22.8 km inside the cell, and
// only its anvil reaches further.
//
// A tower grows as towers passes its cell's hash h.x: it starts 0.01 past it
// and is full 0.1 past it, and it shrinks back the same way. Towers are
// opaque, so they grow in size, not only in density: a cumulus forms out of
// nothing low in the layer and fills out; its rounded top climbs out of the
// layer to the full height as the column widens; then the anvil spreads, and
// last the dome rises out of it. A cell with h.x above 0.9 never has one, so
// at towers 1 every tower can grow full; at towers 0.01 none has any size.
//
// Each tower also lives its life on tower_clock: it is born out of clear air
// and grows as above by TOWER_GROWN of its life, stands mature under its
// anvil, then decays from TOWER_DECAY.x (see below) and is gone by
// TOWER_DECAY.y. Each cell has its own pace (0.75 to 1.5 lives a clock unit)
// and phase, from h, so neighbours are never in step, and each life brings a
// new tower, from k: another place in the cell, size, height and lumps.
float tower_in_cell(vec2 cell, vec3 q, float y, float shape) {
	vec3 h = hash33(vec3(cell, 7.0));
	float grow = clamp((towers - 0.01 - h.x) / 0.09, 0.0, 1.0);
	if (h.x > 0.9 || grow <= 0.0) {
		return 0.0;
	}
	vec2 g = fract(h.yz * vec2(13.7, 9.3) + h.zx * vec2(5.1, 7.9));
	float pace = (3.0 + floor(g.x * 3.999)) * 0.25;
	float lives = tower_clock * pace + g.y;
	float age = fract(lives);
	float decay = smoothstep(TOWER_DECAY.x, TOWER_DECAY.y, age);
	grow = min(grow, smoothstep(0.0, TOWER_GROWN, age));
	if (grow <= 0.0 || decay >= 1.0) {
		return 0.0;
	}
	// Each life's hash: h stepped on by a low-discrepancy sequence. The clock
	// wraps after a whole number of lives, TOWER_LOOP * pace, and the life it
	// wraps from counts as life 0 again, so the tower is the same on both
	// sides. Compared, not taken with mod(): a GPU may divide that number by
	// itself to just under 1, and the tower would jump to another one.
	float life = floor(lives);
	if (life > TOWER_LOOP * pace - 0.5) {
		life -= TOWER_LOOP * pace;
	}
	vec3 k = fract(h + life * vec3(0.7548777, 0.5698403, 0.4301597));
	float supercell = smoothstep(0.5, 1.0, towers) * mix(0.5, 1.0, k.z);
	float top = mix(tower_top * 0.75, tower_top, k.y) * (1.0 + 0.1 * supercell);
	// The young cloud's top lies about a third of the way up the layer; it
	// reaches the full height by grow 0.75.
	top = mix(mix(cloud_bottom, min(cloud_top, top), 0.35), top, smoothstep(0.0, 0.75, grow));
	float ht = (y - cloud_bottom) / (top - cloud_bottom);
	if (ht > 1.1) {
		return 0.0;
	}
	vec2 centre = (cell + 0.38 + 0.24 * k.yz) * TOWER_CELL;
	float radius = mix(2500.0, 4200.0, k.z) * (1.0 + 0.5 * supercell);
	// Decaying, the anvil spreads on downwind, and wider (b), as it thins, but
	// no further than the anvil of the biggest tower these towers make
	// (radius widest) reaches before it decays: tower_density() looks for a
	// tower only in its own cell and the one upwind, and a bigger anvil would
	// end in a straight line along a cell's edge.
	float widest = 4200.0 * (1.0 + 0.5 * smoothstep(0.5, 1.0, towers));
	float anvil_len = min(radius * (1.0 + 0.2 * decay), widest) * mix(4.0, 5.2, supercell);
	float anvil_r = min(radius * (1.0 + 0.4 * decay), widest);
	// The column widens from about half its radius as it climbs; the anvil
	// spreads from grow 0.5.
	float column = radius * mix(0.55, 1.0, smoothstep(0.1, 0.8, grow));
	float anvil = smoothstep(0.5, 1.0, grow);
	vec2 wind = normalize(wind_direction + vec2(1e-4));
	vec2 rel = q.xz - centre;
	float along = dot(rel, wind);
	float across = dot(rel, vec2(-wind.y, wind.x));
	float lean = ht * ht * column * 0.6;
	float flare = smoothstep(0.55, 0.97, ht) * anvil;
	float spread = flare * flare;
	// Until the anvil spreads, the top is rounded like the top of a cumulus.
	float over = max(ht - 0.65, 0.0) / 0.35;
	float cap = mix(sqrt(max(1.0 - over * over, 0.0)), 1.0, anvil);
	float column_r = column * (0.8 + 0.3 * ht) * max(cap, 0.02);
	float shift = anvil_len * 0.42 * spread;
	// A supercell's base spreads out downwind, low down, over its rain, as its
	// anvil spreads.
	float skirt = supercell * anvil * (1.0 - smoothstep(0.04, 0.25, ht));
	float x = along - lean - shift;
	// Upwind a supercell's anvil overhangs its updraft; an ordinary anvil
	// barely passes its column.
	float a = x < 0.0 ? column_r + mix(radius * 0.7 * spread, shift + radius * 0.3 * spread, supercell)
			: column_r + anvil_len * 0.55 * spread + radius * 1.3 * skirt;
	float b = column_r + anvil_r * 1.7 * flare + radius * 0.3 * skirt;
	float dist = length(vec2(x / a, across / b));
	// Far from column, anvil and dome: nothing to sample.
	if (dist > 1.5) {
		return 0.0;
	}
	// Turrets and smaller lumps on the column; the anvil smooth, combed into
	// fibres by the wind, which fan out as it spreads.
	float fan = 1.0 + max(along, 0.0) / anvil_len * 1.5;
	// They boil up the column six times as fast as the layer's noise rises
	// (q holds it once; whole periods in cloud_offset's wrap).
	vec3 rising = q + vec3(0.0, 5.0 * cloud_offset.y, 0.0);
	float turrets = texture(cloud_shape, rising * 0.00028 + k * 3.0).r;
	float small = texture(cloud_detail, rising * 0.0009 + k * 5.0).r;
	float fibres = texture(cloud_map, vec2(along * 0.00004, across / fan * 0.0004) + k.xy).r;
	float bump = mix((turrets - 0.5) * 0.55 + (small - 0.5) * 0.25 + (shape - 0.5) * 0.3,
			(fibres - 0.5) * 0.4 + (small - 0.5) * 0.1, flare);
	// While young the cloud is cut back from its edge inwards: at grow 0
	// nothing is left (the bumps reach only 0.55 below dist). It first shows
	// as a few small lumps near its middle, where the noise is deepest, and
	// fills out by grow 0.25.
	float body = smoothstep(1.0, 0.8, dist + bump + 1.6 * (1.0 - smoothstep(0.0, 0.25, grow)));
	body *= smoothstep(0.0, 0.02, ht) * smoothstep(1.0, 0.95, ht + (fibres - 0.5) * 0.03);
	// The anvil is thinner ice, thinner still far out, and its edge is torn
	// into strands: the cirrus it is turning into.
	body *= mix(1.0, mix(0.65, 0.3, smoothstep(0.2, 1.0, x / anvil_len)), flare);
	// Decaying, the column evaporates from its base up, raggedly along its
	// turrets, and its rain stops; the anvil above lives on, thinning. The
	// cut starts below the lowest turret (ht - 0.15), so nothing steps as the
	// decay begins, and ends above the column's top.
	if (decay > 0.0) {
		float cut = mix(-0.27, 1.15, smoothstep(0.2, 0.85, decay));
		body *= mix(smoothstep(cut, cut + 0.12, ht + (turrets - 0.5) * 0.3), 1.0, flare);
		body *= 1.0 - 0.6 * smoothstep(0.3, 1.0, decay);
	}
	float edge = spread * smoothstep(0.6, 0.95, dist);
	if (edge > 0.0) {
		float strands = texture(cloud_map, vec2(along * 0.0001, across / fan * 0.0012) + k.yz).r;
		body *= mix(1.0, smoothstep(0.65, 0.35, strands), edge);
	}
	// The overshooting dome above the updraft, near full height: it rises out
	// of the anvil's top and widens. Its radius is worked out without dividing
	// by dome_grow, which may be tiny, and kept to 1 m or more: smoothstep() is
	// undefined when its edges meet.
	float dome = 0.0;
	float dome_grow = smoothstep(0.75, 1.0, grow) * (1.0 - smoothstep(0.0, 0.3, decay));
	if (dome_grow > 0.0) {
		float dome_r = max(radius * 0.8 * sqrt(max(dome_grow * (dome_grow - (ht - 0.93) / 0.17), 0.0)), 1.0);
		dome = smoothstep(dome_r, dome_r * 0.7, length(rel - wind * (lean + radius * 0.25)) + (turrets - 0.5) * radius * 0.5 * dome_grow)
				* step(0.93, ht) * step(ht, 0.93 + 0.17 * dome_grow);
	}
	// Last the anvil fades out, before the life ends.
	return clamp(max(body, dome), 0.0, 1.0) * (1.0 - smoothstep(0.75, 1.0, decay));
}

// q: the drifting noise position; y: the real height in metres.
float tower_density(vec3 q, float y, float shape) {
	if (towers < 0.01 || y < cloud_bottom || y > tower_top * 1.25) {
		return 0.0;
	}
	vec2 cell = floor(q.xz / TOWER_CELL);
	float d = tower_in_cell(cell, q, y, shape);
	// High up, a long anvil reaches on downwind out of its own cell: look for
	// a tower half a cell upwind as well.
	if (y > tower_top * 0.55) {
		vec2 upwind = floor((q.xz - normalize(wind_direction + vec2(1e-4)) * (TOWER_CELL * 0.5)) / TOWER_CELL);
		if (any(notEqual(upwind, cell))) {
			d = max(d, tower_in_cell(upwind, q, y, shape));
		}
	}
	return d;
}

// Storm bases. Under a rain or thunderstorm cloud the base is not flat: the
// downdrafts and the cold air spreading out under them churn it into lobes
// and rolls a few hundred metres deep, with creases between. How rough: 0
// for a calm deck (overcast, snow), about half in steady rain, 1 in a
// thunderstorm.
float deck_roughness() {
	return smoothstep(0.3, 1.0, storm) * storm_relief;
}

// The deck's broad rolls, about a kilometre across, at a point of the
// drifting field laid flat (y 0). textureLod here and below: these run in
// loops that may stop early, where texture() cannot pick a level.
float deck_perlin(vec3 flat_q) {
	return textureLod(cloud_shape, flat_q * 0.0003 + 0.61, 0.0).g;
}

// How high a storm base rises at a point, 0 where a lobe hangs low to 1 in
// a crease: rounded cells some 700 m across, high at their rims, set on the
// rolls. The rolls also move the slice taken through the cells, so the
// cells do not repeat with their texture every 2 km.
float deck_rise(vec3 flat_q, float perlin) {
	vec3 uvw = vec3(flat_q.x * 0.0005, perlin * 0.8, flat_q.z * 0.0005) + 0.47;
	float cells = textureLod(cloud_detail, uvw, 0.0).r;
	return clamp(1.5 * cells * cells + 0.9 * (0.5 - perlin), 0.0, 1.0);
}

// How a storm base is lit across its relief, about 1 on average. The faces
// of the lobes turned towards the sun's side are brighter, those turned away
// darker, so the eye reads their shape. The slope averages out over the
// noise, so the deck as a whole keeps its brightness. Real storm bases show
// such relief, but so deep a cloud spreads the light from above all round:
// how much of the sun's side still shows is artistic (storm_relief).
// p: a point low in the deck; h: its height fraction; light_dir: towards the
// sun or the moon.
float deck_shade(vec3 p, float h, vec3 light_dir) {
	vec3 toward = vec3(light_dir.x, 0.0, light_dir.z) / max(length(light_dir.xz), 1e-4);
	// The point cloud_density_at() reads, drifted and leant the same way.
	vec3 q = p + cloud_offset - vec3(wind_direction.x, 0.0, wind_direction.y) * h * 900.0;
	vec3 here = vec3(q.x, 0.0, q.z);
	// Measured over 260 m, so the creases between the cells read soft, not
	// as the hard facets of the cell noise.
	vec3 side = here + toward * 260.0;
	float rise = deck_rise(here, deck_perlin(here));
	float rise_side = deck_rise(side, deck_perlin(side));
	// The slope of the base towards the light: metres up per metre across.
	float slope = (rise_side - rise) * 0.13 * (cloud_top - cloud_bottom) / 260.0;
	// Low lobes show it more than the creases between them. Both are taken
	// midway, where the slope is measured, so the mean stays near 1.
	return 1.0 + 0.6 * clamp(slope * 1.0, -1.0, 1.0) * mix(1.0, 0.5, 0.5 * (rise + rise_side));
}

// Overcast: a grey sky behind and between the ray-marched cloud, dark in a
// storm. It goes behind the clouds, so their bases still show. It lives
// here, before the march, which shades its share of a storm base.
vec3 overcast_sky(vec3 eye, vec3 light_color) {
	vec3 overcast = (sky_zenith * 0.6 + sky_horizon * 0.5 + light_color * 0.05) * (0.65 + 0.35 * eye.y) * 0.55 * mix(1.0, 0.3, storm);
	return mix(overcast, vec3(dot(overcast, vec3(0.2126, 0.7152, 0.0722))), 0.65);
}

// How much of that grey sky() mixes into the clouds, times their cover:
// under thick cloud the clouds themselves are darker than open sky.
float overcast_share(float eye_y) {
	return smoothstep(0.55, 1.0, cloud_coverage) * cloud_density * 0.35 * smoothstep(-0.04, 0.05, eye_y);
}

// The clouds' lives: the noise cloud_life read on a plane through it, square
// to (1, 1, 3), at the cloud's place (x, z), the plane sliding along (1, 1, 3)
// with the time. So each place's life rises and falls in its own time, with
// no drift, and comes round exactly when the time wraps at 1. LIFE_SCALE: the
// noise's periods a metre (8.3 km; its waves some 2 km across, a few cumulus;
// keep in step with Skyforge's _LIFE_SCALE). Higher up the time lags (w), so
// a cloud grows, and dies, from its base up. The life has mean 0 and spread 1,
// capped at LIFE_MOST (keep in step with Skyforge's _LIFE_MOST).
const float LIFE_SCALE = 0.00012;
const float LIFE_MOST = 2.0;
// Light samples within LIFE_REUSE metres of their view sample take its life;
// further ones (only HIGH and ULTRA reach so far), and all those of the
// storm towers' march, whose view samples read none, take the mean life, 0.
// So the light march reads no life. Neither is exact, and the two err
// opposite ways: the view sample lies in cloud, where the life is mostly
// higher than a little way off, which dims the light it gets; the mean life
// thins the far samples, which brightens it. In the demo the cumulus come
// out 2% darker on average than if each light sample read its own life (5%
// at most in a view, at a sun 12 and 40 degrees up), and the storm towers,
// where their light crosses the cumulus, as bright on average (4% at most
// in a frame).
const float LIFE_REUSE = 500.0;

float cloud_life_at(vec3 q, float h) {
	float time = cloud_life_time.x - cloud_life_time.w * h;
	vec3 uvw = vec3(q.x, q.z, -(q.x + q.z) / 3.0) * LIFE_SCALE + vec3(1.0, 1.0, 3.0) * time;
	return min((textureLod(cloud_life, uvw, 0.0).r - cloud_life_time.y) * cloud_life_time.z, LIFE_MOST);
}

// Density at a point (metres, world space). detail false skips the erosion
// (light rays); layer false leaves out the layer, only the storm towers.
// life: the cloud's life here (cloud_life_at()), or below -50 to read it
// here, which leaves it as read, for the light samples close by.
float cloud_density_lived(vec3 p, bool detail, bool layer, inout float life) {
	float h = height_fraction(p);
	// The tops lean downwind: higher up the noise is read further upwind, up
	// to 900 m at the top, so each shape is drawn further downwind. The storm
	// bases' relief (deck_shade), the towers' light in the march and the
	// sunlight Skyforge dims under the clouds read it the same way.
	vec3 q = p + cloud_offset - vec3(wind_direction.x, 0.0, wind_direction.y) * h * 900.0;
	vec3 flat_q = vec3(q.x, 0.0, q.z);
	// A storm base hangs in lobes (deck_rise), and the whole layer drapes
	// over them: lifted where the base rises, by up to 0.13 of the layer
	// (some 400 m).
	float perlin = 0.5;
	float rough = 0.0;
	float rise = 0.0;
	if (cloud_coverage > 0.7) {
		perlin = deck_perlin(flat_q);
		rough = layer ? deck_roughness() : 0.0;
		if (rough > 0.0) {
			rise = deck_rise(flat_q, perlin);
		}
	}
	float lift = 0.13 * rise * rough;
	float hl = (h - lift) / (1.0 - lift);
	// Cumulus: round base, towers tapering up. A flat layer: a band low down.
	float cumulus = smoothstep(0.0, 0.08, hl) * smoothstep(1.0, 0.45, hl);
	float stratus = smoothstep(0.0, 0.05, hl) * smoothstep(0.32, 0.12, hl);
	float profile = mix(stratus, cumulus, cloud_puff);
	float map = texture(cloud_map, q.xz * 0.00003).r;
	float local_cover = clamp(cloud_coverage * 1.25 * (0.7 + map * 1.1), 0.0, 1.0);
	vec4 shape_sample = texture(cloud_shape, q * 0.00011);
	float worley = 1.0 - texture(cloud_detail, q * 0.00007).r;
	float edge = worley * 0.45 - 0.1;
	// The cloud's life lifts its shape (a cloud forms and grows) or lowers it
	// (it thins and evaporates), blended so the shape keeps its mean and
	// spread, and the sky about its mean cover (cloud_life_mix). It is read
	// all through the layer: a test of where it could make cloud would save
	// reads, but costs the GPU more than they do.
	float shape = shape_sample.r;
	float dying = 0.0;
	if (layer && cloud_life_mix.x > 0.0) {
		if (life < -50.0) {
			life = cloud_life_at(q, h);
		}
		shape = (shape + cloud_life_mix.x * life) * cloud_life_mix.y + cloud_life_mix.z;
		dying = max(-life, 0.0);
	}
	float base = remap(shape, edge, 1.0, 0.0, 1.0);
	base = clamp(base, 0.0, 1.0) * profile;
	float d = clamp(remap(base, 1.0 - local_cover, 1.0, 0.0, 1.0), 0.0, 1.0);
	// The layer's own density, before the deck and the towers: a dying
	// cloud's wisps go with it (below).
	float own = d;
	// Under thick cover a deck of stratus closes the gaps: one lumpy sheet
	// low down, the towers rising out of it. Its top rises and falls over
	// kilometres, so its thickness, and the light that comes through, vary.
	// Its base hangs in lobes a few hundred metres deep, thicker and darker,
	// with paler gaps between, at two scales: the textured underside of a
	// rain or storm sky. Under a storm the base follows the deeper relief of
	// deck_rise, with a sharper edge.
	if (cloud_coverage > 0.7) {
		float swell = texture(cloud_shape, flat_q * 0.000035 + 0.3).r;
		float lobes = perlin * 0.65 + texture(cloud_detail, flat_q * 0.0011 + 0.2).r * 0.35;
		float deck_base = mix(0.12 * (1.0 - lobes), 0.015 + 0.13 * rise, rough);
		float deck_top = deck_base + mix(0.08, 0.45, smoothstep(0.3, 0.7, swell));
		float base_edge = mix(0.04, 0.025, rough);
		float deck_profile = smoothstep(deck_base, deck_base + base_edge, h) * smoothstep(deck_top, mix(deck_base, deck_top, 0.4), h);
		float lumps = clamp(remap(shape_sample.r, 0.25, 0.75, 0.3, 1.0), 0.0, 1.0) * mix(0.5, 1.0, lobes);
		d = max(d, smoothstep(0.7, 1.0, cloud_coverage) * deck_profile * lumps * (0.5 + 0.5 * cloud_density));
	}
	// Anvils: storm cloud spreads out near the top, coming in as the cover
	// closes (0.85 to 0.95; skipped below, where it is 0).
	if (cloud_coverage > 0.85) {
		d = max(d, cloud_density * cloud_density * smoothstep(0.8, 0.95, h) * smoothstep(1.0, 0.96, h) * map * cloud_puff * smoothstep(0.85, 0.95, cloud_coverage));
	}
	// Only the layer lives between cloud_bottom and cloud_top; towers rise out.
	d *= step(p.y, cloud_top) * step(cloud_bottom, p.y) * (layer ? 1.0 : 0.0);
	d = max(d, tower_density(q, p.y, shape_sample.r));
	if (d <= 0.0) {
		return 0.0;
	}
	if (detail) {
		// The fine noise boils up through the cloud four times as fast as the
		// shape rises (q holds the rise once; whole periods in the wrap).
		vec3 boiling = q + vec3(0.0, 3.0 * cloud_offset.y, 0.0);
		vec3 curl = vec3(texture(cloud_shape, boiling * 0.0007).gb - 0.5, 0.0).xzy * 250.0;
		float fine = texture(cloud_detail, (boiling + curl) * 0.0012).r;
		// Wispy at the bottom, billowy at the top; a dying cloud goes wispy
		// as it evaporates, by the layer's own share of the density: a tower
		// or the deck about it keeps its edges.
		dying *= clamp(own / max(d, 1e-4), 0.0, 1.0);
		float billow = clamp(h * 4.0, 0.0, 1.0) * clamp(1.0 - cloud_life_mix.w * dying, 0.4, 1.0);
		float erode = mix(1.0 - fine, fine, billow) * 0.45;
		// Towers keep firmer edges than fair-weather cumulus.
		erode *= p.y > cloud_top ? 0.7 : 1.0;
		d = clamp(remap(d, erode, 1.0, 0.0, 1.0), 0.0, 1.0);
	}
	return d * (0.4 + 1.8 * cloud_density);
}

// The same, reading the life here.
float cloud_density_at(vec3 p, bool detail, bool layer) {
	float life = -100.0;
	return cloud_density_lived(p, detail, layer, life);
}

// How far a ray of elevation sine e goes before it has climbed rise metres
// above the eye over the curving earth, which drops away by t*t/2R as in the
// march. Low down it climbs far sooner than over a flat world: on the horizon
// it meets a base 1.5 km up some 140 km out, where a flat world never gets
// there.
float climb_distance(float rise, float e) {
	if (rise <= 0.0) {
		return 0.0;
	}
	// The root of e*t + t*t/2R = rise, in the form that keeps its precision.
	return 2.0 * rise / (e + sqrt(e * e + 2.0 * rise / PLANET_R));
}

// How far the layer is marched. Broken, overcast and storm cloud runs on to
// its horizon: as far as a level ray goes before the earth has curved away by
// the layer's top, some 240 km for a top 4.5 km above the eye. Fair-weather
// cumulus ends at cloud_far, an artistic choice: such fields are patchy, and
// photographs of fair days mostly show a hazy strip of clear sky along the
// horizon, in which a low sun sets. Between the two the reach follows the
// cover, so a sky that clouds over draws its clouds out towards the horizon.
// Never less than cloud_far, for an eye up near the top.
float layer_reach(float eye_y) {
	float horizon = max(sqrt(2.0 * PLANET_R * max(cloud_top - eye_y, 0.0)), cloud_far);
	return mix(cloud_far, horizon, smoothstep(0.4, 0.6, cloud_coverage));
}

// Ray-marched clouds: rgb is the light they send to the eye, a is how much
// they hide what lies behind (1 - transmittance).
// The march covers heights bottom to top and distances t_start to t_end;
// layer false marches only the storm towers.
vec4 march_clouds(vec3 origin, vec3 eye, vec3 light_dir, vec3 light_color, float jitter, float bottom, float top,
		int steps, float t_start, float t_end, bool layer, vec3 behind) {
	// A ray a little below the level still meets the layer far off: the layer
	// curves down with the earth, below the eye's level. Not below the sky's
	// own ground, though (atmosphere(), which lies altitude below the
	// scene's): no cloud is drawn over it.
	float lowest = min(sqrt(2.0 * max(altitude + max(origin.y, 0.0), 1.0) / PLANET_R), 0.02);
	if (eye.y < -lowest || (cloud_coverage < 0.005 && towers < 0.01)) {
		return vec4(0.0);
	}
	// Where the ray enters and leaves the slab of heights, over the curving
	// earth as the samples lie. Taken flat, the march began late for a low ray
	// and never reached the layer near the horizon.
	float t0 = max(climb_distance(bottom - origin.y, eye.y), t_start);
	float t1 = min(climb_distance(top - origin.y, eye.y), t_end);
	if (t1 <= t0) {
		return vec4(0.0);
	}
	// By moonlight the light diffused through broken cloud is lifted, see
	// moon_cloud_glow. The lift comes in as sky() turns the light to the
	// moon, and it shows as the moon's light comes in with the moonlit sky
	// as the twilight fades: until then the eye is still open far, and the
	// lift would show many times too bright. By then the light has turned to
	// the moon, so moon_lean below leans the lift towards it.
	// A deck has its own diffused light below, so it is left out where that
	// takes over.
	float moon_lift = moon_cloud_glow * smoothstep(-0.1, -0.15, normalize(sun_direction).y)
			* (1.0 - smoothstep(0.6, 1.0, cloud_coverage));
	// A ray that meets the layer far off, within a degree or two of the
	// horizon, sees it through so much air that most of its own light and
	// detail are lost: down to a quarter of the steps does there, row by row,
	// which pays for marching the layer on to its horizon. The towers' march
	// starts far out by design, and keeps its steps.
	int march_steps = layer ? int(mix(float(steps), float(max(steps / 4, 8)), smoothstep(40000.0, 90000.0, t0))) : steps;
	// Empty-space skipping: long steps through clear air, then short ones
	// from just before the first cloud met, back to long after a stretch of
	// clear air again. The loop budget is twice the step count.
	float coarse = (t1 - t0) / float(march_steps);
	float fine_len = clamp(coarse * 0.25, 40.0, 250.0);
	float step_len = coarse;
	float t = t0 + coarse * jitter;
	int empty_run = 0;
	float transmittance = 1.0;
	vec3 light = vec3(0.0);
	float c = dot(eye, light_dir);
	float moon_lean = mix(1.0, 4.0 * PI * hg(c, 0.4), 0.5);
	// Strong forward scattering (silver lining) plus a little backscatter.
	float phase0 = mix(hg(c, 0.65), hg(c, -0.3), 0.25);
	float phase1 = mix(hg(c, 0.32), hg(c, -0.15), 0.25);
	float phase2 = mix(hg(c, 0.16), hg(c, -0.08), 0.25);
	// A storm cloud is far taller than the slab marched here: less light
	// reaches its underside, from the sun and from the sky.
	float storm_depth = mix(1.0, 0.4, storm);
	light_color *= storm_depth;
	vec3 ground_ambient = sky_horizon * ground_albedo.rgb * 0.6;
	// Under a thick deck the light inside the cloud has scattered many times:
	// grey, not the blue of the open sky.
	vec3 sky_ambient = mix(sky_zenith, vec3(dot(sky_zenith, vec3(0.2126, 0.7152, 0.0722))), smoothstep(0.55, 1.0, cloud_coverage) * 0.8);
	// Extinction per metre at density 1. Cumulus is dense (visibility inside
	// some 30 m), which gives the crisp, sunlit edges; the light march keeps
	// the gentler value, standing in for the light that scatters many times.
	const float SIGMA = 0.024;
	const float SIGMA_LIGHT = 0.012;
	float first_hit = -1.0;
	// A storm base: how its relief is lit (deck_shade), averaged over the
	// samples by how much each one shows.
	float rough = layer && cloud_coverage > 0.7 ? deck_roughness() : 0.0;
	float shade_sum = 0.0;
	float shade_weight = 0.0;
	for (int i = 0; i < march_steps * 2; i++) {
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
		// Level of detail: the fine erosion only within 30 km. The life read
		// here serves the light samples close by. The storm towers' march
		// (layer false) reads none, and its light samples take the mean life.
		float life = layer ? -100.0 : 0.0;
		float d = cloud_density_lived(p, t < 30000.0, layer, life);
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
				float ahead = travelled - reach * 0.5;
				// Close by, the view sample's life; further on, the mean life
				// (see LIFE_REUSE).
				float light_life = ahead < LIFE_REUSE ? life : 0.0;
				depth += cloud_density_lived(p + light_dir * ahead, j < 2, true, light_life) * reach;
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
			// A storm tower is kilometres of cloud: sunlight diffuses all through
			// it, so its shadow side is a soft grey, not the sky's blue. That light
			// comes in at the sunlit top and flanks, and less of it reaches down
			// through the cloud the lower it is: the column greys downwards, and
			// its base, under it all, is dark.
			float in_tower = p.y > cloud_top ? 1.0 : 0.0;
			if (in_tower < 1.0 && towers > 0.01 && d > 0.3) {
				float h_here = height_fraction(p);
				// The point cloud_density_at() reads.
				vec3 q_here = p + cloud_offset - vec3(wind_direction.x, 0.0, wind_direction.y) * h_here * 900.0;
				in_tower = smoothstep(0.2, 0.8, tower_density(q_here, p.y, 0.5));
			}
			if (in_tower > 0.0) {
				float up = clamp((p.y - cloud_bottom) / max(tower_top * 0.8 - cloud_bottom, 1.0), 0.0, 1.0);
				sun_light += in_tower * (0.35 + 0.6 * exp(-od * 0.05)) * mix(0.08, 1.0, smoothstep(0.0, 0.7, up));
			}
			// By moonlight, the light diffused all through the cloud (see
			// moon_lift). It fades slowly with depth, as diffusion does, not as
			// Beer's law. The octaves above carry the light through the first few
			// optical depths, the thin edges and the rims; this takes over where
			// they die out. So the bodies glow a soft blue-grey and the rims stay
			// as they were. Light diffusing through cloud still leans forward,
			// a broad glow tens of degrees round the moon: the bodies towards it
			// are brighter, those away from it darker (a lobe whose mean is 1).
			sun_light += moon_lift * (1.0 - exp(-od * 0.25)) / (1.0 + 0.2 * od) * moon_lean;
			float h = height_fraction(p);
			// Ambient: sky light from above, ground light from below, less deep inside.
			vec3 ambient = mix(ground_ambient, sky_ambient, h * 0.8 + 0.2) * exp(-d * 0.6) * storm_depth;
			// Deep in a thick deck the sky's light is shut out from above too.
			ambient *= mix(1.0, exp(-od * 0.065), smoothstep(0.6, 1.0, cloud_coverage));
			// Above the layer (the storm towers) the shadow side gets less sky.
			float ambient_share = p.y > cloud_top ? 0.3 : 0.25 + 0.35 * h;
			vec3 scattered = light_color * sun_light + ambient * ambient_share;
			float sigma = d * SIGMA;
			float absorb = exp(-sigma * step_len);
			// A sample behind 90% opacity hardly shows: it is left out.
			if (rough > 0.0 && transmittance > 0.1) {
				float weight = transmittance * (1.0 - absorb);
				float shade = 1.0;
				if (h < 0.3) {
					shade = deck_shade(p, h, light_dir);
				}
				shade_sum += weight * shade;
				shade_weight += weight;
			}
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
	// The aureole: thin cloud before the sun or the moon diffracts its light
	// into a narrow, bright glow some degrees round it, far brighter than the
	// forward lobe above. It is strongest through cloud of optical depth about
	// 1; thick cloud diffuses it away. It is the cloud's own light, from its
	// own depth, so the air and the fades below dim it with the rest. The
	// alpha sky() lays the clouds over with is no measure of depth: faded far
	// off, soft at the edges, and the cirrus and the rain counted in.
	float tau = -log(max(transmittance, 0.01));
	light += light_color * 0.4 * hg(c, 0.95) * tau * exp(-tau) * smoothstep(0.99, 0.95, alpha);
	// Aerial perspective: distant clouds sink into the air before them.
	float distance = first_hit > 0.0 ? first_hit : t0;
	// The air before them hides them into the sky that lies behind (at sunset
	// the glow, not one horizon colour), so they fade out, never darken. Only
	// their light fades into that sky: they still hide what lies beyond them,
	// the stars, the moon and the sun, as a cloud does. Fading their alpha
	// instead let a star or the moon shine through a thick cloud.
	// High up the air is thinner (scale height 8 km), and the haze, which lies
	// low (1.2 km), thinner still: a tower's top kilometres up is seen through
	// less of them than a low cloud as far away. Measured against the layer's
	// top, where the layer's own veil leaves off, so a tower's veil runs on
	// smoothly as it climbs out of the layer.
	float air_scale = 1.0 + 2.0 * haze;
	if (!layer) {
		vec2 rise = vec2(eye.y * distance + distance * distance * (0.5 / PLANET_R), cloud_top - origin.y);
		rise = max(vec2(rise.x, min(rise.x, rise.y)), vec2(1.0));
		vec2 thin_air = 8000.0 * (1.0 - exp(-rise / 8000.0)) / rise;
		vec2 thin_haze = 1200.0 * (1.0 - exp(-rise / 1200.0)) / rise;
		air_scale *= (thin_air.x + 2.0 * haze * thin_haze.x) / (thin_air.y + 2.0 * haze * thin_haze.y);
	}
	float air = 1.0 - exp(-distance * air_scale / 60000.0);
	// Seen from below the layer, the air before a far cloud lies in the
	// clouds' shade, lit by less of the moon than the open sky beyond, and the
	// night glow of the clear horizon, given off some 90 km up, lies behind
	// the cloud: so far clouds sink into a darker haze than the clear
	// horizon. Only by
	// moonlight: by day the crepuscular rays darken the near air, and the far
	// haze stays as bright as the clear horizon. Under thick cover sky_behind
	// has greyed that sky already.
	float shade_air = smoothstep(0.05, 0.85, cloud_coverage) * (1.0 - smoothstep(0.55, 1.0, cloud_coverage) * cloud_density)
			* smoothstep(-0.15, -0.3, normalize(sun_direction).y) * (1.0 - smoothstep(cloud_bottom, cloud_top, origin.y));
	float under = 1.0 - 0.65 * shade_air;
	light = mix(light, sky_horizon * under * alpha, air * 0.35);
	// Their own light dies away with the depth of air before them, to almost
	// nothing on the horizon, some 140 km of air out. Taking off a fixed three
	// quarters kept a quarter of it however far, and the far deck would stand
	// out of the haze along the horizon.
	light = mix(behind * under * alpha, light, pow(1.0 - air, 0.75));
	if (rough > 0.0 && shade_weight > 0.0) {
		// The relief fades into the air with distance; with the sun high, whose
		// light comes down evenly all round; and with no sun or moon up to show it.
		float shade = mix(1.0, shade_sum / shade_weight, rough * (1.0 - air) * length(light_dir.xz) * smoothstep(-0.1, 0.0, light_dir.y));
		// sky() then mixes the overcast grey into the cloud by k: shade that
		// share too, or the grey would wash the relief out. The grey is sky()'s,
		// from the light before storm_depth dimmed it.
		vec3 overcast = overcast_sky(eye, light_color / storm_depth);
		float k = overcast_share(eye.y) * alpha;
		light = max(light * shade + (shade - 1.0) * k / (1.0 - k) * overcast, vec3(0.0));
	}
	// Where the march ends the cloud itself fades out, with no edge: no air
	// does that. The towers' march ends at TOWER_FAR. Under broken or thick
	// cloud the layer's reaches past its horizon (layer_reach), so its fade
	// falls just below the horizon line, where the ground hides it;
	// fair-weather cumulus fade out by cloud_far, above a strip of clear sky.
	float fade = 1.0 - smoothstep(t_end * 0.7, t_end, distance);
	return vec4(light * fade, alpha * fade);
}

// Cirrus: a thin sheet far above, streaked along the wind and torn by a
// warped noise; lit mostly by forward scattering, so it glows near the sun and
// turns gold and pink at sunset.
//
// It is the farthest layer, at some 9 km, behind every lower cloud, and its
// look says so: fine fibres, a small fraction of a cumulus' size overhead;
// translucent ice that adds its light to the blue rather than hiding it (most
// of the blue is scattered by the air below the sheet, in front of it); dimmed
// and warmed by the air before it towards the horizon; and low down hidden by
// the far cumulus, which crowd together into a band there.
vec4 cirrus_layer(vec3 origin, vec3 eye, vec3 light_dir, vec3 light_color) {
	if (eye.y < 0.015 || cirrus < 0.005) {
		return vec4(0.0);
	}
	float t = (cirrus_height - origin.y) / eye.y;
	vec2 p = origin.xz + eye.xz * t + cloud_offset.xz * 1.6;
	// Low down the far cumulus hide it by their own alpha, as far as the
	// layer is marched (layer_reach): sky() lays the cirrus behind them.
	// Fibres (mares' tails): stretched along the prevailing wind, the one
	// skyforge.gd turns the wind from, but curled by two octaves of warp, so
	// no streak runs straight (a straight one would read as a contrail). The
	// frame stays put: it turns about the noise's origin, which drifts tens
	// of kilometres off within the hour, so turned with the wind it swept the
	// whole sheet across the sky at every gust and veer.
	vec2 along = normalize(vec2(1.0, 0.3));
	vec2 q = vec2(dot(p, along) * 0.35, dot(p, vec2(-along.y, along.x)));
	vec2 warp = vec2(texture(cirrus_map, q * 0.000018).r, texture(cirrus_map, q * 0.000018 + 0.5).r) - 0.5;
	q += warp * 8000.0;
	vec2 curl = vec2(texture(cirrus_map, q * 0.00009 + 0.21).r, texture(cirrus_map, q * 0.00009 + 0.73).r) - 0.5;
	q += curl * 1400.0;
	float big = texture(cirrus_map, q * 0.000045).r;
	float fine = texture(cirrus_map, q * 0.00022 + cloud_offset.y * 0.00001).r;
	// The fibres: a few hundred metres across, two octaves; the mipmaps
	// smooth them out far off.
	float hair = texture(cirrus_map, vec2(q.x * 0.0006, q.y * 0.0032)).r * 0.6 + texture(cirrus_map, vec2(q.x * 0.0013, q.y * 0.0075) + 0.37).r * 0.4;
	// Patchy: tufts that fray out, not even lines.
	float d = smoothstep(0.66 - cirrus * 0.22, 0.86, big * 0.65 + fine * 0.35) * mix(0.15, 1.0, smoothstep(0.38, 0.66, hair));
	d = smoothstep(0.0, 0.6, d) * (0.6 + cirrus * 0.4);
	// With much cirrus a thin, even veil (cirrostratus) spreads between the
	// streaks: the sheet that carries halos, ahead of a front.
	float veil_amount = smoothstep(0.6, 0.95, cirrus);
	float veil = veil_amount * 0.22 * (0.6 + 0.4 * big);
	d = max(d, veil);
	float c = dot(eye, light_dir);
	float phase = mix(hg(c, 0.75), hg(c, 0.1), 0.6) * 4.0 * PI;
	// The sun as it is up there: the sheet keeps it minutes after the ground
	// has lost it, and its last light is gold, then pink. It fades out as the
	// sun goes from 4 to 6 degrees down, before sky() turns the light to the
	// moon: the sheet low towards the sun still holds a little of it there.
	vec3 sun_dir = normalize(sun_direction);
	vec3 sheet_light = light_color;
	if (sun_dir.y > -0.1) {
		vec3 sheet = normalize(vec3(eye.x * t, PLANET_R, eye.z * t)) * (PLANET_R + altitude + cirrus_height);
		sheet_light = light_transmittance(sheet, sun_dir) * sun_illuminance * 0.09 * smoothstep(-0.1, -0.07, sun_dir.y);
	}
	vec3 light = sheet_light * phase * 0.5 + sky_zenith * 0.8;
	// The air between the eye and the sheet dims and warms its light; of the
	// sky's own light only the part scattered above the sheet lies behind it.
	vec3 depth = RAYLEIGH_BETA * 8000.0 * (1.0 - exp(-cirrus_height / 8000.0)) + vec3((MIE_SCATTER + MIE_ABSORB) * mie_scale * 1200.0 * (1.0 + 2.0 * haze));
	vec3 through = exp(-depth / max(eye.y, 0.05));
	float behind = exp(-cirrus_height / 8000.0) * dot(through, vec3(0.2126, 0.7152, 0.0722));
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
	float fade = smoothstep(0.015, 0.12, eye.y);
	float a = d * 0.55 * fade;
	// The halo shows all round in the even veil, not only in the streaks.
	float a_halo = max(d, veil_amount * 0.7) * 0.55 * fade;
	return vec4((light * a + sheet_light * halo * 0.45 * a_halo) * through, a * behind);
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
	// Storm towers rain far away: with towers about, look out to 70 km, not
	// 30 km. The samples keep the same spacing (20 steps to 70 km), so none
	// slides as towers changes; the range grows outward instead, as the first
	// towers grow (towers 0.01 to 0.11), and the last step counts only its
	// share. Without towers that is 15.6 steps to 30 km.
	float ratio = pow(70000.0 / near, 0.05);
	float far = mix(30000.0, 70000.0, smoothstep(0.01, 0.11, towers));
	float steps = 20.0 * log(far / near) / log(70000.0 / near);
	// Drizzle fades in from rain 0.01, where the check above skips the shafts.
	float falling = rain * smoothstep(0.01, 0.04, rain);
	// Less a little, so a rounding error at 20 steps adds no empty step.
	int count = int(ceil(steps - 0.001));
	for (int i = 0; i < count; i++) {
		float t = near * pow(ratio, float(i) + jitter);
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
		float density = shaft * falling;
		// Soft where it leaves the cloud base, and lost in the haze far off:
		// no hard-edged curtains standing on the horizon.
		density *= smoothstep(0.0, 900.0, cloud_bottom - p.y) * exp(-t * (1.0 + haze) / 30000.0);
		// Every storm tower rains from its base, wherever the weather is: a
		// heavy shaft kilometres wide, from the part of the base that also lies
		// a few kilometres upwind. So its upwind edge, under the rising air,
		// stays dry, and under a supercell the whole updraft does, its rain
		// falling further downwind. Dense, and seen far across the clear air
		// round the storm.
		float dry = mix(2000.0, 5000.0, smoothstep(0.5, 1.0, towers));
		vec2 upwind = q.xz - normalize(wind_direction + vec2(1e-4)) * dry;
		float under_tower = min(tower_density(vec3(q.x, 0.0, q.z), cloud_bottom + 300.0, 0.5),
				tower_density(vec3(upwind.x, 0.0, upwind.y), cloud_bottom + 300.0, 0.5));
		float storm_rain = smoothstep(0.05, 0.6, under_tower) * 2.0 * smoothstep(0.0, 250.0, cloud_bottom - p.y)
				* exp(-t * (1.0 + 2.0 * haze) / 60000.0);
		// The storm's rain hangs in its shadow, lit by the sky round it, not by
		// the sun: darker than rain under a lit sky. Under a storm deck that
		// light comes through the deck, darker still (Skyforge dims its fog
		// there the same).
		vec3 storm_shade = sky_horizon * 0.4 * mix(1.0, 0.35, storm);
		vec3 shade = (veil * density + storm_shade * storm_rain) / max(density + storm_rain, 1e-6);
		density = (density + storm_rain) * mix(0.6, 1.0, streak) * 0.00012;
		float step_len = t * (ratio - 1.0) * min(steps - float(i), 1.0);
		float absorb = exp(-density * step_len);
		light += transmittance * shade * (1.0 - absorb);
		transmittance *= absorb;
	}
	return vec4(light, 1.0 - transmittance);
}

// The Milky Way along a direction c of the turning sky: the band of the
// galactic plane, wide and warm at the bulge round the centre, thin and cool
// away from it, made of lumpy star clouds cut by dust. crowd: how thick its
// faint stars are here, 0 to 1 (the star clouds, less what the dust hides).
const vec3 GALACTIC_POLE = vec3(-0.868, -0.198, 0.456);
// A fixed turn for the Milky Way's grain of faint stars (orthonormal).
const mat3 GRAIN_TURN = mat3(vec3(0.36, -0.8, 0.48), vec3(0.48, 0.6, 0.64), vec3(-0.8, 0.0, 0.6));
const vec3 GALACTIC_CENTRE = vec3(-0.055, -0.873, -0.484);

vec3 milky_way(vec3 c, out float crowd) {
	crowd = 0.0;
	float b = dot(c, GALACTIC_POLE);
	vec3 side = cross(GALACTIC_POLE, GALACTIC_CENTRE);
	float l = atan(dot(c, side), dot(c, GALACTIC_CENTRE));
	float centre = 0.5 + 0.5 * cos(l);
	float width = mix(0.11, 0.24, centre * centre);
	// Squares, not pow(): pow() of a negative number is undefined in GLSL.
	float across = b / width;
	float band = exp(-across * across);
	float bulge = exp(-b * b / 0.02 - l * l / 0.25);
	if (band + bulge < 0.003) {
		return vec3(0.0);
	}
	// Star clouds: soft lumps at two scales, from the smooth noise (the cell
	// noise would draw cells).
	float clouds = texture(cloud_shape, c * 2.4).r * 0.65 + texture(cloud_shape, c * 6.5 + 0.3).r * 0.35;
	float stars = band * smoothstep(0.32, 0.72, clouds) * mix(0.5, 1.0, centre) + bulge;
	// Dust, as its depth along the ray, in the thin disc close to the plane;
	// a warp swirls it, so its edges are ragged like smoke. The Great Rift, a
	// broad dark lane wandering down the middle from the centre a third of
	// the way round; dark clouds with sharp edges, in thinner dust that
	// browns the light round them; and thin lanes reaching out from them
	// (where a noise crosses its middle value: lines that wind, not the rings
	// of a cell noise).
	float n1 = texture(cloud_shape, c * 3.1 + 0.17).r - 0.5;
	float n2 = texture(cloud_shape, c * 3.1 + 0.53).r - 0.5;
	vec3 cw = c + (GALACTIC_POLE * n1 + side * n2) * 0.12;
	float rift = smoothstep(0.075, 0.012, abs(b - 0.015 + n1 * 0.16)) * smoothstep(-0.6, 0.1, l) * smoothstep(1.8, 0.7, l);
	float lumps = texture(cloud_shape, cw * 6.0 + 0.41).r;
	float clumps = smoothstep(0.46, 0.74, lumps) * 1.1 + smoothstep(0.4, 0.62, lumps) * 0.3;
	float lanes = smoothstep(0.9, 0.98, 1.0 - abs(texture(cloud_shape, cw * 10.0 + 0.77).r * 2.0 - 1.0)) * smoothstep(0.42, 0.52, lumps);
	float in_disc = b / (width * 0.7);
	float depth = (rift * 2.4 + clumps + lanes * 0.6) * exp(-in_disc * in_disc);
	// Dust dims blue light more than red (about as one over the wavelength):
	// starlight through thin dust turns gold and brown, through thick dust it
	// is gone.
	vec3 through = exp(-depth * vec3(0.78, 1.0, 1.28));
	// Old stars, warm and golden round the centre, whiter far from it; with
	// them the pink of glowing hydrogen, as long exposures show it: faint
	// over the star clouds, bright in knots close to the plane (the emission
	// nebulae), most towards the centre.
	vec3 starlight = mix(vec3(0.94, 0.86, 0.9), vec3(1.0, 0.84, 0.72), centre * centre) * stars;
	float near_plane = b / 0.035;
	float knots = smoothstep(0.64, 0.78, texture(cloud_shape, c * 9.0 + 0.62).r) * exp(-near_plane * near_plane);
	float hydrogen = (band * smoothstep(0.3, 0.6, clouds) * 0.3 + knots * 0.9) * (0.4 + 0.6 * centre);
	// A bright aurora lights the whole sky: the faint band is lost in its glow.
	float seen = 1.0 - 0.65 * aurora;
	crowd = clamp(stars * through.g, 0.0, 1.0) * seen;
	// The glow between the stars stays faint, as in long exposures: its
	// brightest star clouds several times the night's glow. Much of the
	// band's light comes from the faint stars drawn over it (crowd).
	return (starlight + vec3(1.0, 0.3, 0.45) * hydrogen) * through * 0.032 * milky_way_brightness * seen;
}

// Aurora: curtains 90 to 350 km up, hanging along wavy lines to the north
// that fold and drift. Green from a sharp lower edge (oxygen, 557.7 nm),
// brightest in a band just above it and fading up the rays; red high up
// (oxygen, 630 nm), a violet fringe at the very foot (nitrogen). The rays
// follow the field lines, which dip some 77 degrees towards the pole: a
// curtain leans south as it rises, and its rays point up to the magnetic
// zenith, some 13 degrees south of the zenith. A ray of the eye lights up
// where it crosses a curtain, by the height it crosses at: that draws the
// sharp foot and the rays, with no volume to march.
float aurora_line(float x, float k) {
	float tm = TIME * 0.015;
	// Slanting across the north, so it sweeps from near to far in the view;
	// a long bend, waves some 500 km long and folds some 190 km apart, which
	// in places run steeply towards the eye. Tighter folds would fall between
	// the steps of the march. Read at level 0: a march has no screen
	// derivatives to pick a mipmap by.
	return 330000.0 + k * 120000.0 + x * (0.35 - 0.6 * k)
			+ 80000.0 * sin(x / 300000.0 + tm + k * 2.1)
			+ 40000.0 * sin(x / 80000.0 - tm * 1.7 + k * 4.0)
			+ 16000.0 * sin(x / 30000.0 + tm * 3.1 + k * 1.3)
			+ 24000.0 * (textureLod(cloud_map, vec2(x / 500000.0 + tm * 0.2, 0.31 + k * 0.37), 0.0).r - 0.5);
}

// The field lines' lean: cot 77 degrees, metres south per metre up.
const float AURORA_LEAN = 0.23;

// Which side of curtain k a point lies on, in metres, positive beyond it:
// p from the planet's centre, h its height. The curtain leans south with the
// field lines as it rises.
float aurora_side(vec3 p, float h, float k) {
	return -p.z - aurora_line(p.x, k) + (h - 100000.0) * AURORA_LEAN;
}

vec3 aurora_light(vec3 camera, vec3 eye, int steps) {
	if (aurora < 0.01 || eye.y < -0.03) {
		return vec3(0.0);
	}
	vec3 o = vec3(0.0, PLANET_R + altitude + max(camera.y, 0.0), 0.0);
	vec3 light = vec3(0.0);
	for (int k = 0; k < 2; k++) {
		float kf = float(k);
		float before = 0.0;
		float h_before = 0.0;
		float x_before = 0.0;
		for (int i = 0; i <= steps; i++) {
			float f = float(i) / float(steps);
			float h = 88000.0 + 270000.0 * f * f;
			vec3 p = o + eye * exit_distance(o, eye, PLANET_R + altitude + h);
			float side = aurora_side(p, h, kf);
			if (i > 0 && side * before < 0.0) {
				// The folds bend the line within a step: test the first guess and
				// interpolate again in the half that holds the crossing, or the
				// foot and the rays zigzag where the sheet is seen obliquely.
				float w = before / (before - side);
				float hm = mix(h_before, h, w);
				float t_mid = exit_distance(o, eye, PLANET_R + altitude + hm);
				vec3 pm = o + eye * t_mid;
				float sm = aurora_side(pm, hm, kf);
				float hc = hm;
				float xc = pm.x;
				if (sm * before < 0.0) {
					float w2 = before / (before - sm);
					hc = mix(h_before, hm, w2);
					xc = mix(x_before, pm.x, w2);
				} else {
					float w2 = sm / (sm - side);
					hc = mix(hm, h, w2);
					xc = mix(pm.x, p.x, w2);
				}
				// A pixel covers more of a curtain that is far off or seen
				// obliquely: its fine noise is read blurrier there, so the far,
				// receding stretches do not shimmer. Only half the estimate: a sky
				// shader does not know the field of view, and near the edges of
				// the frame a pixel spans a smaller angle.
				float line_slope = (aurora_line(xc + 2000.0, kf) - aurora_line(xc - 2000.0, kf)) / 4000.0;
				float facing = abs(dot(eye, vec3(-line_slope, AURORA_LEAN, -1.0)));
				float blur = 0.5 * log2(max(t_mid / max(facing, 0.1) / 360000.0, 1.0));
				// The lower border wanders between some 100 and 112 km along the
				// curtain (harder electrons reach deeper), so the foot waves, in
				// broad, smooth swells: seen from hundreds of km, finer wander
				// draws a jagged ridge, like mountains.
				float wander = textureLod(cirrus_map, vec2(xc / 600000.0 + TIME * 0.0006, 0.83 + kf * 0.29), 5.0).r;
				float above = hc - mix(100000.0, 112000.0, smoothstep(0.25, 0.75, wander));
				// Rays a few km apart with finer striations in them, drifting
				// along the curtain at about 1 km/s and flickering; brighter and
				// dimmer stretches. The fine noise comes from the mipmapped map,
				// blurred to about a half-res pixel.
				float ray = smoothstep(0.3, 0.8, textureLod(cirrus_map, vec2(xc / 40000.0 + TIME * 0.03, 0.13 + kf * 0.4 + TIME * 0.004), 3.2 + blur).r);
				float fine = smoothstep(0.35, 0.65, textureLod(cirrus_map, vec2(xc / 15000.0 + TIME * 0.08, 0.7 + kf * 0.3), 4.5 + blur).r);
				float along = 0.35 + 0.9 * smoothstep(0.3, 0.7, textureLod(cloud_map, vec2(xc / 600000.0 + TIME * 0.001, 0.52 + kf * 0.21), 0.0).r);
				// Green: a sharp foot, the brightest band in the 20 km above it,
				// only a little broken by the rays; above it the rays, fainter,
				// the bright ones reaching higher, and a faint glow between them.
				float foot = smoothstep(-4000.0, 2500.0, above);
				float band = exp(-max(above, 0.0) / 18000.0) * (0.9 + 0.45 * ray + 0.25 * fine);
				float tail = exp(-max(above, 0.0) / (20000.0 + 45000.0 * ray)) * (0.12 + ray) * (0.6 + 0.4 * fine);
				float green = foot * (band + 0.6 * tail);
				// Red tops the tallest rays, and is gone by the top of the march,
				// so it ends in no edge.
				float red = smoothstep(170000.0, 260000.0, hc) * smoothstep(358000.0, 270000.0, hc) * ray * ray;
				float violet = smoothstep(-7000.0, -2500.0, above) * (1.0 - foot);
				// A thin sheet seen edge-on glows brighter: a longer path in it.
				// The sheet turns with the folds of its line, and with irregular
				// pleats some tens of km apart, too small to move the foot.
				float slope = line_slope + 0.6 * cos(xc / 8000.0 + wander * 4.0 + TIME * 0.15 + kf * 2.0);
				float edge_on = 1.0 / max(abs(dot(eye, normalize(vec3(-slope, AURORA_LEAN, -1.0)))), 0.4);
				// The green line, 557.7 nm, lies on the yellow side of the
				// screen's green.
				light += (vec3(0.3, 1.0, 0.15) * green + vec3(1.0, 0.1, 0.32) * red * 0.25 + vec3(0.55, 0.2, 1.0) * violet * 0.12)
						* along * edge_on * (k == 0 ? 1.0 : 0.6);
			}
			before = side;
			h_before = h;
			x_before = p.x;
		}
	}
	return light * aurora * 0.05;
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

// --- crepuscular rays ---------------------------------------------------------

// Sunlight reaching a world point past the clouds, 1 full sun. A cheap look:
// the clouds' own density (no erosion) at three heights on the way up to the
// sun, low in the layer where cumulus are thickest; with a low sun that way
// runs tens of km through the layer. Only the clouds out to cloud_far cast
// shadows, so a sun seen in a gap lights the air before it; so does a low sun
// behind the far clouds, which the sky draws on to its horizon.
float cloud_shadow(vec3 wp, vec3 s, vec3 camera) {
	float y0 = max(wp.y, cloud_bottom);
	if (s.y < 0.02 || y0 >= cloud_top || (cloud_coverage < 0.02 && towers < 0.01)) {
		return 1.0;
	}
	// Under a closed deck no sunlight gets into the air below: no need to look.
	float closed = smoothstep(0.85, 0.95, cloud_coverage);
	if (closed >= 1.0) {
		return 0.1;
	}
	float depth = 0.0;
	for (int i = 0; i < 3; i++) {
		float y = mix(y0, cloud_top, 0.08 + 0.235 * float(i));
		vec3 p = wp + s * ((y - wp.y) / s.y);
		float drawn = 1.0 - smoothstep(cloud_far * 0.7, cloud_far, length(p.xz - camera.xz));
		depth += cloud_density_at(p, false, true) * drawn;
	}
	// A little light still comes through thin cloud and round its edges.
	return mix(mix(1.0, exp(-depth * 6.0), 0.9), 0.1, closed);
}

// Crepuscular rays: the sunlight the air along the eye's ray would scatter to
// the eye but for the clouds that shade it. The single scattering of
// atmosphere(), marched through the air below the cloud tops out to 60 km,
// counting only the shaded part; clear_sky() takes it off the sky. The lit air
// between the shadows reads as shafts fanning out from the sun (and meeting
// again at the point opposite), and the air before a cloud that hides the sun
// lies in its shadow, so that cloud stands darker against the glow. The haze
// lies low and throws its light forward, so the rays are strongest towards a
// low sun; away from it the blue of the high air, above every shadow, fills
// in between them: the shadows turn blue while the shafts stay gold.
vec3 sun_shafts(vec3 camera, vec3 eye, vec3 s, int steps) {
	// Below 1.15 degrees the shadows are not looked for: a ray to the sun
	// runs on for 75 km and more under the layer. The rays fade out on the
	// way down to there, so the sky's glow does not step as they go.
	if (!crepuscular || s.y < 0.02 || eye.y < 0.002 || camera.y >= cloud_top || (cloud_coverage < 0.02 && towers < 0.01)) {
		return vec3(0.0);
	}
	vec3 origin = vec3(0.0, PLANET_R + altitude + max(camera.y, 0.0), 0.0);
	float t_end = min((cloud_top - camera.y) / max(eye.y, 0.01), 60000.0);
	float c = dot(eye, s);
	float phase_r = 3.0 / (16.0 * PI) * (1.0 + c * c);
	float phase_m = cornette_shanks(c, 0.8);
	vec3 depth = vec3(0.0);
	vec3 shaded = vec3(0.0);
	float previous = 0.0;
	for (int i = 0; i < steps; i++) {
		// Closer together near the eye, where the haze is thickest.
		float t = t_end * pow((float(i) + 1.0) / float(steps), 1.6);
		float dt = t - previous;
		float mid = previous + dt * 0.5;
		previous = t;
		vec3 p = origin + eye * mid;
		vec3 d = densities(length(p) - PLANET_R);
		vec3 ext = extinction(d);
		depth += ext * (dt * 0.5);
		vec3 scatter = RAYLEIGH_BETA * d.x * phase_r + vec3(MIE_SCATTER * mie_scale * d.y * phase_m);
		// The same point among the clouds: far off it sits higher above the
		// curving ground, as in the cloud march.
		vec3 wp = camera + eye * mid;
		wp.y += mid * mid * (0.5 / PLANET_R);
		shaded += exp(-depth) * light_transmittance(p, s) * scatter * (1.0 - cloud_shadow(wp, s, camera)) * dt;
		depth += ext * (dt * 0.5);
	}
	return shaded * smoothstep(0.02, 0.04, s.y);
}

// How much of the sun's disk the cloud layer lets through along the eye's ray:
// the march's own density, over the curving earth out to the drawn distance,
// at full resolution. The clouds' alpha comes from the half-res pass, soft at
// their edges, and the march stops at 1%: the sun's disk, hundreds of times
// brighter than the sky, would glow through either, also through the far
// clouds a low sun sets behind. A heaped cloud before it hides it to the pixel.
float clouds_before_sun(vec3 origin, vec3 eye) {
	if (eye.y < -0.02 || (cloud_coverage < 0.005 && towers < 0.01)) {
		return 1.0;
	}
	float t_far = layer_reach(origin.y);
	float t0 = climb_distance(cloud_bottom - origin.y, eye.y);
	float t1 = min(climb_distance(cloud_top - origin.y, eye.y), t_far);
	if (t1 <= t0) {
		return 1.0;
	}
	const int STEPS = 24;
	float dt = (t1 - t0) / float(STEPS);
	float depth = 0.0;
	float first_hit = -1.0;
	for (int i = 0; i < STEPS; i++) {
		float t = t0 + dt * (float(i) + 0.5);
		vec3 p = origin + eye * t;
		p.y += t * t * (0.5 / PLANET_R);
		// Eroded near by, as the march draws it.
		float d = cloud_density_at(p, t < 30000.0, true);
		if (first_hit < 0.0 && d > 0.002) {
			first_hit = t;
		}
		depth += d * dt;
	}
	if (first_hit < 0.0) {
		return 1.0;
	}
	// The march's fade at its far end: a cloud the sky barely draws barely
	// hides the sun. 0.024 is the march's extinction per metre at density 1.
	float fade = 1.0 - smoothstep(t_far * 0.7, t_far, first_hit);
	return 1.0 - fade * (1.0 - exp(-depth * 0.024));
}

// --- sky ----------------------------------------------------------------------

// The sky behind the clouds as the composite lays them over it: through the
// polarizer, and greyed under thick cover. The half-res pass fades distant
// clouds into it, so the two must agree.
vec3 sky_behind(vec3 sky, vec3 eye, vec3 sun, vec3 light_color, bool polarize) {
	if (polarize && polarizer > 0.0 && sun.y > -0.1) {
		// Rayleigh's degree of polarization, about 0.75 at most in a clean
		// sky, less in haze and towards the horizon (multiple scattering).
		float c = dot(eye, sun);
		float degree = 0.75 * (1.0 - c * c) / (1.0 + c * c) * smoothstep(0.0, 0.35, eye.y) / (1.0 + 0.6 * haze + 0.3 * mie_scale);
		sky *= 1.0 - polarizer * degree * smoothstep(-0.1, 0.05, sun.y);
	}
	float grey = smoothstep(0.55, 1.0, cloud_coverage) * cloud_density;
	return mix(sky, overcast_sky(eye, light_color), grey * 0.9 * smoothstep(-0.04, 0.05, eye.y));
}

// The light on the clouds turning from a towards b by w, 0 to 1: along the
// great circle between them at an even pace. A little of the zenith in the
// way it sets out picks the circle through the zenith when b is opposite a
// (a must not point straight up); the last term takes out what that leaves,
// so the turn ends on b.
vec3 turn_light(vec3 a, vec3 b, float w) {
	float cos_ab = clamp(dot(a, b), -1.0, 1.0);
	vec3 way = normalize(b - a * cos_ab + (UP - a * a.y) * 0.001);
	vec3 end = a * cos_ab + way * sqrt(1.0 - cos_ab * cos_ab);
	float angle = acos(cos_ab) * w;
	return normalize(a * cos(angle) + way * sin(angle) + (b - end) * w);
}

void sky() {
	vec3 eye = EYEDIR;
	vec3 sun = normalize(sun_direction);
	vec3 moon = normalize(moon_direction);
	float moon_up = smoothstep(-0.05, 0.1, moon.y);
	float daylight = smoothstep(-0.12, 0.25, sun.y);
	float darkness = 1.0 - smoothstep(-0.2, 0.02, sun.y);
	// The light on the clouds. The sun's, held just above the horizon, goes
	// out with the air at the camera (sun_transmittance), some 2 degrees
	// down; the cirrus keeps its own a little longer (cirrus_layer()). The
	// moon's comes in with the moonlit sky (clear_sky()), as the sun goes
	// from 9 to 17 degrees down: switched on at once, it lit the clouds far
	// brighter than the twilit sky behind them. In between, 6 to 9 degrees
	// down, the light turns from the sun to the moon while none falls on the
	// clouds, so what follows its direction alone never steps: the light
	// march's depth in the ambient under thick cloud, and a storm base's
	// relief. The sun's share ends with the turn, whatever sun_transmittance
	// holds.
	vec3 sun_light_dir = normalize(vec3(sun.x, max(sun.y, 0.02), sun.z));
	float to_moon = smoothstep(-0.1, -0.15, sun.y);
	vec3 light_dir = sun_light_dir;
	if (to_moon >= 1.0) {
		light_dir = moon;
	} else if (to_moon > 0.0) {
		light_dir = turn_light(sun_light_dir, moon, to_moon);
	}
	vec3 light_color = sun_transmittance * sun_illuminance * 0.09 * (1.0 - to_moon)
			+ vec3(0.75, 0.82, 1.0) * sun_illuminance * moon_share * moon_illumination * moon_up * 0.12 * smoothstep(-0.15, -0.3, sun.y);

	if (AT_CUBEMAP_PASS && (AT_QUARTER_RES_PASS || AT_HALF_RES_PASS)) {
		// Godot draws the quarter and half-res passes for the radiance
		// cubemap too, but the cubemap branch below makes its own cheap sky
		// and never reads them: skip their work, a full cloud march over six
		// faces each time the cubemap is redrawn.
		COLOR = vec3(0.0);
		ALPHA = 0.0;
	} else if (AT_QUARTER_RES_PASS) {
		// Crepuscular rays: cloud shadows in the air before the eye.
		vec3 shaded = sun_shafts(POSITION, eye, sun, atmosphere_steps / 2 + 4);
		COLOR = clear_sky(eye, sun, moon, POSITION, shaded, atmosphere_steps);
		ALPHA = 1.0;
	} else if (AT_HALF_RES_PASS) {
		// A static white-noise dither: interleaved gradient noise draws
		// diagonal stripes without a temporal filter to hide them.
		float jitter = hash13(vec3(FRAGCOORD.xy, 3.7));
		// The quarter-res sky is drawn first: distant clouds fade into it.
		vec3 behind = sky_behind(QUARTER_RES_COLOR.rgb, eye, sun, light_color, true);
		// Under broken or thick cloud the layer runs on to its own horizon
		// (layer_reach). Cut short, the far clouds ended in a band of clear sky
		// along the horizon, and a low ray saw only the bases of the nearer
		// ones: a flat ceiling.
		vec4 clouds = march_clouds(POSITION, eye, light_dir, light_color, jitter, cloud_bottom, cloud_top, cloud_steps, 0.0, layer_reach(POSITION.y), true, behind);
		// The storm towers above the layer: from where the ray climbs out of
		// its top, or sooner where the layer's march fades out (before that
		// the layer's own march draws them), out to TOWER_FAR, where only
		// towers are big enough to see; up past the tallest tops and their
		// domes.
		// Under a closed deck no tower shows: the deck hides them.
		float towers_seen = 1.0 - smoothstep(0.85, 1.0, cloud_coverage);
		if (towers > 0.01 && towers_seen > 0.0 && clouds.a < 0.98 && eye.y > 0.01) {
			float layer_end = min(climb_distance(cloud_top - POSITION.y, eye.y), 0.7 * layer_reach(POSITION.y));
			vec4 tall = march_clouds(POSITION, eye, light_dir, light_color, jitter, cloud_bottom, tower_top * 1.25,
					max(cloud_steps / 2, 16), layer_end, TOWER_FAR, false, behind) * towers_seen;
			clouds.rgb += tall.rgb * (1.0 - clouds.a);
			clouds.a += tall.a * (1.0 - clouds.a);
		}
		// Cirrus lies behind the clouds; the rain shafts hang in front of the
		// far ones.
		// It is skipped where it cannot show: under thick cover, and behind
		// cloud that hides it already, low down nearly everywhere.
		float cirrus_seen = 1.0 - smoothstep(0.55, 0.95, cloud_coverage);
		if (cirrus_seen > 0.0 && clouds.a < 0.99) {
			vec4 high = cirrus_layer(POSITION, eye, light_dir, light_color) * cirrus_seen;
			clouds.rgb += high.rgb * (1.0 - clouds.a);
			clouds.a += high.a * (1.0 - clouds.a);
		}
		vec4 shafts = rain_shafts(POSITION, eye, light_color, jitter);
		clouds.rgb = clouds.rgb * (1.0 - shafts.a) + shafts.rgb;
		clouds.a = clouds.a + shafts.a * (1.0 - clouds.a);
		// The aurora glows behind every cloud, once the sky is dark.
		if (aurora > 0.01 && sun.y < -0.12) {
			clouds.rgb += aurora_light(POSITION, eye, 24) * (1.0 - clouds.a) * (1.0 - smoothstep(-0.25, -0.12, sun.y));
		}
		// Lightning lights the clouds from inside: a glow round the channel and
		// a faint flicker across the deck, which stays dark.
		float toward_flash = max(dot(eye, normalize(flash_direction)), 0.0);
		float near_flash = pow(toward_flash, 60.0) + 0.15 * pow(toward_flash, 10.0);
		clouds.rgb += vec3(0.75, 0.8, 1.0) * flash * (0.01 + 0.6 * near_flash) * clouds.a;
		COLOR = clouds.rgb;
		ALPHA = clouds.a;
	} else {
		vec3 color;
		// The light from beyond the air, the stars, the Milky Way and the
		// moon's disk: the clouds hide it by their own opacity.
		vec3 beyond = vec3(0.0);
		vec3 over = vec3(0.0);
		float cover = 0.0;
		if (AT_CUBEMAP_PASS) {
			// The ambient cubemap is blurred anyway: 8 view samples are enough.
			color = clear_sky(eye, sun, moon, POSITION, vec3(0.0), 8);
			if (aurora > 0.01 && sun.y < -0.12) {
				color += aurora_light(POSITION, eye, 10) * (1.0 - smoothstep(-0.25, -0.12, sun.y));
			}
			if (eye.y > 0.02) {
				vec3 p = POSITION + eye * ((cloud_bottom + cloud_top) * 0.45 - POSITION.y) / eye.y;
				float d = cloud_density_at(p, false, true);
				cover = clamp(d * 1.2, 0.0, 1.0) * (1.0 - smoothstep(cloud_far * 0.5, cloud_far, length(p.xz - POSITION.xz)));
				over = (sky_zenith * 1.1 + light_color * 0.35) * cover;
			}
		} else {
			color = QUARTER_RES_COLOR.rgb;
			// The bright stars come out in nautical twilight (sun 6 to 12 degrees
			// down); the Milky Way only once the sky is fully dark (18 down).
			float star_dark = 1.0 - smoothstep(-0.2, -0.08, sun.y);
			float milky_dark = 1.0 - smoothstep(-0.31, -0.2, sun.y);
			// A pixel's width on the sky, in star cells. Taken here, where every
			// pixel runs: screen derivatives need the neighbouring pixels.
			float pixel_cells = max(length(dFdx(eye)), length(dFdy(eye))) * 400.0;
			if (star_dark > 0.0 && eye.y > -0.02) {
				vec3 c = star_frame * eye;
				float crowd = 0.0;
				vec3 milky = milky_dark > 0.0 ? milky_way(c, crowd) * milky_dark : vec3(0.0);
				// Stars: a hashed grid, a few bright among many faint, and in the
				// star clouds of the Milky Way far more faint ones, its grain;
				// twinkling low down. A star shows only as far as it outshines the
				// light round it, the sky's and any aurora or thin cloud before
				// it: a moonlit or twilit sky drowns the faint ones. Each is drawn
				// some three quarters of a pixel in radius where the cells allow,
				// dimmer as it spreads (the same light), so fewer fall between
				// the pixels or flicker as the view turns.
				vec3 sp = c * 400.0;
				vec3 cell = floor(sp);
				vec3 h = hash33(cell);
				float dist = length(sp - (cell + 0.3 + 0.4 * h));
				float pick = hash13(cell + 17.0);
				float magnitude = pow(h.z, 6.0);
				float bright = step(0.94, pick) * (0.15 + magnitude * 8.0)
						+ step(0.86 - 0.35 * crowd * milky_dark, pick) * step(pick, 0.94) * (0.05 + 0.12 * h.z);
				float light_round = dot(color + HALF_RES_COLOR.rgb, vec3(0.2126, 0.7152, 0.0722)) * 6.0;
				bright = max(bright - light_round, 0.0);
				float r = clamp(pixel_cells * 0.75, 0.3, 0.45);
				float star = bright * smoothstep(r, 0.0, dist) * 0.09 / (r * r);
				// The Milky Way's grain: long exposures resolve its star clouds
				// into countless faint stars. A second, finer grid, turned against
				// the first so the two never line up, as thick as the star clouds.
				if (crowd > 0.02) {
					vec3 sp2 = (GRAIN_TURN * c) * 560.0;
					vec3 cell2 = floor(sp2);
					vec3 h2 = hash33(cell2 + 51.0);
					float dist2 = length(sp2 - (cell2 + 0.3 + 0.4 * h2));
					float r2 = clamp(pixel_cells * 1.05, 0.3, 0.45);
					// Many faint, a few brighter, as star counts go.
					float faint = step(hash13(cell2 + 23.0), min(crowd * 1.6, 0.9) * milky_dark) * (0.07 + 0.3 * h2.z * h2.z * h2.z);
					star += max(faint - light_round, 0.0) * smoothstep(r2, 0.0, dist2) * 0.09 / (r2 * r2);
				}
				float twinkle = 1.0 - (1.0 - eye.y) * 0.5 * (0.5 + 0.5 * sin(TIME * (2.0 + h.y * 5.0) + h.x * 40.0));
				vec3 tint = mix(vec3(1.0, 0.8, 0.62), vec3(0.72, 0.84, 1.0), h.x);
				float clear_night = (1.0 - moon_illumination * moon_up * 0.6) * (1.0 - dust) * (1.0 - haze * 0.5);
				vec3 sky_transmit = exp(-RAYLEIGH_BETA * 8000.0 / max(eye.y + 0.05, 0.05));
				beyond += (star * twinkle * tint * star_brightness * star_dark + milky) * clear_night * sky_transmit * smoothstep(0.0, 0.2, eye.y);
			}
			// The moon: a lit sphere with the sun's phase, maria and earthshine.
			float cos_moon = dot(eye, moon);
			if (cos_moon > cos(moon_size)) {
				vec3 offset = (eye - moon * cos_moon) / sin(moon_size);
				float r2 = dot(offset, offset);
				if (r2 < 1.0) {
					vec3 normal = normalize(offset - moon * sqrt(1.0 - r2));
					float lit = smoothstep(-0.05, 0.12, dot(normal, sun));
					// The maria are fixed to the face, and the face to the turning
					// sky: its north towards the celestial pole (star_frame's third
					// row, in world space). So it turns with the sky through the
					// night, as the real moon's does. Taken in world x and y, the
					// face changed shape as the moon crossed the sky, squeezed into
					// bands as it rose and set.
					vec3 pole = vec3(star_frame[0][2], star_frame[1][2], star_frame[2][2]);
					vec3 east = normalize(cross(pole, moon));
					vec2 face = vec2(dot(offset, east), dot(offset, cross(moon, east)));
					float maria = 0.62 + 0.38 * smoothstep(0.35, 0.65, texture(cloud_map, face * 0.22 + 0.37).r);
					float limb = mix(0.75, 1.0, sqrt(1.0 - r2));
					float edge = smoothstep(1.0, 0.9, r2);
					vec3 moon_disk = vec3(0.98, 0.95, 0.9) * (lit * 1.6 * limb + 0.012) * maria;
					beyond += moon_disk * edge * (1.0 - dust * 0.8) * smoothstep(-0.02, 0.03, eye.y);
				}
			}
			// The sun's disk, with limb darkening, colored by the air.
			float cos_sun = dot(eye, sun);
			float r = clamp(acos(clamp(cos_sun, -1.0, 1.0)) / sun_size, 0.0, 2.0);
			if (r < 1.0) {
				float mu = sqrt(1.0 - r * r);
				vec3 limb = pow(vec3(mu), vec3(0.48, 0.58, 0.72));
				float thick_cloud = smoothstep(0.5, 0.95, cloud_coverage) * smoothstep(0.3, 0.8, cloud_density);
				// Heaped cloud before the sun hides it by its own depth, to the
				// pixel, not only by the soft half-res alpha the clouds are laid
				// over with below. Through a flat layer (stratus, high fog) the sun
				// stays a pale coin.
				float heaped = smoothstep(0.2, 0.6, cloud_puff);
				float before = heaped > 0.0 ? mix(1.0, clouds_before_sun(POSITION, eye), heaped) : 1.0;
				float through = min(before / max(1.0 - HALF_RES_COLOR.a, 0.02), 1.0);
				color += sun_transmittance * limb * sun_illuminance * 20.0 * smoothstep(1.0, 0.9, r) * (1.0 - dust * 0.95) * (1.0 - thick_cloud) * through;
			}
			vec4 clouds = HALF_RES_COLOR;
			over = clouds.rgb;
			cover = clouds.a;
		}
		// The moon's halo in the air.
		color += vec3(0.6, 0.7, 0.9) * (pow(max(dot(eye, moon), 0.0), 900.0) * 0.08 + pow(max(dot(eye, moon), 0.0), 60.0) * 0.006) * moon_illumination * moon_up * darkness;
		float above = smoothstep(-0.04, 0.05, eye.y);
		color = sky_behind(color, eye, sun, light_color, !AT_CUBEMAP_PASS);
		float grey = smoothstep(0.55, 1.0, cloud_coverage) * cloud_density;
		// The march stops once a cloud lets less than 1% through: its last
		// percent is no light, or a bright star would still show through it.
		float clear_ahead = clamp((0.99 - cover) / 0.99, 0.0, 1.0);
		color = color * (1.0 - cover) + beyond * (1.0 - grey * 0.9 * above) * clear_ahead + over;
		// The aureole round the sun and the moon is part of the clouds' own
		// light, drawn in march_clouds.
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
		color = mix(color, overcast_sky(eye, light_color), overcast_share(eye.y) * cover);
		// Dust: ochre, glowing towards the sun. A little dust stays in the low
		// air, a band above the horizon; a storm fills the whole sky.
		float sun_glow = pow(max(dot(eye, sun), 0.0), 8.0);
		vec3 dust_sky = dust_color.rgb * (length(sky_horizon) * 0.9 + 0.002) * (0.75 + 1.2 * sun_glow * daylight);
		// Billows: a dust storm rolls in lumps, darker where it is thick and
		// lit on its tops, slowly churning.
		if (dust > 0.05) {
			vec3 bp = vec3(eye.x * 1.6, eye.y * 2.6 - TIME * 0.003, eye.z * 1.6);
			float billow = texture(cloud_shape, bp + cloud_offset * 0.00001).r * 0.6 + texture(cloud_detail, bp * 3.0).r * 0.4;
			dust_sky *= mix(1.0, 0.3 + 1.4 * billow, smoothstep(0.05, 0.6, dust));
		}
		float dust_low = exp(-max(eye.y, 0.0) * mix(14.0, 0.15, smoothstep(0.1, 0.9, dust)));
		color = mix(color, dust_sky, clamp(dust * (0.75 + 0.25 * (1.0 - eye.y)) * dust_low * mix(2.5, 1.3, dust), 0.0, 1.0));
		// Far snow showers: snowfall is patchy, and the heavier showers far off,
		// under their own thicker cloud, show as a band of darker grey low in
		// the sky. A look (snow_band), from moderate snow on. It fades out
		// towards a whiteout, where the falling snow lights the air evenly from
		// every side: the ambient light must not come darker from the horizon
		// there, and the fog hides the sky anyway.
		float showers = smoothstep(0.3, 0.6, snowfall) * (1.0 - smoothstep(0.75, 1.0, snowfall)) * smoothstep(0.6, 0.95, cloud_coverage);
		if (showers > 0.0 && eye.y > -0.05 && eye.y < 0.3) {
			// textureLod: this branch differs from pixel to pixel, where screen
			// derivatives are not to be trusted.
			float patchy = textureLod(cloud_shape, vec3(eye.x * 0.8, eye.y * 2.0, eye.z * 0.8) + cloud_offset * 0.00001, 0.0).r;
			float snow_low = (1.0 - smoothstep(0.0, 0.3, eye.y)) * smoothstep(-0.05, 0.0, eye.y) * (0.75 + 0.5 * patchy);
			color *= 1.0 - min(snow_band * snow_low * showers, 0.9);
		}
		// Lightning: the whole sky lights up for a moment.
		color += vec3(0.55, 0.6, 0.75) * flash * (0.004 + 0.08 * pow(max(dot(eye, normalize(flash_direction)), 0.0), 30.0));
		COLOR = color * exposure;
	}
}
