// Engine_Glane -- a drum machine made of the sounds around you.
//
// THE EAR. The microphone (or the demo kitchen) is written all the time
// into a ring of two minutes, in memory only. An FFT of 512 samples and
// Onsets (rcomplex), with a second detector on the lows rising fast, find
// where a sound starts; for each one the ear sends the script where it is
// in the ring, its time, the peaks of three bands (under 200 Hz, around
// 1.5 kHz, over 5 kHz) and of the whole over its first 30 ms, its spectral
// centroid and flatness, and the level just before it (a clean sound
// stands out of silence). At 360 ms it sends what is left of it at 50, 150
// and 350 ms, whether it had a pitch, and how many onsets followed it in
// that time (a voice, a jingle, a chair dragged: many; the script keeps
// those out). A quiet microphone is heard as a studio one would be: what
// the detectors listen to is lifted with the room's floor, and a sound
// from it counts only if it stands out of that floor (see the ear).
//
// THE KIT. When the script picks a sound, `take` looks for its attack in
// the ring (the onset is found a little late), and copies a second from
// there into one of 32 slots (8 voices, 4 candidates each). A sound heard
// from the microphone is brought on the way to the level of the demo
// kitchen's (-8 dBFS at its peak, by 40 dB at most, never down). Each voice
// plays its slot, transformed for its role as far as `amt` says: at 0 the
// sound as it was, cut; at 1 the role fully held --
//   0 kick      pitched down, low-passed, shortened, under a falling sine
//   1 snare     its body around 200 Hz, its grain above 1.8 kHz, a wire
//               tail, compressed
//   2 clap      three strikes 11 ms apart, a band around 1.1 kHz, a tail
//   3 hat       only the highs, very short
//   4 open hat  the highs, long; the closed hat chokes it
//   5, 6 percs  the sound strikes a modelled drum (a membrane, a bar) tuned
//               to the voice's note
//   7 accident  the sound through a comb tuned to its note
//
//   voice(v, slot, rate, len, amt, gain, pan, send, f)   how voice v plays
//   hit(v, vel), measure(v)  (how loud it comes out: /glane/level)
//   take(slot, pos, dur, raise)   a sound from the ring (pos: its frame
//                            there; raise 1: heard from the microphone,
//                            to be brought to the demo's level)
//   keep(slot, path), recall(slot, path)   a slot to and from a file
//                            (/glane/took when it is there)
//   scan(slot, secs)         the outline of its first secs, 48 peaks (/glane/wave)
//   listen(on), mic(on), micgain(x), thresh(x)
//   demo(kind, vel, var)     the demo kitchen (1 door 2 lid 3 keys 4 glass
//                            5 chop 6 drip 7 cup 8 chair 9 voices)
//   demo_level(x), fx(name, x), space(x), level(x)
//
//   to the script (OSC, port 10111):
//   /glane/hit id pos t peak low mid high centroid flatness before lift mic
//                            (the levels as they came in; lift: what the
//                            detectors' input was lifted by; mic: 1 if
//                            heard from the microphone)
//   /glane/tail id left50 left150 left350 pitched freq others
//   /glane/lv t level lift
//   /glane/took slot attack_offset seconds gain peak   (gain: what a take
//                            from the microphone was raised by; peak: its
//                            peak in the slot now, 0 if not read)
//   /glane/wave slot index peak
//   /glane/level v peak envelope

Engine_Glane : CroneEngine {
	classvar <nVoices = 8, <nSlots = 32, <ringSecs = 120;
	// the peak a take from the microphone is brought to (about where the
	// demo kitchen's sounds peak), and by how much at most
	classvar <takeLevel = 0.4, <maxLift = 100;
	var ring, slots, ringFrames, slotFrames, sr, demoBus, bus, sendBus, grpE, grpD, grpV, ear, master, lua, osc,
		vSlot, vRate, vLen, vAmt, vGain, vPan, vSend, vF, openNode, openUntil = 0, demoLevel = 0.6,
		slotGen, raiseNext = 0, raiseDone = 0;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	*defs {
		var raw = { arg b, rate, len;
			PlayBuf.ar(1, b, rate * BufRateScale.ir(b), 1, 0, 0)
				* EnvGen.ar(Env([0, 1, 1, 0], [0.0008, len.max(0.01), 0.012]));
		};
		// a voice heard, or measured: a probe plays nothing and tells the
		// script how loud the voice comes out (its peak, and the peak of
		// its envelope), for the script to bring every voice to its level
		var out = { arg sig;
			var probe = \probe.ir(0);
			var dry = sig * \gain.ir(1) * \vel.ir(0.8);
			var pk = A2K.kr(Peak.ar(dry.abs));
			// (the envelope's attack near none: the roles' levels were set
			// against a measure close to the peak, a click included)
			var env = Peak.kr(A2K.kr(Amplitude.ar(dry, 0.0002, 0.06)));
			SendReply.kr(TDelay.kr(Impulse.kr(0) * probe, \mlen.ir(0.3)), '/glane/level', [\vid.ir(0), pk, env]);
			sig = Pan2.ar(dry * (1 - probe), \pan.ir(0));
			Out.ar(\out.ir(0), sig);
			Out.ar(\fx.ir(0), sig * \send.ir(0));
		};
		var mix = { arg r, role, amt; XFade2.ar(r, role, (amt * 2) - 1) };
		var demoOut = { arg sig;
			Out.ar(\out.ir(0), sig);
			Out.ar(\room.ir(0), (sig * \hear.ir(0.6)).dup);
		};
		^[
			// ------------------------------------------------------------ the ear
			SynthDef(\glane_ear, {
				var fromMic = \mic.kr(0);
				var mic = SoundIn.ar(0) * \micgain.kr(1).lag(0.1) * fromMic.lag(0.05);
				var in = mic + In.ar(\demo.ir(0));
				var run = \run.kr(1);
				var ph = Phasor.ar(0, run, 0, BufFrames.ir(\ring.ir(0)));
				// (Amplitude.kr on an audio input runs its times 64 times too fast: the
				// tails read single samples)
				var low = A2K.kr(Amplitude.ar(LPF.ar(LPF.ar(in, 200), 200), 0.001, 0.03));
				var mid = A2K.kr(Amplitude.ar(BPF.ar(in, 1500, 1.2), 0.001, 0.03));
				var high = A2K.kr(Amplitude.ar(HPF.ar(HPF.ar(in, 5000), 5000), 0.001, 0.03));
				var tot = A2K.kr(Amplitude.ar(in, 0.001, 0.03));
				// THE EAR HEARS A QUIET ROOM. A phone's microphone, with no
				// gain control of its own, often brings taps and knocks at -45
				// to -55 dBFS: under the detectors' fixed floors (the onsets',
				// the lows' rise, the pitch's), many were never heard. The
				// room's floor is the level's low (it falls at once and rises
				// slowly); what the detectors listen to is lifted until that
				// floor is at -48 dBFS, by 30 dB at most. A sound then counts
				// only if it stands out of that floor, by about 6 dB at the
				// default sensitivity (4 to 11 dB): lifted, the room's own
				// noise would be heard as sounds. The ring, and the levels
				// sent to the script, are not lifted. Only the microphone is
				// lifted: with the demo kitchen the ear is exactly as it was.
				// While the microphone is off its floor rises back towards
				// full scale, so that the ear reopens cautious (nothing
				// lifted, nothing of the room taken for a sound) and settles
				// in a fraction of a second.
				var quiet = LagUD.kr(Select.kr(fromMic, [1, tot]), 6, 0.15).max(1e-6);
				var lift = Lag.kr(Select.kr(fromMic, [1, (0.004 / quiet).clip(1, 31.6)]), fromMic * 0.5);
				var heard = in * lift;
				var chain = FFT(LocalBuf(512), heard, 0.5, 1);
				var lowL = low * lift;
				var lowOn = lowL > ((LagUD.kr(lowL, 0.06, 0.12) * 2.2) + 0.012);
				var onset = Trig1.kr(((Onsets.kr(chain, \thresh.kr(0.3), \rcomplex, 0.8, 0.05, 8, 11) + lowOn) > 0) * run, 0.05);
				var lw = DelayN.kr(tot, 0.02, 512 / SampleRate.ir);
				var w = Lag.kr(lw, 0.012).max(1e-6);
				var cen = Lag.kr(SpecCentroid.kr(chain) * lw, 0.012) / w;
				var flat = Lag.kr(SpecFlatness.kr(chain) * lw, 0.012) / w;
				var now = Sweep.kr(0, 1);
				var t0 = Latch.kr(now, onset);
				var pos = A2K.kr(Latch.ar(ph, K2A.ar(onset)));
				var id = PulseCount.kr(onset);
				var before = Latch.kr(DelayN.kr(LagUD.kr(tot, 0.002, 0.05), 0.06, 0.05), onset);
				var d1 = TDelay.kr(onset, 0.03);
				var pt = Peak.kr(tot, onset), pl = Peak.kr(low, onset), pm = Peak.kr(mid, onset), phh = Peak.kr(high, onset);
				// a sound stands out of the room if its peak over its first 30
				// ms is over the floor before it (from the microphone; anything
				// else always does)
				var stands = (pt > (Latch.kr(quiet, onset) * (\thresh.kr(0.3) * 6).clip(1.6, 3.6))).max(1 - fromMic);
				var hit = d1 * stands;
				var faint = PulseCount.kr(d1 * (1 - stands));
				var pitch = Pitch.kr(heard, 220, 60, 2000, 100, 16, 1, 0.02, 0.5);
				var hasf = Lag.kr(pitch[1], 0.12);
				// a tail is followed for 360 ms from an onset that is not inside
				// another's: the onsets in its window are counted (a jingle, a
				// chair dragged, a voice: many). From the microphone only a
				// sound that stands out of the room opens one, 30 ms after its
				// onset when that is known (its levels still read 50, 150 and
				// 350 ms after the onset), and the onsets that did not stand
				// out are not counted: the room's own noise would keep a sound
				// from its tail, or make it a crowd.
				var win = Trig1.kr(Select.kr(fromMic, [onset, hit]), 0.36);
				var start = (win - Delay1.kr(win)) > 0;
				var lead = 0.03 * fromMic;
				var idT = Latch.kr(id, start), faintT = Latch.kr(faint, start);
				var ptT = Latch.kr(pt, TDelay.kr(start, 0.03 - lead)).max(1e-6);
				var e50 = TDelay.kr(start, 0.05 - lead), e150 = TDelay.kr(start, 0.15 - lead), e350 = TDelay.kr(start, 0.35 - lead);
				var e360 = TDelay.kr(start, 0.36 - lead);
				BufWr.ar(in, \ring.ir(0), ph);
				SendReply.kr(hit, '/glane/hit', [id, pos, t0, pt, pl, pm, phh, cen, flat, before, lift, fromMic]);
				SendReply.kr(e360, '/glane/tail', [idT,
					Latch.kr(tot, e50) / ptT, Latch.kr(tot, e150) / ptT, Latch.kr(tot, e350) / ptT,
					Latch.kr(hasf, e150), Latch.kr(pitch[0], e150), (id - idT) - (faint - faintT)]);
				SendReply.kr(Impulse.kr(15), '/glane/lv', [now, A2K.kr(Amplitude.ar(in, 0.003, 0.12)), lift]);
			}),

			// the outline of a slot's first secs: read in an eighth of a
			// second, 48 peaks
			SynthDef(\glane_scan, {
				var b = \buf.ir(0), dur = 0.125;
				var sig = PlayBuf.ar(1, b, \secs.ir(1) / dur * BufRateScale.ir(b), 1, 0, 0);
				var tick = Impulse.kr(48 / dur);
				var pk = Peak.kr(sig.abs, Delay1.kr(tick));
				SendReply.kr(tick, '/glane/wave', [\slot.ir(0), PulseCount.kr(tick), pk]);
				Line.kr(0, 0, dur + 0.03, doneAction: 2);
			}),

			// the peak of a take, read in the ring before it is copied out:
			// every frame, 64 at a time (a second of sound in 16 ms; past
			// the ring's end, from its start)
			SynthDef(\glane_peak, {
				var b = \buf.ir(0), from = \from.ir(0), steps = (\n.ir(64).max(1) / 64).ceil;
				var dur = steps / SampleRate.ir;
				var i = Line.ar(0, steps, dur).floor.min(steps - 1) * 64;
				var m = Array.fill(64, { arg j; BufRd.ar(1, b, i + (from + j), 1, 1).abs }).reduce(\max);
				var done = TDelay.kr(Impulse.kr(0), dur + 0.005);
				SendReply.kr(done, '/glane/peak', [\id.ir(0), A2K.kr(Peak.ar(m))]);
				FreeSelf.kr(TDelay.kr(done, 0.01));
			}),

			// ------------------------------------------------------- the voices
			SynthDef(\glane_kick, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.4);
				var r = raw.(b, \rate.ir(1) * (1 - (0.35 * amt)), len);
				var body = LPF.ar(r, 1500 - (1000 * amt)) * EnvGen.ar(Env.perc(0.001, (len * 0.7).clip(0.05, 0.5)));
				var f = \f.ir(52) * EnvGen.ar(Env([2.6, 1], [0.06], -4));
				var sub = SinOsc.ar(f, 0.5pi) * EnvGen.ar(Env.perc(0.002, 0.36, 1, -5));
				var role = (body * 1.7) + (sub * 0.9 * amt.sqrt);
				out.(mix.(r, role, amt).softclip);
				Line.kr(0, 0, len.max(0.42) + 0.05, doneAction: 2);
			}),
			SynthDef(\glane_snare, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.3);
				var r = raw.(b, \rate.ir(1), len);
				var body = BPF.ar(r, 200 * \f.ir(1), 0.9) * 3.2;
				var grain = HPF.ar(r, 1800) * 1.5;
				var wires = BPF.ar(WhiteNoise.ar, 4200, 1.3) * EnvGen.ar(Env.perc(0.002, 0.17, 1, -4)) * 0.45 * amt;
				var role = Compander.ar(body + grain + wires, body + grain + wires, 0.12, 1, 0.4, 0.002, 0.08) * 1.9;
				out.(mix.(r, role, amt));
				Line.kr(0, 0, len.max(0.25) + 0.05, doneAction: 2);
			}),
			SynthDef(\glane_clap, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.2);
				var r = raw.(b, \rate.ir(1), len);
				var r3 = r + (DelayN.ar(r, 0.04, 0.011 * \f.ir(1)) * 0.8) + (DelayN.ar(r, 0.04, 0.023 * \f.ir(1)) * 0.65);
				var tail = BPF.ar(WhiteNoise.ar, 1600, 1.1) * EnvGen.ar(Env.perc(0.025, 0.13, 1, -4)) * 0.3 * amt;
				var role = (BPF.ar(r3, 1100, 1.4) * 2.4) + (HPF.ar(r3, 2500) * 0.9) + tail;
				out.(mix.(r, role, amt));
				Line.kr(0, 0, len.max(0.25) + 0.08, doneAction: 2);
			}),
			SynthDef(\glane_hat, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.1);
				var r = raw.(b, \rate.ir(1), len);
				var dec = 0.035 + (0.06 * (1 - amt));
				var role = ((HPF.ar(HPF.ar(r, 7000 * \f.ir(1)), 7000 * \f.ir(1)) * 2.6)
					+ (HPF.ar(WhiteNoise.ar, 8000) * EnvGen.ar(Env.perc(0.0005, 0.025)) * 0.22 * amt))
					* EnvGen.ar(Env.perc(0.0005, dec, 1, -4));
				out.(mix.(r, role, amt));
				Line.kr(0, 0, len.max(0.12) + 0.03, doneAction: 2);
			}),
			SynthDef(\glane_ohat, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.5);
				var r = raw.(b, \rate.ir(1), len);
				var role = ((HPF.ar(HPF.ar(r, 6000 * \f.ir(1)), 6000 * \f.ir(1)) * 2.4)
					+ (HPF.ar(WhiteNoise.ar, 7000) * EnvGen.ar(Env.perc(0.002, 0.42, 1, -3)) * 0.12 * amt))
					* EnvGen.ar(Env.perc(0.002, 0.45, 1, -3));
				var gate = EnvGen.kr(Env.asr(0, 1, 0.02), \gate.kr(1), doneAction: 2);
				out.(mix.(r, role, amt) * gate);
				Line.kr(0, 0, len.max(0.5) + 0.05, doneAction: 2);
			}),
			// the sound strikes a membrane (kind 0) or a bar (kind 1)
			SynthDef(\glane_perc, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.3), f = \f.ir(220);
				var r = raw.(b, \rate.ir(1), len);
				var exc = HPF.ar(r, 80) * EnvGen.ar(Env.perc(0.0005, 0.03));
				var ratios = Select.kr(\kind.ir(0), [[1, 1.594, 2.136, 2.296, 2.653], [1, 2.756, 5.404, 8.933, 13.34]]);
				var amps = Select.kr(\kind.ir(0), [[1, 0.6, 0.45, 0.3, 0.2], [1, 0.4, 0.2, 0.1, 0.05]]);
				var decs = Select.kr(\kind.ir(0), [[0.32, 0.2, 0.15, 0.12, 0.09], [0.6, 0.25, 0.12, 0.06, 0.03]]);
				var res = DynKlank.ar(`[ratios, amps, decs], exc, f) * 0.11;
				var role = res + (r * 0.25 * EnvGen.ar(Env.perc(0.0005, 0.02)));
				out.(mix.(r, role, amt).softclip);
				Line.kr(0, 0, len.max(0.7) + 0.05, doneAction: 2);
			}),
			SynthDef(\glane_odd, {
				var b = \buf.ir(0), amt = \amt.ir(0.7), len = \len.ir(0.4), f = \f.ir(330);
				var r = raw.(b, \rate.ir(1), len);
				var role = (CombC.ar(r, 0.05, 1 / f.max(30), 0.35) * 0.45) + (r * 0.5);
				out.(mix.(r, role, amt).softclip);
				Line.kr(0, 0, len.max(0.4) + 0.4, doneAction: 2);
			}),

			// ------------------------------------------------- the demo kitchen
			// each sound to the ear's input, and to the room as loud as asked
			SynthDef(\glane_d_door, {
				var v = \vel.ir(0.8), k = 1 + (0.15 * \vary.ir(0));
				var f = 68 * k * EnvGen.kr(Env([1.6, 1], [0.04], -3));
				var body = SinOsc.ar(f) * EnvGen.ar(Env.perc(0.002, 0.22, 1, -4));
				var knock = LPF.ar(WhiteNoise.ar, 420) * EnvGen.ar(Env.perc(0.001, 0.025)) * 0.9;
				var wood = Ringz.ar(Impulse.ar(0), 180 * k, 0.07) * 0.15;
				demoOut.((body + knock + wood) * v * 0.5);
				Line.kr(0, 0, 0.4, doneAction: 2);
			}),
			SynthDef(\glane_d_lid, {
				var v = \vel.ir(0.8), k = 1 + (0.08 * \vary.ir(0));
				var exc = WhiteNoise.ar * EnvGen.ar(Env.perc(0.0005, 0.004));
				var sig = Klank.ar(`[[523, 1187, 1752, 2643, 3381, 4420] * k, [1, 0.7, 0.55, 0.4, 0.3, 0.2], [0.9, 0.6, 0.5, 0.35, 0.25, 0.18]], exc);
				demoOut.(sig * v * 0.06);
				Line.kr(0, 0, 1.0, doneAction: 2);
			}),
			SynthDef(\glane_d_keys, {
				var v = \vel.ir(0.8);
				var trig = Dust.ar(70) * EnvGen.ar(Env([1, 1, 0], [0.11, 0]));
				var sig = Mix.fill(5, { arg i;
					Ringz.ar(trig * TRand.ar(0.3, 1, trig), Rand(4200, 9200), Rand(0.04, 0.12))
				});
				demoOut.(HPF.ar(sig, 3000) * v * 0.08);
				Line.kr(0, 0, 0.35, doneAction: 2);
			}),
			SynthDef(\glane_d_glass, {
				var v = \vel.ir(0.8), f = 2350 * (1 + (0.1 * \vary.ir(0)));
				var exc = Impulse.ar(0) + (HPF.ar(WhiteNoise.ar, 3000) * EnvGen.ar(Env.perc(0.0003, 0.002)) * 0.3);
				var sig = Ringz.ar(exc, [f, f * 2.71, f * 5.1], [0.5, 0.25, 0.12]) * [0.25, 0.12, 0.05];
				demoOut.(sig.sum * v * 0.5);
				Line.kr(0, 0, 0.7, doneAction: 2);
			}),
			SynthDef(\glane_d_chop, {
				var v = \vel.ir(0.8), k = 1 + (0.1 * \vary.ir(0));
				var knock = BPF.ar(WhiteNoise.ar, 900 * k, 0.6) * EnvGen.ar(Env.perc(0.0005, 0.03)) * 1.6;
				var board = Ringz.ar(Impulse.ar(0), 340 * k, 0.05) * 0.25;
				demoOut.((knock + board) * v * 0.5);
				Line.kr(0, 0, 0.2, doneAction: 2);
			}),
			SynthDef(\glane_d_drip, {
				var v = \vel.ir(0.8), k = 1 + (0.15 * \vary.ir(0));
				var f = 950 * k * EnvGen.kr(Env([1, 1.7], [0.025], 2));
				var sig = SinOsc.ar(f) * EnvGen.ar(Env.perc(0.001, 0.06, 1, -3));
				demoOut.(sig * v * 0.35);
				Line.kr(0, 0, 0.15, doneAction: 2);
			}),
			SynthDef(\glane_d_cup, {
				var v = \vel.ir(0.8), k = 1 + (0.1 * \vary.ir(0));
				var knock = LPF.ar(WhiteNoise.ar, 2400) * EnvGen.ar(Env.perc(0.0005, 0.012)) * 0.8;
				var ring = Ringz.ar(Impulse.ar(0), [620, 1540] * k, [0.09, 0.05]).sum * 0.12;
				demoOut.((knock + ring) * v * 0.5);
				Line.kr(0, 0, 0.25, doneAction: 2);
			}),
			// a chair dragged: slow to start, noisy, not a clean hit
			SynthDef(\glane_d_chair, {
				var v = \vel.ir(0.8);
				var env = EnvGen.ar(Env([0, 1, 0.8, 0], [0.12, 0.35, 0.15], [2, 0, -3]));
				var sig = BPF.ar(WhiteNoise.ar, XLine.kr(1300, 2600, 0.6), 0.25) * (1 + (LFNoise1.kr(30) * 0.5));
				demoOut.(sig * env * v * 0.35);
				Line.kr(0, 0, 0.7, doneAction: 2);
			}),
			// voices in the next room: a pitched buzz through moving vowels
			SynthDef(\glane_d_voice, {
				var v = \vel.ir(0.8), f0 = 135 * (1 + (0.25 * \vary.ir(0)));
				var syl = LFPulse.kr(5.3, 0, 0.6).lag(0.03);
				var pitch = f0 * (1 + (LFNoise1.kr(3) * 0.08));
				var src = Blip.ar(pitch, 30);
				var f1 = LFNoise0.kr(5.3).range(350, 800).lag(0.02), f2 = LFNoise0.kr(5.3).range(1000, 2200).lag(0.02);
				var sig = (BPF.ar(src, f1, 0.12) * 2) + BPF.ar(src, f2, 0.1);
				var env = EnvGen.ar(Env([0, 1, 1, 0], [0.05, 1.1, 0.1]));
				demoOut.(sig * syl * env * v * 0.5);
				Line.kr(0, 0, 1.3, doneAction: 2);
			}),

			// ------------------------------------------------------- the master
			SynthDef(\glane_master, {
				var sig = In.ar(\in.kr(0), 2);
				var snd = In.ar(\sendIn.kr(0), 2);
				var dt = \dtime.kr(0.3).lag(0.3).clip(0.02, 2.4);
				var fb = LocalIn.ar(2);
				var wet = DelayC.ar(snd, 2.5, dt) + DelayC.ar(fb, 2.5, (dt - ControlDur.ir).max(0));
				var comp = \comp.kr(0.35).lag(0.1).clip(0, 1);
				var drive = \drive.kr(0).lag(0.1).clip(0, 1);
				var thresh, slope, makeup, hot, verb;
				wet = LPF.ar(HPF.ar(wet, 150), \dtone.kr(3400).lag(0.1).clip(300, 18000));
				LocalOut.ar(([wet[1], wet[0]] * \dfb.kr(0.35).clip(0, 0.95)).softclip);
				sig = sig + wet;
				sig = BLowShelf.ar(sig, 120, 1, \bass.kr(0).lag(0.1).clip(-15, 15));
				sig = BHiShelf.ar(sig, 5000, 1, \treble.kr(0).lag(0.1).clip(-15, 15));
				thresh = (-30 * comp).dbamp;
				slope = 1 / (1 + (5 * comp));
				makeup = thresh.pow((slope - 1) * 0.6);
				sig = Compander.ar(sig, sig[0].abs.max(sig[1].abs), thresh, 1, slope, 0.006, 0.1) * makeup;
				hot = 1 + (6 * drive);
				sig = (sig * (1 - drive)) + (((sig * hot).tanh / hot.sqrt) * drive);
				verb = FreeVerb2.ar(sig[0], sig[1], 1, \room.kr(0.45).clip(0, 1), \damp.kr(0.4).clip(0, 1));
				sig = sig + (verb * \space.kr(0.1));
				// the trim: grooves measured RMS 0.12-0.15 with peaks at the limiter
				// before it
				sig = Limiter.ar(LeakDC.ar(sig) * \level.kr(1).lag(0.1) * 0.78, 0.95, 0.01);
				Out.ar(\out.kr(0), sig);
			})
		]
	}

	alloc {
		var s = context.server;
		Engine_Glane.defs.do(_.add);
		sr = s.sampleRate ? 48000;
		ringFrames = (ringSecs * sr).asInteger;
		slotFrames = sr.asInteger;
		ring = Buffer.alloc(s, ringFrames, 1);
		slots = Array.fill(nSlots, { Buffer.alloc(s, slotFrames, 1) });
		slotGen = Array.fill(nSlots, 0);
		s.sync;
		bus = Bus.audio(s, 2);
		sendBus = Bus.audio(s, 2);
		demoBus = Bus.audio(s, 1);
		grpD = Group.head(context.xg);
		ear = Synth.after(grpD, \glane_ear, [\demo, demoBus, \ring, ring]);
		grpV = Group.after(ear);
		master = Synth.tail(context.xg, \glane_master, [\in, bus, \sendIn, sendBus, \out, context.out_b]);
		vSlot = Array.fill(nVoices, { arg i; i * 4 });
		vRate = Array.fill(nVoices, 1);
		vLen = Array.fill(nVoices, 0.4);
		vAmt = Array.fill(nVoices, 0.7);
		vGain = Array.fill(nVoices, 0.8);
		vPan = Array.fill(nVoices, 0);
		vSend = Array.fill(nVoices, 0);
		vF = [52, 1, 1, 1, 1, 220, 440, 330];
		lua = NetAddr("127.0.0.1", 10111);
		osc = [
			OSCFunc({ arg msg; lua.sendMsg('/glane/hit', *msg[3..]) }, '/glane/hit'),
			OSCFunc({ arg msg; lua.sendMsg('/glane/tail', *msg[3..]) }, '/glane/tail'),
			OSCFunc({ arg msg; lua.sendMsg('/glane/lv', *msg[3..]) }, '/glane/lv'),
			OSCFunc({ arg msg; lua.sendMsg('/glane/wave', *msg[3..]) }, '/glane/wave'),
			OSCFunc({ arg msg; lua.sendMsg('/glane/level', *msg[3..]) }, '/glane/level')
		];

		this.addCommand("voice", "iifffffff", { arg msg;
			var v = msg[1].asInteger;
			if (v >= 0 and: { v < nVoices }) {
				vSlot[v] = msg[2].asInteger.clip(0, nSlots - 1);
				vRate[v] = msg[3].clip(0.125, 8);
				vLen[v] = msg[4].clip(0.01, 1);
				vAmt[v] = msg[5].clip(0, 1);
				vGain[v] = msg[6].clip(0, 4);
				vPan[v] = msg[7].clip(-1, 1);
				vSend[v] = msg[8].clip(0, 1);
				vF[v] = msg[9].clip(0.1, 8000);
			};
		});

		// how loud voice v comes out as it is set, at full velocity and no
		// gain (/glane/level v peak envelope)
		this.addCommand("measure", "i", { arg msg;
			var v = msg[1].asInteger;
			var defs = [\glane_kick, \glane_snare, \glane_clap, \glane_hat, \glane_ohat, \glane_perc, \glane_perc, \glane_odd];
			if (v >= 0 and: { v < nVoices }) {
				Synth.tail(grpV, defs[v], [\buf, slots[vSlot[v]], \rate, vRate[v], \len, vLen[v],
					\amt, vAmt[v], \vel, 1, \gain, 1, \f, vF[v], \kind, (v == 6).if(1, 0),
					\out, bus, \fx, sendBus, \probe, 1, \vid, v, \mlen, vLen[v].clip(0.05, 0.4) + 0.02]);
			};
		});

		this.addCommand("hit", "if", { arg msg;
			var v = msg[1].asInteger, vel = msg[2].clip(0, 1.5);
			var defs = [\glane_kick, \glane_snare, \glane_clap, \glane_hat, \glane_ohat, \glane_perc, \glane_perc, \glane_odd];
			var node;
			if (v >= 0 and: { v < nVoices }) {
				// a closed hat (or a new open one) chokes the open hat
				if ((v == 3 or: { v == 4 }) and: { openNode.notNil } and: { SystemClock.seconds < openUntil }) {
					openNode.set(\gate, 0);
					openNode = nil;
				};
				node = Synth.tail(grpV, defs[v], [\buf, slots[vSlot[v]], \rate, vRate[v], \len, vLen[v],
					\amt, vAmt[v], \vel, vel, \gain, vGain[v], \pan, vPan[v], \send, vSend[v], \f, vF[v],
					\kind, (v == 6).if(1, 0), \out, bus, \fx, sendBus]);
				if (v == 4) { openNode = node; openUntil = SystemClock.seconds + vLen[v].max(0.5) };
			};
		});

		// a sound from the ring into a slot: its attack found in the 30 ms
		// before the onset (the detector hears it a little late).
		// A sound heard from the microphone (raise 1) is brought to the demo
		// kitchen's level as it is copied: to takeLevel at its peak, by
		// maxLift at most, never down. A phone's microphone gives takes far
		// under the demo's, and a voice's gain only makes up 12 dB: a quiet
		// take stayed quiet. Its peak is read in the ring first, one take at
		// a time (a build takes up to 32 sounds at once, and each reading
		// reads its whole take on the server), then the slot is written and
		// scaled at once: a voice playing it hears it change once, already
		// raised. A newer take for the same slot makes a waiting one moot.
		this.addCommand("take", "iffi", { arg msg;
			var slot = msg[1].asInteger.clip(0, nSlots - 1), pos = msg[2].asInteger, dur = msg[3].clip(0.02, 1);
			var raise = msg[4].asInteger > 0;
			var back = (0.03 * sr).asInteger, look = (0.042 * sr).asInteger;
			var from = (pos - back).wrap(0, ringFrames);
			var gen = 0;
			// the copy is done by the server in its own time: the script
			// hears /glane/took once it is
			var copy = { arg attack;
				var turn = 0;
				if (raise) { turn = raiseNext; raiseNext = raiseNext + 1 };
				Routine.run({
					var n = (dur * sr).asInteger.min(slotFrames), a = attack.wrap(0, ringFrames), first;
					var g = 1, peak = 0, t0 = Main.elapsedTime, moot = false;
					if (raise) {
						while { (raiseDone < turn) and: { Main.elapsedTime - t0 < 8 } } { 0.01.wait };
						moot = gen != slotGen[slot];
						if (moot.not) { peak = this.peakOf(ring, a, n) ? 0 };
						raiseDone = raiseDone.max(turn + 1);
						if (peak > 1e-6) {
							g = (takeLevel / peak).clip(1, maxLift);
							if (g <= 1.06) { g = 1 };
						};
						moot = gen != slotGen[slot];
					};
					if (moot.not) {
						slots[slot].fill(0, slotFrames, 0);
						if (a + n <= ringFrames) {
							ring.copyData(slots[slot], 0, a, n);
						} {
							first = ringFrames - a;
							ring.copyData(slots[slot], 0, a, first);
							ring.copyData(slots[slot], first, 0, n - first);
						};
						if (g > 1) { slots[slot].normalize(peak * g) };
						context.server.sync;
						lua.sendMsg('/glane/took', slot, (attack - pos) / sr, n / sr, g, peak * g);
					};
				}, clock: SystemClock);
			};
			slotGen[slot] = slotGen[slot] + 1;
			gen = slotGen[slot];
			if (from + look <= ringFrames) {
				ring.getn(from, look, { arg vals;
					var m = 0, i = 0;
					vals.do({ arg x; m = m.max(x.abs) });
					i = vals.detectIndex({ arg x; x.abs >= (m * 0.25) }) ? back;
					copy.(from + i - (0.001 * sr).asInteger);
				});
			} {
				copy.(pos - (0.012 * sr).asInteger);
			};
		});

		this.addCommand("keep", "is", { arg msg;
			var slot = msg[1].asInteger.clip(0, nSlots - 1);
			slots[slot].write(msg[2].asString, "wav", "int16");
		});
		this.addCommand("recall", "is", { arg msg;
			var slot = msg[1].asInteger.clip(0, nSlots - 1), path = msg[2].asString;
			// (a take still waiting for this slot is moot)
			slotGen[slot] = slotGen[slot] + 1;
			Routine.run({
				slots[slot].fill(0, slotFrames, 0);
				slots[slot].read(path, 0, slotFrames, 0);
				context.server.sync;
				lua.sendMsg('/glane/took', slot, 0, slotFrames / sr, 1, 0);
			}, clock: SystemClock);
		});
		this.addCommand("scan", "if", { arg msg;
			var slot = msg[1].asInteger.clip(0, nSlots - 1);
			Synth.tail(grpV, \glane_scan, [\buf, slots[slot], \slot, slot, \secs, msg[2].clip(0.01, 1)]);
		});

		this.addCommand("listen", "i", { arg msg; ear.set(\run, msg[1].clip(0, 1)) });
		this.addCommand("mic", "i", { arg msg; ear.set(\mic, msg[1].clip(0, 1)) });
		this.addCommand("micgain", "f", { arg msg; ear.set(\micgain, msg[1].clip(0, 16)) });
		this.addCommand("thresh", "f", { arg msg; ear.set(\thresh, msg[1].clip(0.01, 2)) });

		this.addCommand("demo", "iff", { arg msg;
			var k = msg[1].asInteger.clip(1, 9), vel = msg[2].clip(0, 1.5), var_ = msg[3].clip(-1, 1);
			var def = [\glane_d_door, \glane_d_lid, \glane_d_keys, \glane_d_glass, \glane_d_chop,
				\glane_d_drip, \glane_d_cup, \glane_d_chair, \glane_d_voice][k - 1];
			Synth.tail(grpD, def, [\out, demoBus, \room, bus, \hear, demoLevel, \vel, vel, \vary, var_]);
		});
		this.addCommand("demo_level", "f", { arg msg; demoLevel = msg[1].clip(0, 2) });

		this.addCommand("fx", "sf", { arg msg;
			var k = msg[1].asSymbol;
			if ([\dtime, \dfb, \dtone, \room, \damp, \bass, \treble, \comp, \drive].includes(k)) {
				master.set(k, msg[2]);
			};
		});
		this.addCommand("space", "f", { arg msg; master.set(\space, msg[1].clip(0, 1)) });
		this.addCommand("level", "f", { arg msg; master.set(\level, msg[1].clip(0, 2)) });
	}

	// the peak of n frames of buf from frame from (past its end, from its
	// start), read on the server. Called from a Routine; answers it, or nil
	// if no answer came.
	peakOf { arg buf, from, n;
		var id = UniqueID.next, peak, t0 = Main.elapsedTime, f;
		f = OSCFunc({ arg msg; if (msg[3].asInteger == id) { peak = msg[4] } }, '/glane/peak');
		Synth.tail(grpV, \glane_peak, [\buf, buf, \from, from, \n, n, \id, id]);
		while { peak.isNil and: { Main.elapsedTime - t0 < 3 } } { 0.01.wait };
		f.free;
		^peak
	}

	free {
		if (osc.notNil) { osc.do(_.free); osc = nil };
		if (master.notNil) { master.free; master = nil };
		if (ear.notNil) { ear.free; ear = nil };
		if (grpV.notNil) { grpV.free; grpV = nil };
		if (grpD.notNil) { grpD.free; grpD = nil };
		[bus, sendBus, demoBus].do({ arg b; if (b.notNil) { b.free } });
		if (ring.notNil) { ring.free; ring = nil };
		if (slots.notNil) { slots.do({ arg b; if (b.notNil) { b.free } }); slots = nil };
	}
}
