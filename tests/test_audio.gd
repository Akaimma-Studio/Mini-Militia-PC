extends TestSuite
## Nobody can listen to the sounds in an automated run, so check the numbers:
## every sound exists, is audible, does not clip, and starts and ends quietly.


func test_every_sound_is_well_formed() -> void:
	var started := Time.get_ticks_msec()
	var sounds := SoundBank.render_all()
	var took := Time.get_ticks_msec() - started
	print("        (rendered %d sounds in %d ms)" % [sounds.size(), took])
	check(took < 1500, "sound synthesis should not hold up launch, took %d ms" % took)
	check(sounds.size() >= 20, "expected a full set of sounds, got %d" % sounds.size())
	for sound: String in sounds:
		var buf: PackedFloat32Array = sounds[sound]
		var seconds_long := float(buf.size()) / SoundBank.RATE
		check(seconds_long > 0.03 and seconds_long < 1.5, "%s: odd length %.2f s" % [sound, seconds_long])
		var peak := 0.0
		var sum_sq := 0.0
		var bad := false
		for v in buf:
			if is_nan(v) or is_inf(v):
				bad = true
			peak = maxf(peak, absf(v))
			sum_sq += v * v
		check(not bad, "%s: contains invalid samples" % sound)
		near(peak, SoundBank.PEAK, 0.01, "%s: peak level" % sound)
		var rms := sqrt(sum_sq / maxf(1.0, float(buf.size())))
		check(rms > 0.02, "%s: too quiet to hear (rms %.4f)" % [sound, rms])
		if sound != "jet":
			check(absf(buf[buf.size() - 1]) < 0.05, "%s: ends abruptly at %.3f, which would click" % [sound, buf[buf.size() - 1]])


func test_every_weapon_sound_exists() -> void:
	var sounds := SoundBank.render_all()
	var db := real_weapons()
	for id: StringName in db.defs:
		var def: WeaponDef = db.defs[id]
		if def.is_slot_weapon():
			check(sounds.has(def.sound), "weapon %s names a sound that does not exist: '%s'" % [id, def.sound])
	for sound: String in sounds:
		check(AudioDirector.LEVELS.has(sound), "%s has no loudness level set" % sound)


func test_jet_loop_has_no_seam() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var buf := SoundBank.render_jet(rng)
	# The step across the loop point should be no bigger than ordinary steps inside it.
	var biggest := 0.0
	for i in range(1, buf.size()):
		biggest = maxf(biggest, absf(buf[i] - buf[i - 1]))
	var seam := absf(buf[0] - buf[buf.size() - 1])
	check(seam <= biggest * 1.5, "loop seam %.3f against a largest normal step of %.3f" % [seam, biggest])


func test_stream_conversion() -> void:
	var samples := PackedFloat32Array([0.0, 0.5, -0.5, 1.0, -1.0])
	var stream := SoundBank.to_stream(samples, true)
	check(stream.data.size() == 10, "two bytes per sample")
	check(stream.mix_rate == SoundBank.RATE, "sample rate carried over")
	check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.loop_end == 5, "loop covers the whole sound")
	check(stream.data.decode_s16(6) == 32767 and stream.data.decode_s16(8) == -32767, "full scale maps to 16-bit limits")
