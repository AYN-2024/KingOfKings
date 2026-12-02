# King of Kings

A mobile strategy game: command a small modern army on one visible battlefield. One finger, units fire on their own, cards deal troops, gold comes from two mines at the centre.

- **Engine:** Godot 4 (owner's decision, 2 Dec 2026).
- **Screen:** portrait, phones first (decided).
- **Look:** low-poly, flat colour 3D, our own style. Top view for the first build; a tilted view is the target look, under discussion.
- **Testers:** iPhone through TestFlight, Android through Google Play internal testing.

## How this project is built

1. **One rulebook.** Every rule lives in the King of Kings rulebook, in the owner's words, with R numbers. The game reads its numbers from `data/rules.json`. Each number is `decided` (the owner said it) or `guess` (to tune by play). Only guesses get sliders in Setup.
2. **One unit sheet.** Every fact about each troop kind lives once, in `data/units.json`. Rules reach a kind by its traits (`flies`, `tracked`, `foot`), never by its name. A kind with a missing fact must not start.
3. **Every rule written once, for every troop.** A rule is one system in `game/rules/` that runs on every troop, both sides. An exception exists only when the owner decided it, and it is listed in `data/rules.json`.
4. **The rules never know about the camera.** They run on a flat 2D map. `game/view/` draws it, in top view or tilted. Switching the view changes no rule.
5. **Every test can be watched.** Tests run headed (drawn on screen) and are recorded. The same tests sit in the app under Tests: the rule grid runs every rule on every troop kind. A result counts only if it can be watched.
6. **Original everything.** Names, units, art and sounds are our own.

## Layout

| Folder | What's in it |
|---|---|
| `data/` | Unit sheet and rulebook numbers |
| `docs/` | The three shared contracts and how the work is split |
| `game/rules/` | The rules engine: one system per rule |
| `game/view/` | Camera, models, effects, sound, screens |
| `tests/` | Watchable tests and the rule grid |

## Work tracking

Jira project **KING** (epics KING-1 to KING-10). The plan and the rulebook live in the project's shared files.

## Status

Repository set up on 2 Dec 2026. Sprint 0 (the look test) is next. Nothing here has been run in Godot yet.
