# Art

Every sprite and icon is drawn by these scripts, so the art can be regenerated or changed in code.
They need Python 3 with pycairo and Pillow; `make_sound.py` also needs ffmpeg, and
`make_rails.py` the game itself. Nothing else: no numpy.

- `make_art.py` — buildings (general store, bank, saloon, land office, cabin, freight depot,
  logging camp, sawmill, smithy), water tower, gold ore sheet, icons. Writes
  `graphics/sprites.lua`.
  - Town life: a window drawn lit (`window`, `glow`) and a chimney top (`mark_stack`) are noted
    as the building is drawn. Each building with lit windows gets a `-glow` picture of the
    windows alone, cut to the box around them, which the game draws unlit by the night, and its entry says where its smoke
    rises and where its light falls. The same goes for the buildings in `make_towns.py`.
  - Shadows (`shadow_for`, `save_shadow`) are drawn full size, cut to the box around the shadow
    and kept at half the size, for the game to draw at scale 1 (`half_size`).
- `make_towns.py` — the towns. It draws 38 more buildings in the same style (hotels, shops,
  church, stable, depot, tents, and a landmark for each kind of town such as the mine head, the
  tipple and the iron works) and writes `graphics/towns.lua`. It also lays out every town:
  `plan_town` picks buildings for the town's kind and size from a seed that is the town's id and
  sets them along streets, and `scripts/townplans.lua` is the result, which the game follows.
  `make_towns.py look DIR` also writes sheets of the buildings and a picture of every town.
  - `KINDS` says what each kind of town is made of; `ROWS` is where the streets are. A changed
    plan needs `C.TOWN_PLAN` in `scripts/config.lua` raised, so that saved games are rebuilt.
  - A building is a `Frame` (footprint in tiles, wall height) with a roof, a wall and details.
- `make_thumbs.py [a|b|c]` — three candidate thumbnails in `art/thumbs/`; with a letter it also
  makes that one the mod's `thumbnail.png`. The mod uses C, the map with the line across it.
- `train3d.py [name ...]` — the rolling stock from 64 angles: four engines (`steam-locomotive` is
  the American 4-4-0, `switcher`, `consolidation`, `mastodon`), the `tender`, the `boxcar`, the
  `ore-car` and the `express-car`.
  For each it writes the body, a paint mask, a shadow and an icon, and lists them in
  `graphics/rolling-stock.lua`. With names it redraws only those. The shadow and the paint mask
  are drawn full size and kept at half the size (one file each), which the game draws at scale 1.
  The mask only lays a colour over parts that are black in the body; over the body at the game's
  zoom a half-size mask can't be told from a full one (checked at two and four times zoom: the
  most any pixel differed was 58 of 255, on a few pixels at the edge of a window frame).
  - An engine is one call to `engine(...)` with its wheel arrangement, boiler, cab, smokestack
    and so on, so a new class is a few lines.
  - Colours made with `P(...)` or `paints(...)` are paint: black in the body sheet, white in the
    mask, and tinted by the game with the colour the player picks. The first full-strength paint
    colour of a model becomes the prototype's default colour.
- `baron.py` — the player's character, a railroad baron. He is a jointed figure of tubes: each
  animation is a function from a moment (0 to 1) to a pose (where the hips, feet and hands are,
  how far he leans), and the arms and legs bend themselves to reach. Writes the sheets
  `graphics/entity/baron-*.png` (body, paint mask and shadow for each), the icon and
  `graphics/character.lua`. `baron.py look DIR` writes review pictures only. Takes about half a
  minute on all cores. The shadow sheets are kept at half the size and drawn at scale 1.
  - `standing`, `running`, `swinging` and `lying` are the poses; `figure` is the man; `ANIMS`
    lists frames, directions and speeds. The paint colours near the top are what the player's
    colour replaces.
  - The pick must land on frame 19 of 26: that is when the game makes the noise and the chips.
- `make_scenery.py [look DIR]` — the country and what a company works with, built from the
  baron's kit of tubes and blocks (things that stand up) or drawn flat (things that lie on the
  ground): saguaro, prickly pear, dead trees, rock pillars, bones, wrecked wagons; sagebrush,
  bunch grass, three kinds of flower, stones; the telegraph pole from four sides and the street
  lamp, unlit and lit; chimney smoke (32 pictures that join end to end) and a tumbleweed; and
  the steam drill (four ways, eight pictures each), the brick furnace with its fire, and the
  crate. Writes `graphics/entity/scenery/`, six icons and `graphics/scenery.lua`, which also
  says where the drill's and furnace's smoke comes out.
- `wildlife.py [look DIR]` — buffalo and wild horses (two coats), each grazing (a four-beat
  walk, head down) and running (a gallop, head up) from 16 sides, 8 pictures a stride, with
  shadows; and the hawk from above. The two horse coats share one set of pictures drawn in a
  grey coat, which the game tints (`horse-bay-tint`, `horse-dun-tint`), and the shadows are kept
  at half the size. An animal is a table of numbers (`BUFFALO`, `HORSE`: the
  rings of its body, where its legs join, how long they are) and `pose` says where its feet are
  at each moment; the legs bend themselves to reach. Writes `graphics/entity/wildlife/` and
  `graphics/wildlife.lua`, which also gives the distance each animal covers in one picture, so
  that feet don't slide. About twenty seconds on all cores.
- `make_signals.py [look DIR]` — the rail signals and the train stop, with `train3d.py`'s
  renderer. The rail signal is a semaphore (timber mast, red blade with a white band: level for
  red, 45 degrees up for yellow, straight up for green, and a picture with the lamp out for a
  signal that shows nothing); the chain signal has the yellow fishtail blade, and blue holds it
  at 45 degrees. Each is 16 ways (a row each) by its states, with the lit lamp as a glow layer
  drawn on every side so that the colour always reads, and a half-size shadow. The train stop is
  a plank halt beside the track (shelter, water barrel, mail crane, two lanterns) four ways, its
  roof also in a white mask for the stop's colour. Writes `graphics/entity/signals/`, three icons
  and `graphics/signals.lua`; `prototypes/signals.lua` uses them.
- `make_belts.py [look DIR]` — the conveyor, which is the game's transport belt: a canvas belt
  with leather edges and laced joints between two timber stringers, on short posts, with a
  wooden drum and a sill at each end of a run. One sheet of the game's own layout: the four
  straight ways, the eight bends, and a start and an end for each way, 16 pictures each. Every
  part is drawn in the belt's own measure (`s` along it, `t` across) and bent to the piece, so
  the joints of one tile run on into the next and the last picture leads back into the first.
  Writes `graphics/entity/conveyor/`, the icon and `graphics/conveyor.lua`;
  `prototypes/redraw.lua` uses them. `look DIR` lays a few runs out as the game would.
- `make_pipes.py [look DIR]` — water: the pipe (riveted sheet iron, bolted flanges, timber
  sleepers), the caps on an open pipe end, the pipe that turns down into a timber-curbed hole to
  go underground, and the wind pump (the game's offshore pump: staging, tower, a wheel of twelve
  blades and a tail vane, four ways by eight pictures). Built with the kit `make_scenery.py`
  uses. The pipe pictures have the base game's names and sizes and their shadows are part of
  them, so `prototypes/water.lua` only changes file names. Writes `graphics/entity/pipes/`,
  three icons and `graphics/pipes.lua`.
- `make_rails.py [look DIR]` — the track. The base game keeps every piece of rail in a few big
  sheets, one per layer. This reads those sheets for the outline of each layer and nothing
  else, fills the outlines with its own roadbed, timber and iron, and works the lit and shaded
  edges out from the outline. The stops at the ends of a line are drawn from nothing, sixteen
  ways. The sheets come out the same size and layout as the base game's, so
  `prototypes/redraw.lua` only changes file names. Needs the game installed
  (`FACTORIO_DATA=/path/to/Factorio/data` if it isn't where Steam puts it); run it again after a
  Factorio update that changes the rail sheets (`check_sprites.py` says if the sizes differ).
- `make_luts.py [look DIR]` — the four colour tables in `graphics/lut/` (day, dusk, night,
  dawn). Each is a function from a colour to a colour, so the look of the light is a few lines
  to change. `look` grades a couple of the town pictures from `docs/` for a preview.
- `make_sound.py [name ...]` — every sound, synthesised in plain Python and encoded to Ogg
  Vorbis with ffmpeg: the saloon piano (an original sixteen-bar tune on an out-of-tune upright),
  the engine's exhaust beat and simmer, two whistles, the telegraph sounder (it spells GOLD),
  the church bell, the anvil, the saw, the axe, crickets, coyotes, the hawk's cry, hooves,
  grunts and snorts. With names it makes only those. Nobody has listened to them yet: they
  were checked as spectrograms.
- `make_pitch.py [results.log]` — pictures for the pitch page (`pitch/img`), drawn from the same
  models. Given a test run's `results.log` it also marks the timber parcels on `map-preview.png`
  and the pitch map, at the places the game put them.
- `make_map.py` — the map of North America: reads the Natural Earth files in `mapsrc/` (public
  domain) and writes `scripts/mapdata.lua`. `map-preview.png` shows towns and parcels on it.
- `sheet.py` — pastes images side by side on a ground-coloured background, for reviewing.

Output is seeded, so reruns give identical files. `tests/tools/check_sprites.py` checks the
sheets against the sizes the prototypes are given.
