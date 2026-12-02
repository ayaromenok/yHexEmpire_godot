## Minimal YAML reader/writer for block-style YAML.
##
## Parses: nested mappings, block sequences (of scalars or mappings),
## inline arrays [a, b, c] with quoted or bare scalars, plain and double-quoted
## strings, integers, floats, booleans and null. Full-line comments (#) are
## skipped. Writes the same subset in two-space indentation.
##
## Used by the data loader (res://data/*.yaml) and by Game's .hea save format.
extends RefCounted

# ========================================================================
# Parsing
# ========================================================================
static func parse(text: String):
	var entries: Array = []
	for raw in text.split("\n"):
		var line := raw.rstrip("\r")
		var trimmed := line.strip_edges()
		if trimmed.is_empty():
			continue
		if trimmed.begins_with("#"):
			continue
		var indent := line.length() - line.lstrip(" ").length()
		entries.append({"indent": indent, "content": trimmed})
	if entries.is_empty():
		return null
	var state := {"pos": 0}
	var value = _parse_block(entries, state, entries[0].indent)
	if value == null:
		return null
	if state.pos != entries.size():
		return null
	return value

static func _parse_block(entries: Array, state: Dictionary, indent: int):
	var line: Dictionary = entries[state.pos]
	var content: String = line.content
	if content == "-" or content.begins_with("- "):
		return _parse_array(entries, state, indent)
	return _parse_mapping(entries, state, indent)

static func _find_key_colon(content: String) -> int:
	var in_quote := false
	for i in range(content.length()):
		var c := content[i]
		if c == "\"":
			in_quote = not in_quote
		elif c == ":" and not in_quote:
			if i + 1 >= content.length():
				return i
			if content[i + 1] == " ":
				return i
	return -1

static func _looks_like_mapping(content: String) -> bool:
	var colon := _find_key_colon(content)
	if colon <= 0:
		return false
	var key := content.substr(0, colon).strip_edges()
	for i in range(key.length()):
		var c := key[i]
		if not ((c >= "A" and c <= "Z") or (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-" or c == "."):
			return false
	return true

static func _parse_mapping(entries: Array, state: Dictionary, indent: int):
	var map := {}
	while state.pos < entries.size():
		var e: Dictionary = entries[state.pos]
		if e.indent != indent:
			break
		var content: String = e.content
		if content == "-" or content.begins_with("- "):
			break
		var colon := _find_key_colon(content)
		if colon < 0:
			return null
		var key: String = content.substr(0, colon).strip_edges()
		var rest: String = content.substr(colon + 1).strip_edges()
		state.pos += 1
		var r = _parse_mapping_value(entries, state, rest, indent)
		if not r.ok:
			return null
		map[key] = r.value
	return map

static func _parse_mapping_value(entries: Array, state: Dictionary, rest: String, indent: int) -> Dictionary:
	if rest == "":
		if state.pos < entries.size() and entries[state.pos].indent > indent:
			var nested = _parse_block(entries, state, entries[state.pos].indent)
			if nested == null:
				return {"ok": false, "value": null}
			return {"ok": true, "value": nested}
		return {"ok": true, "value": null}
	if rest == "[]":
		return {"ok": true, "value": []}
	if rest == "{}":
		return {"ok": true, "value": {}}
	if rest.begins_with("["):
		var arr = _parse_inline_array(rest)
		if arr == null:
			return {"ok": false, "value": null}
		return {"ok": true, "value": arr}
	var scalar = _parse_scalar(rest)
	if scalar == null and rest != "null" and rest != "~" and rest != "":
		return {"ok": false, "value": null}
	return {"ok": true, "value": scalar}

static func _parse_array(entries: Array, state: Dictionary, indent: int):
	var arr: Array = []
	while state.pos < entries.size():
		var e: Dictionary = entries[state.pos]
		if e.indent != indent:
			break
		var content: String = e.content
		if not (content == "-" or content.begins_with("- ")):
			break
		var rest: String = content.substr(1).strip_edges() if content.length() > 1 else ""
		state.pos += 1
		if rest == "":
			if state.pos < entries.size() and entries[state.pos].indent > indent:
				var nested = _parse_block(entries, state, entries[state.pos].indent)
				if nested == null:
					return null
				arr.append(nested)
			else:
				arr.append(null)
			continue
		var item_indent := indent + 2
		if _looks_like_mapping(rest):
			var item := {}
			var colon := _find_key_colon(rest)
			var key := rest.substr(0, colon).strip_edges()
			var rem := rest.substr(colon + 1).strip_edges()
			var r = _parse_mapping_value(entries, state, rem, item_indent)
			if not r.ok:
				return null
			item[key] = r.value
			# continuation keys of this mapping item, aligned at item_indent
			while state.pos < entries.size():
				var ce: Dictionary = entries[state.pos]
				if ce.indent != item_indent:
					break
				var cc: String = ce.content
				if cc == "-" or cc.begins_with("- "):
					break
				var ccolon := _find_key_colon(cc)
				if ccolon < 0:
					return null
				var ck := cc.substr(0, ccolon).strip_edges()
				var cr := cc.substr(ccolon + 1).strip_edges()
				state.pos += 1
				var cr2 = _parse_mapping_value(entries, state, cr, item_indent)
				if not cr2.ok:
					return null
				item[ck] = cr2.value
			arr.append(item)
		else:
			var scalar = _parse_scalar(rest)
			if scalar == null and rest != "null" and rest != "~":
				return null
			arr.append(scalar)
	return arr

static func _parse_inline_array(text: String):
	var t := text.strip_edges()
	if not t.begins_with("[") or not t.ends_with("]"):
		return null
	var inner := t.substr(1, t.length() - 2).strip_edges()
	if inner.is_empty():
		return []
	var items := _split_top_level(inner)
	var out: Array = []
	for item in items:
		var s: String = String(item).strip_edges()
		if s.is_empty():
			continue
		var v = _parse_scalar(s)
		if v == null and s != "null" and s != "~":
			return null
		out.append(v)
	return out

static func _split_top_level(s: String) -> Array:
	var out: Array = []
	var cur := ""
	var in_quote := false
	for i in range(s.length()):
		var c := s[i]
		if c == "\"":
			in_quote = not in_quote
		if c == "," and not in_quote:
			out.append(cur)
			cur = ""
		else:
			cur += c
	out.append(cur)
	return out

static func _parse_scalar(text: String):
	var t := text.strip_edges()
	if t.is_empty():
		return null
	if t.begins_with("\""):
		if t.length() < 2 or not t.ends_with("\""):
			return null
		var out := ""
		var i := 1
		var len := t.length()
		while i < len - 1:
			var c := t[i]
			if c == "\\":
				if i + 1 >= len - 1:
					return null
				var esc := t[i + 1]
				match esc:
					"n": out += "\n"
					"t": out += "\t"
					"r": out += "\r"
					"\\": out += "\\"
					"\"": out += "\""
					_: return null
				i += 2
			else:
				out += c
				i += 1
		return out
	if t == "true" or t == "false":
		return t == "true"
	if t == "null" or t == "~":
		return null
	if _is_int_like(t):
		return int(t)
	if _is_float_like(t):
		return float(t)
	return t

static func _is_int_like(s: String) -> bool:
	if s.is_empty():
		return false
	var i := 0
	if s[0] == "-":
		i = 1
	if i >= s.length():
		return false
	while i < s.length():
		var c := s[i]
		if c < "0" or c > "9":
			return false
		i += 1
	return true

static func _is_float_like(s: String) -> bool:
	if s.is_empty():
		return false
	var i := 0
	if s[0] == "-":
		i = 1
	var digits := 0
	while i < s.length() and s[i] >= "0" and s[i] <= "9":
		i += 1
		digits += 1
	if digits == 0:
		return false
	if i < s.length() and s[i] == ".":
		i += 1
		var d := 0
		while i < s.length() and s[i] >= "0" and s[i] <= "9":
			i += 1
			d += 1
		if d == 0:
			return false
	if i < s.length() and (s[i] == "e" or s[i] == "E"):
		i += 1
		if i < s.length() and (s[i] == "-" or s[i] == "+"):
			i += 1
		var d2 := 0
		while i < s.length() and s[i] >= "0" and s[i] <= "9":
			i += 1
			d2 += 1
		if d2 == 0:
			return false
	return i == s.length()

# ========================================================================
# Writing
# ========================================================================
static func write(value, indent: int = 0) -> String:
	var lines := _emit_block(value, indent)
	return "\n".join(lines)

static func _emit_block(value, indent: int) -> Array[String]:
	var pad := ""
	for _i in range(indent):
		pad += "  "
	if value is Dictionary:
		if value.is_empty():
			return [pad + "{}"]
		var lines: Array[String] = []
		for key in value:
			var v = value[key]
			if v is Dictionary:
				if v.is_empty():
					lines.append(pad + str(key) + ": {}")
				else:
					lines.append(pad + str(key) + ":")
					lines.append_array(_emit_block(v, indent + 1))
			elif v is Array:
				if v.is_empty():
					lines.append(pad + str(key) + ": []")
				elif _all_scalar(v):
					lines.append(pad + str(key) + ": [" + _inline_array_str(v) + "]")
				else:
					lines.append(pad + str(key) + ":")
					for item in v:
						if item is Dictionary:
							var inner := _emit_block(item, indent + 2)
							lines.append(pad + "  - " + inner[0].substr((indent + 2) * 2))
							for k in range(1, inner.size()):
								lines.append(inner[k])
						elif item is Array:
							lines.append(pad + "  - [" + _inline_array_str(item) + "]")
						else:
							lines.append(pad + "  - " + _scalar_str(item))
			else:
				lines.append(pad + str(key) + ": " + _scalar_str(v))
		return lines
	if value is Array:
		var lines: Array[String] = []
		for item in value:
			if item is Dictionary:
				var inner := _emit_block(item, indent + 1)
				lines.append(pad + "- " + inner[0].substr((indent + 1) * 2))
				for k in range(1, inner.size()):
					lines.append(inner[k])
			elif item is Array:
				lines.append(pad + "- [" + _inline_array_str(item) + "]")
			else:
				lines.append(pad + "- " + _scalar_str(item))
		return lines
	return [pad + _scalar_str(value)]

static func _all_scalar(v: Array) -> bool:
	for item in v:
		if item is Dictionary or item is Array:
			return false
	return true

static func _inline_array_str(v: Array) -> String:
	var parts := []
	for item in v:
		parts.append(_scalar_str(item))
	return ", ".join(parts)

static func _scalar_str(v) -> String:
	if v == null:
		return "null"
	if v is bool:
		return "true" if v else "false"
	if v is int:
		return str(v)
	if v is float:
		var digits := "%.6f" % v
		var dot := digits.find(".")
		if dot != -1:
			while digits.length() > 0 and digits[digits.length() - 1] == "0":
				digits = digits.substr(0, digits.length() - 1)
			if digits[digits.length() - 1] == ".":
				digits += "0"
		return digits
	if v is String:
		if _is_safe_bare(v):
			return v
		return _quote(v)
	return _quote(str(v))

static func _is_safe_bare(s: String) -> bool:
	if s.is_empty():
		return false
	if s != s.strip_edges():
		return false
	var first := s[0]
	if not ((first >= "A" and first <= "Z") or (first >= "a" and first <= "z") or first == "_"):
		return false
	for i in range(s.length()):
		var c := s[i]
		if not ((c >= "A" and c <= "Z") or (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == " " or c == "_" or c == "-" or c == "." or c == "," or c == "/" or c == "(" or c == ")"):
			return false
	var lower := s.to_lower()
	if lower == "true" or lower == "false" or lower == "null" or lower == "~" or lower == "yes" or lower == "no" or lower == "on" or lower == "off":
		return false
	if _is_int_like(s) or _is_float_like(s):
		return false
	return true

static func _quote(s: String) -> String:
	var out := "\""
	for i in range(s.length()):
		var c := s[i]
		match c:
			"\\": out += "\\\\"
			"\"": out += "\\\""
			"\n": out += "\\n"
			"\t": out += "\\t"
			"\r": out += "\\r"
			_: out += c
	out += "\""
	return out
