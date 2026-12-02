class_name SoundBank
extends RefCounted
## Every sound in the game, synthesized at startup from noise bursts and sine
## sweeps. There are no audio files: the recipes below are the sounds.
##
## A recipe is a list of layers. Each layer is
##   [start, length, gain, noise, f0, f1, decay, lowpass, attack]
## start/length/attack in seconds; noise 1 = white noise, 0 = a sine gliding
## from f0 to f1 Hz; decay is the exponential fade rate; lowpass is 0..1 where
## 1 leaves noise bright and small values make it a dull rumble.

const RATE := 22050
const PEAK := 0.85

const RECIPES := {
	"shot_pistol": [[0.0, 0.18, 0.9, 1, 0, 0, 42.0, 0.55, 0.0], [0.0, 0.18, 0.7, 0, 240, 80, 34.0, 1.0, 0.0]],
	"shot_smg": [[0.0, 0.12, 0.8, 1, 0, 0, 60.0, 0.7, 0.0], [0.0, 0.12, 0.5, 0, 320, 120, 50.0, 1.0, 0.0]],
	"shot_rifle": [[0.0, 0.2, 0.9, 1, 0, 0, 36.0, 0.5, 0.0], [0.0, 0.2, 0.8, 0, 190, 60, 30.0, 1.0, 0.0]],
	"shot_shotgun": [[0.0, 0.38, 1.0, 1, 0, 0, 15.0, 0.32, 0.0], [0.0, 0.38, 0.9, 0, 150, 42, 16.0, 1.0, 0.0], [0.0, 0.1, 0.4, 1, 0, 0, 50.0, 0.9, 0.0]],
	"shot_sniper": [[0.0, 0.12, 1.0, 1, 0, 0, 55.0, 0.9, 0.0], [0.0, 0.6, 0.9, 0, 520, 70, 13.0, 1.0, 0.0], [0.0, 0.6, 0.35, 1, 0, 0, 6.0, 0.25, 0.0]],
	"shot_rocket": [[0.0, 0.55, 0.9, 1, 0, 0, 7.0, 0.22, 0.04], [0.0, 0.55, 0.6, 0, 110, 60, 8.0, 1.0, 0.02]],
	"explosion": [[0.0, 1.2, 1.0, 1, 0, 0, 4.2, 0.16, 0.0], [0.0, 1.2, 1.0, 0, 70, 28, 4.5, 1.0, 0.0], [0.0, 0.2, 0.5, 1, 0, 0, 22.0, 0.7, 0.0]],
	"reload": [[0.0, 0.08, 0.5, 0, 1700, 1500, 110.0, 1.0, 0.0], [0.0, 0.06, 0.4, 1, 0, 0, 140.0, 0.9, 0.0],
			[0.15, 0.1, 0.6, 0, 1150, 1000, 90.0, 1.0, 0.0], [0.15, 0.08, 0.4, 1, 0, 0, 120.0, 0.9, 0.0]],
	"dry": [[0.0, 0.05, 0.4, 0, 2100, 1900, 160.0, 1.0, 0.0], [0.0, 0.04, 0.3, 1, 0, 0, 200.0, 0.9, 0.0]],
	"jump": [[0.0, 0.13, 0.5, 0, 240, 520, 22.0, 1.0, 0.01]],
	"land": [[0.0, 0.14, 0.7, 1, 0, 0, 34.0, 0.2, 0.0], [0.0, 0.14, 0.8, 0, 95, 55, 30.0, 1.0, 0.0]],
	"hit": [[0.0, 0.07, 0.6, 1, 0, 0, 70.0, 0.8, 0.0], [0.0, 0.07, 0.5, 0, 880, 600, 60.0, 1.0, 0.0]],
	"headshot": [[0.0, 0.3, 0.5, 0, 1320, 1320, 13.0, 1.0, 0.0], [0.0, 0.3, 0.35, 0, 1980, 1980, 16.0, 1.0, 0.0]],
	"hurt": [[0.0, 0.2, 0.9, 0, 130, 70, 20.0, 1.0, 0.0], [0.0, 0.1, 0.3, 1, 0, 0, 40.0, 0.3, 0.0]],
	"death": [[0.0, 0.5, 0.7, 0, 520, 70, 8.0, 1.0, 0.0], [0.0, 0.4, 0.5, 1, 0, 0, 12.0, 0.4, 0.0]],
	"pickup": [[0.0, 0.14, 0.5, 0, 660, 660, 18.0, 1.0, 0.005], [0.09, 0.16, 0.5, 0, 990, 990, 14.0, 1.0, 0.005]],
	"switch": [[0.0, 0.07, 0.4, 0, 1300, 900, 80.0, 1.0, 0.0], [0.0, 0.05, 0.3, 1, 0, 0, 120.0, 0.9, 0.0]],
	"melee": [[0.0, 0.2, 0.8, 1, 0, 0, 22.0, 0.35, 0.05]],
	"melee_hit": [[0.0, 0.14, 0.8, 1, 0, 0, 40.0, 0.3, 0.0], [0.0, 0.14, 0.9, 0, 160, 70, 30.0, 1.0, 0.0]],
	"bounce": [[0.0, 0.07, 0.4, 0, 2300, 2000, 70.0, 1.0, 0.0], [0.0, 0.07, 0.25, 0, 3100, 2900, 90.0, 1.0, 0.0]],
	"throw": [[0.0, 0.14, 0.6, 1, 0, 0, 30.0, 0.3, 0.03]],
	"spawn": [[0.0, 0.32, 0.4, 0, 300, 900, 9.0, 1.0, 0.02]],
	"streak": [[0.0, 0.2, 0.45, 0, 880, 880, 14.0, 1.0, 0.005], [0.1, 0.2, 0.45, 0, 1175, 1175, 14.0, 1.0, 0.005],
			[0.2, 0.25, 0.45, 0, 1480, 1480, 12.0, 1.0, 0.005]],
	"pad": [[0.0, 0.3, 0.6, 0, 220, 980, 9.0, 1.0, 0.01], [0.0, 0.22, 0.5, 1, 0, 0, 16.0, 0.5, 0.02]],
	"ring": [[0.0, 0.3, 0.5, 1, 0, 0, 12.0, 0.6, 0.06], [0.0, 0.3, 0.4, 0, 880, 1320, 10.0, 1.0, 0.01]],
	"teleport": [[0.0, 0.4, 0.45, 0, 300, 1200, 7.0, 1.0, 0.03], [0.05, 0.4, 0.4, 0, 1200, 300, 7.0, 1.0, 0.03],
			[0.0, 0.3, 0.25, 1, 0, 0, 14.0, 0.8, 0.05]],
	"crate_break": [[0.0, 0.25, 0.9, 1, 0, 0, 20.0, 0.45, 0.0], [0.0, 0.2, 0.6, 0, 180, 70, 22.0, 1.0, 0.0],
			[0.06, 0.2, 0.5, 1, 0, 0, 30.0, 0.8, 0.0]],
	"barrel_hiss": [[0.0, 0.16, 0.7, 1, 0, 0, 6.0, 0.95, 0.03]],
	"lift_stop": [[0.0, 0.12, 0.6, 0, 140, 90, 30.0, 1.0, 0.0], [0.0, 0.08, 0.4, 1, 0, 0, 60.0, 0.4, 0.0]],
	"win": [[0.0, 0.5, 0.4, 0, 523, 523, 5.0, 1.0, 0.01], [0.14, 0.5, 0.4, 0, 659, 659, 5.0, 1.0, 0.01],
			[0.28, 0.5, 0.4, 0, 784, 784, 5.0, 1.0, 0.01], [0.42, 0.6, 0.45, 0, 1047, 1047, 4.0, 1.0, 0.01]],
}

const JET_LENGTH := 0.8


## Renders every recipe. Returns name -> PackedFloat32Array of mono samples in -1..1.
static func render_all() -> Dictionary:
	var out := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	for sound: String in RECIPES:
		out[sound] = render(RECIPES[sound], rng)
	out["jet"] = render_jet(rng)
	return out


static func render(layers: Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var total := 0.0
	for layer: Array in layers:
		total = maxf(total, float(layer[0]) + float(layer[1]))
	var count := int(total * RATE) + 1
	var buf := PackedFloat32Array()
	buf.resize(count)
	buf.fill(0.0)
	for layer: Array in layers:
		_add_layer(buf, layer, rng)
	return _finish(buf)


static func _add_layer(buf: PackedFloat32Array, layer: Array, rng: RandomNumberGenerator) -> void:
	var start := int(float(layer[0]) * RATE)
	var length := float(layer[1])
	var n := int(length * RATE)
	var gain := float(layer[2])
	var is_noise := int(layer[3]) == 1
	var f0 := float(layer[4])
	var f1 := float(layer[5])
	var decay := float(layer[6])
	var lowpass := float(layer[7])
	var attack := float(layer[8])
	var phase := 0.0
	var filtered := 0.0
	var glide := 1.0
	if not is_noise and f0 > 0.0 and f1 > 0.0 and n > 1:
		glide = pow(f1 / f0, 1.0 / float(n))
	var freq := f0
	for i in n:
		var idx := start + i
		if idx >= buf.size():
			break
		var t := float(i) / RATE
		var env := exp(-t * decay)
		if attack > 0.0 and t < attack:
			env *= t / attack
		# Fade the very end so no layer stops on a click.
		var tail := float(n - i) / (0.004 * RATE)
		if tail < 1.0:
			env *= tail
		var v: float
		if is_noise:
			filtered += lowpass * (rng.randf_range(-1.0, 1.0) - filtered)
			v = filtered
		else:
			phase += TAU * freq / RATE
			freq *= glide
			v = sin(phase)
		buf[idx] += v * env * gain


## The jetpack: a steady rushing rumble that loops without a seam.
static func render_jet(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var fade := int(0.12 * RATE)
	var n := int(JET_LENGTH * RATE) + fade
	var raw := PackedFloat32Array()
	raw.resize(n)
	var low := 0.0
	var mid := 0.0
	for i in n:
		var x := rng.randf_range(-1.0, 1.0)
		low += 0.09 * (x - low)
		mid += 0.45 * (x - mid)
		raw[i] = low * 1.6 + (mid - low) * 0.35
	# Cross-fade the tail into the head so the loop point is inaudible.
	var keep := n - fade
	var buf := PackedFloat32Array()
	buf.resize(keep)
	for i in keep:
		if i < fade:
			var k := float(i) / float(fade)
			buf[i] = raw[i] * k + raw[keep + i] * (1.0 - k)
		else:
			buf[i] = raw[i]
	return _finish(buf)


## Soft-clips and scales to a consistent peak.
static func _finish(buf: PackedFloat32Array) -> PackedFloat32Array:
	var peak := 0.0
	for i in buf.size():
		buf[i] = tanh(buf[i])
		peak = maxf(peak, absf(buf[i]))
	if peak > 0.0001:
		var k := PEAK / peak
		for i in buf.size():
			buf[i] *= k
	return buf


static func to_stream(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = bytes
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = samples.size()
	return stream
