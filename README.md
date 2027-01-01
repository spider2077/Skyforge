# Skyforge

**Procedural sky and weather for Godot 4.** Add one node and you get:
- a physically based sky;
- volumetric clouds that live: each cumulus forms, grows and dissolves in
  its own time, and storm towers rise, spread their anvils and decay;
  supercells and cirrus;
- the sun, the moon, the stars, the Milky Way and the aurora;
- fog that drifts in patches and burns off, rain, light to heavy snow, hail,
  billowing dust storms and lightning;
- the sound of the weather.

It works in any kind of game.

Everything is made in code: **no textures, no models, no sound files.**

> Made with **Claude Opus** (Anthropic's AI model): the code, shaders, tests
> and documentation were written by Claude Opus in Claude Code, directed and
> reviewed by the project's maintainer.

![Cumulus at golden hour](docs/screenshots/skyforge-01-golden-hour.jpg)

| | |
|---|---|
| ![A double rainbow as the rain passes](docs/screenshots/skyforge-05-rainbow-after-rain.jpg) | ![A lightning strike in a thunderstorm, over wet ground](docs/screenshots/skyforge-08-thunderstorm.jpg) |
| ![A fair afternoon with cirrus](docs/screenshots/skyforge-02-fair-afternoon.jpg) | ![Sunrise through the morning haze](docs/screenshots/skyforge-04-sunrise.jpg) |
| ![The 22° ice halo in a high veil](docs/screenshots/skyforge-06-ice-halo.jpg) | ![An overcast deck](docs/screenshots/skyforge-07-overcast.jpg) |
| ![A dust storm](docs/screenshots/skyforge-09-dust-storm.jpg) | ![Light snow and fresh snow cover](docs/screenshots/skyforge-10-light-snow.jpg) |
| ![A field of cumulus near the sun](docs/screenshots/skyforge-03-cumulus-field.jpg) | ![Stars and the Milky Way](docs/screenshots/skyforge-11-night-sky.jpg) |

All shots come from the demo scene in this repository: only Skyforge and a
plain ground, at ULTRA quality, 1920×1080. They are stills of a live scene:
the clouds drift, each forming, growing and dissolving in its own time, the
fog drifts in patches, rain and snow fall, every lightning bolt is built
fresh, and the weather blends from one kind to the next as the sun, the moon
and the stars move with the clock.

## Try it

Open this folder in **Godot 4.8** or later and press Play: the demo scene runs.

Keys:
- `W` `A` `S` `D` or the arrow keys move, `Shift` runs and the mouse looks;
  after `Esc`, a click takes the mouse back;
- `1` to `0`, `-` and `=` pick a weather;
- `T` and `Shift`+`T` move the time an hour, `[` and `]` slow and speed the
  clock, and `Space` pauses it;
- `Q` steps the quality;
- `L` strikes lightning and `I` goes indoors;
- `H` shows less text, then none, and `F11` toggles full screen.

The keys go by their place on the keyboard, named here as on a US layout, so
the demo plays the same on any layout. The text on screen names them as your
keyboard labels them (on a French one, `Z` `Q` `S` `D` move), and shows the
time, the weather, the quality, the frame rate and the GPU time of a frame.

## Use it in your game

1. Copy `addons/skyforge` into your project.
2. Add a **Skyforge** node to your 3D scene.

Skyforge needs the **Forward+** renderer, the default for desktop projects.

The full guide is in [addons/skyforge/README.md](addons/skyforge/README.md). It covers:
- the features;
- the API, presets and climates;
- the quality settings and their GPU cost;
- wet and snowy surfaces for your own materials;
- the tests.

## License

[MIT](LICENSE). Free for any use, commercial included.
