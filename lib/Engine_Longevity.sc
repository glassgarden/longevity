// Engine_Longevity
// a one-band parametric EQ with tilt, around a 2nd-order (-12 dB/octave) state-variable core,
// after the signal flow of an analogue SVF EQ pedal. True stereo: one core per side.
//
//   in -> input stage -> SVF core (FREQ, Q) -+- LP --- a(TILT) --+
//                                            +- BP --- w(GAIN) --+-> zener soft clip -> VOL -> out
//                                            +- HP --- b(TILT) --+
//
// The three outputs share one pair of poles, as a state-variable filter's do. The mixer's weights
// are fixed resistors, as in a plain analogue mixer: LP and HP by TILT (CCW: low pass only, CW:
// high pass only, noon: both, so the notch between them moves off FREQ as you tilt), and the
// band pass, at its raw level (its peak is Q), by GAIN: CCW none (a notch), noon 0.4, which
// cancels the core's damping at Q noon, so all three knobs at noon are flat. The band pass weight
// doesn't follow Q, so Q sets how strong the whole EQ is: below noon GAIN noon is a broad dip,
// above it a peak, and the resonance falls at 6 dB/octave past FREQ (the spec sheet's curves).
// It's also why self-oscillation is heard at every GAIN but fully CCW.
//
// SuperCollider can't close a one-sample nonlinear loop, so the core is a biquad (SOS) per output,
// with the coefficients of a bilinear-transformed SVF computed at control rate. Self-oscillation:
// Q past 3 o'clock makes the damping negative, so the poles leave the unit circle and the core
// rings up on its own. What holds it (an OTA's and zener's job in the pedal) is extra damping in
// proportion to the core's energy, fed back one block late through LocalIn: the oscillation
// settles where the two meet, and a loud input pushes it aside. See *eq.
//
// All controls take the values of the Lua params as they are (knobs 0..1, options 1-based), so
// the script, the v1 fx mod and the fx rack can all send them unconverted. The Lua side
// (lib/longevity_engine.lua) mirrors the knob laws below for the screen: keep them in step.
//
// commands:
//   freq f       0..1 FREQ knob: 8 Hz .. 6 kHz, 2 kHz at 2 o'clock (8 * 750 ** sqrt(k))
//   q f          0..1 Q knob: Q 0.5 .. 2.5 at noon .. infinite at 0.8 (3 o'clock), self-oscillation past it
//   gain f       0..1 GAIN: band pass weight 0 (notch) .. 0.4 at noon (flat at Q noon) .. +18 dB more
//   tilt f       0..1 TILT: 0 low pass, 0.5 flat, 1 high pass
//   vol f        0..1 VOL: unity at 0.7 (2 o'clock), +6 dB at 1
//   exp f        0..1 expression pedal, summed with FREQ: exp * exp_range octaves
//   exp_range f  -8..8 octaves at full expression
//   mod_src i    FREQ modulation: 1 off, 2 lfo, 3 envelope, 4 crow (cv_f), 5 midi (cv_f)
//   mod_depth f  -8..8 octaves for the lfo and envelope
//   mod_rate f   lfo rate in Hz
//   cv_f f       volts, 1 V/octave (sources 4 and 5)
//   cv_q f       volts added to Q, 1 V = 0.1 of the knob
//   input i      input stage: 1 pad -6 dB, 2 normal, 3 boost +6 dB, 4 hot +12 dB (into an OTA-ish tanh)
//   noise f      0..1 hiss and clicks, rising as FREQ goes past 2 kHz
//   field i      1 mono (L+R in, the same out of both), 2 stereo (a core per side), 3 mono > stereo
//   spread f     0..12 semitones between the two sides' FREQ (stereo and mono > stereo)
//   bypass i     0/1 true bypass (short crossfade to the input, routed like the field)
//   send_a f, send_b f   0..1 to the fx mod's ~sendA / ~sendB (post-volume, includes bypass)
//
// polls: longevity_freq (left core's frequency in Hz, with its modulation), longevity_osc (left
//        core's energy, 0..~0.5 while it sings), longevity_level (left output level)

Engine_Longevity : CroneEngine {
	var synth;
	var buses;
	var sinkBus; // owned fallback for the sends when the fx mod isn't there

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	// the knob laws, mirrored in lib/longevity_engine.lua
	*freqHz { arg k; ^8 * (750 ** k.clip(0, 1).sqrt) }
	// GAIN: the raw band pass weight. 0.4 * (2k)^2 below noon (0 = notch), +36 dB per knob above it
	*gainW { arg k; var kc = k.clip(0, 1); ^0.4 * (((kc < 0.5) * (2 * kc).squared) + ((kc >= 0.5) * ((kc - 0.5) * 36).dbamp)) }
	// TILT: the low and high pass weights, both 1 at noon
	*tiltA { arg k; ^(2 * (1 - k.clip(0, 1))).min(1).squared }
	*tiltB { arg k; ^(2 * k.clip(0, 1)).min(1).squared }
	*volAmp { arg k; ^(k.clip(0, 1) / 0.7).squared }
	// Q: damping (1/Q) from the knob. 2 at 0, 0.4 at noon, 0 at 0.8; past it, negative, down to
	// -g, where g keeps the growth rate (g * w / 2) under 400/s so the energy loop can hold it
	*damping { arg k, hz;
		var kc = k.clip(0, 1);
		var g = (800 / (2pi * hz)).min(0.15);
		// the exponent puts noon at exactly 0.4 (Q 2.5), the GAIN noon weight: flat
		^(2 * ((1 - (kc / 0.8)).max(0) ** (0.2.log / 0.375.log))) - (g * ((kc - 0.8) / 0.2).max(0))
	}

	// one side: a state-variable core as three biquads with shared poles.
	// x: input, hz: frequency (kr), d: the knob's damping (kr), e: last block's energy (kr),
	// ta, tb, w: the tilt and gain weights. Returns [out, energy (ar)]
	*core { arg x, hz, d, e, ta, tb, w;
		var sr = SampleRate.ir;
		var w0 = (2pi * hz / sr).clip(1e-5, 2.9);
		var cs = cos(w0), sn = sin(w0);
		// the OTA/zener's grip on a loud core: damping grows with the energy, so self-oscillation
		// settles at sqrt(-d / k) (about 0.5 at the top of the knob) and resonances compress
		var g = (800 / (2pi * hz)).min(0.15);
		var dEff = d + (4 * g * e.squared);
		var alpha = sn * dEff * 0.5;
		var a0r = (1 + alpha).reciprocal;
		var b1 = 2 * cs * a0r, b2 = (alpha - 1) * a0r; // SOS: y = a0 x + a1 x1 + a2 x2 + b1 y1 + b2 y2
		// numerators (RBJ, bilinear): LP, HP, and the raw band pass (peak Q, like LP's)
		var lk = (1 - cs) * 0.5 * a0r, hk = (1 + cs) * 0.5 * a0r, bk = sn * 0.5 * a0r;
		var out = SOS.ar(x,
			(ta * lk) + (tb * hk) + (w * bk),
			2 * ((ta * lk) - (tb * hk)),
			(ta * lk) + (tb * hk) - (w * bk),
			b1, b2);
		// the core's state, as LP and BP: in quadrature while it sings, so their length is its
		// amplitude without ripple
		var lp = SOS.ar(x, lk, 2 * lk, lk, b1, b2);
		var bp = SOS.ar(x, bk, 0, bk.neg, b1, b2);
		^[out, (lp.squared + bp.squared).sqrt]
	}

	// the whole pedal, shared by this engine and the fx mod effect (FxLongevity). It makes its own
	// named controls (see the commands above, minus bypass and the sends); the caller gives the
	// raw inputs and bypass (smoothed, or a constant) and gets back
	// (out: stereo array, freq: Hz, osc: energy, level: output level), all of the left side.
	// One LocalIn: call it once per SynthDef.
	*eq { arg rawL, rawR, bypass = 0;
		var freq = \freq.kr(0.5), q = \q.kr(0.35), gain = \gain.kr(0.65), tilt = \tilt.kr(0.5);
		var vol = \vol.kr(0.7), exp = \exp.kr(0), expRange = \exp_range.kr(4);
		var fSrc = \mod_src.kr(1), fDepth = \mod_depth.kr(2), fRate = \mod_rate.kr(0.5);
		var fCv = \cv_f.kr(0), qCv = \cv_q.kr(0);
		var input = \input.kr(2), noise = \noise.kr(0.25), field = \field.kr(2), spread = \spread.kr(0);

		var mode = field.round - 1;                       // 0 mono, 1 stereo, 2 mono > stereo
		var sep = BinaryOpUGen('==', mode, 1).lag(0.05);  // inputs kept apart
		var indep = (mode > 0).lag(0.05);                 // the right side has its own core
		var sum = rawL + rawR;
		var dry = [(sum * (1 - sep)) + (rawL * sep), (sum * (1 - sep)) + (rawR * sep)];
		var drive = Select.kr((input.round - 1).clip(0, 3), [-6, 0, 6, 12]).lag(0.05).dbamp;

		// FREQ: knob, expression and modulation, summed in octaves
		var env = ((Amplitude.kr(sum, 0.005, 0.12).max(1e-6).ampdb + 48) / 42).clip(0, 1);
		var mod = Select.kr((fSrc.round - 1).clip(0, 4), [
			DC.kr(0), SinOsc.kr(fRate) * fDepth.lag(0.05), env * fDepth.lag(0.05), Lag.kr(fCv, 0.005), Lag.kr(fCv, 0.005)
		]);
		var oct = Lag.kr(log2(this.freqHz(freq)), 0.03) + (exp.lag(0.03) * expRange.lag(0.05)) + mod;
		var spreadOct = spread.lag(0.05) / 24 * indep;    // half each way, in octaves
		var hzs = [-1, 1].collect { arg side;
			(2 ** (oct + (side * spreadOct))).clip(2, (SampleRate.ir * 0.45).min(20000))
		};
		var qK = q.lag(0.05) + (Lag.kr(qCv, 0.005) * 0.1);
		var ta = this.tiltA(tilt).lag(0.05), tb = this.tiltB(tilt).lag(0.05);
		var w = this.gainW(gain).lag(0.05);

		// hiss and the odd click past 2 kHz (the expo converter and OTAs at high current), into
		// the core, so the filter shapes them
		var hot = hzs.collect { arg hz; (log2(hz / 2000) / 2).clip(0, 1) * noise.lag(0.1) };
		var e = LocalIn.kr(2);
		var cores = 2.collect { arg i;
			// the input stage: a gentle tanh (an OTA's input pair), clean at playing levels
			var x = (dry[i] * drive * 0.5).tanh * 2;
			// a circuit is never silent: the -100 dB floor is what self-oscillation starts from
			x = x + (PinkNoise.ar(0.01) * hot[i]) + (Dust.ar(hot[i] * 2) * 0.03 * hot[i]) + WhiteNoise.ar(1e-5);
			this.core(x, hzs[i], this.damping(qK, hzs[i]), e[i], ta, tb, w)
		};
		var energy = cores.collect { arg cr; Amplitude.kr(cr[1], 0.001, 0.01) };
		var zener = { arg y; (y * 0.8).softclip * 1.25 };     // linear to 0.625, never past 1.25
		var outL, outR, final, amp;
		LocalOut.kr(energy);

		amp = this.volAmp(vol).lag(0.05);
		// DC out first: the zener is the last thing before VOL, so its ceiling holds
		outL = zener.(LeakDC.ar(cores[0][0], 0.9995)) * amp;
		outR = zener.(LeakDC.ar(cores[1][0], 0.9995)) * amp;
		outR = (outL * (1 - indep)) + (outR * indep);
		final = ([outL, outR] * (1 - bypass)) + (dry * bypass);
		^(
			out: final,
			freq: hzs[0],
			osc: energy[0],
			level: Amplitude.kr(outL, 0.01, 0.15)
		)
	}

	*synthDef {
		^SynthDef(\longevity_eq, {
			arg inL = 0, inR = 1, out = 0,
			busFreq = 0, busOsc = 1, busLevel = 2,
			bypass = 0, sendABus = 0, sendBBus = 0, sendA = 0, sendB = 0;
			var r = this.eq(In.ar(inL), In.ar(inR), bypass.lag(0.02));
			Out.kr(busFreq, r[\freq]);
			Out.kr(busOsc, r[\osc]);
			Out.kr(busLevel, r[\level]);
			Out.ar(out, r[\out]);
			// the final output also feeds the fx mod sends (post-volume, like a pedal into the next one)
			Out.ar(sendABus, r[\out] * sendA.lag(0.05));
			Out.ar(sendBBus, r[\out] * sendB.lag(0.05));
		});
	}

	alloc {
		var sendBusA, sendBusB;
		buses = Array.fill(3, { Bus.control(context.server, 1) });
		// fx mod's global stereo send buses (sixolet/fx makes them at startup, the
		// sonocircuit fork at script_pre_init, before engine load)
		sendBusA = ~sendA;
		sendBusB = ~sendB;
		if(sendBusA.isNil or: { sendBusB.isNil }) {
			sinkBus = Bus.audio(context.server, 2);
			sendBusA = sendBusA ? sinkBus;
			sendBusB = sendBusB ? sinkBus;
			"Engine_Longevity: fx mod send buses not found; sends are silent".postln;
		};
		this.class.synthDef.send(context.server);
		context.server.sync;

		synth = Synth.new(\longevity_eq, [
			\inL, context.in_b[0].index,
			\inR, context.in_b[1].index,
			\out, context.out_b.index,
			\busFreq, buses[0].index,
			\busOsc, buses[1].index,
			\busLevel, buses[2].index,
			\sendABus, sendBusA.index,
			\sendBBus, sendBusB.index
		], context.xg);

		[
			[\freq, 0, 1], [\q, 0, 1], [\gain, 0, 1], [\tilt, 0, 1], [\vol, 0, 1], [\exp, 0, 1],
			[\exp_range, -8, 8], [\mod_depth, -8, 8], [\mod_rate, 0.01, 20], [\cv_f, -10, 10],
			[\cv_q, -10, 10], [\noise, 0, 1], [\spread, 0, 12]
		].do { arg spec;
			var name = spec[0], lo = spec[1], hi = spec[2];
			this.addCommand(name, "f", { arg msg; synth.set(name, msg[1].clip(lo, hi)) });
		};
		[[\mod_src, 1, 5], [\input, 1, 4], [\field, 1, 3], [\bypass, 0, 1]].do { arg spec;
			var name = spec[0], lo = spec[1], hi = spec[2];
			this.addCommand(name, "i", { arg msg; synth.set(name, msg[1].clip(lo, hi)) });
		};
		this.addCommand(\send_a, "f", { arg msg; synth.set(\sendA, msg[1].clip(0, 1)) });
		this.addCommand(\send_b, "f", { arg msg; synth.set(\sendB, msg[1].clip(0, 1)) });

		this.addPoll(\longevity_freq, { buses[0].getSynchronous });
		this.addPoll(\longevity_osc, { buses[1].getSynchronous });
		this.addPoll(\longevity_level, { buses[2].getSynchronous });
	}

	free {
		if(synth.notNil) { synth.free; synth = nil };
		if(buses.notNil) { buses.do(_.free); buses = nil };
		if(sinkBus.notNil) { sinkBus.free; sinkBus = nil };
	}
}
