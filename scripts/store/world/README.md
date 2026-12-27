# The lake

The place every picture of Tailscode stands on. The landing page draws it live and the store's panels are drawn from the same files. It is built in Blender out of measured mountains and CC0 trees, so a new hour or another view of it is a matter of one line in `hours.json`.

```bash
export LAKE=/a/folder/with/room/for/5/GB
python3 parts.py                                                              # fetches the trees, the skies and the mountains
blender -b -P world.py -- -58 58                                              # builds the place, 14 GB of memory
blender -b $LAKE/world.blend -P plates.py -- $LAKE/plates 5120 96 night day   # takes the pictures of an hour
```

`web/midgarcorp/scripts/tailscode-stage/pack.py` in the Midgar monorepo makes the page's files out of the plates, and `scripts/store/lake.py` here draws the panels' lakes from those.

**The flight into the cabin at the end of the page.** Put the four devices in `$LAKE/desk` as the `frames` CLI makes them (`display`, `book`, `pad`, `phone`), then run `dim.py`, `flight.py` for the film, `glass.py` for where the display is in every frame of it, and `still.py` for the picture it lands in. A narrow slice of the lake (`-- 8 20`) builds in half a minute and shows all of it but the hills.
