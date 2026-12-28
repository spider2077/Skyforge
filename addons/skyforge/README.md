# Skyforge

**A procedural sky and weather system for Godot 4.** Add one node and get a
physically based sky, volumetric clouds, the sun, the moon and the stars, fog,
rain, snow, hail, dust storms, lightning and the sound of the weather.

Everything is made in code: **no textures, no models, no sound files.** The
noise for the clouds is generated at start, the rain and snow are drawn by small
shaders, the lightning bolts are built fresh for every strike, and the wind,
rain and thunder are synthesized while the game starts.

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
  every hour. At night: twinkling stars, a Milky Way with dust lanes, and a
  moon with its real phase, maria and limb.
- **Sun and moon:** real astronomy for any latitude and day of the year.
  Seasons change the day length and the sun's height. The moon has a
  29.5-day cycle. The scene's lights follow, and only one of them casts
  shadows at a time.
- **Clouds:** a volume ray-marched at half resolution:
  - shapes: Perlin-Worley noise eroded by curl-distorted detail;
  - flat bases, towers leaning downwind, and anvils on storm cloud;
  - light: Beer's law along a cone of samples, multiple scattering in three
    octaves, a two-lobe phase for silver linings, sky and ground ambient;
  - aerial perspective in the distance.

  They drift and slowly change shape. Shadows dim when a cloud crosses the
  sun. Under thick cover a lumpy stratus deck closes the gaps, and light
  diffused through it makes the underside of overcast and storm cloud uneven:
  thin patches glow, thick ones go dark.
- **Cirrus:** a thin ice-cloud layer far above, streaked along the wind. It
  glows near the sun and turns gold at sunset. Each preset has a `cirrus`
  value.
- **Storm towers:** cumulonimbus rising to 13 km out of the layer, with
  cauliflower turrets, an anvil spread downwind and an overshooting dome,
  seen out to 100 km on the horizon. Each preset has a `towers` value: a few
  far off on a fair monsoon afternoon, a sky full of them in a thunderstorm.
  Every tower rains from its flat base. The march skips empty air in long
  steps and takes short ones inside cloud.
- **Optics:** a rainbow with its fainter, reversed secondary and Alexander's
  dark band, when rain passes and the sun breaks through behind it. In
  cirrostratus veils, the 22° halo and sun dogs beside a low sun.
- **Crepuscular rays:** cloud shadows in the low haze of the sky, on MEDIUM
  and up. They show in gaps near the horizon and the sun. Godot's volumetric
  fog takes no cloud shadows, so rays near the camera are not drawn.
- **Rain shafts:** grey curtains hanging from the cloud base in the distance
  wherever it rains, leaning with the wind.
- **Exposure that adapts:** it follows the light in the scene the way an eye
  does, but only part of the way, so dusk and storms stay moody.
- **Sun shafts:** on HIGH and ULTRA a thin volumetric haze lets the sun throw
  shafts past buildings.
- **Weather:** twelve presets that blend into each other:
  - clear and fair;
  - windy, cloudy, overcast and fog;
  - dust storm;
  - rain and thunderstorm;
  - light, moderate and heavy snow, set by visibility as weather reports class
    it: over 1 km, about 500 m, and a whiteout under 200 m. Light snow falls
    in big slow flakes, heavy snow in small fast ones driven by the wind.
- **Climates:** a climate decides how often each preset comes, by season, hour
  and temperature. It brings summer afternoon storms and morning fog, and
  never snow in the heat or dust on wet ground. Three come built in: desert,
  temperate and cold (mountains or the far north, snow much of the year).
- **What weather leaves behind:** wet ground after rain, which dries in sun and
  wind, and snow cover that melts above freezing. Your materials can read
  both.
- **Rain, snow and hail:** GPU particles around the camera, with splashes. A
  height map of the scene above keeps it dry under roofs and awnings.
- **Dust:** drifting haze and fast grit in the wind, inside a wall of fog.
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

1. Copy `addons/skyforge` into your project.
2. Optionally, enable it in **Project > Project Settings > Plugins**. The
   `Skyforge` node works without that.
3. Add a **Skyforge** node to your 3D scene. If you give it no
   WorldEnvironment, sun or moon, it makes its own.

Open `addons/skyforge/demo/demo.tscn` to try it:
- `1` to `0`, `-` and `=` pick a weather (the last three are light, moderate
  and heavy snow);
- `Q` steps through the quality settings;
- `T` moves the time;
- `L` strikes lightning;
- `I` goes indoors.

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
- `wind_direction`, `wind_strength` and `gust`: the wind now, for trees, flags
  and particles of your own.

### Shader globals

Skyforge sets three global shader parameters every frame. A material can use
them for wet or snowy ground and swaying plants:

| Name | Type | What it holds |
|---|---|---|
| `skyforge_wind` | vec4 | x and y: wind direction on the ground; z: strength 0 to 1; w: gust 0 to 1 |
| `skyforge_wetness` | float | ground wetness, 0 to 1 |
| `skyforge_snow` | float | snow cover, 0 to 1 |

Declare them as `global uniform float skyforge_wetness;` and so on. Skyforge
adds them at run time. To use them in the editor too, add them under **Project
Settings > Shader Globals**.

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

GPU time of a whole game frame at 1920×1080 on an RTX 3090, town scene
included, across six weathers:

| Setting | GPU ms a frame |
|---|---|
| LOW | 2.3 to 3.2 |
| MEDIUM | 3.0 to 4.6 |
| HIGH | 3.3 to 6.1 |
| ULTRA | 3.0 to 6.9 (all 18 capture shots) |

What keeps it cheap:
- sunlight through the air is computed in closed form (the Chapman function),
  with no loop, in the sky and on the CPU alike;
- the cloud march skips empty space, and past 20 to 30 km it drops the fine
  erosion noise and half the light samples;
- the ambient cubemap uses 8 atmosphere samples, since it is blurred anyway.

To measure your own scene, turn on
`RenderingServer.viewport_set_measure_render_time()` with vsync off and read
`viewport_get_measured_render_time_gpu()` over some frames.

## Wet and snowy surfaces

`shaders/skyforge_surface.gdshaderinc` gives any spatial shader:
- wet ground that darkens and turns glossy;
- puddles in the low spots of flat ground, with rain ripples;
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
