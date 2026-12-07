# Bey Arena

An auto-battler built from real Beyblade X parts. It's a self-contained feature folder that you can copy into any Flutter project next to `features/beyblade`, which supplies the parts data.

```
lib/features/
  beyblade/            parts catalog (Blade, Ratchet, Bit, stats, images)
  bey_arena/
    bey_arena.dart     what a host app imports (DI, routes, BattleSetup)
    HOST_SETUP.md      wiring for the main app and the test app
    engine/            pure Dart, no Flutter, no packages: the whole game rules
    data/              catalog parts -> engine, stadium and mechanics loaders, profile store
    di/                BeyArenaDependencies.init() (GetIt)
    routes/            BeyArenaRoutes.routes (go_router)
    ui/arena_ui.dart   the one line that picks the Material library
    progression/       pure Dart: profile, level curves, shop, summons, crafter, skill tree
    presentation/      hub, roster, bey, shop, summon, simulator, battle, renderer, HUD
    test_env/          local store for the invite-only test app (Hive), no uploads
    live/              (later, main app) Supabase player data, XP, roster, shop
```

The rule that keeps it portable and testable: everything under `engine/` only uses `dart:math` and `dart:collection`, with relative imports. It runs in `dart run`, in tests, on a server (to re-check results) and in Flutter. Rendering only reads the engine's state.

---

## 1. A match

Matches are Pokémon-style:
- Each side brings up to 3 beys and fights until a side has none left.
- A round is a fight to the death between the active beys. The loser is out, and the winner stays in for the next round. It keeps its HP, and its spin is restored when relaunched (`MatchConfig.relaunchRestoresSpin`).
- A bey is knocked out by:
  - **Burst** (HP 0, or a burst roll);
  - **Spin** (spin energy 0);
  - **Over** or **Xtreme** (it falls into a pocket of that kind).
- Abilities and passives come from the parts and the bey's skill tree. They cast themselves whenever their cooldown is ready.
- The player has one control: the **X-Dash** button. It charges over time and when the bey is hit. Tapping it throws the bey to the Xtreme line and guarantees the grab. **Silenced** blocks it.
- After `suddenDeathAfter` seconds, spin drains faster, so every round ends.

## 2. Numbers

**Two kinds of numbers:**
- **Physical**, from the parts and never scaled by levels: mass, radius, friction, dash/drive, height.
- **Combat:** HP, attack, defense, stamina, burst resistance. Levels, mastery and skills scale these.

**Missing data is `null`, never 0.** The engine fills any missing stat from `ArenaConfig.defaults`:
- The fill-in is chosen by part kind (blade, ratchet, bit) and by archetype (attack, defense, stamina, balance).
- Mass has its own defaults per part kind.
- The adapter turns the catalog's 0 or blank values into `null`.

**Dynamic stats** (`25/55` in the catalog, like Turbo):
- They become a `dynamic_stat` keyword: the value moves from first to second once a share of spin is spent (default ¾).

**Dual-mode stats** (`25-55`, like Operate or Unicorn):
- They become a `dual_mode` keyword. The mode is picked before the battle, in `BeyBuild.modes`.

**Built-in ratchet** (catalog `hasIntegratedRatchet`, e.g. Hells Nether):
- The blade (or bit) carries the ratchet, so the bey is blade + bit with no ratchet. The picker hides the ratchet, equip refuses one, and battle builds drop a stale one.
- A blade and a bit that both have a built-in ratchet can't go together (same rule as the catalog's `integratedRatchetConflict`).

**Damage:**
- `impulse × ratio(attack, defense) × (1 − guard)`, where `ratio` is clamped.
- **Guard** comes from defense and the current spin. A **pierce** hit (Shark Scale's `low_profile`) ignores guard and hits HP directly.

**Burst:**
- The chance is 0 above the burst threshold, which is 30% HP by default.
- Below the threshold, it rises as HP falls: `maxChance × ((thr − hp%) / thr)^curve × hit strength × (1 − burst res)`.
- High defense lowers the threshold toward 25% (`BurstConfig.minThreshold`).
- Keywords can move the threshold. `burst_guard` lowers your own; `burst_breaker` raises the target's on hit.

## 3. Mechanics: keywords (add new ones without touching the engine)

Every special rule is a **keyword**: a small class registered by id, attached to a part, a bey or a skill-tree node with parameters. This works like Dota 2 modifiers.

```dart
class MyKeyword extends KeywordInstance {
  MyKeyword(super.spec);
  @override void modifyStats(BeyUnit u, StatSink s) { s.mult(StatId.attack, 1.1); }
  @override void onHit(HitContext h) { if (h.attacker == unit) h.damage *= 1.2; }
}
KeywordRegistry.instance.register('my_keyword', MyKeyword.new);
```

**Hooks:**
- `onAttach`, `onRoundStart`, `onTick`;
- `modifyStats` (re-run every tick);
- `onBeforeHit` and `onAfterHit`, as attacker or defender;
- `onKnockedOut`.

**Actives** extend `ActiveKeyword` (they have a cooldown, a cast condition and `cast`).

**Built-in keywords:**

| id | Used for | What it does |
|---|---|---|
| `dynamic_stat` | Turbo bit | A stat goes from A to B after a share of spin is spent |
| `dual_mode` | Operate, Unicorn | A stat uses mode 1 or 2, chosen before battle |
| `split` | Bullet Griffon | At a trigger, the bey splits into two units with their own stat multipliers. It's out only when both are out |
| `low_profile` | Shark Scale | When lower than the target, hits pierce guard straight into HP |
| `burst_guard` | defense beys | Own burst threshold −x |
| `burst_breaker` | attack beys | Target's burst threshold +x on hit |
| `smash` | active | The next hit within a window deals ×dmg |
| `spin_steal` | active | Drain the target's spin and gain part of it |
| `haste` | active | Applies Hasted (drive up) |
| `jolt` | active | Applies a status (stun / slow / silence) to the target on the next hit |
| `regen` | passive | HP per second |

**Statuses** are a registry too: `stunned`, `slowed`, `hasted`, `silenced`, `regen`, `shielded`. Each has a duration, stacking rule and cap.

**Where keywords come from:**
- `assets/bey_arena/config/part_mechanics.json` (part `dataId` or name → keyword specs), for now. When the catalog data carries mechanics keywords, the adapter will read them from there and this file only keeps local overrides;
- the catalog's dynamic and dual-mode stats, added automatically;
- level, mastery and skill-tree nodes.

## 4. Stadium (SVG layers, no code per stadium)

**One folder per stadium**, holding 5 SVGs in the same `viewBox`:

| file | shape | used for |
|---|---|---|
| `platform.svg` | polygon / path | The floor, the walls along its edge, and the bowl's centre |
| `rail.svg` | polygon ring / polygon | Drawn; gives the rail direction for Xtreme dashes |
| `pockets.svg` | polygons | Exits. `id` or `class` containing `xtreme` makes an Xtreme pocket; anything else is Over |
| `xtreme.svg` | polygons | The Xtreme line zone, where beys grab and dash |
| `decorations.svg` | anything | Drawn only |

**Supported SVG shapes:** `polygon`, `polyline`, `rect`, `circle`, `ellipse`, and `path` (`M L H V C Q Z`, with curves flattened). Transforms on groups aren't supported, so export flattened shapes.

**Other `stadium.json` settings:** `diameterMm` (default 420), `concavity`, spawn points (optional) and the dash direction.

## 5. Images and spin
- The battle draws the blade's catalog image: the `webp` URL, or the minified one when `ImageConfig.useMinified` is set.
- When the image is missing or fails to load, a fallback from `assets/bey_arena/fallback/` is used, picked by archetype.
- The image rotates by spin direction (left or right), and its spin speed follows the spin energy.

## 6. Screens
- **Hub:** your level, XP, coins and team; Battle, Your beys, Shop, Summon; the free team (any parts, no rewards) and the simulator.
- **Your beys:** owned beys (tap for details) and locked ones (unlock with 10 spirits).
- **Bey:** level and XP, mastery, spirits, ratchet and bit (from parts you own), modes, team, crafter and skill tree.
- **Shop:** ratchets and bits; each has two prices and an unlock level.
- **Summon:** 1 or 10 pulls, odds and pity shown.
- **Simulator:** portrait. Pick 1–3 beys a side, a stadium and a seed. Watch or step through, read the event log and the stats.
- **Battle:** landscape (locked while it's open). HP, spin and status icons, and the X-Dash button. A Battle from the hub shows its rewards on the result card.
- **Layout:** responsive for phones, tablets and web.

## 7. Progression

Game progression is separate from the app's XP.

| | Test mode (`test_env/`) | Main app (`live/`) |
|---|---|---|
| Storage | Local (Hive), no uploads, no sign-in | Supabase |
| **Game XP and level** | Battles, shared level curve | Same, saved server-side |
| Roster | Blades unlocked by level, shop and gacha | Same |
| Shop | Multi-coin; ratchets and bits only (no CX breakdown parts) | Same |
| Gacha | Spirits / duplicates | Same |
| Spirit crafter | Spirits raise a bey's mastery and level | Same |
| Skill tree per bey | Passive and active keyword nodes, unlocked with spirits or coins | Same |
| Leaderboards | none | yes |

Both modes use one interface, `ArenaProfileStore`, so the screens don't care which one is behind them.

**How it works (phase 3, done for test mode):**
- `ArenaProfile` is plain JSON: game XP, wallet, roster (`OwnedBey`: XP, mastery, ratchet, bit, modes, skill nodes), spirits, owned parts, pity, team, record.
- `ArenaRules` holds every rule as a pure function: it takes a profile and returns a new one, or an error with the profile unchanged. The main app's server can run the same code later to check uploads.
- Random results (summons, level unlocks) use a seed stored in the profile, so a replay gives the same result.
- `ArenaProgress` (in DI) loads the profile, runs a rule and saves after every change. Screens listen to it.

**Numbers** (all in `assets/bey_arena/config/progression.json`, editable without code):

| | default |
|---|---|
| Start | 3 blades (one per archetype where possible, common), 2 ratchets, 3 bits, 500 coins, 60 gems |
| Player curve | 50 levels, level 2 at 100 XP, next = prev × 1.04 + 40; brackets Rookie, Blader, Ace, Champion, Legend |
| Bey curve | 30 levels, 80 XP first, next = prev × 1.03 + 30 |
| Battle | win 60 XP + 80 coins + 1 token; loss 25 XP + 30 coins; +10 XP per knock-out; beys that fought get the same XP |
| Level rewards | coins or gems at levels 5, 10, 15, 20, 30, 40, 50; a random locked blade every 3 levels |
| Shop | ratchet 150 coins or 3 tokens; bit 200 coins or 15 gems; unlock level 1–20 per part |
| Summon | 10 gems (90 for 10); common 70% / rare 25% / epic 5%; 1 / 3 / 8 spirits; an epic at least every 30 pulls |
| Crafter | 10 spirits unlock a blade; mastery 1–10 costs spirits + coins; 1 spirit = 40 bey XP |
| Skill tree | 6 nodes per archetype in `skill_trees.json`; tier 1 any time, tier 2 needs mastery 1 and level 5, tier 3 mastery 3 and level 12; pay with spirits or coins |

Blade rarity comes from `rarityByName` (name fragment → rarity) or, if no fragment matches, a stable hash (60% common / 30% rare / 10% epic). A tree for one blade goes in `skill_trees.json` under `blades` with a `match` name fragment.

## 8. Level curves (shared by app XP, game XP, badge XP and card stars)

**Admin rules:**
- The admin sets the max level and the XP needed for each level, and gives a bracket name to ranges of levels (e.g. 1–9 Rookie, 10–19 Blader…).
- A level can grant an item automatically when reached.
- Levels are deleted **only from the top**. Players above the new top drop to it, with XP capped at the new maximum.
- Adding levels doesn't give anyone a level. Stored XP never goes over the old max, so players earn the new levels.
- **Generator:** `next = prev + c` (or `prev × r + c`), with an editable `c` and `r`. It only fills **new** levels; existing levels never change unless edited by hand.

**App XP:**
- Players earn `|Elo change|` per **verified** match. It never goes down, and unverified matches give nothing.

**Badges:**
- A player equips one badge on the deck they register with. It gains XP from that deck's verified matches, the same `|Elo change|`.
- Each level of a badge raises its tier, if the admin turned on progression for that badge.
- Admins can give any item at any tier directly.

**Tiers and rarity:**
- **Rarity order:** common → uncommon → rare → epic → legendary → **exalted** → **coveted**.
- **Tier icons:** one standard icon per tier, used by every item that has tiers, which the admin can override per item.
- **Trading cards** have rarity and **stars** (1–5, each star a level on the card's curve).

## 9. Build order
1. **Engine core (done):** config, parts with null defaults, stats, keywords and statuses, stadium from SVG, battle sim, 3v3 match, X-Dash, self-test and balance tool.
2. **Screens (done):** hub, simulator, landscape battle, the renderer (CustomPainter on a Ticker; Flame can replace it later), plus DI and routes.
3. **Test mode progression (done):** local profile, game XP, roster, shop, summons, spirit crafter, skill tree, screens.
4. App side, Supabase:
   - level curves and admin;
   - app XP from verified matches;
   - rarity with exalted and coveted, tier icons;
   - badge on deck plus badge XP;
   - card stars;
   - admin giving any tier.
5. `live/`: game data in Supabase; leaderboards.
6. Later: PvP over Supabase Realtime (both players share a seed; inputs are only X-Dash taps with a tick number), and roguelike runs.

## 10. Testing and tuning the engine
Run these from the project root. They need only `dart`, not Flutter.
```
dart run tool/arena_selftest.dart      # 44 scenario checks, exits non-zero on failure
dart run tool/arena_cli.dart 42        # one seeded 3v3 match, printed as a log
dart run tool/arena_balance.dart 20    # every sample bey vs every other: finishes, win rates
dart run tool/progression_selftest.dart  # 57 checks: curves, rewards, shop, summons, crafter, skills, store
```
- The same seed and the same inputs give the same match, so the server can re-run a seed to check a result.
- **Current balance** (6 sample beys, 300 rounds):
  - finishes: spin 36%, Xtreme 33%, burst 25%, over 6%;
  - wins: 42–61% per bey;
  - rounds average about 30 s.
- Tune in `ArenaConfig`, then re-run the balance tool.

## 11. Adding to a project
1. Copy `lib/features/bey_arena/`, `assets/bey_arena/`, `tool/arena_*.dart` and `tool/progression_selftest.dart`.
2. In `pubspec.yaml`, under `flutter: assets:`, add:
   - `assets/bey_arena/stadiums/standard/`
   - `assets/bey_arena/config/`
   - `assets/bey_arena/fallback/`
3. `data/beyblade_adapter.dart` expects `lib/features/beyblade/` next to it. The engine itself needs nothing.
