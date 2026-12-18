# Focus backgrounds (1.1.0)

Optional picture behind the focus screen, one per sound. Without an image the screen keeps its plain dark background, so the app works before the pictures exist.

## How to add

1. Generate each image (prompts below), portrait, at least 1290 × 2796 px, PNG or JPEG.
2. In Xcode open `Gumption/Resources/Assets.xcassets`, drag the image in, and name the image set exactly: `ambience-rain`, `ambience-cafe`, `ambience-brown`, `ambience-white`.
3. Nothing else: the focus screen darkens the picture with a 55% scrim so the timer stays readable.

## Rules for every image

- Dark and calm, mostly navy and deep purple to match the app (#13152A). No bright areas.
- Nothing in the middle third: the timer ring sits there.
- No text, no people, no faces, no logos, no red.
- Soft shapes, low contrast, slightly blurred depth. Reads as a mood, not a scene.

## Prompts for Gemini

Gemini often ignores the format when it comes last (the first round came back 16:9). So: start every prompt with the format line, and also ask for it in the chat ("make it portrait, 9:19.5, taller than wide"). If it still returns a landscape image, say: *"Regenerate in portrait orientation, height more than twice the width."*

**Start every prompt with:**
> Portrait orientation, tall vertical phone wallpaper, aspect ratio 9:19.5 (height more than twice the width), 1290x2796. Not landscape.

**End every prompt with:**
> No text, no people, no logos. Very low contrast, dark navy palette (#13152A). The middle third of the image is calm and empty, details only near the top and bottom edges.

**`ambience-rain`**
> The whole frame is a window pane at night, no window frame visible: soft out-of-focus city lights as dim blurred circles stacked vertically, thin raindrops running down the glass, deep navy and muted indigo, a faint warm amber glow at the very bottom. Calm, cozy, gentle mood. Soft focus, subtle film grain.

**`ambience-cafe`**
> A cozy café interior at dusk in a tall vertical composition, seen as an abstract blur: warm out-of-focus string lights as dim golden bokeh at the top, soft candle glow and reflections at the bottom, silhouettes of plants and chairs barely visible at the sides, dark navy and warm brown shadows. Quiet, safe, softly lit. Very shallow depth of field.

**`ambience-brown`**
> Abstract deep soft waves of color flowing vertically, slow smooth gradients in dark indigo, midnight blue and a hint of plum, like a slow tide or slow-moving clouds at night. No sharp edges, no objects. Very calm, heavy, soothing.

**`ambience-white`**
> Abstract fine grain texture like soft static or a dusting of light snow in the dark, tiny specks in pale blue-grey on deep navy, very faint, evenly spread, with a gentle vignette toward the edges. Quiet, airy, minimal.

If a result is too bright, ask Gemini: *"Make it much darker and lower contrast, like a screen dimmed to 20%."* The app also darkens the image, but a dark source looks better.

## Current images

Second round from Gemini, portrait 756 x 1344 (9:16). Center-cropped to 9:19.5 (rain shifted right to leave out the window frame) and upscaled to 1290 x 2796, so they are a little soft. That is fine behind the dimmed focus screen; replace with larger renders when available, same file names.
