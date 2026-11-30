## Seeded value noise with fbm, for terrain generation.

static var _seed := 0

static func init(seed_value: int) -> void:
	# Keep the seed small so that products below can't overflow 64-bit ints.
	_seed = ((seed_value % 1000000000) + 1000000000) % 1000000000

static func _hash(ix: int, iy: int) -> float:
	var h := (ix * 374761393 + iy * 668265263 + _seed * 2246822519) % 2147483647
	if h < 0:
		h += 2147483647
	h = (h * 1103515245 + 12345) % 2147483647
	return float(h) / 2147483647.0

static func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

static func value_noise(x: float, y: float) -> float:
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - ix
	var fy := y - iy
	var sx := _smooth(fx)
	var sy := _smooth(fy)
	var n00 := _hash(ix, iy)
	var n10 := _hash(ix + 1, iy)
	var n01 := _hash(ix, iy + 1)
	var n11 := _hash(ix + 1, iy + 1)
	var nx0: float = lerp(n00, n10, sx)
	var nx1: float = lerp(n01, n11, sx)
	return lerp(nx0, nx1, sy)

static func fbm(x: float, y: float, octaves: int = 4) -> float:
	var total := 0.0
	var amp := 0.5
	var freq := 1.0
	var max_amp := 0.0
	for i in range(octaves):
		total += value_noise(x * freq, y * freq) * amp
		max_amp += amp
		amp *= 0.5
		freq *= 2.1
	return total / max_amp
