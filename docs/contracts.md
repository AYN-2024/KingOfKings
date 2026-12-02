# The three shared contracts

Every lane (rules, controls, cards, view, tests) talks to the others only through these three. Change one only on purpose, and say so in the pull request.

Status: first draft, 2 Dec 2026. Not yet built or run.

## 1. Unit sheet (`data/units.json`)

One entry per troop kind. Required facts: name, card name, role line, traits, size, armour class, health, speed, range, damage, reload, projectile, cost, per-kind cap, build time, and a damage share against every armour class. Fliers also need an altitude.

Traits decide which rules apply: `troop` (every rule in the rulebook), `flies`, `tracked`, `foot`, `vehicle`. Rules never check a kind's name.

## 2. World state

The whole match at one moment, owned by the rules engine. Everyone else only reads it.

- Map: size, river, bridges, two mines, two bases.
- Each troop: id, kind, side, position on the flat map (x, y in points), heading, health, current order, home spot (for guard mode), reload timer.
- Each mine: owner, capture progress, who is taking it.
- Each side: gold, income, hand of 4 plus next, orders in production, army count.
- Match clock.

The engine advances in fixed steps. The same start and the same orders always give the same match. That makes every test replay the same way, and keeps the door open for player versus player later (not decided).

## 3. Orders and events

**Orders** go in. They come from the player's finger, the bot, or a test script, and look the same from all three:

- `move(troops, spot)`
- `attack(troops, target)`
- `card_tap(slot)`, `card_minus(slot)`, `card_cancel(slot)`

**Events** come out. The view, sounds and tests listen to them:

- `troop_spawned`, `troop_died`, `shot_fired`, `hit`
- `fight_started` (first contact signal)
- `mine_changed_hands`, `mine_neutral`
- `card_order_closed`, `card_left_hand`
- `match_over`

A test is a script of orders plus a check on the events. Because it runs on the real field and is drawn, it can always be watched.
