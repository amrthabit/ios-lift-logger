# Prompts for the exercise art

These prompts make the app's art, all of it our own, through ChatGPT's image model. Started 2026-10-07.

`python3 tools/art-gen.py <name>` runs one pose through Codex (`codex exec`,
logged in with ChatGPT, its built-in image tool) and saves
`tools/art/own/<slug>.png`. `--all` runs every pose that has no PNG yet. Then
`python3 tools/art.py --sheet` and look at `.build/art-sheet.png`.

## Rules

- **The only image ever given to the generator is our own master sheet**,
  `tools/art/own/master.png`. Never an old drawing: an image made from one is a
  derivative of it, and the point of this is art with no licence attached. The
  master was made from words alone (the prompt is below), so it is ours.
- **The master is what holds the set together.** Same man, same bench, same
  plates, same machines. Words alone gave a different man and a different bench
  every time.
- **The style block goes first in every prompt, unchanged**, and the camera in
  it is the same for every pose: 45 degrees round from the side, 45 degrees up,
  2 meters away, real perspective. A pose never names its own view.
- **Tell it to take only the look from the master, not its angle.** The sheet is
  drawn from above, and until that sentence was there every pose came back
  looking down on the bench like an isometric diagram.
- **Hand-inked line art, not solid silhouettes, not pencil.** He picked it over
  all three (2026-10-07): the solid pictogram looked generic, the pencil too
  faint. Ink also traces: `art.py` cuts at 200, not 128, or the thin lines go
  dashed at icon size.
- **Spell out the hands.** One roll came back with no thumb. Every prompt says
  four fingers and a thumb.
- **A blank face**, no eyes or mouth: the sheet's mannequin head.
- **Name the body, not the machine.** The 2026-09-22 horizontal calf attempt
  named the machine and got a generic seated cable station. Say where the
  joints are; the equipment follows. See `tools/art-backlog.md`.

## The style block

```style
Using the attached model sheet as the reference: draw the SAME man (same build, same short hair, same blank anonymous face with no eyes, mouth or expression, same loose athletic shorts, same simple sneakers) and the SAME equipment designs as on the sheet. Use the sheet ONLY for the man's look and the equipment designs, NOT for its viewing angle or its line quality.

LINE STYLE: a hand-inked pen and ink drawing, like an illustrator's inked comic or manual illustration, drawn with a real dip pen or brush pen. Solid pure black ink lines, no grey. Lines feel hand-made and natural, not crisp vector strokes: slightly uneven, gently wavering, swelling a little where the pen pressed and tapering to thin points at the ends, occasionally breaking where two strokes meet. Outer contours are NOT heavy or bold; they are about the same weight as the interior lines. Interior lines lightly define the major muscles and the folds of the shorts. Black ink on plain pure white paper. Nothing filled in: everything is white inside the lines. No shading, no hatching, no ink washes, no grey, no paper texture, no color, no text, no floor.

CAMERA (the same for every image in this set): real linear perspective, as if photographed from about 2 meters away. The camera is turned 45 degrees around from the man's side toward his feet, and raised so it looks down at 45 degrees. Nearer things are slightly larger and parallel lines converge gently. NOT isometric, NOT flat axonometric, NOT a low angle, NOT straight overhead.

HANDS (check these most): every visible hand is anatomically complete, with four fingers and one thumb, no extra or missing fingers. A hand gripping a bar or handle wraps the four fingers around one side of it and the thumb around the other side, so the fingers and thumb meet around it. Both hands use the grip the exercise names (overhand, underhand or neutral) and mirror each other; no wrist is twisted backward. Hands are drawn at the same care and detail as the rest of the body.

Smooth bar and handles, no knurling. Square image showing only this one scene, the whole figure and all equipment fully inside the frame with a white margin on every side.
```

## The master sheet

Made once, from words, with no reference. Only remake it on purpose: every
pose is drawn from it.

```master
A character and equipment MODEL SHEET for a set of exercise instruction illustrations, landscape 3:2 image. Clean black ink line drawing on a plain pure white background, in the style of an exercise instruction manual illustration. Drawn entirely with confident black contour lines of slightly varying weight, like a technical anatomy illustration. Nothing is filled in: everything is white inside the lines. No shading, no hatching, no grey, no gradients, no color, no text, no labels, no numbers, no logos, no floor lines. Every item is separate with clear white space between items.

THE MAN, drawn twice on the left side of the sheet, standing relaxed with arms at his sides: once from the front and once in side profile. Athletic, muscular build with realistic proportions, short hair, wearing only plain loose athletic shorts that end above the knee and simple low sneakers. Interior contour lines define the major muscles (pectorals, deltoids, biceps and triceps, abdominals, quadriceps, calves) and the folds of the shorts. The head is anonymous: a clean outline of the skull, ear and short hair, with the face left blank, no eyes, no mouth, no expression, just the smooth profile line of the brow, nose and chin, like a mannequin.

THE EQUIPMENT, arranged in a tidy grid on the right side, all in the same line style, at consistent realistic scale relative to the man:
1. A long straight Olympic barbell with one identical large round weight plate on each end, and a collar outside each plate.
2. A pair of hexagonal dumbbells.
3. An EZ curl bar with one small round plate on each end.
4. An adjustable bench with a padded backrest set at about 30 degrees, a padded seat, and a steel frame with square foot pads.
5. A flat padded bench with the same steel frame and square foot pads.
6. A cable column: a tall rectangular steel tower with a weight stack, a pulley, a cable and a single handle.
7. A seated machine: a padded seat and backrest on the same style of steel frame, with a weight stack tower behind it.
8. A tall pull-up and dip station: a steel frame with an overhead bar and two parallel dip handles.
```

## The poses

### Push

1. **incline barbell** - Incline barbell bench press. The person lies
   on their back on a bench angled up about 30 degrees, feet flat on the floor.
   Both hands hold a long straight barbell with round weight plates on each end,
   pressed straight up, arms locked out and rising from the shoulders, so the
   bar sits directly above the collarbones, not over the stomach.
2. **flat dumbbell** - Flat dumbbell bench press. The person lies
   flat on their back on a flat horizontal bench, feet on the floor. One
   dumbbell in each hand, both pressed straight up above the chest, arms
   straight.
3. **dips** - Parallel bar dips. The person is supported between two parallel
   bars at hip height, hands gripping the bars, elbows bent to 90 degrees so the
   body is lowered, torso leaning slightly forward, knees bent with the feet
   crossed behind. Feet well off the floor. The equipment is a plain dip stand:
   two parallel bars on uprights, NOTHING else on it, no overhead pull-up bar,
   no back pad, no arm pads.
4. **lateral raise seated DB** - Seated dumbbell lateral raise. The person sits
   upright on the end of a flat bench and holds a dumbbell in each hand, both
   arms raised straight out to the sides to shoulder height, making a T shape.
   Each hand holds its dumbbell by the middle of the handle, fingers wrapped
   over the top, palms facing the floor.
5. **overhead ext EZ** - Standing overhead triceps extension. The person stands
   upright holding a short zig-zag shaped curl bar with both hands behind the
   head. Upper arms point straight up beside the ears, elbows sharply bent so
   the forearms and bar hang down behind the head. BOTH hands hold the bar
   together, side by side, directly behind the back of his head; both elbows
   point at the ceiling. The hands hold the bar palms up toward the ceiling,
   fingers curled over the top of the bar from behind, thumbs wrapped under it.
   The bar is CENTERED on his body: its middle is directly behind the back of
   his neck, LOWER than the top of his head, with one plate sticking out past
   each side of his head equally. His elbows are the highest point, above his
   head, and his forearms angle down behind his head to the bar.
6. **flat barbell bench** - Flat barbell bench press. The person
   lies flat on their back on a flat horizontal bench, feet on the floor. Both
   hands hold a long straight barbell with round weight plates on each end,
   pressed straight up above the chest, arms locked out.
7. **incline dumbbell** - Incline dumbbell press. The person lies on
   their back on a bench angled up about 30 degrees, feet on the floor. One
   dumbbell in each hand, both pressed straight up above the upper chest.
8. **overhead dumbbell** - Seated dumbbell shoulder press. The person sits
   upright on a bench with a tall upright back pad and presses a dumbbell in
   each hand straight up overhead, arms fully extended. Both hands use the same
   grip: palms face FORWARD, away from his face, and the knuckles face back
   toward him. Both dumbbells point straight out to the sides, mirror images of
   each other.
9. **machine fly** - Seated machine fly, the long-arm version. The man sits
   upright against a tall back pad. Each hand grips a vertical handle at the end
   of a long machine arm. His arms are almost straight, only slightly bent at
   the elbows, spread wide out to the sides at shoulder height like an open hug,
   palms facing forward. No forearm pads.
10. **shoulder press machine** - Seated shoulder press machine. The
    person sits upright against a vertical back pad and pushes two machine
    handles up overhead, arms nearly straight. The handles are on a lever arm
    that pivots from behind the seat.
11. **lateral raise machine** - CAMERA for this one: from BEHIND him and HIGH
    above, about 60 degrees down, 45 degrees round from straight behind, so we
    look down onto his shoulders, upper arms and the tops of the pads. Machine
    lateral raise, drawn with almost none of the machine: the ONLY machine part
    is a simple padded seat on a short post. He sits upright on it, upper arms
    raised out to the sides almost to shoulder height, elbows bent about 90
    degrees with the forearms pointing forward. On TOP of the outside of each
    upper arm, between shoulder and elbow, rests a SQUARE flat padded block,
    like a small square cushion, lying on the arm and touching only the upper
    arm. Separately, each hand grips its own short vertical handle in front of
    it. The pads and the handles are separate floating pieces with NOTHING
    connecting them, left and right mirror images.
12. **pushdown V bar** - Cable triceps pushdown. The person stands
    upright facing a tall cable tower. A cable runs down from a pulley high
    above to a small V-shaped handle held in both hands at thigh height. Arms
    straight down, elbows pinned to the sides.
13. **pushups** - Push-up at the top. The body is a straight rigid
    line from head to heels, arms straight, hands flat on the floor under the
    shoulders, toes on the floor.
14. **captains chair knee raise** - Captain's chair knee raise. A tall upright
    steel frame with two horizontal padded forearm rests, each with a handle at
    the front. The back support is NOT a flat pad: it is a BOSU ball, a padded
    half dome, mounted on the frame with its dome facing forward into his back,
    tilted back slightly so it leans a little away from vertical. His back rests
    against the dome, forearms on the rests, hands gripping the handles, body
    hanging with both feet off the floor, knees raised up to hip height and bent
    90 degrees.
15. **overhead press machine** - Seated overhead press machine. The
    person sits upright with the back against a pad and presses a pair of
    machine handles straight overhead, arms fully locked out above the head,
    the handles on vertical guide rails behind them.
16. **wrist curl** - Seated barbell wrist curl. The person sits on the end of a
    flat bench leaning forward, forearms resting flat along the top of the
    thighs, palms facing up, wrists hanging just past the knees. The hands hold
    a short straight bar and are curled up toward the body. The palms face UP
    toward the ceiling, the bar rests across the fingers, and the backs of his
    forearms lie flat on his thighs.
17. **wrist extension** - Seated barbell wrist extension. The person
    sits on the end of a flat bench leaning forward, forearms resting flat
    along the top of the thighs, palms facing DOWN, wrists just past the knees.
    The hands hold a short straight bar, knuckles bent upward.
18. **dead hang** - Dead hang. The person hangs from a horizontal overhead bar
    with both hands, overhand grip, shoulder width, arms straight, body straight
    and still, feet off the floor. The equipment is a plain pull-up frame: two
    uprights and one straight overhead bar, NOTHING else on it, no dip handles,
    no arm pads, no back pad.

### Pull

19. **wide grip pull ups** - Wide grip pull-up at the top. Hands grip an
    overhead bar far wider than the shoulders, chin above the bar, elbows bent
    and pointing down and out, legs straight below. The bar is IN FRONT of his
    face, never behind his neck. The equipment is a plain pull-up frame: two
    uprights and one straight overhead bar, NOTHING else on it, no dip handles,
    no arm pads, no back pad.
20. **semi-sup pull ups** - Semi-supinated grip pull-up at the top. NO frame, NO
    crossbar, NO uprights: the only equipment is two short handles floating in
    the air above him, a little narrower than his shoulders, each rotated
    slightly (about 20 degrees) from pointing straight toward him, so their near
    ends are a little closer together than their far ends. He hangs from them,
    one hand on each, palms facing mostly toward each other and slightly toward
    him, both hands mirror images wrapped the same way. He has pulled up so his
    chin is level with the handles, elbows bent and pointing down, knees
    slightly bent, feet off the floor.
21. **close grip pull ups** - Close grip pull-up at the top, seen from the
    front-side angle of the set. Both hands grip the overhead bar overhand,
    knuckles toward the viewer, the two hands TOUCHING each other in the middle
    of the bar, directly above his face. He has pulled himself up so his chin is
    just above the bar. Elbows are bent and point down in front of his chest;
    legs hang straight below, feet together. The equipment is a plain pull-up
    frame: two uprights and one straight overhead bar, NOTHING else on it, no
    dip handles, no arm pads, no back pad.
22. **barbell row** - Bent-over barbell row. The person hinges
    forward at the hips with a flat back, torso about 30 degrees above
    horizontal, knees slightly bent. A long barbell with round plates is pulled
    up to the lower ribs with an overhand grip, elbows driven back past the
    torso. The torso is nearly parallel to the floor, NOT upright, and the bar
    TOUCHES the lower ribs; it does not hang at the hips.
23. **back extension** - 45-degree back extension. A bench slanted at
    45 degrees: the hips rest on an angled pad and the ankles are locked under a
    roller pad at the low back end. The body forms one straight line along the
    slant of the bench, arms crossed over the chest holding a round weight
    plate.
24. **EZ curl** - Standing EZ bar curl. The person stands upright,
    holding a short zig-zag shaped curl bar with an underhand grip. Forearms are
    curled up so the bar is at chest height, elbows fixed at the sides.
25. **lat pulldown** - Wide grip lat pulldown. The person sits on the machine
    seat, thighs held under a knee pad. A long straight bar is pulled down to
    the upper chest, hands far wider than the shoulders, elbows pointing down. A
    cable runs straight up from the bar to a pulley above. The cable attaches to
    the CENTER of the bar, and the bar is in front of his face, pulled down to
    the top of his chest, never behind his neck. He FACES the machine: his chest
    and face point toward the weight stack, his back toward the viewer's side,
    the stack in front of him.
26. **rear delt flye** - Bent-over rear delt fly. The person stands
    bent forward at the hips with the torso nearly horizontal, parallel to the
    floor, NOT upright, head forward,
    knees soft. Both arms are swept straight out to the sides at shoulder
    height like wings, a small dumbbell in each hand.
27. **hammer curls** - Standing hammer curl. The person stands
    upright with a dumbbell in each hand, thumbs pointing up. One arm hangs
    straight down; the other forearm is curled up so its dumbbell is at the
    shoulder.
28. **shrugs** - Dumbbell shrug. The man stands upright, a dumbbell hanging in
    each hand at his sides, arms straight, palms facing his thighs. His
    shoulders are hiked high up toward his ears.
29. **reverse curl EZ** - Standing reverse EZ bar curl. The person stands
    upright holding a short zig-zag shaped curl bar with an OVERHAND grip,
    knuckles on top. Forearms are curled up to horizontal, elbows fixed at the
    sides. BOTH hands are overhand, the backs of both hands facing up toward his
    face.
30. **farmer hold** - Farmer's hold. The person stands tall and
    still, a heavy dumbbell hanging in each hand at the sides, arms straight,
    shoulders back.
31. **neck isometrics** - Neck isometric. The person stands upright
    with one hand's palm pressed flat against the forehead, the head pushing
    forward into the hand, elbow out in front. The other arm hangs at the side.
32. **face pulls** - Cable face pull. The person stands upright facing
    a tall cable tower. A rope attachment at face height is pulled toward the
    face, elbows high and flared out at shoulder height, hands beside the ears.
33. **single arm DB row** - Single arm dumbbell row. One knee and the
    same-side hand rest on a flat bench, torso horizontal, the other foot on the
    floor. The free hand pulls a dumbbell up to the side of his hip, the elbow
    pointing up behind him, high above the back. The dumbbell is beside the hip,
    NOT in front of the chest.

### Legs

35. **squat** - Barbell back squat at the bottom. A long barbell with round
    plates rests across the upper back behind the neck. Thighs parallel to the
    floor, hips pushed back, chest up, heels flat. The bar sits BEHIND his neck
    on top of his shoulders, and his hands grip it on either side of his
    shoulders; the bar is never in front of his face or chest.
36. **RDL** - Romanian deadlift. The person hinges at the hips with a
    flat back, torso leaning forward about 60 degrees from upright, hips pushed
    far back, knees only slightly bent. Arms hang straight down holding a long
    barbell with round plates at knee height, close to the legs.
37. **leg press** - 45-degree leg press. The person reclines in a low
    seat; the feet are on a large footplate up and in front of them, on rails
    angled at 45 degrees. Knees are bent toward the chest.
38. **standing calf** - Standing calf raise machine. The person stands upright
    under two shoulder pads, the balls of the feet on the edge of a small block,
    heels raised high so they are up on their toes. He FACES the machine: his
    chest and face point toward the weight stack tower, and we see his back. The
    two shoulder pads come off the tower toward him and rest on top of his
    shoulders from in front; his hands grip the handles beside the pads. The
    weight stack is drawn plainly, a simple tall box with a few plate lines.
39. **leg extension** - Leg extension machine. The person sits upright
    against a back pad, hands gripping handles beside the seat. The lower legs
    are extended straight out horizontally, shins hooked under a roller pad at
    the ankles.
40. **seated leg curl** - Seated leg curl machine. The person sits
    upright against a back pad, thighs straight out in front, held down by a pad
    on top of the thighs. The lower legs are curled down and back under the
    seat, the back of the ankles pushing a roller pad.
41. **lying leg curl** - Lying leg curl machine. The person lies face down on a
    flat padded machine bench, hands gripping handles at the front. The lower
    legs are curled up to vertical, the backs of the ankles against a roller
    pad. The roller pad presses against the backs of his ankles and moves up
    with them.
42. **hip abduction** - Seated hip abduction machine. The person sits upright,
    knees bent, legs pushed wide apart in a V. The OUTSIDES of the knees press
    outward against two pads. The knees are FAR apart, about twice shoulder
    width, the feet wide apart too. Each pad sits against the outside of a knee,
    touching the skin, never passing through the knee or thigh.
43. **adductor machine** - Seated hip adduction machine. The person
    sits upright, knees bent, legs squeezed together. The INSIDES of the knees
    press inward against two pads that sit between the legs.
44. **seated calf bent knee** - Seated calf raise machine. The person
    sits on a low seat, knees bent 90 degrees, a padded lever pressing down
    across the tops of the thighs just above the knees. The balls of the feet
    are on a small block and the heels are raised high.
45. **horizontal calf** - Horizontal calf press, and the ANKLE is the subject.
    The person sits with the back against an upright pad, legs straight out in
    front and horizontal. Only the balls of the feet touch a SMALL angled
    footplate at the end of the straight legs; the ankles are fully pointed so
    the toes point hard away from the body, like a ballet dancer. The knees are
    straight, not bent. Heels are NOT on the plate; the soles of the shoes are
    almost in line with the shins. The balls of BOTH feet press firmly against
    the footplate, touching it.
46. **bodyweight squat** - Bodyweight squat at the bottom. No
    equipment. Thighs parallel to the floor, hips back, chest up, both arms held
    straight out in front at shoulder height for balance.
47. **deficit single leg squat** - Single leg squat on a box. The
    person stands on ONE leg on top of a low box, squatting deep on that leg.
    The other leg is held straight out in front, off the box, and the arms reach
    forward for balance.
48. **hip thrust** - Barbell hip thrust at the top. The upper back rests across
    the edge of a flat bench, feet flat on the floor, knees bent 90 degrees. The
    hips are pushed up so the torso and thighs make one straight horizontal
    line, a barbell with round plates across the hips, held by both hands. His
    hips are high off the floor, level with his knees and shoulders; he is NOT
    sitting on the floor.