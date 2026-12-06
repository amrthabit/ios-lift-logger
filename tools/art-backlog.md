# Drawings still to generate

For the day there is a ChatGPT subscription and a batch of these can be made in
one sitting, rather than one at a time. Started 2026-09-22.

Every one of the 48 built-in exercises HAS a drawing. Nothing falls back to the
SF Symbol any more. So this is not a list of gaps; it is a list of drawings that
are a COMPROMISE - an honest stand-in that is not the thing itself. Each one was
accepted deliberately, and each is recorded next to its row in `tools/art.py`.

The rule that made these compromises rather than mistakes still holds: a drawing
of the wrong equipment is worse than no drawing. If a generated replacement is
not clearly better than the stand-in, keep the stand-in.

## The queue, worst first

1. **horizontal calf** - currently `calves-press-on-leg-machine`, which is a calf
   press on a leg press sled. Honest, and still wrong: it reads as the `leg
   press` row two lines above it in the same list. This is the one he reported.
   Needs: seated horizontal calf press, back against a pad, legs out
   horizontally, balls of the feet on a SMALL angled footplate - the small plate
   is the whole point, it is what separates this from the leg press.

   Tried once, 2026-09-22, and rejected. The STYLE came back right - outline,
   black on white, no shading, indistinguishable from the two real sources - so
   that much is a solved problem and the batch can trust it. The movement came
   back wrong: flat feet on a wide horizontal board, ankles neutral, knees bent
   ninety degrees, handles at chest height with a stack behind the back. A man
   sitting at a cable station with his feet on a plank. Tracing cannot fix it,
   because tracing preserves the geometry and the geometry is the fault.

   What that taught the prompt: naming the MACHINE lets it fall back on a
   generic seated station. Name the ANKLE instead and make it the subject -
   heels dropped below the plate then driven up so the toes point hard away,
   only the balls of the feet touching, legs straight out in front. The plate
   is small and sits at the END of the extended legs, not under the knees.

2. **lat pulldown** - currently `v-bar-pull-down`. The dataset has no SVG for the
   wide grip version, only a PNG. Same machine, same movement; the bar in his
   hands is the only difference. Needs: wide straight bar, hands outside the
   shoulders.

3. **semi-sup pull ups** and **close grip pull ups** - both currently
   `narrow-parallel-grip-chin-ups`. `chin-ups` has no SVG, so the two exercises
   SHARE one drawing. Needs: two drawings, a supinated/neutral grip and a narrow
   pronated one, so the rows stop looking identical.

4. **barbell row** - currently `reverse-grips-bent-over-barbell-rows`. The
   overhand version has no SVG. Same hinge, hands the other way up. Needs:
   pronated grip.

5. **reverse curl EZ** - currently `biceps-curl-reverse-with-dumbbells`. Right
   movement, right grip, wrong implement. Needs: an EZ bar.

## Permanent, not fixable by generating art

Exercises he adds himself in the app have no drawing and never will from a
pre-built table; they fall back to the archetype glyph. That is correct
behaviour, not a gap.

## How to add one once it exists

Drop the file in `tools/art/`, point its row in `MAPPING` at the new name,
`python3 tools/art.py`, then build and install. The generator works out which
shape a file is by looking at it, so either source's conventions are fine.

Generated art is made from scratch from the prompts, so no licence attaches.
