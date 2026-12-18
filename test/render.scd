// usage: sclang -l lang.yaml render.scd <outdir> <name> <source> [key value ...]
// NRT-renders \longevity_eq for 4 s to <outdir>/<name>.wav: outputs L, R, and the left input
// (the dry source) as a third channel, for transfer-function measurements.
// source: noise  white noise at -32 dBFS rms in both inputs (independent L and R)
//         quiet  silence but for one tiny click at 0.05 s (self-oscillation must start on its own)
//         pluck  a plucked 110 Hz saw in both inputs, 2 per second, peaks about 0.35
//         left   a pulsed 440 Hz tone in the left input only
//         loud   white noise at -10 dBFS rms (the core under a hot signal)
// key value: a control set at the start; key@t value: set at t seconds (e.g. cv_f@2 1)
var dir = thisProcess.argv[0];
var name = thisProcess.argv[1] ? "out";
var source = thisProcess.argv[2] ? "noise";
var pairs = thisProcess.argv.drop(3).clump(2);
var def = Engine_Longevity.synthDef;
var src = SynthDef(\src, { arg out = 10, kind = 0;
	var nz = [WhiteNoise.ar, WhiteNoise.ar] * 0.025 * 1.732;           // rms -32 dBFS
	var click = DelayN.ar(Impulse.ar(0), 0.1, 0.05) * 0.001;
	var env = Decay2.ar(Impulse.ar(2.0), 0.005, 0.4);
	var pluck = LPF.ar(Saw.ar(110), 2500) * (0.05 + (env * 0.3));
	var tone = SinOsc.ar(440) * Decay2.ar(Impulse.ar(1.0), 0.01, 0.4) * 0.4;
	var sig = Select.ar(kind, [nz, [click, click], [pluck, pluck], [tone, DC.ar(0)], nz * 7.1]);
	Out.ar(out, sig);
	Out.ar(2, sig[0]); // the dry source on the third output
});
var kinds = (noise: 0, quiet: 1, pluck: 2, left: 3, loud: 4);
var start = [], later = [];
var score, opts, ddir = dir +/+ name ++ "_defs";
pairs.do { arg kv;
	var k = kv[0].asString, v = kv[1].asFloat, at = k.find("@");
	if(at.isNil) { start = start ++ [k.asSymbol, v] } {
		later = later.add([k.copyToEnd(at + 1).asFloat, ['/n_set', 1001, k.copyRange(0, at - 1).asSymbol, v]])
	};
};
File.mkdir(ddir); // each render its own defs, so renders can run side by side
def.writeDefFile(ddir); src.writeDefFile(ddir);
score = Score([
	[0.0, ['/d_load', ddir +/+ "longevity_eq.scsyndef"]],
	[0.0, ['/d_load', ddir +/+ "src.scsyndef"]],
	[0.01, ['/s_new', \src, 1000, 0, 0, \out, 10, \kind, kinds[source.asSymbol] ? 0]],
	[0.01, ['/s_new', \longevity_eq, 1001, 3, 1000, \inL, 10, \inR, 11, \out, 0] ++ start]
] ++ later ++ [[4.0, ['/c_get', 0]]]);
opts = ServerOptions.new.numOutputBusChannels_(3).numInputBusChannels_(2).sampleRate_(48000);
score.recordNRT(dir +/+ name ++ ".osc", dir +/+ name ++ ".wav", nil, 48000, "WAV", "float", opts, "", 4,
	{ "RENDER DONE".postln; 0.exit });
