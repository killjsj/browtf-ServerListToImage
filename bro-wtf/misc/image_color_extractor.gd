class_name ImageColorExtractor
extends RefCounted


static func get_average_color(texture: ImageTexture, sample_step: int = 8) -> Color:
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		return Color.WHITE

	var total_r: float = 0.0
	var total_g: float = 0.0
	var total_b: float = 0.0
	var count: int = 0

	var width: int = image.get_width()
	var height: int = image.get_height()

	for y in range(0, height, sample_step):
		for x in range(0, width, sample_step):
			var pixel: Color = image.get_pixel(x, y)
			total_r += pixel.r
			total_g += pixel.g
			total_b += pixel.b
			count += 1

	if count == 0:
		return Color.WHITE

	return Color(total_r / count, total_g / count, total_b / count)


static func get_dominant_color(texture: ImageTexture, quantization: int = 8) -> Color:
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		return Color.WHITE

	var hist: Dictionary = {}
	var width: int = image.get_width()
	var height: int = image.get_height()
	var step: int = maxi(1, mini(width, height) / 16)

	for y in range(0, height, step):
		for x in range(0, width, step):
			var pixel: Color = image.get_pixel(x, y)
			var r: int = int(clampf(pixel.r, 0.0, 0.999) * quantization)
			var g: int = int(clampf(pixel.g, 0.0, 0.999) * quantization)
			var b: int = int(clampf(pixel.b, 0.0, 0.999) * quantization)
			var key: int = (r << 16) | (g << 8) | b
			hist[key] = hist.get(key, 0) + 1

	var max_key: int = -1
	var max_count: int = 0
	for key in hist:
		if hist[key] > max_count:
			max_count = hist[key]
			max_key = key

	if max_key == -1:
		return Color.WHITE

	var r: float = ((max_key >> 16) & 0xFF) / float(quantization)
	var g: float = ((max_key >> 8) & 0xFF) / float(quantization)
	var b: float = (max_key & 0xFF) / float(quantization)
	return Color(r, g, b)


static func get_luminance(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b


static func contrast_ratio(a: Color, b: Color) -> float:
	var l1 := get_luminance(a) + 0.05
	var l2 := get_luminance(b) + 0.05
	return maxf(l1, l2) / minf(l1, l2)


static func get_text_accent(texture: ImageTexture, max_count: int = 5) -> Array[Color]:
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		return [Color("#4a4a55"), Color("#4a4a4a"), Color("#4a504a"), Color("#504a4a"), Color("#4a4a50")]

	var width: int = image.get_width()
	var height: int = image.get_height()
	var step: int = maxi(1, mini(width, height) / 32)
	const BUCKETS: int = 24

	var hue_mass: Array[float] = []
	hue_mass.resize(BUCKETS)
	hue_mass.fill(0.0)

	for y in range(0, height, step):
		for x in range(0, width, step):
			var pixel: Color = image.get_pixel(x, y)
			if pixel.s < 0.08 or pixel.v < 0.08 or pixel.v > 0.98:
				continue
			var bucket := int(pixel.h * BUCKETS) % BUCKETS
			hue_mass[bucket] += pixel.s * pixel.v

	var top: Array[Dictionary] = []
	for i in BUCKETS:
		if hue_mass[i] > 0.0:
			top.append({"h": i / float(BUCKETS), "m": hue_mass[i]})
	top.sort_custom(func(a, b): return a.m > b.m)

	if top.size() == 0:
		var avg := get_average_color(texture)
		var h0 := avg.h
		var result: Array[Color] = []
		for i in max_count:
			var h := fmod(h0 + float(i) / max_count, 1.0)
			result.append(Color.from_hsv(h, 0.38, 0.30, 1.0))
		return result

	var palette: Array[Color] = []
	var used: Array[float] = []
	for entry in top:
		if palette.size() >= max_count:
			break
		var h: float = entry.h
		var too_close := false
		for u in used:
			if absf(h - u) < 0.10 or absf(h - u) > 0.90:
				too_close = true
				break
		if too_close:
			continue
		used.append(h)
		palette.append(Color.from_hsv(h, 0.45, 0.32, 1.0))

	var fallback_hue: float = used[0] if used.size() > 0 else 0.6
	for i in range(palette.size(), max_count):
		var h := fmod(fallback_hue + 0.15 * (i + 1), 1.0)
		palette.append(Color.from_hsv(h, 0.38, 0.30, 1.0))

	return palette


static func get_panel_color(hue_shift: float, depth: int) -> Color:
	var base_alpha: float = 0.06
	var base_brightness: float = 0.97
	var depth_alpha: float = minf(base_alpha + depth * 0.03, 0.2)
	var depth_brightness: float = maxf(base_brightness - depth * 0.02, 0.82)
	return Color.from_hsv(hue_shift, 0.03, depth_brightness, depth_alpha)


static func get_text_panel_color(hue_shift: float, depth: int) -> Color:
	var alpha: float = minf(0.15 + depth * 0.05, 0.4)
	return Color.from_hsv(hue_shift, 0.04, 0.92, alpha)


static func get_structural_panel_color(hue_shift: float, depth: int) -> Color:
	return Color.from_hsv(hue_shift, 0.02, 0.95, 0.03)


static func get_tint_color(hue: float, depth: int) -> Color:
	var alpha: float = minf(0.04 + depth * 0.025, 0.14)
	return Color.from_hsv(hue, 0.06, 0.88, alpha)


static func make_text_panel_style(style:StyleBoxFlat,hue: float, depth: int) -> StyleBoxFlat:
	var newstyle := style.duplicate_deep()
	newstyle.bg_color = get_text_panel_color(hue, depth)
	return newstyle


static func make_structural_panel_style(style:StyleBoxFlat,hue: float, depth: int) -> StyleBoxFlat:
	var newstyle := style.duplicate_deep()
	newstyle.bg_color = get_structural_panel_color(hue, depth)
	return newstyle
