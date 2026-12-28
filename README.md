# Skyforge

**Procedural sky and weather for Godot 4.** Add one node and you get:
- a physically based sky;
- volumetric clouds with storm towers, and cirrus;
- the sun, the moon and the stars;
- fog, rain, light to heavy snow, hail, dust storms and lightning;
- the sound of the weather.

It works in any kind of game.

Everything is made in code: **no textures, no models, no sound files.**

> Made with **Claude Opus** (Anthropic's AI model): the code, shaders, tests
> and documentation were written by Claude Opus in Claude Code, directed and
> reviewed by the project's maintainer.

## Try it

Open this folder in **Godot 4.8** or later and press Play: the demo scene runs.

Keys:
- `1` to `0`, `-` and `=` pick a weather;
- `T` moves the time;
- `L` strikes lightning;
- `I` goes indoors;
- `Q` steps the quality;
- arrow keys move and the mouse looks.

## Use it in your game

1. Copy `addons/skyforge` into your project.
2. Add a **Skyforge** node to your 3D scene.

The full guide is in [addons/skyforge/README.md](addons/skyforge/README.md). It covers:
- the features;
- the API, presets and climates;
- the quality settings and their GPU cost;
- wet and snowy surfaces for your own materials;
- the tests.

## License

[MIT](LICENSE). Free for any use, commercial included.
