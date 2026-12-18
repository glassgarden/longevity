// usage: sclang -l lang.yaml fx.scd <outdir> <fork|original>
// Checks FxLongevity against an fx framework compiled beside it (no audio server needed):
// it registered with FxSetup, the slots build the right nodes in the right groups for that
// framework variant, /set reaches the synth, and values are stored. Then NRT-renders the
// \fxLongevity synthdef on a 440 Hz pulsed tone (a peak at 1 kHz, then FREQ swept down at 2 s) to <outdir>/fx.wav.
var dir = thisProcess.argv[0];
var variant = thisProcess.argv[1] ? "fork";
var fails = 0;
var check = { arg what, ok; ("% %".format(if(ok) { "OK  " } { "FAIL" }, what)).postln; if(ok.not) { fails = fails + 1 } };
var fx, def, src, score, opts, tele;

fork {
	// the fork has no getter for the plugin list
	fx = FxSetup.classVars[FxSetup.classVarNames.indexOf(\plugins)].detect { arg p; p.class == FxLongevity };
	check.("registered with FxSetup (" ++ variant ++ ")", fx.notNil);
	if(variant == "fork") { FxSetup.alloc };
	FxSetup.dynamicInit;
	0.2.wait;

	fx.handleSlot(\insert);
	check.("insert: effect in the insert group", fx.syn.notNil and: { fx.syn.group == FxSetup.insertGroup });
	check.("insert: replacer " ++ fx.replacer.tryPerform(\defName), fx.replacer.notNil and: {
		fx.replacer.defName.asString == if(variant == "fork") { "FxReplacer" } { "replacer" } });

	fx.handleSlot(\sendA);
	check.("send a: replacer freed", fx.replacer.isNil);
	check.("send a: effect in the send group", fx.syn.notNil and: {
		fx.syn.group == if(variant == "fork") { FxSetup.sendGroup } { FxSetup.sendAGroup } });
	fx.handleSlot(\sendB);
	check.("send b: effect in the send group", fx.syn.notNil and: {
		fx.syn.group == if(variant == "fork") { FxSetup.sendGroup } { FxSetup.sendBGroup } });

	NetAddr.localAddr.sendMsg("/fx_longevity/set", "freq", 0.6);
	NetAddr.localAddr.sendMsg("/fx_longevity/slot", "none");
	0.3.wait;
	check.("/set stores freq", fx.params[\freq].equalWithPrecision(0.6, 1e-6));
	check.("/slot none frees the effect", fx.syn.isNil and: { fx.slot == \none });

	// the effect alone, full wet, on a pulsed 440 Hz tone
	def = SynthDescLib.global[\fxLongevity].def;
	check.("synthdef \\fxLongevity added", def.notNil);
	check.("telemetry: SendReply and a tele control in the def",
		def.children.any { arg u; u.isKindOf(SendReply) } and: { SynthDescLib.global[\fxLongevity].controlNames.includes(\tele) });
	// the relay: a reply from the server comes out at matron's port as /fx_longevity/tele
	thisProcess.openUDPPort(10111);
	tele = nil;
	OSCFunc({ arg msg; tele = msg }, '/fx_longevity/tele', recvPort: 10111);
	NetAddr.localAddr.sendMsg('/longevity_tele', 1001, -1, 1000.0, 0.3, 0.1);
	0.3.wait;
	check.("telemetry relayed to matron: " ++ tele, tele.notNil and: { tele[1] == 1000.0 and: { tele[3].equalWithPrecision(0.1, 1e-6) } });
	src = SynthDef(\src, { arg out = 4;
		var env = Decay2.ar(Impulse.ar(1.0), 0.01, 0.8);
		var sig = SinOsc.ar(440) * (0.15 + (env * 0.35));
		Out.ar(out, [sig, sig]);
	});
	def.writeDefFile(dir); src.writeDefFile(dir);
	score = Score([
		[0.0, ['/d_load', dir +/+ "fxLongevity.scsyndef"]],
		[0.0, ['/d_load', dir +/+ "src.scsyndef"]],
		[0.01, ['/s_new', \src, 1000, 0, 0, \out, 4]],
		[0.01, ['/s_new', \fxLongevity, 1001, 3, 1000, \inBus, 4, \outBus, 0]],
		[2.0, ['/n_set', 1001, \freq, 0.3]],
		[4.0, ['/c_get', 0]]
	]);
	opts = ServerOptions.new.numOutputBusChannels_(2).numInputBusChannels_(2).sampleRate_(48000);
	score.recordNRT(dir +/+ "fx.osc", dir +/+ "fx.wav", nil, 48000, "WAV", "float", opts, "", 4,
		{ "FX CHECKS %".format(if(fails == 0) { "PASSED" } { "FAILED: " ++ fails }).postln; "RENDER DONE".postln; 0.exit });
};
