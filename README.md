# glane

![the opening: the title gleaned grain by grain, then a drum machine's steps run under it](screenshots/opening.png)

A drum machine made of the sounds around you. glane listens all the
time and gleans the clean sounds of the room: a door, a cup set down, a
lid, keys, a knife on a board. They fall into a basket, sorted by what
they are like. Choose a tempo and press K3: glane picks a kick, a snare,
a clap, two hi-hats, two tuned percussions and an *accident* from the
basket, shapes each one for its role, writes a rhythm (the rhythm of the
place, or a style) and plays it. Then it is yours to change: every step,
every voice, another sound from the basket. No microphone at hand? The
demo kitchen next door makes the noise for you.

## Install

- **norns-js**: open the scripts store (the bag button, top right), find it on the *made for
  norns-js* shelf, press **get**, then **restart** when the page asks.
- **norns**: in maiden, `;install https://github.com/pinktentacle/glane`,
  then SYSTEM > RESTART once so its engine is loaded.

In a browser, the page asks to use the microphone the first time: glane
needs it to hear the room (or use the demo kitchen).

## Play

| | |
|---|---|
| K3 | on the basket: build a kit and a rhythm, and play |
| K2 | play / stop |
| K1 + K2 | listening on / off |
| E1 | page: the basket, the pattern, a voice |

**The basket** — E2 tempo, E3 *shape* (how far every sound is turned
into its role), K1 + E2 the rhythm (the place, house, hip-hop,
breakbeat, afro, bossa, techno), K1 + E3 swing, K1 + K3 a new rhythm
with the same sounds.

On the basket page, the name of the rhythm and the tempo are at the top, then how many sounds the basket holds and the *shape*. Each sound falls into the basket and lies with its family, in piles: thuds, knocks, rings, ticks.

![the basket: each sound falls in and lies with its family (thuds, knocks, rings, ticks)](screenshots/gleaning.png)

K3 builds the kit: the chosen sounds leave the basket and go to their rows.

![K3: the chosen sounds leave the basket for their rows](screenshots/building.png)

While it plays, a row of sixteen small dashes runs along the rim of the basket, the bright one is the step playing, and the sounds of the kit jump in the basket as their voices play.

![playing: the sounds of the kit jump in the basket as they play](screenshots/playing.png)

**The pattern** — E2 a voice, E3 a step, K3 the step (off, on, accent),
K1 + K3 copy the pattern to the next one (A to B...), K1 + E2 the
pattern to edit and play, K1 + E3 the chain (A, A B, A B C, A B C D: one
bar each).

On the pattern page, the letters at the top left are the patterns, the one you edit in white; the rows are the eight voices (kik, snr, clp, hat, opn, pc1, pc2, odd) and the columns the sixteen steps. A bright square is an accent, a dimmer one a note, and an outlined square a note that the fill adds, or one that plays only now and then. The darker column is the step playing.

![the pattern: eight voices, sixteen steps; outlined, the notes a fill adds](screenshots/pattern.png)

**A voice** — E2 a field, E3 its value: the voice itself, pitch, length,
echo, shape, level, pan. K3 another sound from the basket (each voice
keeps four candidates), K1 + K3 lock the voice: K3 on the basket keeps
its sound and its steps.

On the voice page, the name of the voice is large at the top left, and the four squares at the top right are its four candidate sounds, the filled one being the one in use. The picture is the outline of its sound; at the right are the family of the sound and when it was heard. Under it are the fields E2 chooses: pitch, length, echo, shape, level and pan.

![a voice: its sound's outline, what it was and when it was heard, and how it plays](screenshots/voice.png)

**The grid**: eight rows, one per voice, sixteen steps. A press cycles
a step (off, on, accent); hold one to give it a chance (always, half the
time, a quarter). The playhead runs along it. A grid of 64 shows eight
steps, those of the cursor: hold K1 and press its left half for steps 1 to
8, its right half for 9 to 16. A grid of 256 shows two patterns, the one on
the screen and, under it, the next.

**Make some noise.** Clean, short sounds out of silence are the ones
kept: tap a glass, drop a spoon, knock on the table, shut a drawer.
glane leaves out what sounds like a voice, what swells after it starts,
and what comes in a crowd of onsets (a jingle, a chair dragged). With
**speakers** (the default) it stops gleaning while it plays, so as not
to pick up its own drums; with **headphones** it goes on.

## How it plays

**Hearing.** The microphone is written into a ring of two minutes, in
memory only. A spectral onset detector (with a second one on the lows,
which catches a thud right after another sound) marks each sound; 30 ms
later the engine sends where it is in the ring, its levels under 200 Hz,
around 1.5 kHz and over 5 kHz, its spectral centroid and flatness, and
the level just before it. 360 ms later it sends what is left of the
sound at 50, 150 and 350 ms, whether it had a pitch, and how many onsets
followed it. From these the script knows how long a sound lasts, how
tonal it is, and its family: a *thud* (low), a *knock* (short), a
*clank*, a *ring* (tonal, it lasts), a *rattle* (high and noisy), a
*tick* (high and very short). A quiet microphone (a phone's has no gain
control of its own) is heard as a loud one: what the detectors listen to
is lifted from the room's own floor, by 30 dB at most, and a sound
counts only if it stands out of that floor, so the room's noise is not
taken for one. A sound taken from the microphone is brought to the demo
kitchen's level as it is copied out of the ring (raised by 40 dB at
most, never lowered).

**The kit.** Each role has a place in that space (the kick low and
short, the hats high, the percussions tonal); each voice takes the
sound nearest its place, and the three next as candidates; the
*accident* is the sound least like the others. Its attack is found in
the ring and up to a second of it copied out. Then each voice turns it
into its role, as far as *shape* says (0: the sound as it was, cut):

- **kick**: pitched down, low-passed, shortened, under a sine that falls
  into the key's root
- **snare**: its body around 200 Hz, its grain above 1.8 kHz, a wire
  tail, compressed
- **clap**: three strikes 11 and 23 ms apart, a band around 1.1 kHz, a
  tail
- **hi-hat** and **open hat**: only the highs; the closed hat chokes the
  open one
- **percussions**: the sound strikes a modelled drum (a membrane, a
  bar) tuned to the key and its fifth
- **accident**: the sound through a comb tuned to the minor third of the
  key

Every voice is then measured by the engine as it is set, and brought to
its level in the mix: the kit sounds balanced whatever was gleaned.

**The rhythm.** *The place* folds the sounds heard in the last eight
bars onto one bar at your tempo: the bar's one goes where they fit a
drum part best (the low sounds on the beats, the sharp ones on the
backbeat), each sound plays the role it is nearest to. The styles draw
their lines from a few each, and *busy* adds or takes away ghost notes.
Four patterns: the rhythm, two variations, one with a fill. As it plays,
*variation* changes a few notes every bar, and a fill closes every
fourth or eighth bar.

## Measured

**Hearing** (the demo kitchen through the engine in norns-js): a door
is a thud (centroid 130 Hz), a lid and a glass ring (1.3 and 3.6 kHz,
tonal, 0.15 s), keys tick (7 to 8 kHz), a knife, a drip and a cup knock
(0.8 to 2.6 kHz, under 50 ms). The voices next door and the chair are
all left out. The demo's sounds are synthetic: **your room is the real
test**. With a synthetic microphone (taps at -45 dBFS in a -65 dBFS
room): 26 sounds heard of 26 (20 without the lift), at -55 dBFS 25 (12
without), a room of knocks and voices at -50 dBFS 16 of 16 (11 without),
the room alone none, at -20 dBFS in a -45 dBFS room 27 (28 without); a
sound taken from it raised 40 dB, to -9 dBFS.

**Level and load** (norns-js, playing): RMS 0.07 to 0.13 depending on
the rhythm, peaks 0.74 to 0.94. The engine at 10 % CPU on average, 17 %
at its peak (the ear listens all the time).

## Parameters

- **glane**: tempo, rhythm, shape (all voices), busy, swing, variation,
  fills, chain, human, key
- **listening**: listening, listen to (the microphone, the demo
  kitchen), you listen on (speakers, headphones), mic gain, sensitivity,
  demo kitchen level
- **each voice**: pitch, length, shape, level, pan, echo
- **kits**: kit 1-8, keep this kit, load the kit
- **effects**: reverb, reverb size, echo time, echo repeats, echo
  brightness, compression, saturation, bass, treble, stereo width, level
- **midi**: out (General MIDI drum notes), out device, out channel

Nothing that was heard is written anywhere unless you ask: **keep this
kit** saves the eight sounds of the kit (under a second each) and the
patterns in `dust/data/glane/kit1/` (to `kit8/`); the settings are kept
in `dust/data/glane/`.

## Licence

MIT.
