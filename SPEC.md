# tally - spec

A lift and run logger for iPhone 15 Pro. Built and signed on Linux with xtool,
like `ios-fleet` and `ios-teca`. **Deliberately outside `mono`**: this is not
homelab infrastructure, it is a personal training app, and if a server ever
comes it lives in this repo too and merely deploys to the server.

`tally` is a placeholder name. Nothing depends on it yet.

## v0.1, tagged 2026-09-14

**Fully functional on his iPhone 15 Pro, with the backend configured.** Built
and signed on Linux with xtool; 116 commits, no remote.

What is in it:

- The whole set loop: idle to ready to lifting to count to feel and back, with
  rest and time under load measured rather than typed, and `back` on everything
  that recorded something.
- The idle screen: the day picker, the exercise list with hand-rolled
  drag-to-reorder, and the last day of this split one tap away.
- The session screen: the plan as a strip that reorders and switches exercises
  on and off mid-day, the set stack with retroactive correction, and one big
  button for the move of the moment.
- The recent screen: days as cards, rest as a proportional time axis, feel as
  the app's own tally mark, swipe to remove or copy, hold for the spotlight.
- A Live Activity that puts the clock on the lock screen, display only.
- Sync to `tally-sync` on the server over LAN or VPN, merging record by record, and a
  nightly backup to the NAS RAID that verifies its own copy.

What is knowingly not in it: **runs** (the model carries them, nothing writes
one), **buttons on the Live Activity** (App Intents cannot be built from Linux),
and **a git remote**.


## Phase 1 is the whole app

**Phase 1: the phone, alone.** No server, no login, no cloud, no network. One
document on disk. Everything below is phase 1 unless marked otherwise.

**Phase 2, later and optional:** a small self-contained server for durability
and for feeding `~/health`. Its contract is NOT fixed here. What is fixed here
is that phase 1 must not make phase 2 need a migration.

### Why phone-first, when teca is a dumb frontend

teca's standing rule is "do not build a second backend", and it is correct
there: homeui already IS the system of record, with 2239 materials that existed
before the app did.

**This app has nothing to be dumb in front of.** The data does not exist
anywhere until the app creates it; today the record is hand-folded prose in
`~/health/daily/`. Two further reasons the phone owns the truth:

- **Gym signal is bad.** An app that needs the network mid-set fails mid-set.
- **The data is tiny.** ~150 sessions a year x ~20 sets is ~3000 rows. It fits
  in memory with room to spare.

### Deliberately bare, to start

No rounded corners anywhere - every surface is a `Rectangle`, not a small radius
and not a "subtle" one. (One exception now exists, decided on purpose and argued
where it lives: the rest bar. See **The rest bar** below.) No default button chrome (`.buttonStyle(.plain)`
throughout, since SwiftUI's default brings a tint, its own padding and a press
animation nobody chose). No materials, blurs, shadows or gradients. No
`NavigationStack`, `TabView`, `List` or `Form` - each brings bars, insets,
separators and chevrons that were not asked for. One font, two sizes, hierarchy
by weight.

Pure black and pure white, not `Color(.systemBackground)`, which is a near-black
carrying Apple's opinion about elevation. Everything is a token in `Style.swift`,
so "make it less stark" is one file rather than a sweep.

The point is to see what a bare app looks like and then add back only what earns
its place.

### No SQLite on the phone

The original sketch said SQLite, three tables, on the device. **Dropped.** At
3000 rows every query the between-set screen needs is a filter over an
in-memory array, and `ios-teca/Sources/TecaKit/Disk.swift` already does JSON
documents on disk. SQLite would buy nothing and cost a dependency and a
migration story.

SQLite is right for the SERVER, in phase 2, where it matches mono's `store.py`.

The "gap is computed, never a column" decision is unchanged and unrelated to
which machine computes it.

### What phase 1 must do so phase 2 is not a migration

- Every record carries a stable **id** and a **created/updated timestamp** from
  birth.
- Nothing is keyed by array position.
- The document is a list of records, not a nested tree that has to be unpicked.

## The premise

**One tap is the only required action, and everything inferable is inferred.**
One screen, one big button whose label changes with state.

Two facts fall out of the state machine for free, at zero taps:

- **LIFTING -> COUNT gives set duration.** That is tempo data nobody typed.
- **RESTING -> SET_CONFIG gives rest.** Rest is never typed.

Weight and exercise carry forward, so the common case is: **press, nudge reps,
press.**

## State machine

Flat and 2D. Owner's design, with three changes noted below.

```
IDLE ──New session──> PICK_TYPE ──gym──> PICK_DAY ──> PICK_LEAD ──> SET_CONFIG
                          │                                             │
                          │                                          READY
                          │                                             │
                          │                                    ┌── LIFTING ──┐
                          │                                    │      │      │
                          │                                    │    COUNT    │
                          │                                    │      │      │
                          │                                    └── RESTING ──┘
                          │                                           │
                          │                                      SESSION_END
                          │
                          └──run──> READY ──> RUNNING ──> CONFIRM ──> SESSION_END
```

- **SET_CONFIG**: machine, weight, target reps. Carries forward from the last
  set; this is where "press, nudge, press" lives.
- **LIFTING**: the button says End. Pressing it lands the timestamp.
- **COUNT**: reps and feel.
- **RESTING**: countdown, then Next set, looping to SET_CONFIG carrying forward.
- Run branch is shorter and has no set loop.

### Three changes to the sketch

**1. DISCONNECTED is cut.** It only existed to front a server. There is no
server in phase 1, so the app opens straight into IDLE.

**2. The picker states are ESCAPES, not the path.** As drawn, PICK_TYPE ->
PICK_DAY -> PICK_LEAD -> SET_CONFIG is four taps before the first set, which
contradicts the one-tap premise. The app already knows all four: type is gym
unless told otherwise, day is next in the continuum, lead follows from the day,
weight and exercise carry forward. So the default path is **IDLE -> READY in
one press**, with the pickers reachable as an edit affordance from READY. Default
hard, confirm cheaply.

**3. Every state needs a back edge.** His own note, and it is the important one:
he will mistap reps, and a machine with no undo stops getting used.

### RESTING is the one state where he leaves the app

So it must survive backgrounding, and the countdown must be a **local
notification, not an in-memory timer.** This is the single hardest technical
requirement in phase 1.

## Session and run identity

**Session ID is `YYYYMMDD`.** Two sessions on one date append a letter:
`20260831a`, `20260831b`. Runs use the same scheme, so the four segments inside
the Aug 8 outing are `20260808a` through `d`.

**The ID is the START date, and this is not academic.** He trains near midnight
by choice - the Sep 4 leg session ran 23:26 to 00:13. Sessions crossing midnight
are the normal case here, not an edge case, and a session must not change its
identity halfway through.

## Data model

Three record types. Field names are the schema; JSON on disk in phase 1, and the
same shape maps to three SQLite tables in phase 2.

**session**: `id` (YYYYMMDD+letter), `split` (push/pull/legs), `lead` (which
exercise went first), `gym`, `start_ts`, `end_ts`.

**lift_set**: `id`, `session_id`, `seq`, `exercise`, `weight`, `unit`, `reps`,
`partials`, `rest_s`, `feel`, `note`.

**run**: `id` (with letter suffix per segment), `date`, `distance`, `pace_s`
(per km), `elev`, `note`.

**`gap` is COMPUTED, never a column.** Days since the same split.

### Two field decisions that carry weight

**`unit` is lb / bw / plates_per_side.** Plates per side never converts to lb -
the Hammer Strength sled weight is unknown - so a unit field is the only honest
way to store it. Do not normalise.

**A set is one token: `95x8`, not `95 x 8`.** `LiftSet.label` is the one place
that decides, so the between-set history, the recent screen and the frozen
summary cannot drift apart. Spaced, a line of them read as a list of loose
numbers rather than a row of sets. Partials append as `45x8+2p`.

**Weight is a `Double` and must render as one.** `weightLabel` did `Int(weight)`,
so the 12.5lb dumbbell laterals read as `12` with no way to tell that from a real
12. Dumbbells come in half pounds, so the fraction is data. Whole numbers still
read whole - `weightText` is the one place that decides.

**`partials` is its own integer.** A note is unqueryable, and partials are how
he actually finishes sets (`115 for 6 clean + 2 partials`).

### Feel scale, five values

`too easy`, `easy`, `medium`, `heavy`, `failure`.

Exactly these words, as five buttons. They replace the old four
(barely/easy/clean/grinding), which could not separate "left reps on the table"
from "should not have loaded this". `~/health/CLAUDE.md` already uses this set.

### Exercise identity: fix it now, not later

He flagged this himself: `exercise` as free TEXT repeats the mistake the health
log already made and paid for, where "seated calf" meant two different machines
and produced a wrong conclusion that stood for weeks.

**Fix it in phase 1.** It is a lookup table and an enum, not a project, and
deferring it means the first months of data are unqueryable - which is exactly
the data the between-set screen reads. The screen is the feature that earns the
app its keep, so this is load-bearing rather than cosmetic.

**The key must include the GYM.** `~/health/lift/reference.md` already records
that the Second Gym leg curl reads much lighter than the Main Gym
one, and that the Main Gym lat pulldown is a 4-station tower that reads heavier
than its plate number. The standing rule is "log every number from this location
on its own scale, never compare across gyms" - so exercise identity is
`(machine, gym)`, not a name.

## The lock screen is back, as a DISPLAY ONLY

He asked for "a lock screen live activity that just shows the timer", and that
is exactly the half of this feature that always worked. **A clock, centred, and
one word for what it is counting** - `set` or `rest`. Nothing else, and **no
buttons at all**.

The word sits BESIDE the number, not under it, and big enough to read at the
same glance: it is one line, `1:24 rest`, rather than a figure with a caption.
Centring is done with a spacer on each side - the activity hands its content a
leading-aligned box, and a `frame(maxWidth:)` inside that centres the stack
rather than the clock, which left the number sitting off to the left.

It carried the split, the exercise and a set count for one build. Every one of
those is something he already knows while standing in front of the machine they
describe, and on a surface that gets glanced at they are noise around the single
number that cannot be known without looking. The word stays because a number on
a lock screen with nothing beside it is just a number.

**The island is the same fact at another size.** One region, the centre one:
filling leading and trailing with labels is what makes an expanded island read
as a form. Compact puts the word on the left and the number on the right, in the
order they are read, and the number is given room for its widest moment so a
clock crossing a ten does not push the island about.

**The buttons are still impossible, and that is why there are none.** A control
on a Live Activity needs an App Intent, and an intent built with xtool on Linux
ships no `Metadata.appintents` bundle for the system to resolve, so a tap does
nothing, silently. The section below still stands on why. A surface that lies
about what it can do is worse than one that only reports, so the controls are
not drawn rather than drawn dead.

**The clock is rendered by the system from a date**, with
`Text(timerInterval:)`. That is the only kind of clock that stays right on a
locked phone with the app not running - anything the app had to push would be as
stale as the last moment it was awake.

**COUNT and FEEL are `resting` to the lock screen.** They are two questions
asked of him while one rest runs; the lock screen cannot answer either, and a
surface that changed three times during a single rest would be reporting his
tapping rather than his training.

**It reads nothing.** Every value comes from the ContentState the app pushes, so
there is no App Group and no shared file: the widget cannot get out of step with
the app because it has no independent source of truth to get out of step with.
That is also the standing reason `TallyKit` was kept split out while there was
only one bundle - the two processes must compile against one type.

The app mirrors the machine onto it from the one writer, from undo, and from
both ways a day can finish, rather than from a `didSet`, so every place that
moves the machine says out loud that it is keeping the surface in step.

### Why the buttons were parked

The Live Activity was built, worked as a display, and was removed on 2026-09-08.
Its buttons never worked, and the reason is structural rather than a bug.

**App Intents need `appintentsmetadataprocessor`**, a proprietary macOS-only tool
that Xcode runs to emit the `Metadata.appintents` bundle. SwiftPM does not run
it, so a build made with xtool on Linux ships no metadata and the system cannot
resolve an intent when a button is tapped. Nothing happens, silently. This is the
same class of wall as `actool` and asset catalogs. The xtool maintainer's words
on the still-open issue #145: "it should be possible for someone to re-implement
this, but it would probably be an arduous task".

**A closed PR did re-implement it** - xtool-org/xtool#217, a pure-Swift
SwiftSyntax scanner, 14 files and +2254 lines, closed unmerged. The fork is
deleted but the commit `79b3782` is still fetchable from upstream. Vendoring it
is the route back, and it is filed as its own ticket rather than done here: it
means maintaining a patched build tool, and the PR was closed for reasons nobody
has written down.

**The display half genuinely worked** and is worth having back: exercise, set
number and a countdown rendered by the system from a date, so it kept ticking on
a locked phone with the app asleep. The widget code is recoverable at commit
`0904633`.

The display half is now back (see above). Vendoring the closed PR remains the
only route to controls on it, and is still its own ticket.

## The icons are drawn now, and the list is not fixed

### Two kinds of picture, because one size cannot do both

**The drawing IS the icon, everywhere, at icon size.** It was on the exercise
card at 64 and nowhere else, with the lists keeping archetype glyphs - which
made the card's picture a different KIND of thing from the one in the list above
it. His call, and the right one: one picture per exercise, one size, one
meaning. Rows draw it at 26, the card at 28.

The measurement that argued for the split still stands - the art is a whole
figure plus its machine, and it is cleanest at 48 and up - but on a 3x screen a
26 point icon is 78 real pixels with antialiasing, which is a different thing
from the 26 pixel preview that made the case for 64.

**Where the dataset has no drawing, the archetype glyph stands in**, through one
view (`ExerciseIcon`) rather than five screens each remembering to. The dataset
has no farmer hold and no captains chair, and a screen that had to know
that is a screen that eventually forgets.

### Own drawings

Every exercise is drawn from a picture of this project's own: generated from the words in `tools/art-prompts.md`,
one PNG per exercise in `tools/art/own/`, traced to polygons by `tools/art.py` and compiled into
`ExerciseArt.swift`. No third-party art ships. An exercise with no drawing gets an SF Symbol, and a wrong drawing
is worse than none: **a drawing of the wrong EQUIPMENT is a wrong drawing**, so the two seated hip machines
have one each rather than sharing the cable version.

**The shapes are STRINGS, not point literals.** Eighteen thousand `CGPoint`
literals in a switch is a file the type checker spends minutes on; the same
numbers as text parse in microseconds at first use, are cached, and cost the
compiler nothing.

**Filled even-odd, not stroked.** The drawings carve their detail out as holes
in the ink rather than drawing lines, so a non-zero fill turns a figure into a
silhouette.

**The page is dropped.** Each file is two fill groups - a white page and dark
ink - so the art is made to sit on paper. Dropping the page and letting the ink
take the foreground colour is what puts it on a black screen.



### The drawing leads, an SF Symbol follows

**No free ICON set at any licence has machines.** No leg press, no lat pulldown,
no calf raise; that art exists only behind attribution or payment. What DOES
exist free is per-exercise drawings, which is also what every other gym app
shows - Hevy, Strong, Jefit and Fitbod all draw the movement, licensed from
vendors like WorkoutLabs or made in-house.

**Tabler's glyphs were tried here and are gone.** MIT, 5,148 icons, and they
drew the EQUIPMENT rather than the category - a barbell, a plate, a pull-up bar
- which sounded like the better answer and was not: he looked at both and said
Apple's were better. They are, at this size. Apple's are drawn by people who
know what a symbol has to survive at 22 points, and the app is full of system
type for them to sit beside.

So the order is: **the drawing if there is one, Apple's symbol if there is
not.** The symbol maps by MOVEMENT PATTERN, which is the honest version of what
it can do - a press is a press whichever bench it happens on - and the drawings
are what fill the gap it cannot.

### Exercises he adds himself

The constant in `Plan` is everything he had a number for on 2026-09-08, and a
gym is not a fixed list: the reverse pec dec turned up on Sep 13 and had to go
into the ctx inbox as prose, because the app had no row for it.

**`new exercise` sits after the last row of the list**, on the screen where the
day is built. It sat on the EXERCISES caption until 2026-10-03, when both idle
captions went at his request; the end of the list is where a new row would land
anyway. While the form is up it takes the list's place rather than sitting inside
it, because the reorder lane covers the list's trailing edge and would eat every
tap on the right of the form. The lane now also refuses a touch that is not ON a
row, so a touch on the footer cannot pick up the last row. Four facts, which is everything the app needs and nothing it does not:
the name, what the weight means, what it starts at, and which glyph it draws.
The split is the one the picker is already showing - he is standing on the day
he wants it in.

**The name is the identity, lowercased**, because that is what a set record keys
on: `Exercise` is `(machine, gym)` and always has been. A name the constant
already owns is REFUSED rather than merged silently - two rows meaning one
machine would log to the same key and read as one row that keeps changing its
mind - and the same rule is what lets two phones add "reverse pec dec"
independently and agree.

**It lives in the document**, so it syncs, backs up and restores with everything
else, and the server merges it by id preferring the later `updatedAt`. Removing
one leaves a tombstone so the removal travels; the sets that already reference
it are untouched, because it stops being OFFERED, it does not stop having
happened.

**One menu, in `Store.menu`.** Four screens ask "what can he do on this split",
and a custom exercise that shows up on three of them is worse than one that
shows up on none.

**The glyph he picks beats the name-based guess**, through a registry the Store
writes on every load and change. A registry rather than a parameter because five
screens draw an icon from a name alone and none of them otherwise needs to know
a catalog exists.

**An added exercise can pick a DRAWING, not just a glyph.** The constant's
exercises are matched to the art by a curated table he never sees; one he adds
has no row in that table, so the form offers the drawings first and the glyphs
under them. Picking a glyph clears the drawing, because two answers on one form
is one answer too many. It is the only way a new row can say "the pec deck"
rather than "a seat".

**The one text field in the app.** A name is the only thing here that cannot be
picked from a list of things that already exist.


## The between-set screen

The feature that earns the app its keep, because he has 2 seconds to type and 2
minutes staring at the gym TV.

**Maximised during rest. Auto-collapses to the target line and the button when
the countdown hits zero.** Glance order, top to bottom:

1. Rest elapsed vs target
2. This set: target
3. **Same set last time** - reps at this exact weight, with feel, rest taken,
   date and gap
4. Last 3 sessions, one line each
5. Best ever at this weight, and sessions since it moved
6. This session so far - sets done vs target, time elapsed

All of it is a filter over the in-memory document. None of it needs a network.

## Runs: own the GPS

**CLLocationManager with background location. NOT HealthKit for recording.**

HealthKit hands back Apple's smoothed distance with no raw points, so a weird
pace cannot be attributed to anything. Trends need consistency over accuracy: a
GPS that reads 3 percent long every time still trends clean.

- Store **raw points**, always.
- Compute distance in-app, with the **same filter forever**.
- Drop points with accuracy worse than 20m.

Raw points are what make the trend re-derivable if the filter ever changes.

## The plan is a constant, not a screen

**NO PROGRAM BUILDER.** Generic template editors are where trackers go to die.

The plan is the triplet continuum, which lives in code as a constant. A triplet
is one push, one pull, one legs; three triplets make the cycle; **a season is 10
triplets, so 30 sessions.** Day default is `(last_index + 1) % 3`, and the season
rolls at 30.

Squat never rotates and is always first on leg day. Everything else takes a turn
leading. Full programme detail is `~/health/lift/program.md` and is NOT
duplicated here - it moves, and two copies would disagree.

## Anti-features

Deliberately excluded. This list is a feature.

- No social, feeds, kudos, clubs, challenges, leaderboards
- **No streaks or badges** - they punish a deliberate rest week, and he takes
  those on purpose
- No estimated calories - he treats them as noise
- No displayed 1RM
- No body measurements, tape, photos or scans
- **No muscle heatmaps or radar plots.** Weekly hard sets per muscle was
  proposed (GitHub #10) and REJECTED, 2026-10-06.
- ~~No weekly tonnage~~ OVERTURNED 2026-10-06, his call: "user competes with self
  on new week and it shows general weekly trends". The old reason - tonnage
  makes a light high-rep day look like his best session - is answered by WHERE
  it lives: per exercise, inside the exercise panel, beside the rep grid and
  last time's sets, so it is a second reading and never the verdict on a day.
  Weekly reps and weekly volume (pounds only), this week vs last vs best, and
  eight weeks of bars.
- No separate plate calculator or rest timer screens
- **NO NOTIFICATIONS AT ALL.** Not even the rest countdown. The Live
  Activity is the whole surface and it is silent by nature.
- No cloud, no login, no account

## Open questions

- ~~The name.~~ DECIDED 2026-10-05: **PPL Tally**, on the pattern `<split> Tally`.
  The repo, targets and bundle id still say `tally`; how far the rename goes is
  part of the release question (GitHub issue #13). It was `tally` as a
  placeholder; `playout` and `rep` had been rejected during teca's naming for
  shadowing existing vocabulary.
- Whether a session can be edited after SESSION_END, or only appended to.
- What happens to a session left open overnight when the app is killed.

## The walkthrough: a leg day, state by state

The design method the owner asked for, and the test the first version failed.
Every line is what the screen actually says.

**Open the app.** Nothing in progress.

    IDLE / no session
    NEXT UP  LEGS · 4 days since last legs · Main Gym
    [ start legs ]

The first version said `NO SESSION` and offered a `Start` that hardcoded push at
one gym. It knew nothing. This proposes the next split in the continuum, how
stale it is, and where.

**Start legs.** Squat leads, because squat always leads on leg day.

    READY / set up the next set
    squat   155 lb   ·   set 1   target 8
    WEIGHT  [-] 155 lb [+]      TARGET  [-] 8 [+]
    [ start set ]  [ done with this ]  [ end session ]

**Warm up at 95.** Two taps on minus, then start. This is the fix for the worst
bug in the first version: weight was carried forward with NO WAY TO CHANGE IT,
and the Sep 4 squats ran 95, 95, 115, 135, 150, 135. It changes almost every set,
so the edit belongs on the default path rather than behind a button.

    LIFTING / set in progress
    0:24                                     <- running, and this is the tempo record
    [ end set ]

**Rack it.**

    COUNT / how many reps
    REPS  [1..15] as a grid, 8 picked out
    (no transitions: the grid IS the transitions)

**Tap 8.**

    FEEL / how did it go
    8 REPS  HOW DID IT GO
    [too easy] [easy] [medium] [heavy] [failure]

**Tap easy.** The set is recorded HERE and nowhere else, which is what makes undo
a simple truncate.

    RESTING / recorded, resting
    2:58
    [ next set ]  [ +30s ]  [ done with this ]  [ end session ]

**Next set** goes back to READY, not straight to LIFTING. One extra tap when
nothing changes, and free when the weight does, which on a ramp is most sets.

**Mistapped 9 when it was 8.**

    undo  ->  count

Steps back one transition and drops the set that transition recorded. His own
note: he will mistap reps, and a machine with no undo stops getting used.

**Squats done.** `done with this` walks the plan to the next exercise:

    READY / set up the next set
    RDL   145 lb   ·   set 1   target 8

RDL is second on leg day because his RDL is level with his squat and the
posterior chain is what is behind. The order is a constant in code - there is no
program builder, and `done with this` is what walks it.

**Last exercise done.** `done with this` past leg extension has nowhere to go, so
it ends the session rather than dead-ending.

    IDLE / no session
    NEXT UP  PUSH

### What the walkthrough changed

Four gaps, none of which were visible from the state diagram alone:

1. IDLE knew nothing about what day it was or where.
2. **Weight could not change between sets.** The single worst bug, and invisible
   until you walk a ramping lift.
3. There was no way to end an exercise and start the next.
4. A mistap was permanent.

### The app is the machine

`Machine` has six states and `Move` has ten transitions, both in `TallyKit`. The
screen renders `store.available`, so it CANNOT offer a move the machine would
refuse - there is one source of truth about what is legal and it is not in the
view. The state name is the largest type on the screen and the buttons are
labelled as moves rather than as actions.

**The captions under the state name are gone.** "set in progress" under LIFTING
explained a word that was already the plainest thing on screen, and it cost a
line in the one place the layout has to hold still. `Machine.caption` was deleted
rather than left unused.


## Icons: SF Symbols, by movement pattern

Researched 2026-09-08. The ask was an icon per machine and movement.

**One constraint settles it.** Any bundled image needs an asset catalog, and
`actool` is a macOS binary - the same wall as App Intents. SF Symbols are
referenced by NAME at runtime, so they need no catalog, no bundling and no build
step, and they inherit weight and colour from surrounding text for free.

**What that cannot do, stated plainly.** Apple's set covers workout CATEGORIES,
not equipment. There is no lat pulldown symbol, no leg press, no calf raise. The
packs that do have those (Flaticon, Noun Project, IconScout, Envato) either need
attribution or cost money, AND would still need the bundling route above.

So `Icons.swift` maps by MOVEMENT PATTERN, which is the honest version of the
idea: a press is a press whichever bench it happens on. Vertical pull, horizontal
pull, hinge, squat, calf, arms, delts, press.

If per-machine icons are ever worth it, the route is drawing them the way
`tools/icon.py` draws the app icon and shipping them as SwiftPM resources loaded
by path - no catalog required. That is its own project, not a detail of this one.

## The screen, after the second pass

    PULL  20260908                              3 sets
    semi-sup pull ups | BARBELL ROW | back extension    <- the plan, always visible
    
    READY
    set up the next set
    [icon] barbell row   145 lb
    set 2   target 8
    
    prev   135 x 8   easy   142s rest                   <- the set behind
    next   145 lb x 8 target                            <- the set ahead
    
    WEIGHT  [-] 145 lb [+]     TARGET  [-] 8 [+]
    
    TRANSITIONS
    [ start set ]  [ skip to next ]
    
    [ back ]  [ ... ]

- **`back`** replaced `undo`. Same operation - step back one transition, drop any
  set it recorded - but it sits in the row of ordinary controls instead of
  announcing itself.
- **`+30s` is gone.** Rest is a number he looks at, not one he negotiates with.
- **`done with this` became `skip to next`** and sits beside `next set`, which is
  where the decision actually gets made.
- **`end session` is behind `...`**, because it happens once a session and should
  not sit next to a button pressed twenty times.
- **The plan strip and the prev/next set lines are always visible**, so what he
  just did and what comes next are never something to remember or go and find.


### The session screen, second pass: what it shows and what it offers

**The header is gone.** The split, the lead and the session id sat at the top of
the one screen he only sees while standing at a machine, where all three are
things he already knows. The strip below says it better: the day IS its
exercises, and the one in bold is where he is.

**The plan strip is the idle screen's list, laid on its side.** The day in
order, then every other exercise for the split switched off behind it. Tap a
live one to go to it; tap a dead one to add it, at the end, because it is a late
addition rather than a change of mind about what comes next. The off ones are
there so a taken machine costs a tap on something already on screen instead of a
trip to the plan editor.

**The lines between the slots are drawn once, at the grab, and do not move.**
His diagnosis, and it is the right one: the pills are different widths, so
anything that asks "which pill is under the finger NOW" is asking a question
whose answer the last swap changed. After a trade the finger can be over the
pill it traded with, which says trade back, and the strip zigzags under a finger
that is holding still. Two attempts treated that as a timing problem - a
cooldown, then a rule that the finger must leave the pill it carries - and both
only changed the rate of the zigzag. Freezing the boundaries at the moment of
the grab kills it at the root: **the line a crossing is measured against cannot
be moved by the crossing.** A grace band of 14 points on each side handles the
rest, because a finger resting exactly on a boundary is not asking for anything
and without the band it gets everything.

A strip that scrolls mid-drag is corrected for rather than re-measured: the
slots are frozen in the viewport, so the distance the content has travelled
since the grab is added back onto the finger before the comparison. **That
distance comes from the scroll view's own geometry**, not from a
`GeometryReader` inside the content - the reader does not report again while the
strip is being scrolled programmatically, which left the anchor sitting where it
was before the scroll while everything else moved.

**The slot decides everything, including whether the exercise is in the day at
all.** Landing among the live ones puts it in the plan at that place; landing
past them takes it out. One rule, so carrying a pill across the line is the same
gesture as carrying it two places left - and the switched-off ones can be
carried among each other too. **That off order is view state on purpose**: the
session records what the day IS, not what it is not, so there is nothing there
worth writing down - but while he is standing in front of a taken machine,
bringing the one he is considering to the front of the dead ones is worth the
four lines it costs.

**The strip scrolls itself at the edges** while a pill is held against one. A
finger that is already carrying something cannot also flick the strip, so a slot
off screen would otherwise be unreachable. **Smoothly, and by how far in he
is**: jumping to an item two along and animating the jump scrolled in pages and
threw the strip out from under the finger. A few points per frame, faster the
deeper into the edge he holds, is a scroll rather than a series of leaps - and
the pill stays where his finger is, because the frozen slots are corrected by
how far the content has travelled.

**The hold is the moment, and it says so.** The pill used to light up on the
first movement after the hold, which is the app saying "you may drag now" at the
point he is already dragging - and a hold that has not visibly done anything
reads as a hold that has not worked. The press reports no position of its own,
so the finger is tracked alongside it and the pill is picked up where that says.

 The strip scrolls, and a drag that reordered
immediately would make it unscrollable, so this is the one gesture in the app
that has to be asked for twice - only because two gestures want the same
direction. The gesture lives on the scroll view, which never rebuilds, and the
pills report their spans in the strip's own coordinate space: the same two rules
the exercise list was rewritten around. **What is already done cannot be
carried**, because `editPlan` keeps finished exercises in the order they were
lifted; a drag on one would snap back, and refusing it is better than appearing
to accept it.

**The move of the moment is a `BigButton`.** `start set` and `end set` are
pressed twenty times a session, standing up, often without looking, and they
were the same cell as `skip to next` sitting under them. This is the size the
one button on every other screen already is.

**`more` sits above everything the screen is for**, small and flush right. The
big button owns the bottom because his thumb goes there without looking, and the
weight is what he adjusts on the way to pressing it - so the one control that is
neither sits above them both, out of the path. A full width bar for it was the
same size as `end set`, which is the thing he presses twenty times an hour.

**The clock is trimmed to its digits.** A 64pt line is about 76pt tall, and the
dozen points of leading it carries sat on top of the gaps either side of it, so
the clock looked spaced differently from everything else while every gap was in
fact identical. Both clocks are pinned to the digit height; nothing clips,
because the digits are half that.

**The clock and `more` share a row**, and that is what makes the gaps read
evenly. Each of them taking a whole row of its own put two bands where the
screen has two things, and the empty half of each band looked like space nothing
else was given. One is tall and on the left, the other is small and on the
right, neither is in the other's way, and the gaps above and below are the same
gap as everywhere else.

`more` sits at the BOTTOM of that row. The clock is four times its height, so
centring left the button floating in the middle of a tall band with nothing to
line up with; on the bottom edge it is level with the foot of the digits, which
is where the next block starts.

**That row is above whatever the state needs**, in every state: over the stepper
at READY, over the rep grid at COUNT, over the feel list after it. A control
that moves between states is one he has to find each time.

**The toggle is one mark becoming another.** The dots and the cross are the same
control in two states, so the symbol replaces itself and the word crossfades
under it, on a fixed width - a button that changes size as it is pressed reads
as two buttons.

**Opening it takes the bottom of the screen.** Everything the screen normally
offers goes away while the menu is up: leaving `end set` and the stepper
underneath a list of one-off controls means a thumb reaching for the usual place
hits something rare, and the menu is already the answer to "not the usual
thing". `more` itself stays put, so the way out is where the way in was.

**Nor do the reps or the feel.** Fifteen numbers in a grid, on the screen that
has just watched a set end, are not something the word REPS was explaining; and
a list whose every row is a word for how it went does not need to be told it is
about how it went. The rep count that caption carried is already in the stack
above, on the line for the set it belongs to.

**The weight has no caption.** A number between a minus and a plus, on the
screen where the only adjustable thing is the weight, was not a mystery the word
WEIGHT was solving - and the exercise card above it already says the same number
with its unit on.

**The buttons carry marks as well as words.** They are pressed standing up,
often without looking straight at the screen, and a shape is quicker to find
than a word - but the word stays, because a shape alone is a guess. In the `...`
list the mark is there to tell the lines apart at a glance rather than to
replace anything. A move that is drawn as a number, a word in a list or a pill
gets none: an icon for "7" is not an icon.

**Everything else is behind `...`**: `skip to next`, `edit plan`, `end session`
and `discard`. A second option beside the button he actually wants is a thing to
read every single time.

### `back` is gone, and correcting a set is why

Removed 2026-09-23, at his request, in the same breath as the plan screen
learning to edit the exercise in progress: "now that we can edit exercises,
remove back button, it makes stuff more confusing."

`back` stepped one transition and dropped whatever set that transition recorded.
It was written when a mistapped rep count could only be fixed by unwinding the
day to before it, and against a real note of his: he will mistap reps, and a
machine with no undo stops getting used.

**Correcting a set answered that note better.** Any recorded set can now be
changed in place, on the session screen or on a past day, with a `*` beside each
field that was touched. That left two ways to fix one mistake, and they disagree
about what a log IS. Correcting says the set happened and this is what it came
to; `back` said it never happened. The second is a lie about everything but the
last few seconds, and it was the one sitting one tap from `end set`.

**The undo stack went with it.** `Snapshot`, `past`, `canUndo`, `undoLabel` and
`undo()` are all gone from the Store, and `apply` no longer snapshots itself
before every transition. It was in memory only and never part of the document, so
nothing on disk and nothing on the wire changed. Two rules that existed only to
keep the stack honest - that building the day is not a transition to undo, and
that a new day gets a new history - are gone with the thing they protected.

This also retires the orphaned-session bug for good. Undone starts were where
orphans came from: `startSession` appended a session and undo restored the state
without removing it. `closeOrphans` stays, because three are already on the
phone and a document that has them should still heal itself, but nothing can
make another one.


### Bonus work, added to a day that is already closed

His words, 2026-09-13: "the card read 15 sets but the night was 17, semi-sup and
pec dec both happened post-end. Bonus work at the end is normal for him, not an
edge case." Until now those two sets went into the ctx inbox as prose, which is
exactly the duplication the app exists to end.

**The day is extended, not faked.** A set stamped after `endTs` is precisely
what `pruneStraySets` deletes, and it is right to: a set outside its session's
window belongs to no day. So pressing `end session` is treated as what it
actually was - the end of the part he was logging - and the session's end moves
out to cover the work that really happened after it. The frozen summary is
rebuilt, because a summary that disagrees with the sets under it is worse than
none.

**It is marked, because it was typed.** There is no rest before it and no time
under load, since nothing measured either; the pill draws a dash for the
duration, which says nobody timed it rather than that it took no time, and the
caption carries a star. One star, not a per-field one: at pill size there is no
room to say which field, and the day screen is where he reads shapes rather than
audits numbers.

### A set on a past day can be corrected too

The pencil lived only in the live set stack, so a mistyped rep count from two
days ago could be fixed by deleting the day and no other way. **The pills were
already one per set** - each carries the load, the feel and the time it took -
so tapping one is the way in, and it costs no new chrome on a screen made of
them.

It opens **under the exercise it belongs to, on that exercise's own band**, so
it reads as part of the row it came out of rather than as a panel at the foot of
the card. Not under the pill itself: the pills wrap, and a form opening mid-row
would shove every pill after it onto a new line. A short `set 3` above the form
says which one, since the row cannot.

The spotlight's pills are not tappable. That screen is a picture of a day, not a
way into it.

### The editor lost its labels

`weight` was being cut off by the space its label had, and the words were
unnecessary in it: **the value says what it is.** `145 lb` is a weight, `8 reps`
is a rep count, and a row of tally marks is a feel. Dropping the three labels
gave the control back the width they were taking, which is the same fix twice -
the buttons are now big enough to hit without aiming, which is what they are
for.

**One height for every row of it.** The feel marks are 11 points tall and a line
of 17pt type is about twice that, so padding alone gave the three rows three
heights. The row is a fixed height and the content fills it, which is also what
makes each cell's surface the whole row rather than a shape floating in one.

**One set of controls, in `Editing.swift`.** There are three steppers in the app
now - the weight before a set, a set being corrected on the session screen, and
a set being corrected or added on a past day - and they were drifting apart a
row at a time. A stepper is a stepper wherever it turns up.

**The card's swipes are off while the form is open.** It holds a row of pills
and two steppers, and a finger travelling sideways over those means "pick that
one", not "remove this day" - which is one confirm dialog away from throwing an
hour out. The hold goes with them: it would put the spotlight over the thing he
is typing into.

**One width for all three rows.** `weight` was being cut off by a 40pt label,
and the controls ran the full width of the card, which made three small choices
look like three big commitments. The label fits the longest word and the groups
stop well short of the edge, so the rows read as one block of settings.

**The list of exercises is the day's split.** Bonus work is nearly always
another set of something he just did, or the one thing he meant to do and did
last. A free text field would only be a new way to spell an exercise that
already has a name.

### Sync is per set now, not per day

the server used to hear from the phone twice a day - at app open and when a day ended.
That is fine for a backup and useless for anything reading the log while he is
training, and **mid-session is exactly when the server is most stale and when a
question about the day is most worth asking**. Every recorded set, correction,
added set and plan edit now queues a sync.

**Debounced, because the moments worth sending cluster**: a set lands, its feel
lands a second later, a correction follows. One send a couple of seconds behind
the last of them is the same information for a third of the requests.

It costs nothing when it fails. The server is LAN and VPN only, the app is local
first, and a failed sync already means precisely nothing.


### Going back and fixing a set

He asked for it in the plainest way there is: he mistypes reps, or picks the
wrong feel, or the machine was not loaded the way he set it, and noticing two
sets later should not mean living with it.

**Only the three things he TYPED can be changed**: the weight, the reps and how
it went. The rest, the time under load and the moment the set ended were all
measured for free, which is the whole premise of the app, and a hand-corrected
measurement is worth less than a gap.

**Every change is recorded as a change, and shown.** The stack is append-only
because a log that rewrites itself cannot be trusted, and an edit that left no
mark would be exactly that rewrite. So the set carries the names of the fields
that were touched and the row draws a `*` beside each one - **beside the field,
not on the row**, because "this set was edited" and "this rep count was edited"
are different claims and only the second one is true. The reading and how much
to trust the reading are two facts, and the log keeps both.

**It writes as he presses.** There is no save: the star appearing the instant
the number changes IS the confirmation, and a press that lands on the value
already there is not an edit and must not star a set that is telling the truth.

**One ladder, in the kit.** The live stepper and this one had a copy each of
how far a press moves the weight, and the copy lost the direction rule - so a
press up from 20 moved 2.5 instead of 5 and every weight above it sat half a
step off the grid the plates are on. He found it at 77.5lb. A ladder with two
implementations is two ladders, so `SetConfig.weightStep` is now the only one.

**The editor's rows are rounded on both ends and indented under the set they
belong to.** Clipping the editor as one block left the left edge of each row
square against nothing, because the labels beside them carry no surface; a row
of controls is its own object and is shaped like one. The indent puts it past
the number column, so the numbers down the left stay a column of sets and the
editor hangs off one of them rather than reading as a new block.

**The feel marks are centred in the picker and only there.** The uprights sit in
fixed slots so a three and a four line up down a column of sets - that is why
they are not centred in the log - but five of them side by side in a row of
buttons is a different job, and there a one hanging off the left edge of its
button just looks wrong.

**Tapping anywhere else closes it.** The editor has no save and nothing to lose,
so the way out is everything that is not it.

**The pencil is dim and on the far right**, past where the feel mark sits, so a
column of rows still reads as numbers rather than as a list of controls. The
editor under it uses the controls the screen already has at half height: the
same hold-to-repeat stepper, and the feel MARKS rather than the five words,
because at that size the mark is the word.

**The merge had to change for this.** Sets were strictly append-only, which is
exactly why the server could union them by id and call it complete; a corrected
set is the first time two copies of one id can disagree. Sets now carry
`updatedAt` when and only when they are edited, and the server prefers the later
one - so the correction travels, and the common case of a set written once and
never touched takes the same path it always did. Both directions are tested in
`server/test_tally_sync.py`.


### The set stack, polished

It was a run of dim text all in one tone, so the set he is doing looked exactly
like the four behind it, and the numbers did not line up down the column. Four
changes, all of them about reading it at arm's length between sets:

- **The sets are numbered.** How many are behind him is the fact he was counting
  rows to get, and a column of 1 2 3 answers it without being read.
- **Columns, not a sentence.** The number, the set, the time under load and the
  feel mark each hold their own place, so the loads line up down the page and a
  heavier set shows as a longer number rather than as something to compare word
  by word. The mark keeps its place even before there is a mark, so a set that
  gains its feel a moment later does not shuffle the row it is on. That
  placeholder is pinned in BOTH directions: a `Color` is greedy in whatever axis
  is left open to it, and one given only a width took every spare point of
  height on the screen, so starting a set blew the empty row up to fill it.
- **The live line is lit.** What is happening now is white and the record behind
  it is dim; the running rest is the green of the elapsed clock, because it is
  the same fact in a smaller place.
- **One surface.** The stack is a block like everything else on the screen
  rather than loose text on the background, and the rests are indented under the
  loads so the left column is nothing but set numbers.

**It scrolls inside itself, and it is capped.** A long exercise is twelve sets
and as many rests, which is taller than the screen has to spare, and every point
it took came off the bottom - where the button he is reaching for lives. Past
about a dozen lines the stack scrolls and the rest of the screen does not move
at all. **It stays at the bottom**, because the interesting end of an
append-only stack is the end: landing a set, or starting one, brings the newest
line back into view.

**The number column fits two digits.** It was cut to one, so set ten came out as
an ellipsis - a column that exists to be counted and will not say its own number
is worse than no column.

Everything the append-only rule already said still holds: lines are appended
once and never rewritten, and the pending rows carry the same values the
recorded ones will, so nothing moves at the moment a set lands.


### The session screen, brought into the same language

The idle and recent screens moved to tonal rounded blocks; the screen he spends
a whole session on was still drawn in the old square hairline style, which made
the app read as two apps. A first pass:

- **Stacked controls are rounded blocks, not bordered boxes.** Every group -
  transitions, the feel list, the rep grid, the stepper, the bottom row - was a
  stack of cells inside a one point hairline. The cells already carry their own
  tone, so the hairline was outlining something that was already an object. Six
  points of corner and the border goes, exactly as it went on the exercise list.
- **The current exercise is a card, not a rule and a row.** A hairline separated
  the state's name from what is being done to it; a surface separates them
  better, and it puts the exercise and its weight on one object rather than two.
- **The plan strip is pills, in the day picker's language.** The chevrons were
  drawing the ORDER, which left-to-right already says, and the current exercise
  had nothing but a bold weight to mark it - so the one fact the strip exists for
  was the quietest thing in it. A filled pill says it the way the day picker
  says which day.
- **Tap recognisers, not Buttons, inside the strip.** It scrolls horizontally,
  and a Button claims the touch the instant it lands, so a flick that began on a
  pill did nothing. Same rule as the day cards and the drag handle.

This is a first pass and deliberately only the surface: nothing here changes
what the screen says or which moves it offers.


## The button at the bottom of a screen

There is one per screen and it is the thing the screen is for: `start` on idle,
`back` on the recent list. **One component, `BigButton`,** because the two were
written out separately and were already two different sizes and two different
shapes by the time anyone looked at them together.

**A thumb target, not a link.** Three units of padding rather than one - these
sit at the bottom of screens he reaches one-handed between sets, and a
text-height strip was the smallest thing on a screen made of large soft cards.
Rounded to the same 6pt as the day cards with no border, because it is the last
surface in the same stack and a square one among rounded ones reads as belonging
to a different screen.

It replaced `SquareButton` and `SquareChoice`, which nothing had used in a long
time.

## The idle screen

His framing, and it is the right one: "that's where all the big choices live,
after that the user just executes". So the whole day is decided in one place -
which split, which exercises are in it, what order they run - and every other
state in the machine is execution with no decisions left in it.

    IDLE

    push    pull   [ legs ]
      1  [icon] squat                         [=]
      2  [icon] RDL                           [=]
      -  [icon] leg press                     [=]  <- excluded, dimmed
      3  [icon] standing calf                 [=]
      4  [icon] leg extension                 [=]
      + new exercise

    [ last legs 4 days ago ]

    [ start ]

**No weights on this screen.** Each row used to end in the weight it carried
forward, and it was answering a question this screen does not ask: the idle
screen decides WHICH exercises and in WHAT ORDER, and the weight is decided at
the machine, one set at a time, where it can be seen against the last set. A
number that is only ever right by coincidence is worse than no number, and the
rows read as a plan now rather than as a table.

**The RECENT line is one button that reads as a sentence**: `last legs 2 days
ago`. It was a row of parts - the word RECENT, a session id, a count at the far
right - which is three things to assemble into the one fact he wanted. The id
went, because the day itself is on the other side of the tap, and the count
became the phrase it had been standing in for.

Half height, because it leads somewhere else rather than doing the thing the
screen is for: `start` sits below it and has to stay the loudest thing there.

**Tapping it arrives asking a question, not just on a list.** The button names a
specific day of a specific split, so the screen it opens is about that: the
days of that split outlined, and the day it named opened.

**It lands at the TOP of the list**, not on the day it named. Scrolling that day
to the top put every newer day above the fold, so the screen looked like it only
held the selected split (his report, 2026-10-06: "should show everything"). The
named day still opens and is outlined; it just does so where it sits.

**A white outline on the days he asked for.** Cards carry no border normally,
which is exactly what makes one mean something here: it is not chrome the card
has, it is a mark put on it for this trip, and it goes when he taps back. The
tint is untouched, because a day's surface holds still in every state.

`strokeBorder`, NOT `stroke`. A stroke is centred on the edge, so half of it
falls outside the card - and the scroll viewport's own rounded clip then cut that
outer half off at the left and right, where the cards reach the viewport edge.
The sides came out half as thick as the top and bottom.

**The outlines FADE IN, newest first**, about 70ms apart. All of them appearing
at once is a flash; arriving in order walks his eye down the days that answer the
question, starting at the one the button named. It needs a first frame with the
marks OFF to fade from, so the reveal is triggered on appear rather than by the
button - the same reason the day opens on arrival.

Marking the ones he wants rather than dimming the ones he does not - the list
should read as a list with some days picked out, not as a list that has been
mostly switched off.

**The opening happens ON ARRIVAL, a moment after the screen appears**, rather
than being set up by the button that got him there. A card that is already open
when the screen draws has not been SEEN to open, and the point is to show him
which day the sentence on the button was about.

The emphasis belongs to the trip rather than to the list, so `back` clears it.

**It names the last day of the SELECTED split, and counts from it.** There were two lines saying overlapping things - this one naming the most
recent day of ANY split, and a separate "4 days since last legs" underneath. They
pointed at different days while sitting next to each other, which is worse than
either alone. Tap `legs` and the whole line answers for legs, so the day it names
IS the day being counted from, and it is one tap from being read in full.

The count is ELAPSED TIME, not calendar days, and under 24 hours it says `today`
rather than `0 days`. He trains near midnight, so a day-old session reading zero
is the common case rather than an edge one.

**The exercise count, the lead line and the days-since line are gone**, and so is
the "tap to include, drag to reorder" caption. The list is directly above: its included rows are
numbered and `1` IS the lead, so restating it underneath was a second rendering
of one fact - the same mistake the separate lead picker was deleted for. The
caption was explaining controls that already explain themselves, since the drag
handles are always visible and a dimmed row is what excluded looks like.

**The day picker is one rounded strip with a box around the day chosen.** It was
three tiles separated by one point gaps inside a square hairline box - a
segmented control drawn the way they looked before anything had corners. It now
uses the same 6pt language as the day cards, with no border around it and no
rules between the options.

**The selection SLIDES rather than appearing.** `matchedGeometryEffect` gives the
filled block one identity across all three positions, so tapping `pull` moves it
there instead of switching one off and another on. It is the only thing on the
screen that moves when tapped, and watching it travel is what makes the three
read as one control rather than three buttons.

Radii are concentric - strip 8, inset 3, block 5 - so the block's corners sit
parallel to the strip's rather than cutting across them.

**The exercise list is rounded and unbordered too.** Its rows already carry their
own tone, so the corner is all that is needed to make them a block; the hairline
around them was the last square edge on the idle screen.

**THE LEAD IS NOT PICKED. It is the first included row.** That is why the
separate lead picker disappeared after one build: two controls for one fact is
one too many, and dragging an exercise to the top says "this leads" more directly
than selecting it somewhere else.

**At least one exercise, always.** Toggling off the last included row is refused
rather than allowed-and-then-guarded, because a day with nothing in it has no
lead and `start` would have nothing to begin with.

**An excluded row is dimmed, not removed.** The full menu for the day stays
visible, and putting something back is the same gesture as taking it out.

### The chosen order is DATA now

The Plan constant is only the starting proposal. What he builds is frozen into
`Session.plan` at start, and that is what the timeline draws and what `next
exercise` walks. `Plan.next`/`previous` take an order rather than a split, so
there is no path by which the constant and the day can disagree.

`Session.plan` is optional so documents written before this screen existed still
decode; nil means "whatever the constant said", which is what those sessions
actually ran.

### The reorder is hand-rolled, and the List is gone

This used to say that reliable drag-to-reorder means `List` with `.onMove`, and
that hand-rolling one would be a lot of code to end up somewhere worse. It was
wrong, and the evidence took four attempts to gather: **about a quarter of drags
that started on the system reorder control scrolled the list instead**.

Three fixes failed, and each one ruled something out.

- Reserving a 44pt trailing strip with `listRowInsets`. A guessed width that is
  a few points narrow leaves a sliver where the row's own control takes the
  touch, and that control does not drag, so the scroll view got the pan.
- Removing the custom insets and letting the List inset its own rows. Fixed
  nothing, and stacked the List's padding on the row's own until fourteen
  exercises no longer fit a screen.
- A real `@State` `EditMode` binding instead of `.constant(.active)`, and a tap
  recogniser instead of a Button. Reduced it. Did not fix it.

So it is not the geometry around the handle. It is **the handle's own hit area,
which is not ours to widen** - and his read was the same one: "the hitbox of the
drag handle needs to be big, way bigger than hamburger menu".

Now it is a plain `ScrollView` of rows, and the trailing **64 points of every
row is a handle lane** that can be aimed at without looking. The lane takes the
touch with a `highPriorityGesture`, which is the part the three attempts were
missing: a plain gesture competes with the scroll view's pan and loses sometimes,
a high-priority one is offered the touch first and the scroll view only ever sees
what starts outside the lane. Minimum distance is zero, because a reorder that
waits for travel spends that travel deciding whether it is a reorder.

**The drag is measured in the global space, not the lane's own.** A
`DragGesture` reports its translation relative to the view it is attached to,
and that view is the one the gesture offsets - so the row moved down, its local
space moved with it, the reported travel shrank, the row came back, and it
oscillated at the rate the gesture reports. A feedback loop, which is why it
read as a 30Hz zigzag rather than as a wrong position. The row swaps compound
it, because they move the lane to a new index mid-gesture. `.global` is fixed to
the screen and neither can touch it.

**What is carried is an exercise, not a slot.** `Store.settle` re-partitions the
plan after every move - included first, excluded after - so a row does not
always land where the arithmetic sent it, and an index held across a move starts
naming whichever row took that slot. That was the wrong row swapping with the
one below it. The drag looks the carried exercise up each time, and spends the
distance it ACTUALLY travelled rather than the distance it was sent, so a row
that `settle` bounced back spends nothing and stays quiet.

**The carried row is magnetised to the hole it would drop into.** It is drawn at
that gap rather than at the finger, so it sits ON a row at rest instead of
hovering between two, and the finger leads it rather than carrying it. The
travel still decides WHEN the gap moves; the magnet only decides where the row
is drawn.

**At the hole's OWN position, not at a multiple of the pitch from where the drag
started.** Counting rows off a starting point is right to within a point or two
and wrong by one to five, which is what it landed misaligned by. The hole
reports where it is every frame, including while it slides into place, so the
row follows it there and lands ON it rather than near it.

**Dragging a row past the line switches it, both ways.** The live rows are the
top of the list and the switched-off ones are the bottom, so the boundary
between them is already on the screen: carrying an exercise below an off one
turns it off, and carrying an off one above a live one turns it on. It is the
same statement the tap makes, made by putting the thing where it belongs
instead of by aiming at it, and it needs nothing new drawn to explain it.

It flips only on a REAL crossing. Landing exactly at the boundary leaves the row
as it is, so a row nudged to the end of the live block stays live and one nudged
to the top of the dead block stays dead - which is what keeps the last row of
either group draggable at all. The refusal to switch off the last live exercise
still stands: the row moves, it just stays live while it does.

**Held is its own tone**, brighter than the row would be otherwise (0.24 against
0.10 live, 0.08 against 0.02 off), and opaque. A row in the hand has to be
findable at a glance among the ones shuffling around it, and how lit it is is
the only thing it can be told apart by - there are no shadows in this app to
lift it with.

**Held is not a third state, though.** A row carried below the line is OFF, and
it dims in the hand to say so, so the drop is never news.

**The icons are squares.** A symbol is as tall as it is - a barbell and a figure
are not the same height - so an icon left to its own height gave every row a
different one. Fixing both sides is what makes the rows read as a block.

**The carried row is a copy, drawn over the list, not the row itself.** It
used to be the row itself, left in the list and offset by the travel less
whatever the swaps had accounted for. That compensation has to agree with the
layout to the point and it never quite did, so the row jumped a little at every
swap; shaving the number - a row's height, then the real pitch between two rows
- only ever made the jump smaller. A copy placed at where it started plus how
far the finger has gone has nothing to agree with. The list can shuffle however
it likes underneath; the thing in the hand is where the hand is, by
construction. The row it came from is left as a hole, which is exactly the gap
it will drop into.

**A step is the distance between two middles, not one row's height.** The two
are close enough to look right until a swap happens, and then the row jumps by
the difference every time - which is why the first row was perfect and every row
below it was not. The gap between two neighbouring middles is the number the
layout actually used, and it is taken once, when the drag starts.

**The rows say where they are; the finger is matched to the nearest one.**
Working the row out of a content top and a row height was off by one - dragging
the second row picked up the first - and the arithmetic was never worth
defending. Nothing is offset at the moment the finger lands, so the rows' own
frames are exact, and the row whose middle is nearest the touch is the row he
touched. The height is still what a STEP is measured in; it is no longer what a
row is found with.

**Both halves of the sum are measured in one named coordinate space.** The rows
report where they begin, the gesture reports where the finger is, and those two
numbers are subtracted from each other - so they have to share an origin.
Against `.global` they did not, and a touch picked up the row six below the one
under it.

**One gesture, on a lane that never moves.** The gesture used to live on each
row, and moving a row to a new slot REBUILDS that row, which cancels the gesture
attached to it; the fresh one that replaces it re-anchors to wherever the row
now sits, so the row stepped out from under the thumb at every swap. Two fixes
aimed at how the travel was measured - the global coordinate space, then an
anchor held by the screen - were aiming at the wrong thing: the gesture was not
surviving the swap at all. The lane is now drawn over the whole list, outside
the scrolling content, and never rebuilds. The rows draw the handle glyphs; the
strip owns the touch for all of them and works out which row came up under the
finger from where the rows begin and how tall one is.

The two earlier fixes stay, because they are still right on their own terms: the
gesture reports WHERE THE FINGER IS in the global space, and the distance from
where it touched down is worked out here.

**The carried row does not animate; its neighbours do.** Its slot moves on the
same ease as everything else, but the offset that compensates for the slot
changes in a single frame - so the row flew a whole row up and slid back down
under the thumb after every swap. Clearing the animation for that one row rather
than for the move keeps the neighbours' slide, which is the only sign that the
swap happened.

**The rows move during the drag, not at the end of it,** so the list is always
in the order it looks like it is in and letting go is not a commit. One row's
height is the unit of all of this, so it is measured off the rows rather than
guessed from the font.

**The target is computed from where the row STARTED, not from where it is now.**
Measuring each step against the current slot is what made half a row unusable:
the swap fires at half a row, which leaves the row half a row short of its new
slot, which reads as half a row backwards and swaps it straight back. Widening
the threshold to a whole row hid that, at the price of having to drag a whole
row to trade places with the one below - which is not a reorder, it is a chore.
Against the original slot the target only ever grows with the travel, so it
cannot argue with itself, and half a row is the honest threshold: the row trades
places with whichever row it has covered more than half of.

The tap area now **ends where the lane begins**, so the two do not overlap at
all - which is the thing every previous version got wrong in a different way.


### History moved off the idle screen

The last four days used to sit inline underneath the plan. Backfilling the health
record put eleven days behind that list and made the cost obvious: **the idle
screen is where the NEXT day is decided**, and a growing list of finished ones
pushed that decision down the screen while still being too cramped to say what
any of those days actually contained.

So the idle screen keeps ONE line - how many days there are and what the last one
was - and it opens `RecentScreen`.

    RECENT   last was pull 20260907                    11 days

**The recent screen is not a seventh machine state.** Nothing on it changes what
the next set will be, and a state would have to be legal from idle and illegal
from everywhere else for no reason. It is view state on the idle screen, which is
the only place that can open it.

A day is one line until tapped, then it opens to **one line per exercise with
every set on it**, which is the whole reason for a separate screen: there is room
to show the sets rather than a count of them.

    legs   2026-09-08   23:05   19m              5 sets
    4d since legs
    [icon] squat

    squat
      [48][    2:59    ][41][    3:01    ][53]
      95x13            135x10            155x8
    RDL
      [1:06][    3:00    ][47]
      135x15             135x12

      [ remove ]

**THE CLOSED CARD NAMES THE LEAD, with its icon, and stops there.** It used to
read `lead squat` directly above a block that began with squat - the same fact
twice, one line apart. Now the lead is the exercise itself rather than a
sentence about it, which is what a lead IS: the first thing in the day.

**And the lead is drawn ACROSS THE FOLD.** Its title is the last line of the
closed card; opening does not repeat it, it carries straight on with that
exercise's sets. So the card unfolds from the row rather than restating it, and
no exercise is named twice.

    closed              legs   2026-09-08   23:05    5 sets  2 ex  19m
                        [icon] squat
    ---- tap ----
    opening adds            [48][ 2:59 ][41][ 3:01 ][53]
                            95x13      135x10      155x8
                        [icon] RDL
                            ...

`exercise()` is therefore two halves, `title` and `pills`. Every other exercise
is drawn whole from the same two pieces, so the lead cannot end up looking like a
different kind of row.

**One type size across the header line.** The split was set a step larger than
everything beside it, which made the row read as a heading with details after it.
It is not a heading - it is the first of four facts about the day, and weight
alone is enough to say it is the one that names it.

**Date, start, minutes, then sets.** In that order because that is the order they
answer in; the minutes used to sit at the far end beside the set count, which put
a fact about TIME among facts about volume. The exercise count is gone: the
exercises are listed directly underneath and the lead is named on the closed
card, so it counted something the card was about to show either way.

**The date reads as a date.** `2026-09-08`, then the START time. The id was
printed raw beside a `Sep 8` saying the same thing in fewer digits; the prose
date left and the id stayed, punctuated. Only the start, because the end is the
start plus the minutes already in the row - and he trains near midnight, so when
a day BEGAN is the part that says something.

**A DAY MUST SCREENSHOT WHOLE.** His words, and it is the requirement the layout
answers: every set brings how it felt, how long it was under load and the rest
that preceded it, plus the hours the session ran - because he trains near
midnight and the hour is part of what a day was.

**THE DAY IS A TIME AXIS, one exercise per row.** It was a vertical stack - a
line per set, a line per rest. Every fact was there and none of the SHAPE was:
whether a set took twice as long as the one before it, or whether the rest before
the top set was the rest he meant to take, had to be read a number at a time.

Each exercise is now a run of pills left to right, work and rest alternating,
wrapping at the edge and carrying on below.

**ONE SECOND IS THE SAME WIDTH IN BOTH.** That is what makes it an axis rather
than a row of badges. Rest genuinely dwarfs work - a 48 second set against a
three minute rest - and the row says so before a number is read. The cost was
chosen: at that scale a work pill is narrow, and below about 48 seconds it hits
the floor and stops being proportional. Legibility wins there, and only there.

**Half a point per second, and a WRAPPED ROW IS A FAILED ROW.** The scale exists
to be tight enough that a whole exercise fits one line: the second line restarts
at the left and reads as a fresh beginning rather than a continuation, which is
the one thing an axis must not do. At 0.5 the Sep 8 squat - three sets and the
rests between them - is 274pt of an available 319.

**Under a minute loses the `0:`.** On a row where a set is 24pt wide, two
characters saying "less than a minute" are two characters the number already
said.

**The caption does not widen the pill.** `135x10` is wider than the pill above
it, and letting that set the item's width pushed the next pill along by the
length of a LABEL rather than the length of a DURATION - which breaks the axis.
The label keeps its natural width and runs on underneath whatever follows.

**The time sits INSIDE the pill, the set underneath it.** The pill answers "how
long, compared to the others" and the caption answers "of what". Rest pills carry
no caption, because a gap is not about anything.

**The set's colour is its FEEL.** The tallies are gone from this screen, but the
one thing they carried is not - it moved onto the pill, which is now the only
mark that set draws. Rest keeps its own colour against the 180s target. Both
index `S.scale`, so green means the same kind of thing in either.

**NIL IS NOT ZERO.** Every backfilled set has no duration - the health log never
recorded one - and `0:00` would claim the set took no time rather than that
nobody timed it. Those draw at the minimum width with a dash.

**The row starts with WORK.** A rest pill sits between the two sets it separates,
so the gap before an exercise's first set - the walk from one machine to the next
- is not drawn: it belongs to neither exercise.

`Flow` is a `Layout` and had to be. `HStack` cannot wrap, and a `Grid` would force
columns, which is exactly wrong when the pills are deliberately different widths.

### One scale, used twice

`S.scale` is five colours, green through the ordinary grey to red, and both the
feel tallies and the rest bars index into it. Two private copies would drift, and
a green tally above a green bar that meant something else would be worse than no
colour at all. Index 0 is always the EASIEST end - too easy, or more rest than
planned.

**No column headings and no set counts.** `95x13`, `medium` and `48s` are each
obvious on sight, so a row of labels above them was three words explaining
nothing, repeated on every day; and the sets are right there to be counted.

**ONE TINT, ALWAYS.** A card used to lighten when opened, which made a closed
card and an open one read as two kinds of thing - and the spotlight a third. A
day is one object whatever is being shown of it, so the surface holds still and
only the contents change.

**Each day is a separate card**, with a gap between them, a very subtle 6pt
radius and NO border. They were one block with hairlines between them, which read
as rows of a spreadsheet - a shape that says "compare these columns", when what a
day actually is is a self contained thing.

That is the second exception to the zero radius rule, after the rest pill, and
for the same kind of reason: separate cards need an edge, and a little corner is
a cheaper edge than a hairline. The border went with it, because a card with both
is a card outlined twice. The contents lost their own tinted rectangle too - a
box inside a rounded box - so the card is the only surface.

**SEVERAL DAYS OPEN AT ONCE.** Comparing this leg day against the last one is the
reason to be on this screen at all, and a list that closes what you are reading
in order to show you the next thing cannot do it.

**It opens smoothly.** A card grows by a couple of hundred points, and snapping
moves everything below it with no sign that it is still the same list. The
animation is what makes it read as one card unfolding rather than the screen
being replaced.

**A column the whole day is missing is not drawn.** The backfilled days have no
time under load at all and rest on only one of them, so keeping the headings
would make those a wall of dashes all saying the same thing once. A dash still
appears for a set missing one among others, because there the gap is about that
set.

**Derived from the sets, not from `session.summary`.** The frozen summary is only
the best set of each exercise, which answers "what did that day amount to" - the
right question the moment a day ends. This screen asks "what exactly did I do",
and only the sets can answer that. Both readings are legitimate, which is why
they come from different places.

The gym is shown only when it is NOT the usual one. Exercise identity includes
the gym and numbers never compare across them, so a day somewhere else has to say
so; a day at Main Gym saying "Main Gym" eleven times is noise.

## The end of the day

`end session` no longer drops straight back to idle. It closes the day, freezes a
summary, and shows it:

    PULL  lead barbell row              20260908
    DONE
    that was the day

    14        5           47
    sets      exercises   minutes

    BEST OF EACH
    barbell row      145 x 8
    wide grip pull ups   bw x 6
    back extension   35 x 15
    EZ curl          50 x 10

    [ done ]

**The summary is FROZEN, not derived on the fly.** Everything in it could be
recomputed from `sets`, so it is a snapshot rather than a source - but it is what
the day WAS when he closed it, and it cannot drift if a set is edited or undone
afterwards.

`best` is the heaviest set of each exercise, and at equal weight the one with
most reps. One line per exercise, in the order he did them.

## Defaults come from LAST TIME, not from the constant

The Plan constant is now only the answer for a split he has never done. Once
there is a previous day of the same split, that day's exercises, order and
weights are what the idle screen proposes.

This closes a real hole: his numbers climb, and a constant baked in months ago
would keep proposing a weight he had left behind, so every session would start
with the same nudging.

**The weight taken is the FIRST set of each exercise, not the top set.** He ramps
- the Sep 4 squats went 95, 95, 115, 135, 150, 135 - so the number he wants when
he walks up to the bar is where he STARTED, not where he finished.

Anything in the constant he did not do last time is still offered, excluded, at
the bottom. Dropping an exercise once does not delete it.

**The weight comes from the last time the EXERCISE was done, not the last day
of the split.** Changed 2026-10-07, GitHub #18. The order is still the previous
day's, but each row's weight is the first set of the latest session that
actually has a set of it, on or off, whatever the split. Taking it from the
previous day alone meant a day that listed an exercise without doing it handed
that row back to the constant: the Oct 6 MCP test session (one set, no
laterals) made the next push propose laterals at 12.5 after thirteen sets at
15. The constant's weight is now only for an exercise he has never done.

## The rest target is measured, not set

Decided 2026-09-23. His question was whether to keep every wait at three minutes
or make a default per exercise and let him configure each one. The answer is
neither, and the first thing worth saying is that the question had a false
premise in it.

**Nothing in this app waits.** `180` lived in exactly one place, `S.restColour`,
which tints the rest pill on the recent screen. The clocks count UP, and SPEC
already bans the alternative twice over: no rest timer screens, and "NO
NOTIFICATIONS AT ALL. Not even the rest countdown." So this was never a choice
about what to prescribe. It is a choice about what the colour is measured
against.

**And the flat number was lying.** The scale is five colours from "far more rest
than planned" to "barely rested". His measured rest per exercise spans a factor
of five - 39 seconds on captains chair knee raises, 93 on rear delt flyes, 119
on shrugs, 126 on EZ curls, against 196 on machine flyes - while squat, barbell
row, dips, RDL and incline barbell all sit within a second or two of exactly
three minutes. Against a flat 180 every accessory scored in the hardest colour
on the scale, every single time. A colour that says the same thing about every
set of an exercise carries no information about that exercise.

**So the target is his own median on that exercise**, falling back to 180 under
three logged rests and for anything new. No configuration, nothing to type,
nothing to keep up to date, and it moves on its own as his training does. This
is not a new principle: "Defaults come from LAST TIME, not from the constant" is
already how the idle screen proposes weights. The app measures him rather than
asking him to describe himself.

Configuring it per exercise was the other real option and it lost on the same
ground the program builder did. It is 29 numbers to invent and then maintain,
and the moment one of them is stale the pill reports the gap between his log and
his intentions rather than anything about the set.

### The outlier window, and a misreading worth recording

The first cut set the floor at 20 seconds, because counting every set in the
FILE showed a log full of one and two second rests and of forty minute ones.
Every one of those came from **deleted sessions** - the removed backfill and the
discarded days, which are tombstoned rather than erased, and were being counted
because nothing said not to. It threw away two thirds of the incline barbell
history and pushed standing calf from a 66 second median to 120.

Filtered to live sessions the log holds 119 rests, the shortest 10 seconds and
the longest under ten minutes. **The window excludes none of them.** It is a
guard for the drive home that has not been logged yet, not a cleanup of what is
there, and the floor is 10 rather than 20 because a short rest on an accessory
is real - it is the entire reason this is per exercise - and a floor that reaches
up into genuine rests would flatter every one of them back toward the middle.

The general lesson is older than this feature and the repo keeps relearning it:
**`doc.sets` is not the log.** Sets outlive the sessions that own them, so any
aggregate has to filter by `liveSessions` first, exactly as `progression` does.

## The live rest row

The rest line appears the MOMENT rest starts, counting up, at the same weight as
the set lines around it. It used to appear only once the next set landed, which
meant the one row missing from the history was the one he was actually in the
middle of.

### One origin for rest, and `at` is it

The row was still janky after it stopped disappearing, because **three different
numbers were being called "rest"**:

- the live row counted from the previous set's END (`restSince: endedAt`)
- the frozen row counted from the previous set's `at`, which was the moment FEEL
  was tapped - seconds later, so the number visibly dropped when a set began
- the stored `restS` was "now minus the previous `at`", counting the questions at
  one end and not the other, so a 3:00 rest was written down as 3:30

The fix is upstream of all three: **`at` is when the set ENDED**, not when the
reps and feel were tapped in. Rest starts the moment the set ends and runs
through the questions, so timing `at` at `feel` folded his tapping speed into
every measurement that used it.

Rest is now defined once - from the previous set's end to this set's start - and
the number he watches stop is the number that gets stored.

**And it does not leave when the set starts.** `restSince` is nil while LIFTING,
so the row used to vanish the instant he pressed start and come back at COUNT - a
line popping out of the middle of the screen and shoving everything below it up,
twice per set. During the set the rest is simply OVER, so it freezes at what it
was instead of disappearing. The frozen value is measured the same way the
recorded one is, from the last set landing to the moment this one started, so the
row on screen and the row that ends up in the history agree.

## Phase 3: the MCP

`ctx` already serves `~/health` to a phone session and is the right shape for
what it holds: prose the desktop wrote, read-only, fetched whole. **The set data
is not that.** It is 240 records and rising, it changes while he is standing in
the gym, and the questions asked of it - what did the last three legs days look
like, is squat still flat, what should today be - are computed answers rather
than files.

So `server/tally_mcp.py` serves the DOCUMENT, computed. It reads the same
`/var/lib/tally/tally.json` that `tally-sync` merges into, holds nothing of its
own, and every number it returns is derived from the records the phone wrote.

### The four answers

    overview()          where he is, in one call
    days(...)           whole sessions, as run
    exercise(machine)   one lift across its history, both lines
    live()              the session in progress, mid-day

**`overview` exists to stop the four round trips.** A session that has to ask
four times to answer "what should today be" will be asked to ask once and guess
the rest, so one call carries the recent days, the gap since each split, the
current best of every lift and the open session if there is one.

**`exercise` carries both lines, and they come apart.** Capability is the best
e1RM of the day and answers whether he is getting stronger; stimulus is the
total weight moved and answers whether he is doing enough work to expect to.
That distinction is not decoration - his squat capability was flat from Aug 18
while stimulus fell by nearly half over the same weeks.

**Current best is ranked by e1RM, not by the number on the bar.** Eight at 145
is a better set than three at 155 and a table sorted by weight would say
otherwise.

### What it refuses to do

**It writes two things, and only two** (added 2026-10-06, GitHub #14). `log`
appends a TYPED set - marked `added` like the phone's own typed rows, rest and
duration absent rather than zero, dates as floats - into the given or open
session, or a new one when given a split. `amend` corrects weight, reps,
partials or feel and marks the field edited, so the phone shows the asterisk and
the merge prefers it by `updatedAt`. Both take an exclusive flock on `<db>.lock`
that tally-sync now takes too: two processes write that file, and without it a
sync landing mid-write would silently undo the other.

**`target`, `tag` and `plans`/`push` came second** (GitHub #17), because each
needed a field the app did not have, and Codable drops unknown keys - the phone
would have decoded the merged document without it and the next sync would have
carried the loss back. Now the model has them, all optional: `Document.targets`,
`Document.plans`, `Session.tags`, `LiftSet.tags`. tally-sync merges the two new
lists by id, later `updatedAt` winning - and it HAS to name them: the phone
adopts what the merge returns, so a list the merge leaves out is deleted on both
sides by one sync.

- **target**: one per exercise per gym; the phone shows `target 170x8  note`
  under the exercise card, until that exercise has been done on a later day.
- **tag**: short lowercase marks on a session or a set; session tags show as
  `#new gym` on the recent card's second line.
- **plans / save_plan / push**: a plan is a split, a name and an ORDER - weights
  default to last time, as everywhere. A pushed plan becomes the idle screen's
  proposal for its split (its exercises on, in order; the rest off) until a day
  of that split has been done after the push.

**Every newer answer comes in an envelope**: server clock and timezone, when the
document last changed and whether that is STALE (an open day not synced for 15
minutes - Claude is told not to advise mid-session then), days since each split,
the open session and current exercise, and the sets changed since the last read,
capped at 10, with the cursor held on the server because the model has no memory
between chats. The newer reads are `exercises` (canonical names per gym - log
with these), `session`, `history` (one gym, never mixed), `trend` (both lines
plus each day's median rest as context, not a third line) and `runs`.

**It does not aggregate rest or time under load.** His standing rule, carried in
the code rather than left to whoever is reading: they are context that explains
a set after the fact, never a trend that predicts one.

**It does not serve a removed day.** Removal is final on the phone and the
server holds the tombstone so the phone can forget it; handing one back here is
the single thing that tombstone exists to prevent.

**It does not convert ISO back to floats.** Dates on the wire are floats and
dates out of the MCP are ISO, one direction only. A hand-written ISO timestamp
in the document took the sync endpoint down once already.

### The shaping is plain functions, and tested

`server/test_tally_mcp.py` runs the whole surface against documents built in
memory, with no fastmcp, no network and no auth - which is why only the tool
wiring lives behind `main()`. The tests are the cases where being wrong would be
quiet: a removed day coming back, a hand-typed set reading like a measured one,
and the clock.

### Auth is ctx's, because ctx already solved it

Anthropic's infrastructure makes the request, not the phone, so no header or
source address can prove who is calling and a bearer token this server issued is
the only account-specific signal. FastMCP's `OIDCProxy` faces Anthropic and
handles DCR itself while acting as an ordinary confidential OIDC client against
Authelia. Both connector fields are left blank. The comments in
`/opt/homelab/pi/ctx/server.py` are the reference for every awkward parameter.


## Phase 2: sync, LAN and VPN only

Built 2026-09-08. `server/tally-sync.py`, stdlib only, one file, deployed to the server
as `/opt/tally/tally-sync.py` under `tally-sync.service` on port 8123.

**LAN AND VPN ONLY, BY CONSTRUCTION.** It binds a plain port on the server rather than
sitting behind the public Caddy, and the server's tunnel to the VPS carries only 443 - so
nothing here is reachable from the internet without someone adding a route on
purpose. Verified: unreachable from the VPS, reachable from the LAN. nftables
allows 8123 from `192.0.2.0/24` and `198.51.100.0/24` and nothing else.

**The cost was chosen: a gym session does not sync at the gym.** The app is
local-first so nothing is lost - it syncs on the way home, or whenever the VPN is
up. That keeps TM-120's surface reduction intact rather than adding a public
hostname to it.

### One endpoint, and it merges

    POST /sync   {"doc": <document>}  ->  {"doc": <merged>, "counts": {...}}

Send everything, get everything back. **Last-writer-wins on the whole document
would have been simpler and wrong**: backfilled history written server-side and
sets logged on the phone would clobber each other depending on who spoke last.

So the merge is RECORD LEVEL, keyed by id. Sets union (append-only in the app, so
a union is complete). Sessions union, preferring whichever copy has an `endTs` -
a finished day beats the same day still open, whichever side holds it. Runs
union.

That makes backfill safe in both directions and the endpoint idempotent: sending
the same document twice changes nothing. Both properties are tested.

### When it fires, and when it says anything

**At app open, and when a day ends.** Those are the two moments the document is
new information: the first because the phone may have been away, the second
because the day is closed and its summary frozen. It used to fire whenever the
idle screen appeared, which is many times a day and mostly for nothing.

**SILENT ON SUCCESS.** A permanent status line reporting every outcome put a
sentence about plumbing on the screen where the next day gets decided, and a sync
that worked is not news. `syncTrouble` is nil unless the last attempt failed;
only then does a line appear, and tapping it retries. A problem with no way to
act on it is worse than no message, which is why the retry lives on the failure
rather than in a row of its own.

### On the client

`Sync.run` posts the document and adopts the reply. It is ALLOWED TO FAIL,
always: 6 second timeout, no retry, nothing in the machine waits on it and
nothing in the UI blocks on it. A merge can only ADD records, so adopting the
reply cannot lose a set logged seconds earlier - that set went up in the same
request.

Fires automatically when the idle screen appears, which is the right moment: the
last day is finished and the next has not started. The status line on that screen
is also the manual trigger.

### No token, deliberately

`TALLY_TOKEN` is supported and unset. The network is the boundary, which is the
same posture `config.example.com` already takes. Set it if anything else ever shares
the LAN.

## The day buttons stopped working, and why

Found 2026-09-08. Tapping `push`/`pull`/`legs` on the idle screen changed the
state and the screen did not move: the highlight stayed put, the proposal did not
change, and the days-since line answered for the wrong split. Three bugs in a
chain, and the first two were invisible on their own.

**1. Undo did not remove the session it undid.** `startSession` appends a
`Session`; `undo` restored the state and truncated `sets` and left the session
behind. Every undone start stranded an OPEN session in the document that the
machine was no longer in and could never get back to. `Snapshot` now carries
`sessionCount` alongside `setCount` and undo truncates both, which is correct for
the same reason: sessions are only ever appended.

**2. `currentSplit` asked the document before the machine.** It read
`openSession` first, so any stranded session overrode the split idle was actually
showing. **Being in `.idle` MEANS no session is being executed**, so idle's split
is the answer and nothing in the document gets to contradict it. This is the fix
that makes the buttons respond.

Three orphans were already on the phone by the time this was found, all `push`,
which is why every day read as push. `closeOrphans` heals a document that already
has them: idle plus an open session is a contradiction, and a genuinely
interrupted session comes back as `.ready` or `.lifting` because the state is on
disk too - so the pairing is precise enough to act on.

**3. Building the day was going on the undo stack.** `pickSplit`,
`toggleExercise` and `moveExercise` each pushed a snapshot, so `back` - whose job
is taking a mistapped rep off - could walk out of a live session into a browse
from ten minutes earlier. Undo is for what the machine RECORDED. The stack is
also cleared when a day ends or is discarded, so `back` can never reach into a
day that is over.

`daysSinceSameSplit` was reading `doc.sessions` raw at the same time, so a removed
day still counted and an open session counted as its own predecessor. It uses
`liveSessions` and `endTs` now, like everything else.

## The progression line, REMOVED from the session screen

Taken off on 2026-09-15 at his request. Between sets he is looking at the number
he is about to lift and the clock telling him when; a chart of where that number
has been is a thing to READ, and the session screen is the one place where
reading is not the job. `Progression.swift` stays and still draws: the drawing
was never the problem, the placement was, and the recent screen or the MCP is
where a history line belongs.

What it was, for whoever puts it back somewhere better:

Added 2026-09-08. On READY, above the weight stepper: the TOP SET of this
exercise, session by session, as a bare line with a dot per day.

    TOP SET                              115x8  >  135x8
    (a line, no axes, last dot in the live colour)

**Top set, not volume, and not an estimated 1RM.** Both were considered and both
lose to their own SPEC entries. Tonnage is an anti-feature because a light
high-rep day outweighs a heavy one, so a volume line would call his easiest
session his best; 1RM is excluded because it is a number he has never lifted. The
top set is how he already talks about this - "150x8 NEW 8RM, beats the Aug 5 top
of 145x8" - so the chart says what the log says. Heaviest, ties broken by reps,
the same rule the frozen day summary uses.

**Bodyweight lifts plot REPS.** Pull ups have no load, so progress is reps and
plotting weight would draw a flat line along zero.

**Three sessions minimum, or it draws nothing.** One session is not a trend and
two is barely one, and an empty box is better than a line implying a story the
data cannot support. Today that means it appears on squat, barbell row, flat
dumbbell and dips, and nowhere else - a threshold that fixes itself as he trains.

No axes, no gridlines, no legend and no charting library. The two numbers that
matter are written as text at the ends, which reads faster than an axis, and the
shape carries the rest.

**A dip in the line can be real.** Squat reads `145x8 > 115x5 > 150x8` because
the middle point is the light squat practice he did on the Aug 8 PUSH day. It is
not a bad leg session, it is a day squats appeared for other reasons. The chart
plots the top set of every day the exercise was touched, which is the honest
reading, and the alternative - guessing which days "count" - is worse.

## The exercise panel: history on request

Added 2026-10-03. His words: "for each exercise while i do it, would be cool if
there is a button to show more info on that exercise, like weight/reps matrix
along with stats of last time done".

**Tap the exercise card on the session screen** - the one with the icon, the
name and the weight, which now carries a dim `info.circle` at its end. The
whole card is the target, not the glyph, because the hand reaching for it has
just let go of a bar.

**This does not undo the progression line's removal.** That came off because a
chart drawn BY DEFAULT is a thing to read on the one screen where reading is not
the job. This draws nothing until he asks and leaves the moment he taps, so the
screen he lifts from is unchanged.

**The spotlight's shape**: blur behind, one card, no chrome, a tap anywhere
closes it. A second kind of overlay would be a second thing to learn.

What is in it, in the order he would ask:

1. **Counts.** Sessions, sets, and the most reps ever at TODAY'S weight - not the
   heaviest set ever, which is a number for another day.
2. **Last time.** The last session before today that had this exercise, with its
   date and how long ago, and every set with its rest and feel.
3. **The grid.** Weight down the side, heaviest at the top; reps across, from his
   own fewest to his own most (capped at 14 columns, losing the low end). Each
   cell is how many sets he has done at that pairing, written in and shaded by
   it. Last time's cells are green and today's weight row is lit, so the cell to
   beat is the one just right of the green.

4. **The week** (added 2026-10-06, GitHub #11). Reps and volume this week, last
   week and the best of the last eight, with eight weeks of bars under it. This
   week turns green once it passes last week. Weeks start Monday. Volume is
   weight x reps in pounds only; bodyweight and plates-per-side show reps.

Per `Exercise`, so machine AND gym, and live sessions only - the same rules as
every other derived number. No 1RM and no tonnage, per the anti-features; the
grid is the honest form of what either would summarise.

## Re-deciding the day: alternates, machine taken, shuffle, time

Added 2026-10-06, GitHub #1, #2, #3, #5. Four ways a planned day meets a real
gym, all reading ONE table.

**`Anatomy` (TallyKit) is that table**: per exercise in the constant, one primary
muscle, a tier (main, accessory, extra) and an ordered list of alternates on the
same split. Curated by hand for the reason the drawings are: a wrong stand-in
sends him to a machine that does not do the job, so where nothing honest exists
the list is empty. One muscle, no helpers - helpers only served weekly hard sets
per muscle, which he rejected (#10). An exercise he added himself has no row: it
never clashes and has no alternates. `Arrange` holds the ordering rules as pure
functions.

**Alternates show in the exercise panel** as one `instead:` line, best first -
the same list `machine taken` picks from, so what it says is what that does.

**`machine taken` is ONE line in `more`**, from READY on an exercise with no sets
yet (the same guard `editPlan` already argues for), and it says what it will do.
It tries the smallest change first - his rule, 2026-10-06: "first just swap
current and next exercise and if not possible due to a scheduling conflict rule
then do substitution":

1. `taken: swap with RDL` - the next exercise comes forward and the taken one
   goes straight after it. Every exercise stays; the day moves by one.
2. `taken: do incline dumbbell instead` - when the swap breaks a rule, its best
   stand-in, and the taken one LEAVES the day (still one tap away on the strip).
   Doing leg press and then squat as well, because squat was busy, is two quad
   lifts rather than a swap.
3. `taken: dips first` - when no stand-in fits either, the first later exercise
   that breaks no rule, with the taken one at the earliest slot that breaks none.

The rules, the same three throughout: nothing he called taken in the last FIVE
minutes comes next (his number, about a set elsewhere; the memory is in memory
only); nothing that repeats the muscle he has just finished comes next ("no leg
press right after squat"); and the taken one is never put straight next to its
own muscle. An earlier version offered two lines and always reinserted the
original; one button that picks is what he asked for after using it.

**`shuffle` was REMOVED 2026-10-07**, his call ("remove shuffle button, why do we have shuffle
button?"). It came from his own Oct 5 list (#3), and once A, B and custom existed a random order had
no job: the days he wants are the presets. What it was, for the record: it kept the leader and
re-drew the rest. The
preference is weighted keys - tier plus a random spread, so main lifts tend
early and extras late - and the constraint is no same muscle back to back,
enforced by building each draw slot by slot. Random keys alone left 1 in 12
push days with two chest lifts together even at 300 draws. The result is an
ordinary order: drag it, toggle it, shuffle again.

**The time pill shows the day's estimate**, `~72m`, from his own medians per
exercise (sets per session, set duration, rest), the rest target's rule of
measuring him rather than asking. Tapping it offers 30/45/60/75/90/120, and it
works BOTH WAYS (his ask, the same day): under the estimate a budget switches
exercises off - extras first, then accessories, latest first, never the leader;
over it, it switches exercises ON, the ones he does most often on this split
first, while each still fits. Either way one tap on a row undoes it.

## The ramp, and edit sync

Added 2026-10-06, GitHub #7 and #12.

**The ramp is worked back from the top set, and it is PER EXERCISE**: shown by
default only on the big lifts - squat, RDL, flat and incline barbell, his
"squats, bench, and deadlifts basically" - and hidden everywhere else. `show
ramp` / `hide ramp` in `more` flips it for the exercise he is on and is
remembered. Hiding RESETS a ramp in progress, so showing it again offers a fresh
one from the stepper's weight, whether or not sets are already done. Shown, before the first set of a pounds exercise, READY offers `ramp to 165` under the stepper: set the stepper to the
top, tap it, and the stepper drops to the first warm-up with every step laid out
as chips (`85x5 115x3 140x2 165`). Each landed set moves the stepper to the next
step on its own; any chip can be tapped; the stepper still overrides it all.
**On a barbell the ramp is plates, not percentages.** The first version took
50/70/85 percent rounded to 5lb, which for a 165 squat said 85, 115, 140 - each
a little pile of odd plates. His words, the same day: "fix them to sensible
ones, like 95 > 135 > 155 and such, easier to load". So a barbell ramp is the
last two plate landmarks clear of the top (95, 135, 185, 225, ...: bar plus 25s,
45s, 45s and 25s) plus that landmark with 10s or 5s on, at least 10lb under the
top: 165 gives 95x5 135x3 155x3, 225 gives 135x5 185x3 205x3. The barbell lifts
are a curated list in `Ramp`. Dumbbells and pin stacks go up in fives anyway, so
they keep the percentages, rounded to 5lb, dropping anything under 20lb. Pounds only: plates per side has nothing between
whole plates, and bodyweight nothing to ramp. `Ramp` is pure, in TallyKit. The
ramp is VIEW state: it is a way of reaching a weight, not a fact about the day.

**Edit sync.** Correcting the weight of the LATEST set of the exercise he is on
also moves the weight for the next set, and the card's weight flashes green so a
number he did not set by hand is never changed silently. Unless the stepper was
moved since that set - read as "the next weight no longer equals what the set
said", which needs no marker - because then the stepper is the newer intention.

## PR flash and the go-up flag

Added 2026-10-06, GitHub #8 and #9. One comparison, `Progress` in TallyKit.

**PR flash.** When a set lands that beats his history for that exercise - more
reps at that weight than ever, or heavier than ever - a green line shows above
the set stack for four seconds with a success haptic: `PR  165x8, best at 165
was 7`. Nothing on a first time (no history, or a weight never lifted), or every
new machine would flash. Nothing persists: SPEC bans badges, and a flash at the
moment is feedback, not a badge.

**Go up: REMOVED 2026-10-06, GitHub #23.** It was a green line at READY, `8+ on
every set at 165: go up next time`, once every working set of the day hit the
tier's ceiling (8 main, 12 accessory, 15 extra). It fired on incline DB 45 at
12 and 10, and he took it out the same night: he decides when to go up, the app
only logs.

That night's rule, which outranks anything here that reads otherwise: **only
data, no reasons, no suggestions, stats not sentiment.** A flash that says what
a set beat is data; a line that says what to do next is a suggestion. Do not
bring one back, in any form, without asking him.

## The exercise behind the session screen

Added 2026-10-06, GitHub #4, approved by him at LOW opacity. The current
exercise's drawing (or symbol) at 320pt and six percent white, centred behind
the whole session screen, crossfading when the exercise changes. Raised to
THIRTEEN percent at his request after seeing six, and the set stack's own faint
card was removed so the two tints stop stacking into a grey block over it.

**Every control over it is FROSTED** (his ask, the same day: "buttons should
blur background", "make the icon background blur properly"). The fourth
exception to "no materials, no blurs", after the rest pill's radius, the day
cards' and the spotlight: an `.ultraThinMaterial` under each control's own tint
- the `more` cells, the big button, the exercise card, the stepper, the rep grid,
the feel row, the ramp chips - so the drawing blurs where a control crosses it
instead of showing through line for line. One modifier, `frosted()`, in
`Style.swift`. The app is pinned to dark mode for it: materials follow the
phone's setting, and a light one over a black screen is a white slab. Not an icon in
a list - so it does not break "one size, one meaning" - but the room he is
standing in. It takes no touches and is not drawn on idle or in the plan editor.

## The lock screen grows a rest bar and the next set

Added 2026-10-06, GitHub #6. Still DISPLAY ONLY - no buttons until App Intents
work in an xtool build. While RESTING, under the clock: a bar filling toward his
measured rest target for the exercise (`ProgressView(timerInterval:)`, drawn by
the system so it moves on a locked phone), and `next  incline barbell 145x8` -
the exercise, the stepper's weight and the rep count the grid would highlight.
The expanded Dynamic Island carries the same line in its bottom region. During a
set, the clock is still the whole surface.

The exercise name was taken OFF this surface once as noise, because he is
standing at the machine. That argument holds during a set and not during a
rest, which is when he is deciding where to walk - so it is back, for rests only.

## Two builds, and CSV export

Decided 2026-10-06, GitHub #13 and #16. ONE TREE, TWO APPS:

- **His**, `Tally`, `com.amrthabit.tally`: syncs to the server, backed up nightly to the
  RAID. Unchanged.
- **Release**, `PPL Tally`, `com.amrthabit.ppltally`: local only. Nobody else
  has a the server, so `sync()` returns before doing anything - not a failure to report,
  there is nothing to sync to. Its own bundle id means it installs BESIDE his,
  with its own empty data, never over it.

The switch is `Flavor.release` in TallyKit, flipped only for the length of
`tools/release.sh` and restored on exit. A build flag through `Package.swift`
was the obvious alternative and was not used: SwiftPM caches the evaluated
manifest, so an environment variable read there can go stale silently.

**CSV export** is the release build's only backup and is in both builds: a `csv`
pill beside the RECENT title opens the share sheet with `tally.csv`, one row per
set, live sessions only. Dates in it are ISO 8601 - unlike the sync wire, which
is floats - because the file is for people and spreadsheets.

## Icons get room - TRIED AND REVERTED

2026-10-06, his report: "some icons are getting clipped make their size same but area bigger so they
don't cut". The first attempt gave every `ExerciseIcon` a box 30 percent larger than its glyph and
took the frames away from the callers. That grew every plan row and the exercise card by about eight
points and shifted every name right, which he saw at once as margins changing unprompted - and the
`new exercise` row, which keeps the old icon column, stopped lining up.

Reverted to the exact previous geometry. The rule it leaves: **an icon fix must not move the rows.**
Row height is also the unit the drag counts in. Which icons clip is still open; the next attempt has
to find the specific ones rather than resizing all of them.

## Preset days, A and B

Added 2026-10-06, his ask: "a couple more buttons for different splits, like Push A / Push B, with
preset exercises there, presets can be edited in place after selecting them, clicking outside takes
out of preset ... do sensible A/B splits based on my recent activity and make default be the other
split since last session".

**Two pills beside shuffle and time, `push A` and `push B`**, for whichever split is showing. Tapping
one loads it: its exercises on, in its order, at the weights the ordinary proposal carries; everything
else off.

**"Active" is not a flag. It is a match**: a preset is lit while the switched-on rows ARE its
exercises, in order. Toggling or dragging a row edits the matched preset in place. Shuffle, time fit
or another split change the rows without touching the preset, so it simply stops matching - which is
exactly "clicking outside takes you out of it, and does not change it". Nothing to keep in step.

**They are `SavedPlan`s**, ids `push-a` / `push-b` / ..., in the document: they sync, back up, and the
MCP's `save_plan(split, "A", ...)` writes the same record. A plan PUSHED from a chat still wins the idle
screen over the default.

**Generated ONCE, for a first timer only**, then never written by the app again (his rule): from the
last six full sessions of the split (four exercises or more - his squat-only and three-exercise days
are real but are not what a day is), the exercises in at least half of them in their usual order, A
and B told apart by LEAD (push incline then dips; pull wide then row; legs squat then RDL both days),
and pairs he alternates rather than pairs - stand-ins seen together under half the time, like seated
and lying leg curl - split one to each. A removed preset is never regenerated. Generated defaults are
stamped at the EPOCH, so anything he or a chat wrote always wins the merge over a fresh phone's guess.

**His were written by hand**, 2026-10-06, on the server: Push A incline-led, Push B dips-led with flat barbell
as the press and incline dumbbell; Pull A wide-led, Pull B row-led so the row gets a turn ahead of the
pull ups; Legs A seated curl and hip abduction, Legs B lying curl and the bent-knee seated calf.

**The default is "the other one"**: the preset LESS like the last full day of the split, a tie going
to the one more like the day before that, so the two alternate.

**A third pill, `custom`.** Added 2026-10-07, his ask: "add a new button beside a/b split, the custom
button, if its not a or b then we edit custom". This REVERSES "shuffle or time fit change the rows
without touching the preset" for the case where nothing is lit: a day that matches neither A nor B
used to be nobody's, so a hand-built day was lost the moment he tapped A to look at it. Now:

- `custom` is a third `SavedPlan` per split, id `push-custom`, never generated. Tapping it when none
  exists makes the list on screen custom (his follow-up the same day: "i should be able to hit custom
  at the start when its unset, should be set to current selected list"), and edits go to it from
  there, not to A.
- Matching still decides what is lit, with ONE tie breaker: the pill he last tapped, held in memory.
  Custom copied from A holds A's exercises, and without it A would light instead of the pill he
  chose.
- It is lit whenever the list is neither A nor B, and that is when an edit goes to it: a toggle, a
  drag, a shuffle or a time fit off A leaves A as it was and writes the result to custom. An edit
  while A is lit still edits A in place.
- **A chat pushes a day into it**: `tally_push_day(split, exercises)` writes the split's custom slot
  and pushes it, so the next idle screen for that split opens on it with `custom` lit. A and B are
  never touched by a push: a one-off day from a chat is not a new preset.
- **A chat edits any of the three** with `tally_save_plan(split, "A" | "B" | "Custom", order)`, and
  ONLY those names: any other name used to save a plan no pill ever shows, which reads as success and
  changes nothing on the phone.

## Skips and taken machines are recorded

Added 2026-10-07, GitHub #20. A session carries `skips`, bare rows of what the day planned and did
not do: the exercise, when, and its slot in the plan; a TAKEN machine adds what replaced it. No
reason field, by his rule of Oct 6 (only data, no reasons). Written by `next exercise` on an
exercise with no sets, by taking one out of the day in the plan editor, by `taken`, and at `end
session` for anything planned and never started. A skip that undo walks back into a set is dropped
at the end; a taken row stays, because the machine really was taken. The MCP shows them as
`skipped` on each day, and each set now carries its `id` for `tally_amend` and `tally_tag`.

## Polish pass, 2026-10-06 evening

His list after using it, each one now the rule:

- **The ramp offer sits beside `more`** on the clock row; the step chips stay under the stepper, and
  they are ONE joined control - no gaps, one rounded shape - because they are one ramp. The `show
  ramp` line in `more` exists only where a ramp can: pounds, 40lb and up.
- **The `more` mark moves with the button.** Two marks cross-fading in a fixed slot, not a symbol
  `.replace`, which draws its swap where the old glyph was and so stayed behind as the button slid.
- **`more` closes first, then acts.** Its lines are computed from the state, so acting while it was
  still fading rewrote them under his finger (`next exercise` changed the `taken` line).
- **The preset row has the screen's own gap above it**, not the list's 4pt.
- **The exercise panel**: taps on the card stay on the card, only outside closes it; the drawing is
  large and faint in its top-right corner; more air between blocks; every number says its unit (`145
  lb x 8 reps`); `alternates` replaces `instead`, and he can EDIT them - chips of every exercise on
  the same split, tap to add or remove, order is the order added - stored on the phone (a preference,
  and the sync merge would drop a new document key) and used by `taken`.
- **The weekly bars say what they are** - pounds moved per week, weight times reps over every set,
  Monday to Sunday; reps for bodyweight - and holding or dragging a finger across them names the bar
  under it, the touch version of a hover.
- **`ramp` sits right beside `more`**, one cluster on the right, and says just `ramp` - the weight
  is the stepper's. The clock is fixed-size with layout priority so the cluster can never squeeze it;
  `more` lost a private spacer that had been claiming the free width and pushing `ramp` away.
- **The `more` / `close` words cross-fade like the marks**, both present, one faded; a text content
  transition drew `close` in its final place before the sliding button got there.
- **Captions say only what they are**: `pounds moved per week`, `reps x weight`.
- **The `more` label moves as one piece** (`.geometryGroup()`): its words had been animating as views
  of their own and arrived before the pill.
- **Hiding the ramp restores the stepper to the top set.** Left on the first warm-up, the offer could
  not come back - a 95 top set has no warm-ups.
- **The grid reads exactly like the bars**: on TOUCH, no hold first (a hold was tried and felt like a
  different control). The readout follows the finger across tiles, STAYS on the last tile with sets
  over an empty one or off the card, and clears on release; the tile being read goes solid white. The
  panel will not scroll while it is read, and scrolls itself to the readout AFTER layout - scrolling in
  the same pass aimed at a box of zero height and stopped short of a long history.
- **No shrink-to-fit text in the panel.** Labels with a minimum scale factor resized themselves during
  the readout's animated layout passes, which read as fonts changing at random. Columns are wide
  enough for full-size text instead.
- **Pull the panel past either end and it dismisses**, bouncing always so a short card can be dragged.
- **Alternates are small pills**, and the panel's sections are divided by faint rules - the first one
  always below the corner drawing, because the header is at least as tall as it.
- **Holding a grid tile reads it**: every set at that weight and rep count, newest first, with the
  date, how long ago (`1m 3d ago`) and its feel - listed UNDER the grid so nothing above moves out
  from under the finger. `edit` sits right beside `alternates`.
- **The rep grid is a heatmap**: the app's green, stronger with more sets. Only LAST SESSION'S TOP
  SET is outlined; lighting every set of the last session lit the back offs, and the top set is the
  cell to beat.

## The weight stepper

**5lb at 20 and above, 2.5lb below it**, which is how the dumbbells are actually
made. It was a flat 10, on the reasoning that the rack by the platform has no 5s
- true of the barbell plates, and wrong for everything else in the gym. A flat 10
made every light lift a fight: the 12.5lb laterals could not be reached from 10
at all. Plates per side still move by one.

**The step depends on the DIRECTION.** Going down from 20 uses 2.5 because the
number being moved to is below 20; going up from 20 uses 5. Deciding from the
current value alone would make 20 a one-way door.

    up from 10     10  12.5  15  17.5  20  25  30  35  40
    down from 45   45  40  35  30  25  20  17.5  15  12.5  10

**Hold to keep going, and it accelerates.** A ramp is 95 to 155, twelve presses
at 5lb, and tapping twelve times between sets is how an app stops getting used.
Held, that ramp takes about a second and a half; there is a floor on the speed so
it stays aimable, and a pause before repeating starts so an ordinary tap is one
press rather than two.

`HoldCell` is not a `Button`, and it cannot be: a Button consumes the press and
reports only the release, so there is no "still held" to repeat on. It is a plain
surface with a zero-distance drag, which reports press and lift separately.

## Editing the plan mid session

`edit plan` sits behind `...`. His framing was the moment rather than the
feature: halfway through, swap something in, out or around. The idle screen
decides the day, but a day only survives a busy gym if it can be RE-decided - a
taken machine should cost a reorder, not a session.

**Same gestures as the idle screen**, deliberately: tap to include or exclude,
drag to reorder, first included row is what comes next. There is nothing new to
learn because it is the same list, scoped to what has not happened yet.

**What is already done is not in the list.** It is shown above it and cannot be
moved or removed. Those exercises are a record of the day rather than a plan for
it, and editing them from a screen about the future would be editing history.

### The done section was invisible, and it is the past now

His report, 2026-09-23, was exactly literal: it does not show done. It was
rendering the whole time, in `S.rule` - `white: 0.22`, which is correct for a one
pixel hairline on black and is not a text colour at `S.small`. It reads in
`S.dim` now, the grey the app already uses for context lines, which is a grey
rather than an opacity on `fg` precisely so a stack of quiet things cannot
compound into nothing.

**And it carries the sets.** A list of names he had just lifted told him nothing
he did not already know; what makes the past worth a third of this screen is what
the sets came to, so each exercise reads the way a day reads on the recent
screen. The format is `LiftSet.label` and nothing else - that comment says it is
the one place the format is decided, and a fourth spelling invented here is the
drift it exists to stop. Still not touchable: this screen edits the future, and a
set is corrected where it is shown.

### The exercise in progress can be swapped out now

It used to be refused outright. The reason was real - `Plan.next` finds the next
exercise by locating the current one, so dropping it stranded `skip to next` -
but the rule was aimed at the symptom, and it made the screen useless for half
the moments it exists for. **An exercise with no sets on it has not happened**,
and walking up to a machine that is taken is precisely the case this screen was
built for.

So the plan is taken as given and **the machine is moved** to whatever now leads
it.

**The first row IS what comes next, and that is the whole rule.** It first moved
only when the current exercise was taken OUT of the plan, which missed the
commoner half of what the screen is for: his words, "if editing and swapped
current with another ex, going back it should promp to start the new ex with
previes next". Dragging something above the current row is exactly that swap -
both exercises are still in the day, so nothing was removed, so nothing moved,
and the session screen came back pointed at the old exercise while the list said
otherwise. The idle screen has always worked this way, where the lead is not
picked but is whatever sits at the top; this makes the editor say the same thing
instead of something subtly different.

**The exercise he swapped away from is next**, and that needs no code. The order
written is the order he arranged, so `Plan.next` after the new lead is the row
below it, which is the one he moved down.

**There is no prompt to write.** READY's primary move is `start set` on the one
big button, so a screen that comes back pointed at the new exercise IS the offer
to start it. A dialog asking the same question would be the chrome this app
spent the session removing.

Three more things fall out of it:

- **Only from READY.** A running set, or one waiting on its reps or its feel,
  belongs to the exercise it started on; repointing the machine underneath it
  would file the answer against the wrong name. The editor refuses the swap
  there, and only there.
- **Only when nothing has been lifted on it**, and this guard is load bearing.
  An exercise he is part way through is in `doneExercises`, so it is not in the
  remaining plan at all - which means the lead is some LATER exercise, and a bare
  "is the current one still the lead?" test would walk him off a machine he is
  standing at mid-exercise. Sets on it mean he is there; only an untouched
  exercise is a plan rather than a place.
- **Rest keeps running.** He is still resting from the set he actually did, and
  changing which machine he walks to next does not give him that time back.
  Restarting the clock would claim it did.
- **The weight comes from the same place the idle screen gets it**, so a swapped
  in exercise arrives loaded to what he lifted last rather than to zero.

**The other half needs no rule at all.** Once a set is recorded the exercise is
in `doneExercises`, which puts it in the section above and out of the editable
list entirely. "If current already has something we count it in past" was already
how the data worked; nothing had to be added for it.

The one rule left is that the remaining plan can never be emptied, because
`Plan.next`, `skip to next` and the lead the session screen shows all read from
it. The editor refuses to switch the last one off and `editPlan` refuses to write
an empty tail - the same rule at both ends, because the editor is not the only
caller it will ever have.

### It is the same list now, not a list that resembles it

His question, 2026-09-23: "why not make the edit plan work like the idle plan?
seems like uncessary duplication". It was, and it was worse than duplication.

The idle screen's reorder is hand-rolled over a plain `ScrollView` because
`List` + `.onMove` + `editMode` lost about a quarter of its drags to the scroll
view, and three attempts to fix that from the outside failed. **The plan editor
was still on `List` + `.onMove` + `editMode`.** So the screen reached
mid-session, in a gym, one-handed, had the worse of the two drags - and every
lesson the idle screen paid two sessions and seven fixes for stopped at its own
file.

`PlanList` is that list, once. The lane, the named coordinate space, the target
measured from where the drag started, the carried row drawn as a copy over the
list, the crossing rule, `highPriorityGesture`, the one-line row - all of it in
one place. **The caller owns only where the rows live and what a change means**:
the idle screen's rows are machine state and its callbacks are transitions, the
editor's are local `@State` it throws away on cancel, and neither difference
reaches the gesture.

`Store.settle` is shared the same way. The editor had its own copy, identical
line for line, and the partition is a RULE about what the list means rather than
a helper.

### Done exercises are IN the list

His words: "i want done exercises to show in the same list". They were a block
above it, which said they were a different kind of thing - and they are not.
They are the same day, earlier. One list reads top to bottom as one sequence of
what happened and what is left, which is how he is reading it when he stops
halfway through to re-plan.

A done row is the same row minus everything that implies it can change: no
handle in the lane, no tap, and a check where the position number goes - the
number answers "what is next", and nothing about a finished exercise is next.
What it gains is the sets, in `LiftSet.label` like everywhere else.

**The lane still covers them, so they have to report where they are.** The lane
is drawn over the whole list and finds the row under the finger by nearest
middle. With the done rows silent, a finger landing on one would find the first
draggable row instead and pick it up from nowhere near it. So they report their
middles under NEGATIVE keys, and a negative answer is refused - a real answer
rather than a near miss. The same filter keeps them out of the pitch: a pitch
averaged across two blocks of different heights describes neither.

### The footer is the button every other screen ends with

`cancel` and `save` were a hand built pair of square cells with a hairline around
them, which made the one screen reached from the menu the one screen whose footer
was a different object: square where `back` and `start` are rounded, hairlined
where nothing else is. They are `BigButton`s now, which already carries the
shape, the weight and the press behaviour.

**And the names are one line each.** A name long enough to wrap made its row
twice the height of the others, so the list jumped as rows were toggled and the
hand-rolled drag arithmetic - which assumes one row height - had nothing to be
right about. It truncates: the icon and the position number already identify the
row, so losing the tail of a long name costs nothing.

## The spotlight: one day, the whole screen

Added 2026-09-11. **Hold a day and it takes the screen**, with everything behind
it under a heavy blur.

His reason was specific and it is the whole design: a long day does not fit a
card, and a screenshot of half a day is not a record of anything. So the
spotlight is a full height viewport for one day and nothing else.

**NO CHROME, SO A TAP ANYWHERE PUTS IT DOWN.** No title bar, no close button, no
page furniture, because anything added here ends up in the photograph - and with
nothing in it to press, every tap can mean the one thing. Dragging still scrolls
a long day, because a tap recogniser gives up the moment the finger travels.

**AS MUCH ROOM AS IT NEEDS, NOT ALL OF IT.** The card CAN reach the edges and
should not when the day does not go that far: a two exercise day pinned to full
height is a mostly empty rectangle. It sizes to the day, centres while it fits,
and scrolls once it does not.

**IT IS THE SAME CARD, PICKED UP** - same header, same bands, same tint, same
corner as the one in the list. Holding a day should feel like the card was
lifted, not like a different screen was opened about it, so the only things that
change are how much room it has and what is behind it. Black is painted under
the card's translucent tint, because otherwise the blurred list comes through the
day itself, which is the one thing the blur exists to prevent.

**The blur is the third exception to the bare rules**, after the rest pill's
radius and the day cards'. SPEC bans materials and blurs, and this earns its way
out the same way the others did: the blur is not decoration, it is what makes the
screenshot clean. Without it the list shows through at the edges of the frame and
the picture is of an app rather than of a day. A scrim goes over it too, because
blur alone leaves bright shapes that still read as content.

**The state lives in the Store, not in `RecentScreen`.** The overlay has to be
drawn above `ContentView`'s padding to reach the edges of the screen, and only
`ContentView` is outside that padding. It is deliberately NOT in `Place`:
everything else about where he was looking survives a kill because returning to
it is useful, and returning into a full screen takeover opened by accident
yesterday is not.

**Three gestures now share one card** - tap to expand, swipe to remove, hold to
spotlight - and they have broken each other twice. The rules that keep them
apart: the swipe waits 18 points so the scroll view gets vertical drags first;
the tap is a tap recogniser, which fails the moment the finger travels; and the
hold sets a flag the tap checks, because SwiftUI's tap has no maximum duration
and a long press that ends is still a tap as far as it knows.

`ExerciseTitle`, `ExercisePills` and `ExerciseRow` are shared by the card and the
spotlight so a day cannot look like two different days depending on how it was
opened - the exact drift that put the lead's name on screen twice.

## Discarding a session

`discard session` sits behind `...` next to `end session`, and it is **the only
red thing in the app.**

**It is not `end session`.** End keeps the day, freezes its summary and shows it.
Discard throws the whole thing away as though it never happened, which is what a
session started by mistake or abandoned before it was really a session needs.

**It asks twice**, arming to `discard, for real` on the first tap. "Nothing is
one mistap from disappearing" applies hardest to the control that can bin an
hour of work, and a second tap costs nothing on something pressed a handful of
times a year. Closing the menu disarms it, so it can never sit waiting for an
unrelated tap.

It marks rather than erases, using the same tombstone as REMOVE: a session
started before the last sync is already on the server, and deleting only the
local copy would let the next merge hand it straight back.

### Red is the second colour, and the last one

`S.danger` marks controls that THROW WORK AWAY and nothing else. A destructive
control that looks like every other button is the one place this app's flatness
would genuinely cost him something - every surface is the same rectangle, so
there is otherwise nothing to make the hand hesitate. The colour is doing a job
rather than decorating, which is the same test `S.live` had to pass.


## Deleting a day

**Removing a day is FINAL on the phone** (owner, 2026-09-08). There is no bring
back, no REMOVED list, and the app does not carry removed days around.

The mechanism is still a soft delete, because the deletion has to travel:
`deleteDay` sets `deletedAt` and `updatedAt`, and the day vanishes from history,
from the next-day proposal and from the timeline - filtered by session in ONE
place (`liveSessions`) rather than five.

**The tombstone is dropped only after a sync succeeds**, and that ordering is the
whole design. The delete goes up in the same request that brings the merged
document back, so the server has been told before the phone forgets. Forget first
and the server would hand the day straight back as live on the next sync.
`Store.forgetDeleted` is what drops it, and it is called on the merged reply and
nowhere else.

**The SERVER still keeps everything.** This is the phone declining to fetch its
own deletions back, not a purge - the server holds the durable record, and that is where
a day would have to be recovered from if one ever mattered again. Recovering one
is a deliberate act on the server, which is the right home for an operation that
should never be one tap away.

**Removing is a SIDE SWIPE, and then a question.** There is no remove button any
more: a destructive control living inside the contents meant the one thing that
cannot be undone sat directly under the sets, in the flow of reading a day back.

`.swipeActions` was not available - that needs a `List`, and this screen is a
plain `ScrollView` on purpose - so the gesture is hand rolled. Three things it
has to get right:

- **Left removes, RIGHT COPIES** the day to the clipboard as plain text. The
  same shape the screen draws - header, then an exercise at a time with its rests
  between its sets - because a day is copied in order to paste it somewhere that
  is not this app, usually `~/health`, and a format he has to re-read is one he
  will rewrite by hand instead. A screenshot carries the same day as a picture;
  this is the version that can be searched, diffed and edited.
- **Only remove is coloured.** Red here means "throws work away", and copying
  throws nothing away - giving it a colour of its own would make the red mean
  less. Copy gets the plain surface every other control has, and the set count is
  briefly replaced by `copied`, because a copy that says nothing leaves him
  wondering whether it took.
- **Horizontal intent only**, or the card creeps sideways every time the list is
  scrolled.
- **Simultaneous with everything else.** The header still has to take taps and
  the scroll view still has to take vertical drags; an exclusive gesture eats one
  or the other, and both matter more than the swipe does.

A SOLID RED SLAB is revealed, the width of the swipe, with the word in it once
there is room for the whole word. It was a label floating at the trailing edge,
which read as text sliding out from under the card rather than the card being
pulled off something. The system's is a filled region for a reason: the colour is
the warning, and a warning should not be something you have to read.

**It resists past the threshold**, moving 0.35 of a point per point beyond the
distance that will fire. That is the feel of a system swipe - it tells the hand
it has gone far enough without stopping dead, which reads as broken - and it
springs back rather than easing, because the card is being LET GO of.

**The header is not a Button any more.** A Button claims the tap for itself, so a
swipe that ended over the header opened the day on the way past: swiping to
remove something and having it unfold instead. One drag recogniser now decides
which happened, because only it knows how far the finger actually went - under
ten points of travel is a tap, past the threshold is a swipe, and anything
between is neither.

**The card always springs back and the question is asked separately.** Holding it
open behind a delete button would leave a day in a half-deleted state, which is a
state the app would then need opinions about.

### A forgotten id came back, and took the sets with it

Found 2026-09-09, on the first real session after removal became final.

`mintSessionId` counts the sessions the phone is holding for that date. The phone
FORGETS a removed day completely, so after ten test days on 2026-09-08 were
removed and forgotten, the count came back zero and the next session was minted
`20260908` - an id already spent. The server still held 23 sets under it, sets
union by id, and the real leg day silently adopted all of them.

**Forgetting the contents of a day is fine. Forgetting that the id was spent is
not.** `Document.retired` is the list of ids that have been used and thrown away;
`forgetDeleted` adds to it as it drops a day, and `mintSessionId` counts it.

The merge unions it and **never subtracts** - if one side could shrink it, an id
would come back around exactly as before. That is tested.

This is the cost of the phone not carrying removed days, and it is a fair one: a
list of dead ids is a few bytes, where the days themselves were the thing worth
dropping.

### Cleaning the server was not enough, and could not be

The 23 strays were deleted server-side and came straight back. **Sets are a pure
union with no tombstone**, so a set the phone holds is re-uploaded on the next
sync and re-created. Deleting a set on the server is not a delete, it is a pause.

So the phone has to be the one to let go. `pruneStraySets` drops sets that cannot
belong to the session they claim: **a set happened DURING its session**, which is
not a preference but what a session IS, so a set stamped outside its own day's
start and end is wreckage. Only FINISHED days are judged - one still open has no
end to be outside of.

It runs at load AND on every merged reply. At load so nothing wrong is ever
pushed up; on the reply because a stray the server still holds would otherwise be
handed back every single sync.

Checked against the real document before it shipped: it drops exactly the 23 and
touches none of the 138 backfilled sets.

**This is the second fix, not the first.** `retired` stops the id being reused,
which is the cause; this clears what the bug already wrote and catches anything
else that ever lands in the same state.

### Soft delete forced a change in the sync merge

The obvious rule - "the copy with a `deletedAt` wins" - is ONE WAY by
construction. Delete would propagate and restore never could: bring a day back on
the phone, sync, and it returns deleted.

So sessions carry `updatedAt` and the merge prefers the later edit. Both
directions are tested.

Note the asymmetry this creates, and it is deliberate: SESSIONS are
last-writer-wins, SETS are a pure union. That is correct while sets are
append-only. If sets ever become editable they need the same stamp.

## Choosing the gym

Added 2026-10-07, his ask: "add simple way to add and select gyms". Before this the gym was whatever
the last session said, and `Main Gym` - his gym, hardcoded in five places - when there was none.

- **A menu at the top right of IDLE**: the gym, with a pin. It lists every gym a live session
  happened at, most recent first, and `Add gym`, which asks for a name. Picking one rebuilds the
  proposal for that gym.
- **The list is the log.** Nothing new in the document, because the sync merge returns only the lists
  it knows. A gym just added has no session yet, so the phone keeps it until he trains there.
- **The choice is sticky and local**: it stays until he picks another.
- **Weights come from the same gym first.** Exercise identity is `(machine, gym)`; at a gym where he
  has never done an exercise, any gym's last number beats the constant.
- **A day is labelled with its gym only when it is not the USUAL one**, which is now the gym with the
  most days rather than a name in the code. The default before any gym exists is `Gym`, so the release
  build no longer says Main Gym to anyone.

## Kilograms, half steps, bodyweight, the info sheet

Added 2026-10-07, his fast answers to the release blockers.

**Pounds are stored; kilos are shown.** Tap the weight number - in the session stepper or a set
editor - and that EXERCISE shows in kg from then on, everywhere it is drawn: stepper, set lines, ramp
chips, the exercise panel, PR flashes. Per exercise, on the phone. Nothing about a record changes, so
no merge rule, no MCP read and no CSV changes. In kg the stepper climbs a kg ladder (2.5, 1.25 under
9kg) and computes the stored pounds from the ROUNDED kilo value, so one kilo weight is always the same
stored number and the reps x weight grid never splits it into two cells. `Shown` in TallyKit.

**Going back halves the step, for the current set.** 135, plus, 140, minus, 137.5. Each reversal halves
again, down to a quarter; a new set or exercise starts at the full step. His words: "if user hits plus
then minus then decrease increments by half for current set, i think thats simplist and covers
everything weight related". Live stepper only; the editors keep the plain ladder.

**Bodyweight is on the session, like the gym.** Typed on the idle screen (`174`, `79 kg`; anything
outside 60-700lb is refused as a typo), remembered on the phone, stamped on each session as it starts,
and onto the open one if he weighs in late. Pounds stored. The MCP shows it as `bodyweight_lb`.

**The default program stays his.** His call: "PPL is as generic as it gets, im not optimizing for
anyone else just me and common sense". A beginner needs consistency and tracking, not a program.

**An info sheet** from the `i` on the idle screen: how the app works, who made it, the art credits the
release needs somewhere in the app, and a debug block (version and build, app id, flavor, iOS, counts,
sync state).

**The debug block is also where the everything-ever numbers live** (`Totals`): first day, days
trained, sessions per split, per week, average days between, sets, reps, TONNAGE, time in the gym and
under load, the last seven days, most-done exercise, heaviest set. Above it, a CARDS block: a day card for each split
(the same `Totals`, filtered to that split, plus its exercises) and every exercise he has done, most
sets first, each opening the exercise panel the session screen uses - through `store.panel`, so it is
drawn at ContentView's top level like the spotlight. Below the debug rows, MORE STATS (`MoreStats`): about 118 numbered
rows in eight groups (calendar, sessions, sets and reps, feel, rest and tempo, load, gyms and body,
for fun), a tasting menu he asked for - "do like +100 new stats we'll pick the ones to stay later".
Numbered straight through so he can name the keepers; the rest get deleted. His framing: "make it like stats
screen, but we dont want stats commitment so we keep it in debug". Tonnage stays an anti-feature as
something to chase; a line at the bottom of a debug list is the one place it is allowed. No chart, no
screen of its own.

## The e1RM line, and the model behind it

Added 2026-10-07, his ask: "after each lift while waiting the app should display e1rm along with
percentage change over avg of last 5 sessions". This REVERSES "no 1RM" for ONE line and nowhere
else: while resting after a set, under the exercise card, dim and small, `e1rm 257  +10.7% vs last
5`. An estimate, not an attempt - he does not do maxes - and a reading, not a suggestion.

- **The model** is `server/estimate.py` (the source, with the backtest) and `Estimate.swift` (a port,
  because the gym has no network). Fitbod's rep formula; the feel read as reps in reserve (easy 3,
  medium 1, heavy and failure 0); per-muscle fatigue with a fast tank that refills with rest and a
  slow one that does not; helper muscles so one lift tires the next. Carry from earlier days is in
  the model and off. Held-out miss 2.08 reps against 2.55 with no fatigue model. A free fit
  overfit at 16 sessions, so the numbers are his Oct 6 guesses with medium at one rep, chosen by
  held-out error. CHANGE ONE, CHANGE BOTH.
- **Today's number is the best so far today**, against the mean of the last five sessions of the
  exercise. The percentage needs three earlier sessions; "+27.9% vs last 1" is noise.
- **Bodyweight lifts show only the percentage**: a dip "e1rm" of 291 includes him.
- **Ghost sets are dropped** (a single rep marked too easy, or unmarked). Unusual but possible sets
  are kept: a robust median instead of the mean was tried and was no better.
- The MCP reports the same model as `e1rm` everywhere, with `e1rm_epley` beside it.

## The redesign, first pass: one accent, Archivo, the weight is the giant

Decided 2026-10-11, from his canvas "PPL Tally redesign": four screens, black, ONE
accent `#5fd97a`, the font Archivo. This first pass is the visual language and
the layouts that need no new model. The battery, `at least N reps` and plates
per side are the second pass.

**Three rules above are overturned by it, on purpose:**

- **"One font, the system font."** Now Archivo, bundled as six static weights cut
  from the variable font (a SwiftPM resource registered with CoreText at launch;
  no asset catalog, so no `actool`). SIL OFL, in `Sources/TallyKit/Fonts/`. The
  family is a token, so `system` brings the old face back for comparison. The
  Live Activity keeps the system font: it is another process and registers
  nothing.
- **"No weights on this screen"** (the idle screen). The rows now end in the
  LAST TOP SET of each exercise, dim. What was taken off was the weight the row
  PROPOSED, which is right only by coincidence; what is put back is what he
  actually lifted last time, which is a fact. Same rule as the summary: heaviest,
  ties broken by reps.
- **"No rounded corners"** had already gone a corner at a time. The radii are
  tokens now and larger (12 for a block or button, 9 for a cell inside one).

**Green means go, once per screen.** `start` on idle and `start set` at READY are
filled with the live colour, with dark text; every other big button is the grey
surface it was. The live colour still marks the running clock and the lead's
number, so green is still state and not decoration.

**The state name is the largest word, and the weight at READY is larger.**
`title` (56) for IDLE, READY and the rest; `hero` (112) for the weight he is
about to lift, centred over the stepper. The stepper's middle cell says only the
unit, `lb` or `kg`, and tapping it still flips the exercise between them - a
third copy of the number would have been one too many.

### The design loop, without Xcode

There are no SwiftUI previews on Linux and no hot reload; both need Xcode. What
CAN change without a build is a value read at draw time, so every value `S` hands
out - colours, type sizes, the font, radii, the gap, the big button's size - is
read through `Tokens`. A DEBUG build polls `design/tokens.json` on the laptop
(`tools/tokens.sh`) twice a second and redraws when it changes; the phone is
mirrored onto the laptop with UxPlay (`uxplay -n desk -nh`), so an edit and its
result sit side by side within a second. Layout changes still need a build.

The compiled defaults are what every build ships. When a value settles in
`tokens.json`, it is moved into its default in `Style.swift` or `Tokens.swift`;
the file is a scratchpad for the design, not a second source of truth. The
release flavor and every non-DEBUG build never poll.

## At least N reps, and the battery

Added 2026-10-11, the second pass of the redesign, from his notes of 10 and 11
October. Both are the e1RM model run backwards: `Estimate` reads a set and says
what max it implies; `Reach` takes the max and today's fatigue and says what a
set at this weight has in it, and how full the tank is while he rests.

**`at least N reps`, under the weight at READY**, in the live colour. Recomputed
every second, so it climbs while he rests, and the moment the stepper moves.
`N = floor(fresh * (1 - fatigue) * (1 - cold))`, where `fresh` is Fitbod's
formula solved for reps at this weight, `fatigue` is the fast and slow tanks on
this lift's muscles right now, and `cold` is his own sketch from 10 October: up
to a quarter off a lift's first work, eased by its own ramp (`1 - exp(-ramp/10)`,
the ramp counting today's reps at each set's share of the heaviest so far).

**The max is the MCP's estimate, not the best ever, and the log decided it.** His
note said "E = the lift's max". Checked before it was built, on every medium,
heavy and failure set in the log (198), each predicted only from the sessions
before it:

| max used                           | "at least" true | slack   |
|------------------------------------|-----------------|---------|
| best ever                          | 49%             | -       |
| the estimate (recency, trust)      | 76%             | +0.8    |
| the estimate, with the cold term   | **87%**         | +2.0    |

The best ever is one lucky day, so it calls too many reps on half his working
sets - the word "at least" would have been false as often as true. Warm-ups
cannot test any of it: an easy 95x10 squat had far more than three reps left, so
they were left out of the check rather than counted as misses.

**The battery replaces the big rest clock.** It fills as the fast tank refills,
its ceiling drops by what the slow tank has taken, and its notch is READY at 80
percent of what is reachable; past the notch it is the live colour. Also checked
first: across 277 logged rests he started the next set at a median charge of 86
percent, at or above the notch on 82 percent of them, and the big lifts rest a
median 180s, which is what the model gives for the notch after two sets. The
notch is where he already stops resting, drawn - not a rule. The rest clock
stays, small, inside it, because `rest_s` is still what gets logged; before the
day's first set the tank is full and the clock is shown alone.

**Only data.** The number is a floor and is labelled one; nothing tells him to go
up, rest longer or stop.

**Where the phone and the server now differ, on purpose, and what to port:**
the phone filters the estimate to THIS gym (INVARIANTS 9) and `estimate.py` does
not yet; and the phone says nothing at or past the max where `reps_at` returns 1.
`Estimate.walk` is `annotate` line for line, and `Estimate.estimate` is
`estimates()`, so the e1RM line, the MCP and `at least` read one model.

`Reach` is plain Foundation and tested on Linux: `swift test --package-path
Tests/reach`, including his hand checks (RDL at 280: 10 at 205, 6 at 225) and his
notch times (1:55 after one hard set, 3:00 after two, 3:21 after three).

## The calendar, and two rules it bends

Added 2026-10-11, his ask: "recents make it show calendar, good days are green
dots, those with a session, 1 day without a session is good too, 2 days the
second day is grey, 3rd day is red, 4th day is extra red."

Recents IS the calendar, nothing else on it but the `back` button: months
scrolling vertically, oldest on top and THIS month at the bottom, where it opens
(`defaultScrollAnchor(.bottom)`), with no `<` `>` buttons (his asks, same day). Each day's whole cell is its colour, the number large
on it and the split (`push`, `pull`, `legs`) under the number on a trained day.
A day with a session is full green; a gap is read as a run, so the first day off
is LIGHT green (a rest day is training, but not a session), the second grey, the
third red and the fourth and every one after it extra red. Before the first
session and after today there is no fill, and today is outlined - dim while it
has no session yet, because the day is not over. Tapping a day with a session
opens its session screen.

The first version (same morning) was a small card of dots above the old list of
day cards, with rest days the same green as trained ones. His correction: "calendar
should be only view, month shown big, green on whole day number and also
contains day push/pull/leg. a rest day should be light green". The list went;
a day is read in full on the session screen anyway.

**It bends two rules, on purpose, and says so here:**

- **"No streaks or badges - they punish a deliberate rest week"** (Anti-features).
  A run of days without a session now turns red. The one day off that a rest day
  is stays (light) green, which is the part of that rule it keeps, and a planned rest
  week will read red - his call, made knowing it.
- **"Red is the second colour, and the last one"** (Discarding a session): red
  marked controls that throw work away and nothing else. The third and fourth
  empty day are red here, and `S.scale[3]` is the dull red the feel scale
  already uses; the loud `S.danger` is only the fourth day on. Everywhere else
  it still means what it meant.

## Buttons at the bottom

2026-10-11, his ask: "no back buttons up top, keep most buttons down below".
The reading screens (info, a split's card, a session opened from recents) had a
`back` / `done` pill beside the title. `ReadingHeader` is now the title alone and
each of those screens ends in a `BigButton`, the same thumb target as recents'
`back` and the idle screen's `start`.

Info had a fourth button's worth of room down there and too much on one page
("the info screen has too much info"), so its bottom row is `back | stats |
guide | about`: one page each, the page on screen lit and the others dim (not
green; green is for the one button that starts something). It says `back`, not
`done`, like every other way out.

## One popover, and it is ours

The clock pill's budgets were a SwiftUI `.popover` with compact adaptation. On
the phone it took two presses to open and showed two popovers stacked: the pill
it was attached to re-renders when `budgeting` flips (it lights up), and the
popover was re-presented mid-presentation.

Every popover in the app is now `Floating` (`Sources/Tally/Floating.swift`).
His rule: "make sure all app's popovers use same component". Do not add a
`.popover` anywhere.

The second try was an `.overlay` on each control, lifted with an alignment
guide. It did not float above the clock pill, and the battery's panel, wider
than the battery and centred on it near the left edge, ran off the screen. A
panel drawn inside a control cannot know where the screen is. So now the
control only reports its frame in the root's coordinate space; ONE host at the
root (`.floatingHost()` on `ContentView`) measures the panel and places it
above the control, clamped 12pt inside the screen, below it only if there is no
room above. The host also lays a near-clear layer over the app while a panel is
up, so a tap anywhere outside closes it.

## The battery moves by the percent

His question: "why doesn't battery update on each percentage change?" Because
its level was the FLOORED "at least N" over the target, so with a target of 8 it
could only sit on 10 percent steps, and jumped one step per whole rep recovered.
The level now reads `Reach.repsLeft`, the same number before the floor, so it
creeps up through the rest. `ready` (the buzz, the green `start set`) still uses
the floored N, so it agrees with the "at least" on screen.

**It says reps, not percent** (his idea, 2026-10-11: "the text should be how
many reps, not arbitrary percentage"). Inside, in white over fill and track
alike: the unfloored reps to one decimal while it climbs, the whole "at least
N" once past the target. The target is still the 80 percent mark of the fill,
just not printed, and the "N reps" line that sat above the battery is gone. With
no max to read it falls back to percent.

**Colours are iOS's, with the threshold moved** (his ask, 2026-10-11): amber
while it charges, green once past the 80 percent notch, nothing else. It had
been white below the notch.

Info > about has "the maths": the model in words, with its constants. It
quotes `Estimate` and `Reach`; change the model, change that card.

**Bigger beside the weight** (his ask, 2026-10-11): the battery is 80x38 with
22pt reps, the rest clock 30pt, each in a 92pt slot either side of the weight
(they were 58x28, 16pt, 22pt, 70pt).

**The weight row is a fixed height** (his ask, 2026-10-11: no layout shift when
the weight changes width, the same distance above `lb` always, no extra space
under it). It had been an HStack sized by the hero line, whose descent showed as
a gap above the stepper and which shrank whenever a wide weight scaled down,
moving everything under it. Now the row is the digits' cap height (0.74 of
`hero`) and the weight, battery and clock are overlays on its bottom edge: the
weight by its baseline, the battery flush bottom-left, the clock flush
bottom-right by its baseline. Overlays cannot resize the row.

**One green** (2026-10-11): the feel/rest scale's second step was its own
bluer green and the Live Activity hard-coded a third. Both are `S.live` now, the
scale step at 60 percent opacity.

**No hole in the tile grids** (same day, from a screenshot): `close` is always
last; with an odd number of other tiles it fills the empty cell, with an even
number it is a full-width bar under them. Nothing else moves.

**The clock is the battery's twin** (same day): the same 80x38 box as the
battery's BODY (not its nub, his correction), the same track, corner and 22pt
white type, flush bottom-right as the battery is flush bottom-left. It had been
bare 30pt text on the baseline.

**Tap the clock for reps against rest** (same day: "it should show time vs reps
and a green line on where we reached"). A `Floating` panel draws `reach`'s
unfloored reps across the rest - five minutes, or a little past now if longer -
with the target dashed (amber) and now as a green line and dot, on plain axes:
whole-rep ticks up the left with faint grid lines, minutes along the bottom, a
key under it.

THE FLAT START IS THE MODEL, not the drawing: fatigue is capped at 60 percent
(`fatigueCap`, phone and server alike), so straight after a hard set the reps
sit at that floor until fatigue decays under the cap, then climb. It is the battery's own
number over time, so the two cannot disagree. Drawn with paths; the app uses no
chart framework.

**Quarters as one glyph in the giant weight** (same day): `102.5` became `102`
and a one-half sign, likewise a quarter and three quarters, so the hero takes
one character for the fraction instead of two. Only the hero
(`SetConfig.heroLabel`); logs, the CSV and everywhere else keep decimals.

**The target is a tap, not a long press**, and opens `Floating` above the
battery.

**The target is clamped to five minutes.** "If I select something wild like 15
reps at 135 lb bench I'm gonna wait forever." A target is offered only if this
weight will have that many reps in it after at most five more minutes of rest
(`reach` read at now + 300s); a saved target past that is used as the most it
will reach, and when even 5 is out of range the one reachable number is the only
choice. With no max to read, nothing is clamped.

## The session is a deck of exercise cards

2026-10-11, his ask: "the sets could be inside the exercise's bounds, and
previous / next exercises would look like current one's card". Under the state
title the day is now a horizontal deck: the current exercise is one card the
width of the screen holding its name, the reading line, the target and its sets
with the rests between them; the exercises either side are the
same card, off screen: the card is full width on the controls' margin and the
dots say there are more (his ask, same day; they had peeked in at the edges).
Swipe to go to one, only between sets (READY); mid-set and while answering the
deck is locked. Dots under it say where in the day he is.

**The strip is gone**, his call over keeping it as an index above the cards. Its
two other jobs, hold-to-reorder and tap-to-add a switched-off exercise, were
already in `edit plan`. The faint full-screen drawing moved into each card,
bottom right, so it belongs to the exercise it shows.

Same day, from screenshots: the green rest pill is gone at READY, COUNT and
FEEL alike (the big clock is the same rest), "at least N" drops out of the
reading line while the battery is up (the battery says N), and the battery
shows no bolt once it is ready.

## Added weight on bodyweight lifts

2026-10-11, his ask: "for bodyweight lets add the weights, so users can add
additional weights to bodyweight, make it simple". A bodyweight set's `weight`
was always 0 (all 107 on the server were), so it now carries the ADDED load - a belt, a
vest, a dumbbell between the feet - with 0 meaning none. No new field, no
migration. It reads `bw` at 0 and `bw+25` with weight on; the stepper, which
bodyweight never had, steps it from 0 with `+ lb` in the middle cell. The load
the models read is `bodyweight x share + added`, in `Estimate.walk`, `reach` and
`server/estimate.py` alike.

Every unit has the stepper now, which also means swiping from a weighted
exercise to a bodyweight one no longer pulls the stepper away; the pick is
animated and the giant weight rolls its digits to the next exercise's.

**Below zero is assisted** (same day: "allow - for that machine that helps").
The assisted pull-up / dip machine takes weight OFF, so it is negative added
weight: `bw-40`, load `bodyweight x share - 40`. Only bodyweight steps below
zero, and never past all of him (floor = minus the session's bodyweight). The
ladder mirrors there - -20 to -25 is a 5, -20 to -17.5 a 2.5 - tested in
`Tests/stepper`. The middle cell reads a plus-minus sign and the unit.

## The exercise card, cleaned up

2026-10-11, his ask, from a screenshot: everything looked clean except the card.
Next to the bottom half (a few large black things in boxes, one job each) the
card was small grey text crammed top-left, a stats sentence to be read word by
word, the sets as tiny tinted pills with `0s` noise, and the drawing cropped off
the card's edge. Now, in the bottom half's language:

- the NAME is large and black, and the info icon is gone: a TAP ANYWHERE ON THE
  CARD opens the exercise panel (the name alone was too hidden; his "where did
  exercise info go?"). A set pill's own tap still opens it for correction.
- the STATS are tiles, a large number over a small label (`205 / ef1rm`), the
  way the battery and the clock read
- the DRAWING is centred and fitted to the card, never cropped
- the SETS sit at the foot of the card, right above the weight, as compact
  pills in ONE LINE that scrolls sideways, anchored to the end so the newest is
  always in view (his ask, same day: "not stack"; it had wrapped). `SetStrip`.
  A swipe starting on that row scrolls the sets; elsewhere it changes exercise.
  The row's touch area reaches 32pt above and below the pills and out to the
  card's edges (padding taken back outside, so it looks the same), and above it
  is an 18pt DEAD ZONE where a drag scrolls nothing, so the sets and the cards
  never compete for one swipe. The dead zone is there ONLY while the deck can be
  swiped (between sets, more than one card); otherwise there is no second swipe
  to keep apart and it would only be a dead patch. And only when the row
actually SCROLLS: pills that fit the card leave the row unscrollable
(`scrollDisabled`), so a swipe across them goes to the deck, and no dead zone;
an empty row takes no touches at all. The tallies in a pill are as wide as their own marks
  (`FeelMark(tight:)`), not four fixed slots.
  Before that they were pills flowing left to right and wrapping: `135x8 ||| 2:10 140x8 |||`, the rest
  just a dim time between them (the chevron went, and the pills tightened) (his correction, same day: rows took
  the card's height for a short record). No time under load unless live; the
  set's panel has it. No "not started" on an untouched card. Both the current
  card and its neighbours are a spacer then the flow, with no scroll view, so
  the sets sit flush to the bottom at the same height wherever the card is
  (they had jumped about 20pt). `Flow` is the app's one flow layout; the alternates
  editor's private copy went.
- the card's STATS are the exercise's own numbers only - ef1rm, ec1rm, vs
  last 5 - never "at least" or vol, which hang on the weight on the bar and so
  read differently in the middle and at the edge (his ask, same day). The
  battery carries the reps.
- EVERY CARD draws the same things - stats and set flow - so a swipe only
  slides; nothing pops in as a card reaches the middle (same day).

**Same day, three more:** the sets are anchored to the card's bottom-right
corner, newest in the corner and growing leftward (a short row had sat at the
left); a dot goes GREEN once its exercise is done - has sets today and he has
moved off it, since there is no planned set count to measure against; and the
state title (RESTING, COUNT) is centred over the centred weight.

**The state title is gone** (same day: "its not needed, more space for
exercise"). RESTING, COUNT, FEEL were the largest type on the screen saying what
the controls under the card already say; the card takes the room.

**No weight in the card's corner** (same day): from `start set` on, the card's
top right repeated the weight (`135 lb`, `bw`) that the live pill at its foot
already shows. Gone.

**The set row follows the newest set** (same day): it scrolls to its end when a
set starts, gains its reps or feel, or lands - a beat after the change, and
again once the pill has eased to its width, because scrolling in the same
moment went to where the end used to be.

## Two sections, fixed

2026-10-11, his ask: the screen is two sections, the exercise card and the
controls, and when the controls change the two should keep their heights - the
heights they have at rest. The controls (clock row, what the state needs, the
big button and `more`) are one block whose height is measured at READY with the
menu shut, remembered across launches (`controlsHeight`), and held in every
state, laid out from the bottom up; the card takes the rest and never resizes.
The `more` tiles went from 84pt stacked (icon over word) to 52pt with the icon
beside the word, because five of the tall ones ran past that height.

**COUNT and FEEL fill the block instead of sizing it** (same day). The rep grid
ran about 10pt past the fixed height, so the card jumped at `end set`, and the
five full-width feel rows were twice the height. Now the rep grid's cells share
whatever height is left under the countdown, and FEEL is one row of five tiles -
the tally large over its word, easiest on the left - that does the same.

## The idle screen: every control at the bottom

2026-10-11, his ask: the session screen's rule brought to idle. No IDLE title
and no header row. The day's list is on top; under it the presets and time
row, the push / pull / legs picker, then `start` and `more`. Bodyweight, the
gym and the info sheet - small controls in the header - are tiles in `more`,
beside recents and export csv; their alerts hang on the screen, since `more`
closes as they open. While `more` is open the push / pull / legs picker and the presets and time row
hide: buttons he will not press there have no reason to show.

**`more` replaces the controls IN PLACE, it is not a new screen** (his reasoning,
2026-10-11): "users like to get anchored to as few screens as possible; the
problem with all other apps is there are a billion screens and it takes ages to
get used to all of them." A menu takes over the bottom of the screen it was
opened from, and everything else on that screen stays where it is.

## First run

2026-10-11, his ask: "ask them to set up their weight and gym, ask them what
their next session is, then ask them to select a preset or edit it, then ask
them to continue when they're ready at the gym; at the gym we show them how to
do it on the job."

`Onboarding`: six steps, one question each - welcome, bodyweight (lb or kg),
gym, next split (three big tiles with their muscles), the day (the idle list
itself, tap to switch off, drag to reorder), and "at the gym?". Large title, one
sentence, the answer, and the way forward a `BigButton` at the bottom with
`back` beside it. Every answer goes straight into the store, so the tour leaves
the app as if he had set it up on the idle screen. "I'm at the gym" starts the
session; "later" lands on idle.

The first session then coaches itself (`Coach`): one line over the card's foot
for the step on screen - set the weight and start, end set when racked, how many
reps, how hard, what the battery and clock are - tap to put it away. It turns
off when that session ends.

Shown only when the log has no session and the tour is not done; Info > guide has "replay the tour" (moved from about, his ask).

The weight step: the number centred at hero size with a green cursor, the lb /
kg switch centred under it; `back` and `next` are one height (they were a
compact and a full button side by side).

**The tour, second pass** (same day, his walk through it):

- THE FIRST DAY IS EASY: four exercises switched on, weighted ones first and
  bodyweight after (`Store.easeFirstDay`), the rest in the list switched off.
  The stepper and battery read plainest on a plate.
- BODYWEIGHT IS EXPLAINED when the first one comes up: you are the weight; the
  stepper adds on top, or below zero takes off for an assisted machine.
- THE REST IS TAUGHT IN ORDER: tap the battery; only once he has, tap the clock
  for the curve; only then, keep logging sets of this exercise and swipe the
  card when done. Each gate is a flag the battery, clock and deck set when used.
- FEEL IS SPELLED OUT: too easy is a warm-up; easy, about 3 clean reps left;
  medium, 1 more, barely; heavy, none left; failure, the last rep failed - the
  ones a spotter saves. In the model easy is 3 in reserve, medium 1, and heavy
  and failure both 0 at full cost, so failure counts in the numbers exactly as
  heavy does; its own mark is for knowing which sets really failed.
- The coach line sits ABOVE the card's set row, not over it; while a popover
  is up it moves to the card's top, under the stats, because the clock's curve
  opens upward over the card's lower half and hid the line explaining it.

**The day page** (same day): one page past the last exercise, the deck has
`today` - the session's minutes, sets and exercises as tiles, and every
exercise done with its set pills. Its dot is a flag. On it the big button is
`end session`, and the weight row and stepper step aside.

**Bodyweight reads every gym** (same day). The battery for dips showed the bare
tank, a percent, though the log had 18 sets of them: the tour's new gym had no
history, and the max reads this gym only (INVARIANTS 9). That rule is right for
machines, which differ between gyms; the load in a bodyweight lift is HIM, the
same everywhere, so `reach` now pools every gym for bodyweight lifts. A weighted
lift with no history at this gym still falls back to the tank's percent - there
is nothing to read reps from.

**Scrub the dots** (same day: "can I hold on the dots to move between exercises
quickly?"). Press and slide along the dots, like the iOS page dots: each dot is
a 20pt slot, the finger's position picks one, the deck follows with a selection
tick per step and the dot under the finger grows. A tap jumps to one dot. The
row's touch area is 30pt tall. Between sets only, like the swipe.

**`more` lost `next exercise`** (same day). The deck already goes to any
exercise in any order between sets - swipe the card, scrub the dots. The
MACHINE-TAKEN SWAP was removed with it and put back the same day, his call: it
is not navigation, it rewrites the plan by the day's rules and remembers the
machine was taken. It does not show on the day page, where there is no machine.
`more` in a session: the swap, `edit plan`, `end session`,
`discard session`, `close`.

**The plan editor reorders the whole day** (same day: "allow reordering past
exercises too, just show if sets are already logged on it - the count, not too
complicated"). Done exercises were a locked block at the top of the list. Now
they are rows like the rest, draggable anywhere, with `3 sets` in green on the
row; they cannot be switched off, because a recorded set cannot leave the day.
`editPlan(_:wholeDay:)` keeps the order exactly as given (it used to pin done
exercises first) and puts back any done one missing from it; the lead it moves
the session to is the first row not yet lifted on.

**Gyms are edited in place** (same day: "I don't want the default glassy Apple
thing; replace the controls with gym edit controls, same style buttons to edit
and remove, and allow renaming"). The gym tile in `more` was a system `Menu`.
Now it turns the bottom of the idle screen into the gym panel: a grid of gym
tiles in `more`'s style, the chosen one lit with a green edge, each captioned
with its session count; tap one to choose it. Under them `add`, `rename`,
`remove`, `done`. Add and rename type into a field in the same place, with
`cancel` and `save` - no alert. A rename is one edit to the gym's entry in
`doc.gyms` (below); nothing else changes. `remove` works only for a gym with no history, so nothing is
orphaned.

## Gyms have ids

2026-10-11, his design: "gym has ids in the background hidden from the user,
tables join on the id, and renaming is trivial after that." The first rename
rewrote every session and set at the gym - hundreds of records, each re-stamped
to sync - because the name WAS the identity.

Now `doc.gyms` holds `Gym {id, name, updatedAt, deletedAt}` and every record's
`gym` field is an id. NO MIGRATION: every gym that existed is its own id
(`Main Gym` is the id `Main Gym`), and a gym with no entry shows its id as its
name, so not one record was rewritten. New gyms get a generated id (`g-1a2b3c4d`).
Rename edits the entry's name; removal tombstones it (only for a gym with no
sessions, so nothing is orphaned). The sync merge carries `gyms` like the
catalog - union by id, later `updatedAt` wins - and the MCP shows names
(`gym_name`) and takes a gym from a chat by name, any case, or by id (`gym_id`).
Sets in MCP output still carry the id, which equals the name for every old gym.

A gym edit (add, rename, remove) syncs two seconds later (`syncSoon`); before,
only launch, a set and the end of a session did, so a rename sat on the phone.

ORDER MATTERS ON DEPLOY: the phone adopts the merged document, so a server that
does not know `gyms` drops the list on every sync. Server first, then phone.

**Bodyweight is edited in place too** (same day: "same treatment for
bodyweight"). The `more` tile opened a system alert with a text field. Now the
bottom of the idle screen becomes the bodyweight panel: the number large and
centred with the keyboard up, the lb / kg switch under it, then `cancel` and
`save` - dim until the number reads as a bodyweight. The split picker and the
presets row step aside, as for `more` and the gyms.

**The keyboard slides away** (same day). Closing the bodyweight or gym-name
panel removed the field with the keyboard still up, and iOS dropped the keyboard
with no animation. Now the focus is let go first, the keyboard slides down, and
the panel closes 280ms later; the tour's weight and gym steps do the same.

**Recents, two more** (same day). A day with two sessions shows a line per
session (two push days read `push` twice, where it had shown one line per
distinct split), and tapping it opens the app's popover listing them by split
and start time; a day with one opens straight in. And the scroll is kept:
RECENTS holds the month at the top while a day is open, so coming back lands
where he was rather than at the bottom.

**Leftovers cleared** (same day): the plan editor lost its PLAN title and
caption, as the session screen and idle had; the tour's welcome page draws the
app's mark large - four white strokes and the green strike - where it was empty
black; and RecentScreen lost the old day cards, their add-a-set form and the
scroll and outline machinery that served them, 810 lines down to 179.

**The exercise panel, reordered and with an estimate grid** (same day). The
reps x weight grid now sits above the weekly block (his order), and under it a
second grid, "estimated, fresh": the same reps across the top, weights from
about 95 percent of the e1RM down on the plate grid, and in every cell the
tally the model says he would log - two (easy, 3+ left), three (medium, 1-2
left), four (heavy, at the limit) - or a dim dot past the estimate. It is
`Reach.repsToFailure` against the panel's own ef1rm, with no fatigue: what is
possible walking up fresh. Pounds lifts only.

**Last time and as-run read like the session card** (same day). The exercise
panel's "last time" (a numbered list, units spelled out) and every as-run row in
Recents and the summary (a wrapping row of time-scaled pills) are now the
session card's own row: `SetStrip` of `SetPill`s with `RestPill` times between,
one line scrolling sideways from the newest. A day read back looks like the day
as it was logged. Tapping a set in an as-run row still opens it.

## Between sets, away from the screen

2026-10-11, four of his yeses:

- THE LOCK SCREEN SHOWS THE BATTERY. The Live Activity cannot run the model, so
  the app works out when the battery will reach the target (`Store.readyAt`:
  `reach` read forward in five second steps, the target clamped as the battery
  clamps it) and hands the lock screen two dates. Its bar fills amber from the
  end of the set to that moment, beside `8 reps` and a countdown to it - drawn
  by the system, so it moves on a locked phone. It replaced the bar toward his
  usual rest, which stays as the fallback when there is nothing to read.
- THE BUZZ REACHES THE POCKET. A local notification, "Ready", scheduled for the
  same moment (`Buzz.swift`), replaced whenever the rest, the weight or the
  target changes, withdrawn when a set starts or the day ends. Permission is
  asked at the first rest.
- THE BATTERY SHOWS BEFORE THE FIRST SET. It reads the model now, not the rest,
  so before anything is done it is the fresh "at least N" - there was nothing
  in its slot before.
- PLATE MATHS. Tap the giant weight on a barbell lift (named barbell, squat,
  deadlift or RDL, not a machine) for the plates a side, heaviest first, on a
  45 lb or 20 kg bar. `Stepper.plates`, greedy over the plates a gym has, tested
  in `Tests/stepper`.

**The plates popover lets the stepper through** (same day). Any tap outside a
popover closes it; for the plates only, the `-` / `+` stepper is a hole in the
outside-tap layer (`Floating(passThrough:)`, an even-odd shape), so the weight
can change under the open popover. The panel is its own view reading the store,
so its plates follow the weight live; it had been captured once at opening.

**The tour asks for notifications, with the reason** (same day). A step before
"at the gym?": "a buzz when ready" - tally works out when this weight will have
the target reps in it again and buzzes then, so the phone can stay in a pocket;
the only notification it sends. `allow` shows the system prompt; `not now` is
remembered (`buzz.declined`) and the app then never asks on its own at a rest.
Info > guide has "turn on the ready buzz": it asks again, or, if iOS already
holds a no, opens Settings.

**Each coach line once** (same day: "why do I keep seeing the guide after the
first set?"). The coaching runs for the whole first session, and its per-step
lines - set the weight (or the bodyweight note), end set, how many reps, how
hard - showed on every set. Now each is marked seen when its step is left and
never shows again; the rest is taught once already (battery, clock, swipe).
Ending or discarding the session switches coaching off; neither restarts the
tour, only "replay the tour" does, and that resets every line.

## Tips, once each, whenever they first come up

2026-10-11, his model: "for each step, if it's shown don't show it again; if the
user clicks something they haven't clicked before, we onboard them on it; and
the reset in the guide resets everything." The coaching is no longer tied to the
first session. Every session step's line (start, bodyweight, lifting, reps,
feel, and the rest's battery - clock - swipe in order) shows the first time that
step comes up, ever, and is marked seen when the step is left. Every feature has
one first-time line (`FirstTime`, all in one table so they read as one voice):
the idle screen, its `more`, the gym and bodyweight panels, Recents, the plan
editor, the exercise panel, the session's `more`, the day page and the plates.
Shown until put away or the feature closes, then never again. Info > guide's
"replay the tour and tips" resets the tour and every tip (`Coach.reset`, every
`coach.` key).

**Every set row ends at one right edge** (same day, from a screenshot of a past
leg day's as-run). A row that fit sat in a trailing frame inside the side
padding; a row that overflowed was scrolled until its end marker touched the
view's edge, past that padding, so long rows ended a padding further right. The
end marker is now the right inset itself (`S.gap` wide with the spacing), with
no trailing padding, so the last pill ends `S.gap` in either way - in the
session card, the as-run rows and the panel's "last time" alike.

**As-run rows: icon on two lines, name flush right** (same day). The drawing is
44pt on the left, as tall as the name and the set row together; the name sits
right-aligned over the row, so it and the newest set share the right edge. The
row is narrower for it, and scrolls.

**Read-back rows stay inside their own frame** (same day, from a screenshot).
The set row's scroll reaches out past its frame to the card's edges - right for
the session card, which runs edge to edge - and in the as-run rows that reach
ran a long row's pills up under the icon. `SetStrip(bleed: false)` for the
as-run rows and "last time": the scroll stays inside the frame, a long row
scrolls away under its own left edge, and the last pill ends on the name's
right edge.

**The day's exercise cards match** (same day). Their header icon spans both
lines - 52pt on the left of the name and the day's reading, the card's own 14pt
padding either side of it - and the reading is tiles instead of a sentence:
`+2.8% / vs expected` (green when up), `243 / today`, `236 / expected`; a first
time at the gym is `305 / first ef1rm`.

**The day's tiles read against the recent average** (same day: "show +/-
surprise vs recent avg just like e1rm"). Minutes, sets, exercises and lb moved
each carry the change against the mean of the last five finished sessions of
the same split before this one - `+8%  vs last 5`, green when up - the way an
exercise card reads its best against the expected e1RM. Nothing shows without
an earlier day of that split.

**Strength vs expected heads the day** (same day, his pick). A full-width tile
over the four: every exercise's best implied max against the e1RM the log
expected of it that day (the cards' green number), averaged and weighted by its
sets, green when up. Each lift is read only against itself, so a day cannot look
strong for doing heavy lifts - which is why an average e1RM across lifts was
turned down. Minutes went white (green is for go and for up), and the date sits
beside the title on its baseline, day over time.

**A finished session opens as its history screen** (same day: "once a session
is done, replace whatever is shown with its history screen"). The summary state
drew its own block under the session screen's controls. Now `.summary` is the
same `SessionScreen` Recents opens - strength vs expected, the tiles against the
recent average, as run, the exercise cards - with `done` (a checkmark) as the
way out, which finishes the day, and without the remove option, since the day
just ended is not where it is thrown away.

**Copy as text caught up, and a day can be shared as a picture** (same day).
The copied text printed the gym's ID (the old name after a rename) and nothing
added since the day screen grew: it now names the gym, carries the day's
bodyweight, leads with `strength +2.8% vs expected`, and titles each lift with
its best against expected, `+2.8%  (243 vs 236 expected)`. The strength reading
is one function, `Store.strength(of:)`, shared by the page, the text and the
picture. The idle list's last-time label lost added bodyweight (`bwx8` for a
`bw+25x8`); fixed.

`share`, beside `copy as text`, hands the share sheet the day as one picture
(`ShareCard`, drawn with `ImageRenderer` at 3x): the split and date, strength vs
expected, minutes / sets / exercises / lb moved, and every exercise with its sets
as wrapping pills, so a long row is all there - what a screenshot of the
scrolling page never was. It replaces holding a day to show it big, which went
with the old list; `Spotlight` is unreachable and can go.

**Copy as text reads on its own, and PRs are marked** (same day). The text was
a terse log with an unexplained second date - the session id - and bare numbers.
Now: the split and the full date and times with the length; gym and bodyweight;
"weights in lb (unless marked kg), each set as weight x reps"; the totals; the
day's strength "against the e1rm expected"; and "session id:" named as such.
Each exercise has its e1rm today and the one expected with the change, a "vs
last time" line (that day's date; e1rm, top set and set count, then -> now), or
"first time here", then its sets numbered, with feel, the rest before each, and
any PR spelled out ("PR: heaviest yet (was 175)", "PR: most reps at 185 (was
12)"); a lift with a PR says so in its title.

A PR is the session flash's own rule (`Progress.record`): heavier than the lift
has ever been, or more reps at a weight than ever, never on a first time - now
judged for any set against every set BEFORE it (`Store.record(for:)`), so a day
read back marks exactly what it beat at the time. Marked as a green `PR` on the
set pill (session card, as-run rows, the shared picture) and as `PR heaviest` /
`PR reps` on the exercise cards' set rows.

**ef1RM over time, in the exercise panel** (same day: "a simple progress chart
per exercise, just ef1rm over time"). Under the headline, above last time: one
dot per session, the estimate as it stood after that day (the estimate run with
only the sessions up to it), so the last dot IS the headline - a uniform shift
in "now" scales every recency weight alike and leaves the mean unchanged. This
gym, pounds lifts, two sessions or more. White line, the last dot green, on
plain axes - round weight ticks with faint grid lines up the left, up to four
dates along the bottom (the best-ever rule it first had went, his call); drag along it to read any day,
with a tick per session, and the panel's scroll held still meanwhile. In the
panel and not the session screen, which lost a progression line on purpose:
between sets is not for reading. `E1rmChart` replaced the unused top-set chart
in `Progression.swift`.

**The chart is read off its axes** (same day: "simple and usable straight from
8th grade"). Dragging draws dashed lines from the point to both axes and tags
the value where the level line meets the weight axis and the date where the drop
line meets the time axis. Nothing appears above the chart; the caption is the
only text up there.

## 1.1

2026-10-12: version 1.1 (build 8), tagged `v1.1`. Mostly design and usability:
the session screen as a deck of exercise cards on a fixed controls block; the
reps battery with its curve, lock screen bar and ready buzz; Recents as a
calendar; the idle screen's controls at the bottom with gyms and bodyweight
edited in place; first-run onboarding and once-only tips; gyms with ids; the
exercise panel's ef1RM chart and estimate grid; the day screen with strength vs
expected, PRs, a share picture and clearer copied text.

