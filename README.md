# AXIOM: ECLIPSE-09

Major Kael Voss — callsign **Major X** — wakes alone aboard the deep-space
vessel **ECLIPSE-09**, lost after an unknown phenomenon, with no clear memory of
what happened and a ship AI too damaged to say where they are.

A 2D side-view pixel-art game in which the physical rules of reality are
tangible artifacts the player can carry, throw and install:

| Rule | Intent |
| --- | --- |
| **Gravity** | Re-aims or rescales the gravity vector for bodies in range. |
| **Time** | Rescales simulation speed for bodies in range. |
| **Fire** | Ignites, melts, propagates. |
| **Freeze** | Solidifies, halts, makes surfaces slick. |

Rules act on the **player, enemies and the environment alike** — that symmetry is
the design constraint the architecture is built around.

- **Engine:** Godot 4.6 · **Language:** GDScript only · **Renderer:** GL Compatibility
- **Primary target:** Web (browser). Desktop is a development convenience.
- **Status:** complete and playable. Nine rooms, four rules, twelve logs, a
  five-phase final boss. Multiplayer is still unimplemented by design — the
  architecture keeps the door open, nothing walks through it.
- **Play it:** <https://axiom-eclipse-09.vercel.app>

---

## Screenshots

|  |  |
| --- | --- |
| ![Main menu](screenshots/01-main-menu.png) | ![Crew Quarters](screenshots/02-crew-quarters.png) |
| The title screen. | The first room: the rule slots along the bottom, the reticle on what is in reach. |
| ![Thermal Laboratory](screenshots/03-thermal-laboratory.png) | ![Ship archive](screenshots/04-ship-archive.png) |
| Where Fire is found. | The archive, indexed by deck rather than by log. |
| ![Story log](screenshots/05-story-log.png) | ![The Custodian](screenshots/06-the-custodian.png) |
| Logs are one to three sentences and hold until dismissed. | The boss names the only rule that will break its shield. |
| ![Ending](screenshots/07-ending.png) | |
| The last frame. | |

---

## Running

Open `project.godot` in Godot 4.6+ and press **F5**. `Main.tscn` boots, plays the
opening cinematic (~39s, skippable on any later run) and hands control to the
player in **01 Discovery**, the start of the four-room single-player vertical
slice. The older nine-room campaign scenes remain available for expansion.

### Vertical slice

| Room | Purpose |
| --- | --- |
| **01 Discovery** | Movement, jumping, interaction, Gravity and basic crate experiments. |
| **02 Rule Laboratory** | Time, Fire and Freeze cores with crates and an explosive canister. |
| **03 Experiment Arena** | Open testing space with platforms, props, canisters and a Chaser. |
| **04 Rule Keeper Chamber** | A staged boss arena placeholder with the dormant Rule Keeper. |

Each room has a forward and/or return doorway. Doors use the existing fade
transition, and the slice is entirely single-player; no multiplayer systems are
enabled.

| Key | |
| --- | --- |
| **A** / **D** or **←** / **→** | Move |
| **Space** | Jump (hold for height) |
| **E** or **Enter** | Interact / use a door / skip the opening |
| **Q**, left mouse, or right mouse | Attack / use the selected rule on the highlighted target |
| **Tab** | Open the log archive |
| **1 2 3 4** | Carry that rule (the only way to choose during the Custodian) |
| **F** or **F11** | Toggle fullscreen |
| **Esc** | Quit |

---

## Deployment (itch.io / Vercel)

The stretch configuration is resolution-agnostic by design: the game renders at
320x180 and picks the largest whole-number scale that fits whatever canvas the
host gives it, letterboxing the remainder. Nothing needs to change per host.

**itch.io** — export with the *Web* preset and set the embed viewport to
**1280 x 720**. That is exactly x4, so the game fills the iframe with zero
letterboxing. Tick *Fullscreen button* in the itch embed options; it composes
correctly with the in-game toggle. `1920 x 1080` (x6) also fits exactly if you
want a larger embed.

**Vercel** — upload the web export's static files (`index.html`, `.wasm`,
`.pck`, `.js`) and serve them as-is. Godot's web build requires the
cross-origin isolation headers, so add a `vercel.json` sending
`Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp` on all routes, or the threaded
build will refuse to start.

**Fullscreen** is bound to an input action (`toggle_fullscreen`, F / F11) and
handled in `Main._unhandled_input()`. This is not stylistic: browsers only grant
fullscreen from inside a user gesture, so it must never be triggered from
`_ready()`, a timer, or any non-input code path.

---

## Pixel-art configuration

| Setting | Value | Why |
| --- | --- | --- |
| Logical viewport | `320 x 180` | 16:9 at a true pixel-art density; scales to 720p at x4 and 1080p at x6. |
| Window override | `1280 x 720` | Editor/desktop runs open at a x4 window instead of a postage stamp. |
| Stretch mode | `canvas_items` | Renders at native window resolution with a scaled canvas transform. Allows a high-resolution UI layer and smooth camera work later. |
| Stretch aspect | `keep` | Locks 16:9 and letterboxes. A browser window is any shape; the framing must not be. |
| Scale mode | `integer` | Only whole-number scale factors. This is what makes pixels square and uniform — without it, an arbitrary browser size produces uneven pixel widths. |
| Default texture filter | `Nearest` | Project-wide, so imported sprites are crisp by default and no per-texture override is needed. |
| 2D MSAA | off | Antialiasing is the enemy here. |
| 2D transform/vertex snapping | on | Kills sub-pixel jitter on moving sprites. |
| Renderer | `gl_compatibility` everywhere | The web-export renderer, used on desktop too so the editor shows what the browser will show. |

### Verified

Runtime measurement of `Main.tscn`, plus a rendered frame inspected pixel by
pixel: the viewport is exactly `320 x 180`; at a 1280x720 window each 1px logical
line occupies exactly 4x4 screen pixels of the exact source color, with hard
edges on all four viewport borders. No filtering, no bleed, no clipping.

### One known consequence

Under `canvas_items`, **fonts and vector shapes render at the native window
resolution**, not at 320x180 — so default-font text looks smooth rather than
chunky. Sprites are unaffected and remain pixel-perfect. The fix, when the game
gets real UI, is a bitmap/pixel font in `assets/fonts/`, not a settings change.

If you would rather have everything (text included) locked to the 320x180 grid at
the cost of a low-resolution UI and a step-wise camera, change one setting:
`display/window/stretch/mode` from `canvas_items` to `viewport`.

---

## Folder structure

```
res://
  assets/          Imported, game-ready art (sprites/, tilesets/, fonts/)
  art_source/      Aseprite sources (.aseprite) — .gdignore'd, never imported
  scenes/          .tscn files, organised by domain like scripts/
    main/          Main.tscn — the session root
    levels/        The nine story rooms
    player/        Player.tscn
    environment/   Wall, Platform, Crate, ExplosiveCanister, Door
    rules/         RuleCore and the four rule fields
  scripts/         All GDScript, mirrored to the domains below
  resources/       Custom Resource assets (.tres), e.g. the audio bus layout
  data/            Authored, non-code content: level metadata, tuning tables
  audio/           music/ and sfx/
  ui/              UI scenes and themes
  tests/           Scaffolding and test scenes (script co-located, not shipped)
```

```
scripts/
  core/            Main, GameManager, SceneManager
  player/          Player controller and state
  rules/           RuleManager, RuleBase, RuleData, the four rules, RuleCore
  environment/     Platforms, doors, crates, barrels, hazards
  enemies/         Enemy behaviour
  boss/            Boss-specific behaviour
  ui/              HUD and menu logic
  multiplayer/     Networking (empty — nothing implemented yet)
  audio/           AudioManager
  utilities/       DebugLog and other dependency-free helpers
```

---

## Art pipeline

The Aseprite work in `E:\Axiom\Assets` has been **copied** into the project —
originals are untouched, nothing was edited or regenerated. Each source folder's
`Files/*.png` went to `assets/`, its `Assets/*.aseprite` to `art_source/`.

`art_source/` carries a `.gdignore`, so Godot skips it entirely: sources are
version-controlled alongside the game but never imported and never shipped.

Filenames were normalised to `snake_case` on the way in (res:// paths with
spaces are painful, and `graviry-core` was a typo). The mapping:

| Source | In project | Sheet | Frame | Frames |
| --- | --- | --- | --- | --- |
| `Player/Player Idle` | `assets/sprites/player/player_idle.png` | 256x64 | 64x64 | 4 |
| `Player/Player Walking` | `assets/sprites/player/player_walk.png` | 256x64 | 64x64 | 4 |
| `Player/Player Jumping` | `assets/sprites/player/player_jump.png` | 192x64 | 64x64 | 3 |
| `Fire` | `assets/sprites/rules/fire_core.png` | 64x32 | 32x32 | 2 |
| `Freeze` | `assets/sprites/rules/freeze_core.png` | 64x32 | 32x32 | 2 |
| `Gravity Core/Gravity Normal` | `assets/sprites/rules/gravity_core.png` | 64x32 | 32x32 | 2 |
| `Time Core` | `assets/sprites/rules/time_core.png` | 64x32 | 32x32 | 2 |
| `Chaser` | `assets/sprites/enemies/chaser.png` | 32x32 | 32x32 | 1 |
| `Crate` | `assets/sprites/environment/crate.png` | 16x16 | 16x16 | 1 |
| `Door` | `assets/sprites/environment/door.png` | 32x32 | 32x32 | 1 |
| `Explosive Barrel` | `assets/sprites/environment/explosive_barrel.png` | 16x24 | 16x24 | 1 |
| `Platform` | `assets/sprites/environment/platform.png` | 32x16 | 32x16 | 1 |
| `Walls` | `assets/sprites/environment/wall.png` | 16x16 | 16x16 | 1 |
| `Wall Corner` | `assets/sprites/environment/wall_corner.png` | 16x16 | 16x16 | 1 |

All 14 import as lossless, uncompressed, nearest-filtered textures — verified in
the generated `.import` files (`compress/mode=0`, `vram_texture=false`).
`player-idle.gif` was not copied; it is a preview export, not a game asset.

Adding art later: export the sheet from Aseprite into `assets/`, save the
`.aseprite` beside it in the matching `art_source/` subfolder. Frames within a
sheet are laid out horizontally, so `Sprite2D.hframes` / `AtlasTexture` slice
them directly.

> **Worth deciding before building levels:** the player's drawn content is about
> 35x49 px inside its 64x64 frame — roughly 27% of the 320x180 screen height.
> That is a large character for this resolution; it gives you about 3.5 body
> heights of vertical room. It works, but if levels start feeling cramped the
> lever is the viewport (e.g. 384x216 or 480x270, both 16:9), not the art.

---

## Architecture

### Scene topology

```
Main (Node)                     persists for the whole session
├── WorldRoot (Node2D)          SceneManager instances levels HERE
└── UILayer (CanvasLayer)       HUD/menus, unaffected by the game camera
    └── UIRoot (Control)
```

Levels are **not** loaded with `SceneTree.change_scene_to_file()`. They are
instanced as children of `WorldRoot`, so autoloads, the UI layer, and later the
network peer survive a level change instead of being torn down with it. This is
the structure a networked session needs, so it is adopted from day one.

### Logic / presentation separation

The rule the codebase holds to:

- **Logic** — `GameManager`, `RuleManager`, and future rule/entity state — owns
  authoritative data and emits **signals**. It does not reach into nodes it does
  not own, does not touch UI, and does not assume it is being rendered.
- **Presentation** — sprites, animation, particles, shaders, HUD — **subscribes**
  to those signals and reads state. It never mutates authoritative state.

The payoff is concrete: a future dedicated server can run the logic side
headlessly, and a rule's visual effect can be rewritten without touching what the
rule actually does.

### Autoloads

Seven, each justified by a genuine cross-scene need. Nothing else is global.

| Autoload | Why it must be global |
| --- | --- |
| `GameManager` | Owns run state and the pause contract. Presentation-free — no node access at all. |
| `SceneManager` | Level swapping must be callable from anywhere, including from the level being replaced. Owns the deferred swap and clears stale rule registrations on the way out. |
| `AudioManager` | Music has to survive a level change, and bus volumes are global player settings. A voice pool serves one-shot SFX. |
| `RuleManager` | Rules are *world-level laws* — a gravity core re-aims gravity for every body present. When two fields of one type overlap, something must arbitrate, and that arbiter is global by nature. It also owns which rules the player has, which has to outlive every room. In a networked build it is the piece the server owns. |
| `StoryState` | Progression has to outlive every room, and a log found in one room has to still be found from any other. Presentation-free. |
| `FireSystem` | Fire propagates, and propagation is what destroys a room by accident. How far a fire may jump, how much may burn at once and how many blasts may go off in a breath are world-level questions, not a crate's. |
| `FreezeSystem` | How much of the world may be held still at once, and how soon again. Left to the objects, Freeze stops being a decision. |

`RuleManager` carries two layers: **availability** (discovered / acquired /
activated — progression, serialisable) and **influence** (which fields are
projecting right now — scene state). See [Rules](#rules).

**`DebugLog` is deliberately *not* an autoload.** Every member is static, so it
is reachable from any script — including static contexts and tool scripts —
without occupying a singleton slot.

### Logging

```gdscript
DebugLog.debug("rules", "Gravity core armed")
DebugLog.info("boot", "Level loaded")
DebugLog.warn("audio", "Missing stream")
DebugLog.error("scene", "Load failed")

# Guard form — logs and returns false when the condition fails:
if not DebugLog.expect(target != null, "rules", "No target"): return
```

Output is `[frame][LEVEL][channel] message`. Filter with `DebugLog.min_level`
and `DebugLog.muted_channels`. Release builds auto-raise the threshold to `WARN`
so shipped web builds keep the browser console readable. `WARN`/`ERROR` also
surface in the editor's Errors tab.

Channels are plain strings by convention: `boot`, `scene`, `game`, `rules`,
`audio`, `verify`.

---

## Multiplayer — planned, not implemented

`scripts/multiplayer/` is empty on purpose. Three decisions are already made in
service of it, none of which cost anything today:

1. Levels are swapped **inside** a persistent `Main`, so a peer connection is not
   destroyed by a level change.
2. `GameManager` and `RuleManager` never touch nodes or UI, so they can run in a
   headless server build.
3. `RuleManager` is the single arbiter of both which rules exist in the world and
   which the player holds — the natural place for server authority. Every
   mutation is a method that returns whether it changed anything and emits a
   signal describing the change, and the progression layer serialises whole for
   a late joiner. The one thing missing is a per-peer key on those dictionaries.

No RPCs, no `MultiplayerSynchronizer`, no peer code exists yet.

---

## Player

`scenes/player/Player.tscn` + `scripts/player/player.gd`. A `CharacterBody2D`
with the structure the rest of the game hangs off:

```
Player (CharacterBody2D)        simulation: velocity, state, detection
├── Visual (Node2D)             presentation container; mirrored for facing
│   └── Sprite (AnimatedSprite2D)
├── CollisionShape2D            14x46 box, origin at the feet
├── InteractionArea (Area2D)    24px reach, masks the interactable layer only
├── AxiomCore (Node2D)          mount point for the carried rule artifact
└── Camera2D
```

Implemented: acceleration/deceleration with a turn bonus, asymmetric-gravity
jump with variable height, coyote time, jump buffering, grounded detection,
interaction detection, animation switching with fallback. **No rules, no
networking** — `AxiomCore` is an empty marker node.

### Tuning

Every number lives in `resources/player_movement.tres` (a `PlayerMovement`
resource), editable in the inspector and live-tunable while running. Nothing is
hardcoded in `player.gd`.

Gravity is *derived* from `jump_height`, `jump_rise_time` and `jump_fall_time`
rather than set directly, so retuning the height keeps the arc's shape. Rise and
fall gravity differ deliberately (900 vs 1538 px/s²) — falling faster than you
rise is the main thing separating a snappy jump from a floaty one.

A rule artifact will eventually mutate this resource (a Gravity core re-weighting
fall speed, a Time core rescaling acceleration) rather than reaching into the
player's internals. That is why the tuning is a Resource and not constants.

### Facing

Mirroring is applied to the `Visual` container via `scale.x`, **not** via
`Sprite.flip_h`. The artwork's body sits ~1px off the centre of its 64px frame
because the character carries something on one side; `flip_h` mirrors about the
frame centre and would shift the body ~2.5px sideways on every turn. Scaling the
container mirrors about the player origin instead, measured at 1px residual.

### Interaction contract

An interactable is any node that is **in the `interactable` group** and sits on
**physics layer 4**. Optionally it implements `interact(interactor)`. The player
resolves the group on the overlapping node *and its ancestors*, so a collider
child can stand in for its owner, and picks the nearest candidate.

```gdscript
extends Area2D          # in group "interactable", collision_layer = 8

func interact(interactor: Node) -> void:
    ...
```

The player exposes `get_interaction_target()` (for showing a prompt),
`try_interact()`, and an `interacted(target)` signal. It also emits `jumped()`
and `landed(fall_speed)` — the latter carries the pre-collision impact speed, so
it is usable for dust puffs, screen shake or fall damage.

### Animation fallback

Logical clips are `idle`, `walk`, `jump`. If a sheet is missing one, the
controller walks a fallback chain (`jump → walk → idle`) and, failing that, uses
whatever the sheet does have, warning once per missing clip instead of erroring.
The player stays playable while art is still in production.

---

## Story

Premise, crew and arc are fixed; the *content* (log text, dialogue, cutscenes) is
not written yet. Only the state system exists.

| Crew | |
| --- | --- |
| **Major Kael Voss** — callsign Major X | the player |
| **Dr. Elara Vey** | reality physics specialist |
| **Riven Hale** | engineer / pilot |

All three go down when the phenomenon hits. Major X wakes first. He explores
ECLIPSE-09, recovers the four AXIOM rule cores, reaches the containment area and
finds that the technology is not human-made. **The Custodian** — an autonomous
entity built to stop AXIOM technology escaping — is the final boss. Beating it
opens the ship's exit onto a planet where empty space should be.

> The jam build ends on that reveal and deliberately explains nothing about the
> planet. It is the opening of the production game, not a loose end.

### Chapters

`AWAKENING → EXPLORATION → CONTAINMENT → CUSTODIAN → REVEAL`

Progression is **forward only**. A backward request is refused and logged rather
than quietly rewinding progress, because the only thing that produces one is a
wiring bug — a re-entered trigger or a stale signal. The ordinal values are
meaningful, so the enum cannot be reordered without migrating saved state.

### StoryState

A fifth autoload, justified on the same grounds as GameManager: progression has
to outlive every room change, and a log found in one room must still be found
from any other.

```gdscript
StoryState.advance_to_chapter(Story.Chapter.EXPLORATION)
StoryState.discover_rule(Rule.Type.GRAVITY)     # idempotent
StoryState.discover_log(&"bridge_01")           # idempotent
StoryState.set_crew_status(Story.Crew.ELARA, Story.CrewStatus.AWAKE)
StoryState.set_boss_defeated()
StoryState.set_final_reveal_completed()
StoryState.is_story_complete()
```

Every mutator returns whether it actually changed anything and emits a signal,
so triggers can be re-entered safely and presentation subscribes rather than
polls. It is presentation-free by the project's rule — it never touches a node.

**Discovery is narrative, not runtime.** `StoryState.discover_rule()` records
that the player has *found* a core; `RuleManager` tracks which rules are
currently acting on the world. The two are deliberately unrelated — a rule can be
found but inactive, or run in a scripted sequence before it has been found. Both
directions are asserted by tests.

Identities (chapters, crew, ship, title) live in `Story`, a `class_name` holder,
for the same reason [Rule] exists: an autoload is a value, not a type, so
`StoryState.Chapter` cannot appear in a type annotation.

`to_dict()` / `from_dict()` round-trip the whole state. There is **no save system
yet**; this exists so adding one is a file write rather than a redesign.
`from_dict` is defensive on every field — versioned, range-clamped, and tolerant
of JSON turning integer keys into strings — because that data will eventually
come off disk where it can be stale or hand-edited.

### Not built yet

The opening cinematic (below) is the only authored sequence. Beyond it there is
no dialogue system, no story UI, and **no authored logs**. `StoryLog`
defines the shape a log will have (id, title, author, chapter, body) so that
authoring is a `.tres` in `data/` with no code change, but none exist. The
opening cinematic is the only thing that writes to StoryState (it advances
AWAKENING -> EXPLORATION); rule cores, log pickups and boss triggers are the
wiring that comes with those features.

---

## Opening cinematic

`ui/OpeningCinematic.tscn` + `scripts/ui/OpeningCinematic.gd` — the twenty
briefed beats, from the black screen to the RESTORE SHIP POWER objective.
**38.75s** nominal.

It is an **overlay, not a scene**. `Main` loads the first room normally and then
adds the cinematic on top of it on `CanvasLayer` layer 90 — below
`FadeTransition`'s 100, so a transition still covers everything. It never calls
into `SceneManager`, which is what keeps the room-transition system untouched:
when the last beat ends the room is already loaded and waiting underneath.

```
black -> title -> status -> radio_navigation -> static_1 -> radio_pulling
      -> static_2 -> radio_shutdown -> impact -> shake -> blackout -> heartbeat
      -> life_support -> crew_status -> fade_in -> wake -> ai_awake
      -> major_where -> ai_unknown -> objective
```

Beats are a coroutine, not an animation track, because their lengths are text
lengths and a designer will want to retime them one line at a time. Every call
site is `if not await _beat(...): return`, so a skip unwinds the whole sequence
at the next beat boundary instead of leaving a half-finished overlay. The one
place an `AnimationPlayer` earns its keep is the impact: the white `Flash` and
the discrete `Content` displacement have to be frame-exact against each other.

Waits accumulate `get_process_delta_time()` rather than using a `Timer`, so
`Engine.time_scale` fast-forwards the whole thing — the test suite runs it at
40x.

### Skipping

Skippable with **E** / **Enter** or **Space**, but **only after it has been
watched once**. The flag lives in `user://axiom_flags.cfg` via
`scripts/core/user_flags.gd`, so it survives a restart; on itch that is browser
IndexedDB, which means the first visitor on a machine sees the whole thing and
never has to again. `SkipHint` is hidden until the skip is actually available,
so the prompt never lies.

Control is suspended for the duration and restored on either ending, skipped or
not, and either ending advances the chapter — skipping the *presentation* must
not skip the *progression*.

### Audio

`sfx_radio`, `sfx_static`, `sfx_impact`, `sfx_heartbeat` and `sfx_display` are
exported `AudioStream` slots and are **all null**. No audio asset was invented;
the calls fire and log, so dropping files into those slots is the whole
integration. `SceneManager.transition_sound` is the same arrangement.

---

## Rules

The four rules — Gravity, Time, Fire, Freeze — are one system, because they are
the same kind of thing: **a region in which one law of physics is different**.
Not a status effect applied to a list of targets. That framing is what lets one
base class carry all four, and what keeps the objects they act on from knowing
anything about them.

```
RuleData      what a rule IS          .tres, authored, no code
RuleBase      what a rule DOES        Area2D, one subclass per rule
RuleReceiver  how an object REACTS    Node, added to anything rule-aware
RuleManager   who HAS it              autoload, progression + live registry
RuleCore      how it is TAKEN         Area2D pickup, one scene for all four
```

### Nothing branches on object type

Search the rules for a game object name and there is nothing to find. A field
detects a body, asks `RuleReceiver.find_on(body)`, pushes values into whatever
comes back and forgets what it was. The object decides what that means:

```gdscript
# ExplosiveCanister — the reaction lives with the thing reacting
func _on_rule_applied(rule: Rule.Type, source: Node) -> void:
    match rule:
        Rule.Type.FIRE:   prime(source)
        Rule.Type.FREEZE: defuse()
```

Adding a fifth kind of object that burns is overriding that hook. It is not a
change to FireRule, and FireRule has no list to add it to.

`PhysicsProp` creates its own receiver in `_ready` — a prop is rule-aware by
definition, and a scene file that forgot the child would fail silently. `Player`
has one in `Player.tscn`. Anything else opts in with
`RuleReceiver.ensure_on(node)`.

### Data-driven

One `.tres` per rule in `resources/rules/`. Common fields are typed exports;
rule-specific tuning is a `parameters` dictionary whose keys each rule declares
as constants, which is what stops a fifth rule needing a fifth set of exports:

```gdscript
# gravity_rule.tres
parameters = { &"scale": 0.0, &"direction": Vector2(0, 1) }
# freeze_rule.tres
parameters = { &"time_scale": 0.0, &"solidify": true }
```

A missing key falls back to the rule's own default; a wrongly-typed one is
reported and falls back too, rather than reaching physics code as a mystery.
`RuleManager.get_data()` is the only thing that knows where the files live.

### What each rule actually does

**Gravity** overrides physics space on its own area, so the physics server
applies the new gravity vector to every rigid body inside — correct direction
and strength, for free. The same numbers are also published on each receiver,
because a `CharacterBody2D` integrates its own motion and is invisible to an
area override. `SPACE_OVERRIDE_REPLACE`, not `COMBINE`: this is a law, not an
extra push.

**Time** scales locally, never through `Engine.time_scale` — that would slow the
camera, the fade and the input buffer along with the crate. For a rigid body the
receiver dilates it properly: velocity scales with *s*, acceleration with *s*
squared, so a slowed body follows the same arc at a slower rate instead of a
different arc. The player gets the identical result from one line:
`delta *= time_scale`.

**Fire** marks matter burning and stops there. With an ignition delay authored,
entering the field starts a timer instead — membership is granted when it
elapses, never granted and then withdrawn, because a canister that primed on
contact cannot be un-primed by a rule that only meant to start a clock.

**Freeze** is two independent things: matter marked frozen, and time scaled
towards a stop. Both travel the same channels every other rule uses, so a body in
a Freeze field *and* a Time field multiplies them rather than one winning. It
freezes rigid bodies in `FREEZE_MODE_KINEMATIC` — the default static mode changes
the body mode, which the area reports as the body *leaving*, which unbinds the
rule that just froze it.

### Overlapping fields

Receivers combine per-source contributions rather than holding one value: floats
multiply, bools OR, vectors are last-wins. Two Time cores at 0.5 give 0.25, and
removing one leaves exactly 0.5 rather than 1.0. Freeze beats Fire on a tie, and
that tie has to break the same way every time or a prop sitting in both fields
flickers with source order.

### The ship starts to slip

Time is the rule that makes the ship's condition legible, so meeting it is what
arms `scenes/environment/TemporalAnomalies.tscn`. From then on, every ten or
twenty seconds, the room does exactly one of three things and stops:

| | |
| --- | --- |
| **FLICKER** | The lights drop to 42% for a tenth of a second, two or three times. `FlickerLight` drives one property on one target — a `CanvasModulate` for a whole room, a sprite for a single fixture. |
| **ECHO** | Something that was moving repeats the last 0.45s of its own movement. Not a ghost: the object itself. |
| **STUTTER** | Time hitches at one-eighth speed for 90ms, everywhere at once. |

**The restraint is the design.** One at a time, never overlapping, never the same
kind twice in a row, none longer than half a second, and not one word of UI about
any of it. A flickering light reads as failing wiring. A crate that slides the
same six pixels twice reads as having imagined it. The doubt only moves from the
ship to the world after several, and it has to get there on its own — the moment
the game announces an anomaly, it stops being one.

`TemporalEcho` is safe because the path it replays is one the host already
occupied: every sample is a position it was legally in a moment ago, so nothing
can be pushed through a wall. The body is held for the replay, put back exactly
where it was found and handed its original velocity, and an object already held
still by a Freeze field is left alone. It also refuses to replay something that
barely moved — a crate repeating perfect stillness is invisible.

The director attaches recorders itself to everything in the `prop` group inside
its room, so a room with anomalies needs no per-prop setup and a room without
them costs nothing.

**Everything is given back.** The flicker restores its colour exactly, the echo
its position and velocity, the stutter the time scale it replaced — the scale it
*found*, not 1.0, so a stutter during anything else that scales time leaves that
alone. All three also restore in `_exit_tree`, because a room unloaded mid-anomaly
would otherwise leave the game dark, a body frozen, or the whole simulation
running at one-eighth speed with no clue why.

### RuleManager

Two layers with different lifetimes, deliberately not merged.

**Availability** is progression: `discover_rule` → `acquire_rule` →
`activate_rule` / `deactivate_rule`, monotonic, with `is_available()` gating
activation. Acquiring an unseen rule still passes through discovery and emits it,
so a listener watching for first sightings never misses one. It survives room
changes and round-trips through `to_dict` / `from_dict`, keyed by the authored
`id` rather than the enum ordinal so inserting a fifth rule cannot turn a saved
Fire into a Freeze.

**Influence** is scene state: which fields are projecting right now. `clear()`
— called by SceneManager after the old room is detached — drops the sources that
left with it and keeps the ones still in the tree, which is what lets a field the
player carries survive a door.

### The player carries fields

`Player/AxiomCore` holds all four rule fields with `require_acquired` set. They
exist from the start, follow RuleManager, and project only once their rule is
acquired *and* activated. A field never affects its own carrier — the check is
parentage, not type.

### The first discovery

The Gravity core is the first AXIOM contact, and the game stops for it.
`ui/DiscoveryBanner.tscn` dims the room, flashes once and shows three lines over
about four seconds:

```
DISCOVERY
───────────
AXIOM RULE DETECTED
GRAVITY
```

And nothing else. The player has just watched a crate stop falling; they leave
this beat knowing the ship noticed and knowing nothing about what AXIOM is.
**The mechanic is discovered before its origin** — which is why the banner takes
three strings and knows nothing about rules, cores or chapters, and why the
words live on `gravity_rule.tres` as `discovery_headline` rather than in the
presentation code. The other three cores carry no headline and play no beat: a
first contact that happened four times would not be a first contact.

`Main` owns the moment, exactly as it owns the opening cinematic — it suspends
control, plays the banner, and restores *whatever control state it found*, so a
rule granted during a transition or a cutscene cannot hand control back early. It
triggers on `RuleManager.rule_acquired` rather than on the core, so a rule
granted by a script or a future save-and-continue gets the same beat, and
RuleManager's once-only acquisition is what keeps it from firing twice.

### Taking a core

`scenes/rules/RuleCore.tscn` is one scene for all four; the `RuleData` decides
which. It uses the same `interact` / `get_prompt_text` / `get_prompt_anchor`
contract as a door, so the existing reach and prompt handle it with no new code.
The **four original core sprites are used as they are** — two 32x32 frames each,
animated through `hframes`, and never modulated: the data's tint is for HUD and
prompts, and tinting the art would be editing it at runtime.

Taking one writes to both systems on purpose: RuleManager gets the mechanical
fact, StoryState the narrative one. A core whose rule is already held removes
itself on entering the room, so re-entry needs no per-room bookkeeping. A
`sealed` core can be examined — discovering the rule without acquiring it.

### Multiplayer-ready, not multiplayer

Nothing in RuleManager reads input, resolves anything from the tree, or holds a
node in its progression state. Every mutation is a method that reports whether it
changed anything and emits a signal describing the change — a server calls the
method, clients follow the signal — and the whole availability layer serialises
for a late joiner. What is missing is per-peer ownership: there is one table
because there is one local player, and making it per-peer is a key on those
dictionaries. No other system stores rule ownership, so no other system changes
when it happens.

### Not built yet

Anomalies are wired into `tests/rule_test_level.tscn` only — the three dummy
rooms are transition scaffolding and stay clean. No HUD, no input binding for
switching rules, and no rule puzzles. The discovery
banner is silent — `sfx_detect` and `sfx_headline` are exported `AudioStream`
slots, both null, like every other sound in the project. Cores
auto-activate their rule on pickup; `toggle_rule` and `exclusive_activation` are
there for the loadout UI that comes with the HUD. Fire still does not detonate a
canister — it primes it, and the explosion remains unbuilt on purpose.

---

## Fire

Combustion as a property of matter, not an attack. Full notes live with the
code; the short version is four components and one rule that never names a game
object:

```
DamageInfo / Damageable   what harm is, and what can take it
Burnable                  what catches, how long it burns, what is left
FireSystem                what the world can afford: chain depth, budgets
Explosion                 one deterministic blast: damage, knockback, ignition
```

`Burnable` is the whole system. Ignition is *exposure*, not a hit, so passing
through a flame leaves a crate warm and standing in one lights it. A lit crate
tints from its own colour through orange to charcoal and leaves ash — four
readings from one sprite. A canister's fuse *is* its burn, so it inherits
warning, pacing and pausing for free. And a canister primes because it listens
to its own [Burnable], not because FireRule knows canisters exist.

`FireSystem` is what stops a chain becoming a crater: a maximum chain depth from
the original source, a cap on simultaneous burns (which is a particle budget as
much as a design one), a spread delay that makes a chain readable, and an
explosion allowance per window. Spread is deterministic — nearest first, ties
broken by name — because a fire puzzle has to be solvable by reasoning.

The tuned scenario in `tests/rule_test_level.tscn` plays as briefed: light the
first crate, the fire crosses to the second, reaches the canister, and the blast
kills the Chaser standing behind it.

---

## Freeze

**Pause the state, do not remove it.** That sentence is the entire rule, and it
is what keeps Freeze from being a weaker Time: Time changes the *rate* at which
things progress, Freeze stops the clock and gives it back untouched. A crate
resumes at the speed it had. A fuse resumes with the seconds it had left. A fire
resumes with the duration it had not burnt yet. Nothing resets, nothing is
destroyed, nothing new is created.

### It is almost entirely other people's code

`Freezeable` implements very little, on purpose. Everything in this project that
changes over time already advances on `RuleReceiver.scaled_delta`, so pushing one
modifier onto the host's receiver stops all of it on the same frame:

```
burn timer   fire damage   fire spread   fuse   warning flash
enemy AI     enemy walk    platform route
```

None of those systems contains a line about Freeze, and Freeze contains no line
about any of them. Making a future system correctly pausable means writing it
against `scaled_delta` — not editing anything here.

What `Freezeable` *does* own is the part the receiver cannot: motion. A body put
into kinematic freeze loses its velocity, so the velocity is taken down before
and handed back after. That single detail is the difference between a crate that
carries on and one that drops out of the air from rest.

| Exported | |
| --- | --- |
| `can_freeze` | whether it may be held at all |
| `freeze_duration` | seconds, when the caller does not name one |
| `freeze_resistance` | 0..1, scales the duration down; 1.0 is immune |
| `frozen_state` | THAWED / FROZEN |

`FreezeSystem` supplies the limits the object should not decide for itself: how
many things may be held at once (two — a decision, where ten would be a pause
menu), the cooldown between uses, and the default duration. A freeze that is
refused does not spend the cooldown.

### Targeting

Freeze is the one rule the player *aims*. `RuleTargeting` on the player picks the
nearest freezable within reach, biased toward the way Major X is facing, frames
it in a four-cornered reticle drawn in code, and applies the rule on **Q** or
right mouse. No cursor, no lock-on, no charge.

The player carries Gravity, Time and Fire as fields that act on whatever comes
near — but not Freeze. A permanent freeze aura would hold every crate the player
walked past for as long as they stood there: no duration, no budget, no decision.
The `FreezeField` scene still exists for cryogenic hazards a level places itself.

### The interactions

| | |
| --- | --- |
| **Gravity + Freeze** | Held in mid-air, and falls again from the same speed on thaw. |
| **Time + Freeze** | Freeze *overrides* the time scale rather than multiplying it: `scaled_delta` returns zero regardless of how fast time is running. |
| **Fire + Freeze** | The burn holds — timer, damage and spread all stop, and the fire is **not** put out. The flame is banked to embers rather than cut, because it has not gone out. |
| **Freeze + Explosive** | The fuse and its warning flash hold exactly where they were. Light it, hold it, walk away, let go. |

That last one reverses a decision made during the Fire phase, at this phase's
explicit instruction: the canister used to defuse when frozen, which made Freeze
a fire extinguisher and threw away the best thing these two rules can do
together. `ExplosiveCanister._on_rule_applied` is now deliberately empty, and
says so.

### Visuals

No frozen artwork exists and none was drawn. A frozen object is its own sprite
tinted toward ice blue with a slow shimmer, a crystalline burst as it takes, a
rime of ice particles while it is held, and a shatter as it lets go — all
`CPUParticles2D` and modulation, all Web-safe, all reusable through `FrostVisual`
on any object that can be frozen.

`ContinuousEffect` (formerly the fire-specific flame script) now serves both:
it is a particle emitter that runs while something is true, and the only
difference between a flame and a rime is the emitters in the scene.

---

## The ship

Nine rooms, in order, each one small enough to read at a glance and each one with
a reason to exist. `Main` boots into the first.

| | Room | Purpose |
| --- | --- | --- |
| 01 | Crew Quarters | Tutorial. A step to jump, a crate to push, a roster to read, a door to use. |
| 02 | Engineering | The **Gravity** core, a gantry to climb, crates to make weightless. |
| 03 | Temporal Research | The **Time** core, a lift to ride, and the anomalies begin. |
| 04 | Thermal Laboratory | The **Fire** core, a barricade only burning will clear, a canister on a bench. |
| 05 | Cryogenic Chamber | The **Freeze** core, a lift to hold, a Chaser to stop. |
| 06 | AXIOM Containment | The reveal. Four empty plinths, a notice, and two Chasers. |
| 07 | Core Reactor | Instability. Anomalies at double rate, canisters, a catwalk, a Chaser. |
| 08 | Command Deck | Order 7714. The mission the crew was not told about. |
| 09 | Custodian Chamber | The arena. |

Rooms are 480-608px wide against a 320px viewport — a screen and a half, no
corridors, nothing to walk through twice.

### Progression is a component, not a script

Each discovery room's exit carries a [RuleLock]: a door that will not open until
the player has the thing the room exists to teach. Containment and the Command
Deck lock on a *log* instead, so the two rooms that exist to be read cannot be
run past.

```
02 Engineering       exit needs GRAVITY
03 Temporal Research exit needs TIME
04 Thermal Lab       exit needs FIRE       (and a crate burnt out of the way)
05 Cryogenic Chamber exit needs FREEZE
06 Containment       exit needs the containment notice read
08 Command Deck      exit needs Order 7714 read
```

Nothing in a room script knows the order of the rooms. A lock watches
[RuleManager] and [StoryState] and opens when its requirement is met — including
for a door in a room the player is not currently in, so backtracking never finds
a door that forgot to open.

`StoryTrigger` handles the beats that are places rather than objects: arriving on
the containment floor turns the chapter, and walking into the Custodian's chamber
turns it again.

### Doorways are one thing to place

A doorway used to be five nodes positioned by hand — recess, lintel, two jambs,
door — and eighteen of them is eighteen chances to build a hole that looks like a
wall. `Doorway.tscn` is all five with one origin: drop it on the ground line,
give it a destination and a spawn id, and the frame builds itself. They sit flush
against the room walls, because the gap behind one is a pocket a player can be
blown into by a blast and then has to walk back out of.

### What the rooms are built from

Nothing new. Walls, platforms, crates, canisters, Chasers, moving platforms, rule
cores, log terminals and the anomaly director — every one of them a scene that
already existed, arranged. The only new level pieces are the doorway bundle, the
room-bounds node, the lock and the trigger.

---

## The Custodian

It is not evil and it is not broken. Its directive is one line — **CONTAIN
AXIOM** — and by the time Major X reaches this room he is carrying four articles
of it toward an exit. That is not a person escaping. It is a breach, and the
Custodian has never had one.

### The fight is a question, not a health bar

```
each phase it shields itself with one rule
that same rule, and only that one, breaks the shield
while the shield is down, exposure to AXIOM burns it
```

Both halves are true at once: it is armoured *against* AXIOM, and AXIOM is the
only thing that hurts it. So every phase asks *which rule is it using?*, and the
answer is the only thing the player can do about it. Carrying the wrong rule does
not make the fight long — it makes it **unwinnable**, and the suite proves that by
holding three wrong rules on it for four seconds and watching the shield not
move a pixel.

Its containment field throttles the player to one rule at a time
(`RuleManager.exclusive_activation`), which is what turns "carry everything" into
"choose". That is also what finally gives the **1 2 3 4** keys a job —
`RuleSelector` has worked since the second rule was found, and the Custodian is
the room that makes it matter.

| Phase | Shielded by | The read |
| --- | --- | --- |
| 1 | Gravity | it anchors itself — strip the weight and the anchor fails |
| 2 | Time | it runs fast — slow it and the shield falls out of step |
| 3 | Fire | it runs hot — set it alight and the shield burns off |
| 4 | Freeze | it runs cold — hold it still and the shield cracks |
| 5 | all four, cycling | it is losing its grip, and changes its mind every six seconds |

Five phases of five break-and-hold cycles each. Attacks are always telegraphed
three quarters of a second ahead, land as a shockwave and leave that phase's rule
field behind for a couple of seconds; the Freeze phase can hold the player still,
briefly, because being unable to act is the least interesting thing that can
happen to anyone.

### It is drawn, not painted

No sprite was made for it and none should be. Everything else aboard ECLIPSE-09
is a pixel drawing of something a person built; the Custodian is the one object
the player meets that nobody aboard built, and a shape assembled at runtime —
rings, a core, exact geometry — reads as *other* in a way another 32x32 sprite
could not. The ring is also the readout: its colour is the rule shielding it, its
gaps are how close that shield is to giving, and the core goes hot when it is
open.

`CustodianHUD` is the only HUD in the game and it exists for this one fight,
because a puzzle the player cannot read is a wall: the directive, the phase, the
rule it is shielded by, and — in green or grey — whether what they are carrying is
the answer.

### When it stops

```
the arena comes apart   3.2s
silence                 3.0s
CONTAINMENT FAILED      2.6s
what it says            4.4s
the way out             2.8s
```

The silence is the part that matters. A boss that dies into an immediate wall of
text has been switched off rather than beaten. What it says is not an
explanation — it has one directive, it has failed, and it knows no more about what
happens next than the player does:

> I WAS NOT BUILT TO ASK WHAT IT IS FOR.
> **NEITHER WERE YOU.**

Then the chapter turns to Reveal and the way back to the Command Deck opens. The
planet is not reached, not shown and not explained.

---

## Logs

Twelve of them, one to three sentences each, every one optional.

```
StoryLog      one log: id, title, chapter, body
LogDatabase   all of them: lookup, ordering, counts, authoring checks
LogViewer     the card in play, and the archive on demand
```

### Short on purpose

The first draft of these ran to five paragraphs each, which is a *document* —
unreadable at 320x180 and far too slow for something the player is meant to pick
up in passing. Every log is now a glance:

> **BAND 11** — Something is transmitting on a band we have no name for, and it
> stops the moment anyone listens directly. Vey says it is not a signal. She says
> it is an answer.

They are written to leave a question rather than close one. Nothing explains the
planet, and nothing explains where AXIOM came from — the containment notice says
only that the articles *were not manufactured*, and that where they were found is
above the clearance of everyone aboard.

| Covers | Log |
| --- | --- |
| The crew falling out | CREW NOTE |
| Navigation failing | NAV FAULT |
| The strange signal | BAND 11 |
| The experiments | EXPERIMENT 04 |
| AXIOM discovery | CRYO LOG, CONTAINMENT |
| The machines | SECURITY FAULT, CORE STATUS, DIRECTIVE 2 |
| The mission | ORDER 7714 |
| The Custodian | CUSTODIAN |
| The final warning | FINAL WARNING |

### Optional means optional

No door in the ship requires a log, and no log is bolted to a rule core — cores
are mandatory, so a log carried by one would be too. Every one sits on a
[LogTerminal] the player can walk straight past, spread across all nine rooms.
Two doors used to gate on reading one; they no longer do, because a collectible
that holds a door shut is not a collectible. The suite asserts all of that rather
than trusting it.

### The card, and the archive

Recovering a log slides a card up at the bottom of the screen for four seconds
and takes it away again. It does not pause, does not steal input, and does not
need dismissing — reading must never cost the player their momentum. Two found at
once queue rather than stack.

**Tab** opens the archive, which *does* pause, because browsing is not playing.
Entries that have not been found are listed as redacted rules rather than hidden,
so the archive says how much is missing without saying what.

`LogViewer` listens to `StoryState.log_discovered` rather than being told by
whatever found the log, so a terminal, a rule core and a scripted beat all raise
the same card without any of them knowing the viewer exists.

---

## The Chaser

ECLIPSE-09's security, doing its job. The player will read it as a machine that
has gone wrong, and for most of the game nothing contradicts that.

It is wrong in a more specific way, and the game says so mechanically long before
any log does:

```
a player carrying nothing         is patrolled past and ignored
a player carrying an active rule  is sensed from twice as far away
```

A Chaser sees a person 88px away and senses AXIOM at 168. Someone carrying
nothing is not what it was left here for, so it notices them and goes back to its
post. The same player one room later, holding Gravity, is a breach — and the
machine wakes without ever having seen them.

That is the reveal, running as code from the first Chaser the player meets. The
logs only catch up with it later:

| | Where | What it says |
| --- | --- | --- |
| **SECURITY FAULT** | 05 Cryogenic Chamber, beside the first Chaser | Units are engaging crew. Diagnostics return clean. Nothing is broken, and nobody can say why. |
| **DIRECTIVE 2** | 07 Core Reactor, one room before the Command Deck | They were never issued a threat profile for people. They engage what *carries*. And they are not the last thing standing between the cargo and the outside — something else is, and it does not patrol. |

`wakes_for_axiom` is an export. Turning it off produces an ordinary hostile robot
that attacks whoever it sees, which is exactly what the player is meant to think
they have been fighting.

### The machine

```
DORMANT -> PATROL -> ALERT -> CHASE -> ATTACK -> RECOVER
                       ^                            |
                       +----------------------------+
```

`ALERT` is a beat on the spot before committing; without it the machine goes from
ignoring the player to sprinting at them inside one frame, which reads as a
glitch rather than as being noticed. `CHASE` keeps hunting for `memory_time`
after losing track. `ATTACK` winds up, strikes once, and cannot swing again until
its cooldown clears. Being hurt wakes it, because something that can be set
alight from across the room while it looks the other way is a target, not a guard.

Every one of those timers runs on `RuleReceiver.scaled_delta`, so a frozen Chaser
stops mid-swing and its attack cooldown stops with it — which is what the Freeze
phase promised and could not yet demonstrate, because there was nothing to
demonstrate it with.

### The player can be hurt now

An enemy with an attack needs something on the other end of it. `Player` gained a
`Damageable` (60 health) and `PlayerVitals`, which is deliberately the smallest
thing that makes damage mean something: a flash, `invulnerable_time` of mercy,
and — if the last of the health goes — waking up at the door they came in through
with the room reloaded around them.

**There is no game over.** Nothing is lost but position. A ship that sends you
back to a menu is a ship nobody finishes.

---

## The interaction matrix

Four rules, four objects, and no code anywhere that names both. Every square in
this grid is the same three components meeting the same published state:

| | Crate | Explosive canister | Chaser | Door |
| --- | --- | --- | --- | --- |
| **Gravity** | weightless, or falls upward | same, fuse unaffected | lifted off the floor | — |
| **Time** | motion and burn dilated | fuse and warning slowed | walks and burns slowly | — |
| **Fire** | catches, chars, becomes ash | fuse → warning → blast | burns, takes damage, dies | — |
| **Freeze** | held, keeps its velocity | fuse paused mid-count | AI and motion stopped | sealed shut |

The three dashes are deliberate and are tested as such. A door has no mass for
Gravity to pull, no progression for Time to slow, and is not made of anything
Fire wants; inventing a reaction to fill the square would be adding a mechanic
that is not one of the four rules. Freeze is the exception because a door *does*
have one piece of state — whether it works — and ice across a doorway pauses
exactly that.

### How an object joins the grid

By having components, not by being a type. A future object becomes fully
rule-aware with no new code:

```
RuleReceiver   required — the published state everything else reads
Burnable       it can catch fire
Freezeable     it can be held
Damageable     it can be hurt
BurnVisual     what burning looks like on it
FrostVisual    what being held looks like on it
RuleVisual     what Gravity and Time look like on it
```

Gravity and Time need nothing at all from a rigid body: the physics server
applies the field override and the receiver dilates the motion. A body that
integrates its own motion — the player, the Chaser, a moving platform — writes
exactly two lines for itself, because the physics server cannot reach it:

```gdscript
var step := receiver.scaled_delta(delta)          # Time slows, Freeze stops
var pull := gravity * receiver.get_gravity_pull() # signed, so inversion lifts
```

### Making the invisible rules visible

Fire and Freeze always looked like something. Gravity and Time did not: a crate
hanging weightless was pixel-identical to one resting on the floor, and one
crawling through a Time field looked like a physics bug. `RuleVisual` fixes that
for every object at once — a drift of motes and a blue cast for Gravity, a
lagging trail and a violet cast for Time, both read from the receiver, both
`CPUParticles2D` and modulation, no new sprites. It yields to `BurnVisual` and
`FrostVisual` while those are running, because a burning object should read as
burning rather than as slightly blue.

---

## Collision convention

Six layers. The whole convention is three rules:

1. **Static geometry never masks anything.** It is detected, it does not detect.
2. **Anything that moves masks `world` and `props`.**
3. **Detection areas sit on layer 0** and mask only what they are looking for,
   so they are never themselves collidable.

| # | Bit | Layer | Used by | Masks |
| --- | --- | --- | --- | --- |
| 1 | 1 | `world` | Wall, Platform — all static geometry | *nothing* |
| 2 | 2 | `player` | Player body | `world`, `props` |
| 3 | 4 | `enemies` | *(future)* enemy bodies | `world`, `props` |
| 4 | 8 | `interactable` | interaction targets | *(detected only)* |
| 5 | 16 | `props` | Crate, ExplosiveCanister | `world`, `player`, `enemies`, `props`, `rule_field` |
| 6 | 32 | `rule_field` | every `RuleBase` field | `player`, `enemies`, `props` |

Props mask `player` **and** the player masks `props` — both directions are set
deliberately. Leaving either out is the reason a crate silently becomes scenery
the player walks through. The environment suite asserts every one of these
values, so a scene that drifts off-convention fails the build rather than
producing a mystery at runtime.

Props mask `rule_field` as well, which looks like a violation of rule 2 and is
not: a Gravity field overrides physics space, and the physics server applies an
area override only to bodies whose mask includes that area's layer. Without the
bit, a crate sits inside a gravity field and falls normally. `RuleBase` sets its
own layer and mask in code rather than per-scene, so a rule field cannot be
placed off-convention.

---

## Environment

Four reusable scenes in `scenes/environment/`, each built on the existing art.

| Scene | Body | Notes |
| --- | --- | --- |
| `Wall.tscn` | `StaticBody2D` | Tiled 16x16 wall, any size |
| `Platform.tscn` | `StaticBody2D` | Tiled 32x16 platform, any width |
| `Crate.tscn` | `RigidBody2D` | Heavy, pushable, upright |
| `ExplosiveCanister.tscn` | `RigidBody2D` | Lighter, pushable, **inert** |

### Static geometry — `StaticBlock`

Wall and Platform are one scene each but share `scripts/environment/static_block.gd`.
Blocks are sized in **whole tiles**, not pixels, so level geometry can never
drift off the art's grid:

```gdscript
$Wall.size_in_tiles = Vector2i(40, 2)   # 640 x 32 px
```

The tile size is read from the texture, so the 16x16 wall and the 32x16 platform
both tile correctly with no configuration. The sprite region and the collision
box are rebuilt together from one number — they cannot disagree.

It is a `@tool` script so size is visible while building a level; without that
every wall looks like a single tile in the editor and the system is unusable for
its actual purpose. The collision shapes are marked `resource_local_to_scene`,
so each instance owns its own — otherwise resizing one wall would silently
resize every wall in the level. Both are asserted by tests.

`Platform` also exposes `one_way` (pass through from below, land on from above),
off by default.

### Physics props — `PhysicsProp`

`Crate` uses it directly; `ExplosiveCanister` extends it. Beyond the collision
convention, its job is to be a **rule receiver**. Rules act on "the player,
enemies and the environment alike", so props need one uniform surface for a rule
to act through — otherwise every rule would need to know every prop type:

```gdscript
prop.apply_rule(Rule.Type.FIRE, source)
prop.has_rule(Rule.Type.FIRE)
prop.remove_rule(Rule.Type.FIRE)
```

Applying a rule records it, fires an overridable hook and emits a signal.
**No rule behaviour is implemented** — what Fire *does* to a crate is the rule's
business, and no rule exists yet.

`teleport()` moves a prop properly: assigning `global_position` on a
`RigidBody2D` is silently reverted, because the physics server owns the
transform.

### ExplosiveCanister

**Nothing detonates.** No blast, no damage, no radius. What exists is the state
the explosion will hang off and the seam a rule reaches through:

```gdscript
canister.prime(fire_source)   # INERT -> PRIMED
canister.defuse()             # PRIMED -> INERT
```

Fire is expected to call `prime()` and Freeze `defuse()`, by overriding
`_on_rule_applied`. That wiring is deliberately absent — igniting is rule
behaviour. Presentation subscribes to `state_changed`; the canister never
touches its own sprite.

### Pushing

`CharacterBody2D` transfers **no** force to a `RigidBody2D` — the prop simply
blocks it. The player turns walking-into-a-prop into an actual force
(`push_force`, 800).

The push is driven by a short forward probe rather than by `move_and_slide`'s
own contacts. Reacting to slide collisions looks correct but judders badly: the
collision zeroes `velocity.x`, so next frame the player re-accelerates from rest
and advances 0.30px while the prop moves 0.37px away, breaking contact. Measured,
the force landed on only 66% of frames and the crate crawled at 15px/s against a
predicted 51. Probing by intent applies it continuously — the crate now holds a
steady 51px/s against the player's 110.

Tuning lives on the props: mass, `friction` (0.2) and `linear_damp` (4.0) set
the terminal speed to `(push_force - friction) / (mass x damp)`. The crate is
deliberately heavy enough to need a committed shove; the lighter canister runs
at about 84px/s.

> `wall_corner.png` has no scene — none was requested. It is the natural input
> for a future autotiled `TileSet` rather than a standalone prop.

---

## Rooms and transitions

### Scene topology

```
Main (Node)                     persists for the whole session
├── WorldRoot (Node2D)          the current room is instanced HERE
├── ActorRoot (Node2D)          persistent player + interaction prompt
│   └── InteractionPrompt
├── UILayer (CanvasLayer)       HUD/menus
│   └── UIRoot (Control)
└── FadeTransition (CanvasLayer, layer 100)
```

**The player lives in ActorRoot, not inside a room.** Rules are carried:
walking into the next room holding a Gravity core has to keep the *same* player,
not spawn a fresh one. Rooms therefore contain geometry, doors and spawn points,
never a player. `Main.player_scene` is optional — left null, a room may embed its
own player, which is what the older test levels do.

### The sequence

`SceneManager.transition_to_room(path, spawn_id)` runs the whole thing, in the
order the player perceives it:

1. Suspend player control
2. Transition sound
3. Fade to black
4. Swap the room
5. Place the player at the destination spawn
6. Fade back in
7. Restore control

It lives on SceneManager rather than on Door because *every* room change wants
it, whatever triggered it — a door, a death, a scripted cut. Re-entrant calls are
dropped rather than queued: a second door press mid-transition should do nothing,
not schedule another trip.

### Doors are data

```gdscript
@export_file("*.tscn") var destination_scene: String
@export var destination_spawn_id: StringName
```

**No room name appears anywhere in `Door.gd`** — a test asserts this against the
source file. A door knows two authored values and hands them to SceneManager.

The destination is a **path string, not a `PackedScene`**. That is load-bearing:
a PackedScene export embeds a hard dependency, so a cycle of rooms
(A → B → C → A) would become a circular *resource* dependency. A path resolves
lazily at transition time, so cycles are just data. The dummy rooms are a closed
three-room cycle precisely to prove this.

A Door is an **interaction point, not a physically opening door** — and not a
sprite either. It has no art of its own: the doorway is *architecture*, built
from wall tiles in the room as two jambs and a lintel framing an unlit 32x64
opening. The Door node is just the invisible volume that says "there is a way
out here", sized to the opening the level builds around it.

`door.png` is no longer used by the game. It lives in `art_source/environment/`,
which carries a `.gdignore`, so it is preserved but never imported or shipped.

Frame pieces are `Wall` instances with **`solid = false`** — decoration that
draws but does not collide, so the opening stays walkable. The room's real
boundary is the wall column behind it. `locked` gates travel while still showing
a prompt.

### Spawn points

```gdscript
@export var spawn_id: StringName          # matched by a Door
@export_enum("Left:-1", "Right:1") facing # face into the room on arrival
```

Doors name a spawn by id rather than by position, so moving an arrival point is a
level edit and never a code edit. Ids only need to be unique within their own
room, so rooms stay independent: RoomB does not know it is RoomA's destination.
A missing id falls back to the room's first spawn with a warning, rather than
dumping the player at the world origin.

### Interaction prompt

`ui/InteractionPrompt.tscn` floats above whatever the player can currently use.
It knows nothing about doors, or about any specific interactable — it watches one
signal on the player and asks the target what to say:

```gdscript
target.get_prompt_text() -> String    # "" suppresses the prompt entirely
```

Anything without that method gets a default. Adding a new interactable never
means touching the prompt.

### Fade

`ui/FadeTransition.tscn` is its own CanvasLayer at layer 100, so it covers the
HUD as well as the world, with `PROCESS_MODE_ALWAYS` so a transition completes
even if the tree is paused underneath it. It knows nothing about scenes —
`fade_out()` / `fade_in()` are awaitable and it darkens a rectangle.

> **The transition sound is a placeholder.** The step is wired and ordered but
> has nothing to play: assign `SceneManager.transition_sound` (drop a stream into
> `audio/sfx/` and set it from Main) to make it audible. Until then it logs that
> it fired. No audio asset was invented.

---

## Camera

`scripts/core/CameraController.gd` — a `Camera2D` living inside `Player.tscn`
but running as **`top_level`**, so it stays packaged with the player while
owning its own world transform. Rigid parenting would make a dead zone
impossible: the camera would be pinned to the target by definition.

Following is two-stage:

1. A **rigid window** (`dead_zone`, 22x14 px half-extents) that only moves when
   the target pushes its edge. This is what stops the camera chasing small
   movements — walking 14px inside the window moves the camera not at all.
2. An **exponentially smoothed** position chasing that window, frame-rate
   independent, with a slower vertical rate (4.0) than horizontal (7.0).

### Vertical readability

An ordinary jump moves the camera **zero pixels**. While airborne the focus
anchors to the height the target last stood at, and only the *excess* beyond
`vertical_release` (56px, just above the 52px jump height) is followed. It is a
deadband, not a clamp — subtracting the band keeps the transition continuous, so
there is no frame where the focus jumps by the release distance.

On landing the vertical focus **recentres** to the new ground line. Without
that, the dead zone parks the camera wherever the last excursion left it — up to
14px off the canonical framing, permanently — so identical situations would get
framed differently depending on how the player arrived.

### Room limits

The camera has no opinion about what a room is, only about the rectangle it must
stay inside:

```gdscript
camera.set_room_bounds(Rect2(0, -60, 640, 400))   # glide into the new limits
camera.set_room_bounds(bounds, true)               # recentre — for teleports
camera.clear_room_bounds()
```

The clamp is applied to the smoothed position *immediately* on a bounds change,
not on the next frame, so a room change can never leave a frame rendered outside
the new room. A room **smaller than the screen** is centred rather than clamped
to an inverted range.

Rooms claim the camera on enter and deliberately **do not release it on exit** —
overlapping triggers fire exit after the neighbour's enter, so clearing on exit
would wipe the room the player just walked into.

### No jitter

Camera positions are rounded to whole pixels (`snap_to_pixel`). A sub-pixel
camera combined with the project's 2D transform snapping makes sprites shimmer
against each other. The unrounded position stays the authoritative state and is
only rounded on write, so rounding never feeds back into the smoothing.

### Effects

`scripts/core/CameraEffects.gd` — a reusable component that produces a per-frame
`offset` rather than moving a camera itself, so it composes with any follow logic
and is testable without a camera.

Screen shake is trauma-based: callers add trauma, it decays continuously, and
the offset is proportional to trauma squared. Overlapping sources accumulate
naturally and the tail drops away fast, reading as an impact rather than as the
camera slowly calming down.

```gdscript
camera.shake(0.5)        # or effects.shake(0.5)
```

Shake is **clamped inside the room bounds** along with everything else. At a
room edge that makes the shake one-sided — the correct trade, since the boundary
is a hard guarantee and the wobble is decoration.

> Shake is the only effect implemented, and nothing in gameplay triggers it yet.
> It exists so the camera *supports* shake when combat and the rule artifacts
> need it.

---

## Temporary scaffolding

Everything in `tests/` is scaffolding — **delete once real levels exist.**

`tests/player_test_level.tscn` — ground, two ledges, bounding walls and one
interactable crate. Currently `Main`'s boot scene. Note the low ledge has only
44px of clearance, so a 46px-tall player cannot walk under it; that is level
geometry, not a controller bug.

`tests/camera_test_level.tscn` + `tests/test_room.gd` — two adjacent rooms
(A is 2 screens wide, B is exactly one screen wide so the camera pins to its
centre), a ledge and bounding walls. Currently `Main`'s boot scene. `test_room.gd`
shows the minimum a room owes the camera: a `Rect2`.

`tests/environment_test_level.tscn` — ground, walls, two platforms, two crates
and a canister, inside one camera room. Currently `Main`'s boot scene.

`tests/player_test.gd` — headless behaviour suite, 43 checks:

```
godot --headless --path . --script res://tests/player_test.gd
```

`tests/camera_test.gd` — headless behaviour suite, 45 checks: dead zone, smooth
follow, jump/fall vertical behaviour, room containment every frame, transitions
in both directions, sub-screen rooms, pixel alignment, jitter and shake.

```
godot --headless --path . --script res://tests/camera_test.gd
```

`tests/rooms/RoomA|B|C.tscn` — three dummy rooms wired into a closed cycle
A → B → C → A. Each has one door on the right and an arrival spawn on the left,
so the loop is walk-right-and-enter. `Main` boots RoomA.

`tests/room_transition_test.gd` + `.tscn` — 60 checks: the prompt appearing and
reading ENTER, control suspension, the fade reaching full black and clearing,
room swapping, spawn placement, the full three-room cycle, the re-entrancy
guard, missing-spawn fallback and locked doors.

```
godot --headless --path . res://tests/room_transition_test.tscn
```

Note this one runs as a **scene**, not via `--script`. Replacing the main loop
with a custom `SceneTree` skips autoload registration entirely — root ends up
with no children and `SceneManager` does not exist — so any test touching an
autoload has to boot the engine normally. The other three suites never touch one.

`tests/story_test.gd` + `.tscn` — 85 checks covering the briefed identities, the
opening state, forward-only chapters, idempotent discovery, crew status, the
endgame flags, reset, and snapshot/restore including malformed and JSON-round-
tripped data. Runs as a scene (StoryState is an autoload).

```
godot --headless --path . res://tests/story_test.tscn
```

`tests/rule_test_level.tscn` — one long room with all four cores, two crates, a
canister and a ledge. Take a core and walk past the props to see the rule you are
carrying act on them. Boot it by pointing `Main`'s **Boot Scene** at it.

`tests/rule_test.gd` + `.tscn` — 155 checks: the four data files, the
availability state machine and its signals, snapshot/restore including a JSON
round trip, receiver membership and modifier combination, field activation,
binding, unbinding and gating, and then each rule driven through real physics —
a crate weightless under Gravity and dilated under Time, a canister priming after
Fire's ignition delay and defusing under Freeze, cores taken and rooms re-entered,
and the player slowed and held up by fields it walks into. The last section
boots `Main` and asserts the Gravity discovery beat: its four beats in order,
the exact wording, control suspended and restored, and the other three rules
staying silent. Runs as a scene.

```
godot --headless --path . res://tests/rule_test.tscn
```

`tests/anomaly_test.gd` + `.tscn` — 32 checks: silence until Time is discovered
(and not by any other rule), the lights dropping and coming back to the exact
colour they started at, an echo rewinding a falling crate and returning it to
within a hundredth of a pixel, a stutter restoring whatever scale it found, one
anomaly at a time, no kind twice in a row, and a director freed mid-anomaly still
giving back what it borrowed. Runs as a scene.

```
godot --headless --path . res://tests/anomaly_test.tscn
```

`tests/fire_test.gd` + `.tscn` — 80 checks: taking the core, a crate catching
only on sustained exposure, burning, charring and turning to ash, a canister's
fuse and blast, an enemy burnt to death, spread down a row with the chain limit
and burn budget holding, the damage interface including resistance and refresh,
effects freeing themselves, and Fire against each of the other three rules.

`tests/freeze_test.gd` + `.tscn` — 89 checks: taking the core, a crate that keeps
its velocity, an enemy that stops and resumes without its AI being reset, a fuse
paused and resumed, a burn held mid-burn, a moving platform holding its place on
its route, duration and cooldown, the simultaneous-freeze cap, targeting and its
refusals, the visuals cleaning up, Freeze against Gravity and Time, and a
hygiene pass — nothing left frozen, nothing teleported, no node added by
freezing, and a freed host releasing its slot.

```
godot --headless --path . res://tests/fire_test.tscn
godot --headless --path . res://tests/freeze_test.tscn
```

`tests/custodian_test.gd` + `.tscn` — 59 checks, run at eight times speed
because the fight is minutes long: it is dormant until engaged; three wrong rules
held on it for four seconds do nothing and direct damage of any kind is refused;
the right rule opens it and exposure burns it; letting go closes it again and a
moment's slip does not throw away the attempt; all five phases can be cleared
with the rule each one names; the pacing arithmetic is five cycles a phase and
not a sponge; defeat records the story, lifts the throttle and runs a sequence
that destabilises, goes quiet, and *then* speaks.

```
godot --headless --path . res://tests/custodian_test.tscn
```

`tests/log_test.gd` + `.tscn` — 43 checks: the database loads, orders and
reports; every log is three sentences or fewer and short enough to read at a
glance; all eight briefed subjects are covered and nothing mentions the planet;
every log is placed on a terminal somewhere in the ship and none is unreachable;
no door requires one and none is attached to a mandatory pickup; the card raises
without pausing and queues when two arrive together; the archive opens, pauses,
browses and closes.

```
godot --headless --path . res://tests/log_test.tscn
```

`tests/chaser_test.gd` + `.tscn` — 48 checks: patrolling a post and turning at
its ends, ignoring an unarmed player stood in front of it, waking for AXIOM from
beyond sight and saying which of the two it was, the alert beat before
committing, the strike and its cooldown, invulnerability stopping the second
swing, dying and respawning with nothing lost, being woken by damage, and Freeze
stopping the hunt and the cooldown together. It also checks the two logs say what
they are supposed to and sit in the right rooms.

```
godot --headless --path . res://tests/chaser_test.tscn
```

`tests/campaign_test.gd` + `.tscn` — 131 checks: every room loads and is the
right size, every door resolves to a room that exists, every spawn a door asks
for is actually in the room it points at, every room holds something to do, each
discovery room holds the core it is named for — and then it plays the sequence:
take each rule, watch each locked exit open, read the two logs that gate the last
two doors, arrive in the Custodian's chamber with four rules and the chapter
advanced, and walk back the way it came.

```
godot --headless --path . res://tests/campaign_test.tscn
```

`tests/interaction_test.gd` + `.tscn` — 61 checks: the whole matrix above, one
square at a time, plus the squares that must stay empty — Gravity and Time are
asserted not to light, prime, hurt or hold anything, and freezing is asserted to
destroy nothing. It also checks that a rule the player cannot see is not
shipped: the auras and tints appear and disappear with the fields that cause
them.

```
godot --headless --path . res://tests/interaction_test.tscn
```

`tests/opening_cinematic_test.gd` + `.tscn` — 30 checks: the twenty beats in the
briefed order, length inside the 30-45s brief, a first viewing refusing 60 skip
presses, a second run skipping with the flag carried across boots, control
suspended and restored on both endings, the chapter advancing, and a door
transition still working afterwards with the fade back to clear. Runs as a scene
at `Engine.time_scale = 40`.

```
godot --headless --path . res://tests/opening_cinematic_test.tscn
```

`tests/environment_test.gd` — headless behaviour suite, 66 checks: the collision
convention on every scene, tiling, per-instance shape independence, walls
blocking, standing on platforms, crates falling and being pushed, the canister
moving and staying inert, and the rule hooks.

```
godot --headless --path . res://tests/environment_test.tscn
```

It drives real `InputEvent`s through the real physics loop rather than calling
methods directly, so it exercises the same path a player does — including the
`_unhandled_input` edges that jump buffering and interaction depend on. Exits
non-zero on failure, so it drops straight into CI.

`tests/debug_scene.tscn` + `tests/debug_scene.gd` — It reports viewport/window/scale at runtime and draws 1px primitives
(a flush border, a 16px grid, a 1px checkerboard, a 1px diagonal) at exact
integer coordinates, so pixel-perfect rendering can be judged by eye: every line
must be identically thick and every gap identically even. It also displays a few
imported sprites, cycling the sheet-backed ones, so texture import settings and
frame slicing can be confirmed at a glance.

To boot a different scene instead, select `Main` in `scenes/main/main.tscn` and
change its **Boot Scene** export.

---

## Conventions

- **GDScript only.** No C#, no GDExtension, no external plugins.
- Files and folders `snake_case`; scene node names `PascalCase`. Exceptions:
  `Player.tscn`, `CameraController.gd` and `CameraEffects.gd` were specified with
  those names and kept as given.
- Scripts live in `scripts/<domain>/`, mirroring the scene that uses them. The
  one exception is `tests/`, whose scripts are co-located because they are
  scaffolding, not shipped content.
- Tabs for indentation (Godot default). Static typing everywhere.
- Cross-system communication is by **signal**, not by `get_node()` into another
  system's tree.
