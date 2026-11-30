## Pointy-top hex helpers (axial coordinates).

const SQ3 := 1.7320508075688772

static func neighbors(p: Vector2i) -> Array[Vector2i]:
	return [
		Vector2i(p.x + 1, p.y),
		Vector2i(p.x + 1, p.y - 1),
		Vector2i(p.x, p.y - 1),
		Vector2i(p.x - 1, p.y),
		Vector2i(p.x - 1, p.y + 1),
		Vector2i(p.x, p.y + 1),
	]

static func distance(a: Vector2i, b: Vector2i) -> int:
	var dq := a.x - b.x
	var dr := a.y - b.y
	var ds := -dq - dr
	return int((abs(dq) + abs(dr) + abs(ds)) / 2)

# All tiles within `radius` of `origin` that also lie in the map's hex shape.
static func around(origin: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dq in range(-radius, radius + 1):
		for dr in range(-radius, radius + 1):
			if abs(dq) + abs(dr) + abs(dq + dr) <= radius * 2:
				var t := Vector2i(origin.x + dq, origin.y + dr)
				out.append(t)
	return out

static func hex_to_pixel(q: int, r: int, size: float) -> Vector2:
	return Vector2(size * SQ3 * (q + r * 0.5), size * 1.5 * r)

static func pixel_to_hex(pos: Vector2, size: float) -> Vector2i:
	var qf := (SQ3 / 3.0 * pos.x - 1.0 / 3.0 * pos.y) / size
	var rf := (2.0 / 3.0 * pos.y) / size
	var sf := -qf - rf
	var rq := roundi(qf)
	var rr := roundi(rf)
	var rs := roundi(sf)
	var dq: float = absf(float(rq) - qf)
	var dr: float = absf(float(rr) - rf)
	var ds: float = absf(float(rs) - sf)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(rq, rr)

