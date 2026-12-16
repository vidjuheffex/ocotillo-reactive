# Examples

Use uv and Python 3.12–3.14 to run any of these demos from the repository root.

```sh
uv run ocotillo demos/run.scm dinner
uv run ocotillo demos/run.scm mixer
uv run ocotillo demos/run.scm cues --dev
uv run ocotillo demos/run.scm cart
uv run ocotillo demos/run.scm embedded-mixer --dev
```

The demo runner accepts `--dev` immediately after the demo name and forwards
the remaining arguments. Each demo also runs directly, for example
`uv run ocotillo demos/cues.scm`. Direct launches give the app every argument.

Dinner uses the platform defaults. The cart, mixer and lighting demos opt
into Fusion and share [default.qss](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/styles/default.qss).
The embedded mixer keeps its Python host's theme.

## Color mixer

![RGB sliders and a preview swatch](mixer.png)

Drag a slider, type a hex color and press Enter. Undo restores all three
channels together. [Mixer source](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/mixer.scm) · [Shared controls](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/mixer/controls.sld)

## Lighting rehearsal

![Editable cue sheet with a stage preview](cues.png)

Try editing a duration during playback. Sorting affects the view and moving
a row changes the playback order. [Cue sheet source](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/cues.scm) · [Reactive tables](tables.md)

## Shopping cart

![Cart with quantity and Undo controls](cart.png)

Change the quantity, undo edits and check out through two dialogs in one
[flow](reference.md#flows). [Cart source](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/cart.scm)

![Name prompt](name.png)
![Confirmation dialog](charge.png)

## Embedded mixer

Run a Scheme panel inside an existing Python application. Each tab has its
own undo history. [Embedding guide](embedding.md) · [Python host](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/embedded_mixer.py)
