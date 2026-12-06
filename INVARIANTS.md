# tally - invariants

The rules a change must not quietly undo. One line each, with the SPEC section
that argues it. SPEC carries the reasoning; this file is only the list, so a
change can be checked against it in a minute.

Breaking one is allowed. Breaking one silently is not: rewrite the rule here and
its SPEC section in the same commit, saying what it was, what was wrong with it
and what it is now.

## The record

1. **The phone owns the truth.** Logging a set needs no network, no login and no
   server. Sync is a copy, never a dependency. [Phase 1 is the whole app]
2. **Every record has a stable id and timestamps from birth.** Nothing is keyed
   by array position. [What phase 1 must do so phase 2 is not a migration]
3. **Rest and time under load are measured, never typed.** Only weight, reps and
   feel are typed. [The premise]
4. **`at` is when the set ENDED.** Rest runs from the previous set's end to this
   set's start, once, and the number shown is the number stored. [One origin for
   rest, and `at` is it]
5. **A correction marks the field it touched**, and only the three typed fields
   can be corrected. A press that lands on the existing value is not an edit.
   [Going back and fixing a set]
6. **Derived numbers are computed, never stored.** `gap`, e1rm, medians and
   targets all come from the sets. The frozen day summary is the one snapshot,
   and it is a snapshot, not a source. [Data model] [The end of the day]
7. **Pounds are stored. Kilos are display only.** `bw` and `plates_per_side`
   never convert. [Two field decisions that carry weight] [Kilograms, half
   steps, bodyweight, the info sheet]
8. **Nil is not zero.** An untimed set has no duration, not `0:00`; a set
   without rest has no rest. [History moved off the idle screen]
9. **Exercise identity is `(machine, gym)`.** Numbers never compare across gyms.
   Anything new that groups or looks up sets says which identity it uses, and
   pooling across gyms is a stated choice. [Exercise identity: fix it now, not
   later] [Choosing the gym]
   STATED EXCEPTION: a bodyweight lift's max for "at least N" and the battery
   pools every gym, because its load is him, not a machine (2026-10-11).
10. **A session id is its START date**, `YYYYMMDD` plus a letter, and a spent id
    is never minted again. `retired` only ever grows. [Session and run identity]
    [A forgotten id came back, and took the sets with it]
11. **A set happened during its session.** One stamped outside a finished day is
    wreckage and is pruned. [Cleaning the server was not enough, and could not be]
12. **`doc.sets` is not the log.** Every aggregate filters through `liveSessions`
    first. [The outlier window, and a misreading worth recording]
13. **Removing a day is final on the phone and a tombstone on the server.** The
    tombstone is dropped only after a sync succeeds. [Deleting a day]

## The wire

14. **The merge is record level, by id, and the later `updatedAt` wins.** It must
    name every list in the document: the phone adopts the reply, so a list the
    merge leaves out is deleted on both sides by one sync. [One endpoint, and it
    merges] [What it refuses to do]
15. **Dates on the wire are floats**, seconds since 2001-01-01. ISO appears only
    in the CSV and in MCP output, never going in. [CLAUDE.md, The server]
16. **A model change is made in both places.** `server/estimate.py` and
    `Estimate.swift` compute the same numbers; change one, change both.
    [The e1RM line, and the model behind it]

## The machine and the screen

17. **The app is the machine.** Every screen renders `store.available`, so no
    screen can offer a move the machine would refuse. [The app is the machine]
18. **One tap is the only required action**, and everything inferable is
    inferred. Defaults come from last time, never from a constant he has
    outgrown. [The premise] [Defaults come from LAST TIME, not from the constant]
19. **The idle screen is where the day is decided.** Every other state only
    executes it. The lead is the first included row, and a day always has at
    least one exercise. [The idle screen]
20. **One big button per screen, at the bottom, and it is the move of the
    moment.** Anything rarer is behind `more`. [The button at the bottom of a
    screen] [The session screen, second pass]
21. **One place decides each spelling.** `LiftSet.label` for a set (`95x8`),
    `weightText` for a weight, `clockText` for a clock, `S.scale` for the five
    feel and rest colours. [Two field decisions that carry weight] [One scale,
    used twice]
22. **Feel is five words**, too easy, easy, medium, heavy, failure, drawn as the
    app's tally mark. [Feel scale, five values]
23. **A drag lives on a view that never moves or rebuilds**, measured in one
    named coordinate space, with the target counted from where the drag
    started. A Button never shares a view with a drag. [The reorder is
    hand-rolled, and the List is gone]
24. **`ExerciseIcon` is the only view that picks drawing or symbol**, and
    `ExerciseArt.swift` is generated, never edited. An icon fix must not move
    the rows. [The drawing leads, an SF Symbol follows] [Icons get room - TRIED
    AND REVERTED]
25. **The Live Activity is display only.** No buttons until App Intents work in
    an xtool build. [The lock screen is back, as a DISPLAY ONLY]

## The stance

26. **Only data. No reasons, no suggestions, stats not sentiment.** An estimate
    is shown as a floor ("at least 15") and never as advice about what to do
    next. [PR flash and the go-up flag]
27. **The anti-features stand**: no social, no streaks or badges, no calories, no
    body photos or scans, no muscle heatmaps, no notifications, no program
    builder. [Anti-features] [The plan is a constant, not a screen]
28. **The free app never needs a server.** Everything that works today stays
    free and local. Only features that cannot exist without a server, such as
    the MCP, are ever charged for. [ctx inbox, 2026-10-11]
29. **`Flavor.release` is false in every commit.** A true there silently turns
    his sync off. [Two builds, and CSV export]
30. **Every design change goes into SPEC in the same commit**, in the same voice.
    When evidence overturns a decision, the section is rewritten to say the
    opposite and records the attempts that produced the evidence.

## Open

Decisions the rules above will need and do not have yet:

- **One definition of a week.** The exercise panel starts weeks on Monday; the
  consistency label and the four-week comparison must use the same one.
- **Bodyweight history.** Bodyweight is stamped on each session; a separate
  history (and the weekly waist field beside it) is not decided.
- **The leg press sled weight.** Until it is known, plates per side cannot
  become pounds, and rule 7 holds.
