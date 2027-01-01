# Skyforge

**A procedural sky and weather system for Godot 4.** Add one node and get a
physically based sky, volumetric clouds, the sun, the moon and the stars, fog,
rain, snow, hail, dust storms, lightning and the sound of the weather.

Everything is made in code: **no textures, no models, no sound files.** The
noise for the clouds is generated at start, the rain and snow are drawn by small
shaders, the lightning bolts are built fresh for every strike, the wind and
rain are synthesized while the game starts, and the thunder is synthesized
anew in the background as the strikes use it.

> Made with **Claude Opus** (Anthropic's AI model): the code, shaders, tests
> and documentation were written by Claude Opus in Claude Code, directed and
> reviewed by the project's maintainer.

## Features

- **Sky:** a physically based atmosphere, ray-marched over a round planet:
  - Rayleigh, Mie and ozone scattering;
  - the earth's shadow, so twilight and the blue hour come out of the model;
  - a share of multiple scattering.

  The same model runs on the CPU. It colors the sunlight, the fog and the
  ambient light of the clouds, so the sky, the light and the haze agree at
  every hour. Twilight light grazes the earth through hundreds of
  kilometres of ozone, which gives the blue hour its blue and violet.
- **Night sky:** the stars and the Milky Way turn about the celestial pole
  for your latitude, once a sidereal day, and the night sky shifts with the
  seasons. The bright stars come out in nautical twilight, the Milky Way only
  in full dark: a band of star clouds, warm and wide at the galactic centre,
  cut by the Great Rift and dark dust filaments, its star clouds grainy with
  faint stars. The moon has its real phase, maria and limb. Clouds hide the
  stars, the moon and the sun as far as they are thick, so a star never
  shines through a cloud, and thin cloud before the sun or the moon glows in
  a bright aureole.
- **Aurora:** set `aurora` (0 to 1) for curtains 90 to 350 km up, folding
  and drifting: green at their sharp foot, red high up, fine rays along the
  field lines. They light the land green.
- **Sun and moon:** real astronomy for any latitude and day of the year.
  Seasons change the day length and the sun's height. The moon has a
  29.5-day cycle. The scene's lights follow, and only one of them casts
  shadows at a time.
- **Clouds:** a volume ray-marched at half resolution:
  - shapes: Perlin-Worley noise eroded by curl-distorted detail;
  - flat bases, towers leaning downwind, and anvils on storm cloud;
  - light: Beer's law along a cone of samples, multiple scattering in three
    octaves, a two-lobe phase for silver linings, sky and ground ambient;
  - aerial perspective in the distance. Broken, overcast and storm cloud runs
    on to the layer's own horizon over the curving earth (some 240 km), where
    the far clouds crowd into a band that sinks into the haze. Fair-weather
    cumulus fade out by some 45 km, above a hazy strip of clear sky along the
    horizon, in which a low sun sets.

  They drift with the wind and live: each cumulus forms out of clear air,
  grows from its base up, boils at its top and goes wispy as it evaporates,
  in its own time over a few minutes, its neighbours each in theirs
  (`cloud_evolution` sets the pace). Shadows dim when a cloud crosses the
  sun. Under thick cover a lumpy stratus deck closes the gaps,
  and light diffused through it makes the underside of overcast and storm
  cloud uneven: thin patches glow, thick ones go dark.
- **Cirrus:** a thin ice-cloud layer some 9 km up, streaked along the wind,
  the farthest layer, behind every lower cloud. It looks it: fine fibres;
  translucent ice that adds its light to the blue instead of hiding it;
  dimmed and warmed by the air towards the horizon; hidden low down by the far
  cumulus. It is lit by the sun as it is up there, so it glows gold and then
  pink after the sun has set for the ground. Each preset has a `cirrus`
  value.
- **Storm towers:** cumulonimbus rising to 13 km out of the layer: a lumpy
  column of turrets that flares at the top into a wine-glass anvil, fanning
  far downwind and torn at its edge into fibrous strands, with an
  overshooting dome; sunlight diffuses in from its top and flanks, so its
  shadow side is grey and its base, under kilometres of cloud,
  dark. Seen out to 100 km on the horizon; a closed deck hides them. Each preset has a `towers` value: a few
  far off on a fair monsoon afternoon, a sky full of them in a thunderstorm.
  Each tower lives its own life of 30 to 60 real minutes: it grows out of the
  layer, stands mature under its anvil, then decays, its column evaporating
  from the base up, so its rain stops, while the anvil spreads and fades;
  then a new one grows near by.
  Above a `towers` of 0.5 they grow towards supercells, the biggest most:
  an updraft over 10 km wide, tops to 14 km, an anvil fanning out some 45 km
  downwind and overhanging upwind, and a broad, flat base reaching downwind
  over the rain. Every tower rains from its flat base but for its upwind
  edge, and a supercell from downwind of its dry updraft: a dark shaft in the
  storm's shadow. High tops show through less air than low cloud as far
  away. The march skips empty air in long
  steps and takes short ones inside cloud.
- **Optics:** a rainbow with its fainter, reversed secondary and Alexander's
  dark band, when rain passes and the sun breaks through behind it. In
  cirrostratus veils, the 22° halo and sun dogs beside a low sun.
- **Crepuscular rays:** cloud shadows in the air, on MEDIUM and up. The sky
  loses the sunlight that the shaded air below the cloud tops would scatter,
  so shafts of lit haze fan out from a sun behind broken cloud, strongest
  towards a low sun, and the air before a cloud that hides the sun lies in
  its shadow. Heaped cloud on the line to the sun hides its disk, even far
  off where the air makes the cloud look pale; through a flat layer the sun
  shows as a pale coin. Godot's volumetric fog takes no cloud shadows, so
  rays near the camera are not drawn.
- **Rain shafts:** grey curtains hanging from the cloud base in the distance
  wherever it rains, leaning with the wind.
- **A photographic look:** the exposure follows the light the way an eye
  does, but only part of the way, so a grey day stays grey and storms stay
  moody; at the blue hour it opens far, so the sky glows blue while the land
  goes dark. AgX tone mapping with contrast and saturation, and a polarizing
  filter that deepens the blue away from the sun.
- **Sun shafts:** on HIGH and ULTRA a thin volumetric haze lets the sun throw
  shafts past buildings.
- **Weather:** twelve presets that blend into each other:
  - clear and fair;
  - windy, cloudy, overcast and fog, which burns off as the morning sun climbs;
  - dust storm;
  - rain and thunderstorm;
  - light, moderate and heavy snow, set by visibility as weather reports class
    it: over 1 km, about 500 m, and a whiteout under 200 m. Light snow falls
    in big slow flakes, heavy snow in small fast ones that streak in the wind.
- **Climates:** a climate decides how often each preset comes, by season, hour
  and temperature. It brings summer afternoon storms and morning fog, and
  never snow in the heat or dust on wet ground. Three come built in: desert,
  temperate and cold (mountains or the far north, snow much of the year).
- **What weather leaves behind:** wet ground after rain, which dries in sun and
  wind, and snow cover that melts above freezing. Your materials can read
  both.
- **Rain, snow and hail:** GPU particles around the camera, with splashes. A
  height map of the scene above keeps it dry under roofs and awnings.
- **Dust:** drifting haze and fast grit in the wind, inside a wall of fog. In
  a storm the wall rolls in billows that ride the wind, lit on their tops and
  dark below (in the volumetric fog: Forward+, MEDIUM and up).
- **Fog that lives:** patches of thicker and thinner fog drift with the wind
  and change shape as they go, flat wisps roll low down, and the fog
  breathes, thickening and thinning slowly so that the sun's disk comes and
  goes. Fog that burns off breaks up into patches, and mist in rain and snow
  drifts the same way. The mean sight distance and colour stay those of the
  even fog. The patches and wisps are drawn in the volumetric fog (Forward+,
  MEDIUM and up); the breath shows everywhere. Skyforge does not know the
  ground, so the wisps roll at the camera's own height and below, fading
  out 4 m above it: they suit a camera near the ground.
- **Lightning:** flashes inside the clouds and branching bolts to the ground.
  Each one lights the sky and the scene, and the thunder comes after the light
  at the speed of sound.
- **Sound, synthesized live:**
  - wind that rises and falls with the gusts;
  - a howl in a gale;
  - rain and its patter, drumming on the roof indoors;
  - hail;
  - near and far thunder.
- **Indoors:** call `set_indoors(true)`. The rain, snow and dust stop at the
  walls, the room gets less sky light and the weather sounds muffled.

## Install

Skyforge needs the Forward+ renderer, the default for desktop projects. On the
Mobile renderer the clouds come out in black and orange bands, and on the
Compatibility renderer the sky stays black.

1. Copy `addons/skyforge` into your project.
2. Optionally, enable it in **Project > Project Settings > Plugins**. The
   `Skyforge` node works without that.
3. Add a **Skyforge** node to your 3D scene. If you give it no
   WorldEnvironment, sun or moon, it makes its own.

Open `addons/skyforge/demo/demo.tscn` to try it:
- `W` `A` `S` `D` or the arrow keys move, `Shift` runs and the mouse looks;
  after `Esc`, a click takes the mouse back;
- `1` to `0`, `-` and `=` pick a weather (the last three are light, moderate
  and heavy snow);
- `T` and `Shift`+`T` move the time an hour, `[` and `]` slow and speed the
  clock, and `Space` pauses it;
- `Q` steps through the quality settings;
- `L` strikes lightning and `I` goes indoors;
- `H` shows less text, then none, and `F11` toggles full screen.

The keys go by their place on the keyboard, named here as on a US layout, so
the demo plays the same on any layout. The text on screen names them as your
keyboard labels them: on a French one, `Z` `Q` `S` `D` move. It also shows
the frame rate and the GPU time of a frame.

For an AI agent or a script running the demo beside someone at work, add the
user argument `--agent-run`. The demo then never captures the mouse, plays at
a quarter of the volume and opens on a second screen if there is one. Start it
minimized, since Godot brings the window it opens to the front:

```
godot --path <project> res://addons/skyforge/demo/demo.tscn -- --agent-run
```

## Use

```gdscript
@onready var sky: Skyforge = $Skyforge

func _ready() -> void:
    sky.night_changed.connect(func(night: bool) -> void:
        get_tree().call_group("street_lamps", "set_on", night))
    sky.lightning_struck.connect(func(at: Vector3, distance: float, ground: bool) -> void:
        print("strike %.0f m away" % distance))

func _process(_delta: float) -> void:
    sky.hours = my_game_clock_hours   # or set drive_time = true

func _on_entered_building() -> void:
    sky.set_indoors(true)
```

- `camera_cut()`: call it after a teleport, a cut to another view or a
  respawn. For a few frames the volumetric fog draws without its history from
  the old view, which in thick fog or snow would smear blocky shapes for a
  second or two, and the rain and snow refill around the camera. Skyforge
  also calls it by itself when the camera moves more than `cut_distance`
  (25 m) or turns more than `cut_angle_deg` (35°) in one frame.
- `hours`: game hours since midnight of day 0. `36.5` is 12:30 on day 1.
- `set_weather(name, blend_hours)` and `set_weather_now(name)`. The names are
  `clear`, `fair`, `windy`, `fog`, `cloudy`, `dust_storm`, `overcast`, `rain`,
  `thunderstorm`, `light_snow`, `snow` (moderate) and `heavy_snow`.
- `weather`, a `SkyforgeWeather`, holds:
  - `current` and `state`, the blended values;
  - `wetness`, `snow_cover` and `temperature_c`;
  - `to_dict()` and `from_dict()` for save files.
- `location`, a `SkyforgeLocation`: latitude, start day of the year, length of
  the year and the moon's age.
- `ground_color`: the colour of your land (desert brown by default, green for
  grassland). It is the ground below the horizon and the light thrown up onto
  cloud bases; snow cover turns it white.
- `climate`, a `SkyforgeClimate`: `SkyforgePresets.desert()`,
  `SkyforgePresets.temperate()`, `SkyforgePresets.cold()` or your own `.tres`. Add your own presets to
  its `presets` array.
- `fog_burn_off` (0 to 1): fog in sunshine burns off as the sun climbs, as
  morning fog does: some 80 m of sight at sunrise, a few hundred metres with
  the sun 12° up. Fog under a cloud deck stays; 0 keeps fog all day.
- `wind_direction`, `wind_strength` and `gust`: the wind now, for trees, flags
  and particles of your own.
- The look (group **Look** in the inspector):
  - `exposure_day`, `exposure_twilight` and `exposure_night`: the exposure in
    full day, at the blue hour and in deep night;
  - `contrast` and `saturation`: the AgX tone mapper's contrast and the
    colour saturation (1 is neutral);
  - `polarizer` (0 to 1): a polarizing filter on the camera; it deepens the
    clear sky's blue 90 degrees from the sun, and leaves the light on the
    scene alone;
  - `moon_brightness`: moonlight as a share of sunlight, far above the real
    1/400000, as night photographs show it;
  - `moon_cloud_glow`: by moonlight, the light diffused through broken cloud.
    The default 0.2 gives moonlit cumulus as night photographs show it,
    slate blue-grey bodies, brighter towards the moon, with bright rims; 0 leaves the
    bodies dark against the sky, and 1 makes them nearly as bright as by day.
    Overcast and rain decks keep their own diffused light;
  - `milky_way_brightness`: 1 shows the Milky Way as long exposures do under a
    dark sky, star clouds cut by dark dust, with pink nebulae; lower for a sky
    lit by towns, or for the fainter band the eye sees;
  - `storm_relief` (0 to 1): how rough the underside of rain and storm cloud
    is, lobes and rolls on its base lit from the sun's side (0 a smooth deck;
    overcast and snow decks stay smooth);
  - `cloud_evolution` (0 to 2): how fast the clouds live. At 1 a cumulus
    lives a few minutes and a storm tower 30 to 60, in real time, as the
    clouds drift, also while the game's clock runs fast: only a `drive_time`
    clock above `time_scale` 60 speeds both up, by `time_scale` / 60 (a game
    with a fast clock of its own can set this higher from code). Cumulus
    live from a few clouds to broken cloud; a nearly clear sky and a closed
    deck only drift and slowly change shape. 0 freezes their shapes while
    they drift on;
  - `aurora` (0 to 1): the aurora, for a polar map or a strange night;
  - `fog_patches` (0 to 2): how strongly fog drifts in patches and wisps and
    breathes, all in full at 1; above 1 only the patches grow stronger; 0 is
    an even, still fog;
  - `dust_billows` (0 to 2): how strongly a dust storm rolls in shaded
    billows; 0 is an even wall of dust.

### Colours

Skyforge works out its light in linear units, as a renderer does: the sky,
the sun's colour from the air it crosses, the fog in the sky's own units.
Godot reads the colour of a light, of the ambient light, of the fog and of the
volumetric fog's albedo as sRGB, as its colour picker shows it, and so does a
`Color` handed to a shader; a `Vector3` or `Vector4` goes over as it is. So
Skyforge encodes its light as sRGB when it hands it over, and the land and the
clouds take the sun's light in the same colour. The colours you set,
`ground_color` and `dust_color`, are sRGB, as the colour picker shows them.

If your own code uses `sun.light_color`, hand it to Godot as it is: as the
colour of a light or a material, or as a `Color` shader parameter, Godot
decodes it. Decode it with `srgb_to_linear()` only to work with it in linear
light, or to pass it to a shader as a `Vector3`.

### Shader globals

Skyforge sets four global shader parameters every frame. A material can use
them for wet or snowy ground and swaying plants:

| Name | Type | What it holds |
|---|---|---|
| `skyforge_wind` | vec4 | x and y: wind direction on the ground; z: strength 0 to 1; w: gust 0 to 1 |
| `skyforge_wetness` | float | ground wetness, 0 to 1 |
| `skyforge_snow` | float | snow cover, 0 to 1 |
| `skyforge_rain` | float | rain falling now, 0 to 1 (hail counts half); the ground stays wet after it stops |

Declare them as `global uniform float skyforge_wetness;` and so on. Skyforge
adds them at run time. To use them in the editor too, add them under **Project
Settings > Shader Globals**. Enabling the plugin declares them, and with the
plugin on, the editor declares any that are missing each time it opens.
0.4.3 added `skyforge_rain`, which `skyforge_surface.gdshaderinc` reads: in
the editor, a material that includes it compiles only once it is declared.

## Quality

| Setting | Cloud steps | Light samples | Atmosphere steps | Noise detail | Extras |
|---|---|---|---|---|---|
| LOW | 24 | 3 | 8 | 64³ / 32³ | no volumetric fog, no SSAO, fewer particles |
| MEDIUM | 40 | 4 | 12 | 96³ / 48³ | volumetric fog in thick weather |
| HIGH | 64 | 6 | 16 | 128³ / 64³ | sun shafts all day |
| ULTRA | 96 | 6 | 24 | 128³ / 64³ | longer sun shafts |

`quality` can be changed while the game runs. The ambient cubemap that lights
the scene is updated over several frames at every tier, and is 256 px only on
ULTRA.

GPU time of a whole frame at 1920×1080 on an RTX 3090, in a full game scene,
across 20 capture shots (every weather, by day and by night):

| Setting | GPU ms a frame |
|---|---|
| LOW | 1.9 to 3.9 |
| MEDIUM | 2.7 to 6.1 |
| HIGH | 3.3 to 7.5 |
| ULTRA | 3.6 to 9.1 |

All four were measured with 0.4.1. The same shot varies by about 0.3 ms from
one run to the next, now and then by up to 2 ms.

Of what 0.4 added, the clouds' lives cost the most: in the demo they add 10 to
20% to a frame's GPU time on ULTRA, 0.4 to 0.7 ms on average, and up to 10%
(0.2 ms) on LOW to HIGH. The fog's drifting patches add a few per cent at
most, in thick weather.

What keeps it cheap:
- a fog's patches and wisps share the dust storm's fog volume and the clouds'
  noise: four texture reads a froxel, and two more up to 4 m above the
  camera's height;
- sunlight through the air is computed in closed form (the Chapman function),
  with no loop, in the sky and on the CPU alike;
- the cloud march skips empty space, and past 20 to 30 km it drops the fine
  erosion noise and half the light samples;
- a cloud's life is one read of a small 64³ texture, at each sample in the
  cloud layer and at each light sample;
- a ray that meets the layer far off, near the horizon, takes down to a
  quarter of the steps, and the cirrus is skipped where the clouds hide it;
- the ambient cubemap uses 8 atmosphere samples, since it is blurred anyway,
  and skips the half and quarter-resolution passes that Godot also draws for
  it: its clouds come from one density sample a texel.

To measure your own scene, turn on
`RenderingServer.viewport_set_measure_render_time()` with vsync off and read
`viewport_get_measured_render_time_gpu()` over some frames.

## Wet and snowy surfaces

`shaders/skyforge_surface.gdshaderinc` gives any spatial shader:
- wet ground that darkens and turns glossy;
- puddles in the low spots of flat ground, with ripples while it rains;
- snow that settles on surfaces facing up.

It reads the shader globals below. `shaders/skyforge_ground_example.gdshader`
shows how to use it, and the demo ground uses it.

## Tests

```
godot --headless --path <your project> res://addons/skyforge/tests/run_tests.tscn
```

## How it was made

Skyforge was written by **Claude Opus** (Anthropic) working in Claude Code.
The maintainer set the goals, judged the screenshots and steered each pass.
Claude Opus wrote the code, shaders, tests and these docs. It also measured
every change in a running game, with captures of each weather and GPU timings.

The approach follows [abyssal-garden](https://github.com/Noniv/abyssal-garden)
by Noniv (MIT): a whole world, its look and its sound generated by code with no
asset files. Skyforge borrows the idea, not the code.

The techniques come from published real-time rendering work:
- the sky: single scattering by Rayleigh, Mie and ozone, with an estimate of
  multiple scattering, after Hillaire (2020);
- sunlight through the air: Schüler's closed-form Chapman function;
- the clouds: Perlin-Worley noise and a cone light march after Schneider
  (Horizon Zero Dawn, 2015), multiple scattering in octaves after Wrenninge,
  and energy-conserving integration after Hillaire (2015).

## License

[MIT](LICENSE)
