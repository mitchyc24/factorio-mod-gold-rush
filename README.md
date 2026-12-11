# Gold Rush

A Factorio 2.1 mod: prospectors turned railroad barons on a map of North America. No research,
no electricity, no biters. You buy what you need in towns, lay track, and trade between 28 real
towns whose prices move with what is on their shelves.

- Mod portal: https://mods.factorio.com/mod/GoldRush
- Homepage and documentation: https://goldrush-factorio.netlify.app
- How the game is meant to work, rule by rule: [DESIGN.md](DESIGN.md)

## How it is made

Gold Rush is my design, and I want to be open about how it is built: the code, the scripts that draw every picture, the tests and its documentation are written with Claude, an AI from Anthropic, working from that design. I decide what goes in, play it, and bring back what needs fixing. The changelog lists every change in each version and says plainly when one breaks anything from an older version.

## What is in this repository

| Path | What it is |
|---|---|
| `info.json`, `data.lua`, `data-final-fixes.lua`, `settings.lua`, `control.lua`, `prototypes/`, `scripts/`, `locale/`, `graphics/`, `sound/`, `thumbnail.png`, `changelog.txt`, `LICENSE.txt` | The mod itself. These are the files that go into a release. |
| `art/` | The scripts that draw the mod's graphics and make its sounds. Nothing is drawn by hand. |
| `tools/make_docs.py`, `tools/docs/` | The documentation generator. It reads the mod and writes `docs/` and `site/`, and checks that figures quoted in the hand-written texts agree with the mod. |
| `docs/` | The generated documentation, developer pages included. |
| `site/` | The generated public homepage, as deployed to Netlify: the same pages for players. It is static; there is no build step on Netlify. |
| `pitch/` | A one-page pitch for the mod. |
| `tools/package.py`, `tools/publish.py`, `tools/portal.py` | Build a release zip into `dist/`, upload it to the mod portal, and keep the portal page's text and pictures in step. |
| `tests/` | Headless tests (`tests/core/README.md`) and a speed benchmark (`tests/perf/README.md`). |
| `local/`, `player_testing_notes.txt` | A brief for new players and notes from play tests. |

## Working on it

The tests and the documentation generator need a Factorio 2.1 install. They look for the Steam
install on Linux; set `FACTORIO` to point somewhere else.

```
tests/core/run.sh 78100          # the full test run, base game only (about two minutes)
DLC=1 tests/core/run.sh 78100    # the same with Space Age and the other expansion mods enabled
tests/perf/run.sh 9000           # time a busy game tick by tick (the game must hold 60 updates a second)
python3 tools/make_docs.py       # write docs/ and site/ again
python3 tools/package.py         # build dist/GoldRush_<version>.zip
```

Every change goes into `changelog.txt` under the version it ships in. A change that breaks
anything from an older version (a save that won't load the same, a setting renamed or removed,
a remote call changed) is listed first, under "Breaking changes", so players are told before
they update; a version that breaks nothing says so there too.

`tools/publish.py` and `tools/portal.py` read a mod portal API key from a `.env` file
(`FACTORIO_MOD_API=...`), which is not in the repository.

## Licence

MIT. See [LICENSE.txt](LICENSE.txt).
