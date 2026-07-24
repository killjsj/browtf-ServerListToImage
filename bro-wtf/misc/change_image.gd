extends Control

signal color_palette_changed(text_palette: Array, panel_hue: float)
var _dImage:Texture2D
@export var defaultImage:Resource:
	set(value):
		if(value is Image):
			value.generate_mipmaps()
			image = ImageTexture.create_from_image(value)
			_dImage = value
	get:
		return _dImage
var image: ImageTexture:
	set(value):
		_image = value
		for n in get_children(true):
			if n is TextureRect:
				n.texture = value
		if value:
			_prepare_color_cache(value)
			_extract_and_apply_colors(value)

var _image: ImageTexture
var _glass_shader: Shader
var _current_hue: float = 0.6
var _cached_colors: Dictionary = {}
var _themed_nodes: Dictionary = {}
var _downscaled_img: Image = null

@export var ui_root: Node
@export var bg_texture_rect: TextureRect

func _ready() -> void:
	_glass_shader = load("res://glass.gdshader") as Shader
	for n in get_children(true):
		if n is TextureRect and n.material is ShaderMaterial:
			n.material.set_shader_parameter("quality", 0)

func _prepare_color_cache(texture: ImageTexture) -> void:
	var img := texture.get_image()
	if img == null or img.is_empty():
		return
	_downscaled_img = img.duplicate()
	var target_size := 160
	var max_dim = max(_downscaled_img.get_width(), _downscaled_img.get_height())
	if max_dim > target_size:
		var scale := float(target_size) / float(max_dim)
		_downscaled_img.resize(
			max(1, int(_downscaled_img.get_width() * scale)),
			max(1, int(_downscaled_img.get_height() * scale)),
			Image.INTERPOLATE_LANCZOS
		)
	_cached_colors.clear()
	_themed_nodes.clear()

func _on_content_manager_on_img_accquired(img: ImageTexture) -> void:
	self.image = img

func _on_content_manager_on_update_ui(_items: Array) -> void:
	await get_tree().process_frame
	_apply_to_new_nodes(ui_root, _current_hue, 0)

func _extract_and_apply_colors(texture: ImageTexture) -> void:
	var dominant := ImageColorExtractor.get_dominant_color(texture)
	var avg := ImageColorExtractor.get_average_color(texture)
	var hue := avg.lerp(dominant, 0.5).h
	_current_hue = hue
	_themed_nodes.clear()
	_apply_to_ui(ui_root, hue, 0)
	emit_signal("color_palette_changed", [], hue)

func _calc_panel_depth(node: Node, root: Node) -> int:
	var depth := 0
	var cur := node
	while cur != root and cur != null:
		cur = cur.get_parent()
		if cur is PanelContainer:
			depth += 1
	return depth

func _ensure_glass_material(panel: PanelContainer, depth: int, tint: Color) -> void:
	var mat: ShaderMaterial
	if panel.material != null and panel.material is ShaderMaterial and panel.material.shader == _glass_shader:
		mat = panel.material as ShaderMaterial
	else:
		mat = ShaderMaterial.new()
		mat.shader = _glass_shader
		panel.material = mat
	mat.set_shader_parameter("blur_amount", maxf(1.5, 5.5 - depth * 0.6))
	mat.set_shader_parameter("brightness", maxf(0.8, 1.05 - depth * 0.6))
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("quality", 0)

func _has_text_directly(panel: PanelContainer) -> bool:
	for c in panel.get_children():
		if c is RichTextLabel or c is Label:
			return true
	return false

func _sample_bg_under_label(label: Control) -> Color:
	if _downscaled_img == null:
		return Color.BLACK

	var cache_key := label.get_path()
	if _cached_colors.has(cache_key):
		return _cached_colors[cache_key]

	var img := _downscaled_img
	var img_w := img.get_width()
	var img_h := img.get_height()

	var vp_size := get_viewport().get_visible_rect().size
	var global_rect := label.get_global_rect()
	var x0 := clampi(int(global_rect.position.x / vp_size.x * img_w), 0, img_w - 1)
	var y0 := clampi(int(global_rect.position.y / vp_size.y * img_h), 0, img_h - 1)
	var x1 := clampi(int((global_rect.position.x + global_rect.size.x) / vp_size.x * img_w), x0, img_w - 1)
	var y1 := clampi(int((global_rect.position.y + global_rect.size.y) / vp_size.y * img_h), y0, img_h - 1)

	var r: float = 0.0; var g: float = 0.0; var b: float = 0.0; var count := 0
	var step := maxf(1.0, maxf(x1 - x0, y1 - y0) / 4.0)
	for py in range(y0, y1 + 1, step):
		for px in range(x0, x1 + 1, step):
			var pixel := img.get_pixel(px, py)
			r += pixel.r; g += pixel.g; b += pixel.b; count += 1

	var result := Color(r / count, g / count, b / count)
	_cached_colors[cache_key] = result
	return result

func linearize(ch: float) -> float:
	if ch <= 0.04045:
		return ch / 12.92
	else:
		return pow((ch + 0.055) / 1.055, 2.4)

func _relative_luminance(c: Color) -> float:
	var r := linearize(c.r)
	var g := linearize(c.g)
	var b := linearize(c.b)
	return 0.2126 * r + 0.7152 * g + 0.0722 * b

func _contrast_ratio(c1: Color, c2: Color) -> float:
	var l1 :float = _relative_luminance(c1)
	var l2 :float  = _relative_luminance(c2)
	var lighter :float = max(l1, l2)
	var darker :float = min(l1, l2)
	return (lighter + 0.05) / (darker + 0.05)

func _ensure_contrast(bg: Color, text_color: Color, min_ratio: float = 4.5) -> Color:
	if _contrast_ratio(bg, text_color) >= min_ratio:
		return text_color

	var bg_lum := _relative_luminance(bg)
	var hue := text_color.h
	var sat := text_color.s
	var step: float = 0.02
	if bg_lum > 0.5:
		var v := 0.25
		while v >= 0.02:
			var c := Color.from_hsv(hue, sat, v, text_color.a)
			if _contrast_ratio(bg, c) >= min_ratio:
				return c
			v -= step
		return Color.BLACK
	else:
		var v := 0.65
		while v <= 0.98:
			var c := Color.from_hsv(hue, sat, v, text_color.a)
			if _contrast_ratio(bg, c) >= min_ratio:
				return c
			v += step
		return Color.WHITE

func _text_color_from_bg(bg: Color) -> Color:
	var sat: float = 0.6 if _relative_luminance(bg) > 0.5 else 0.7
	var base_v: float = 0.2 if _relative_luminance(bg) > 0.55 else 0.8
	var text_color := Color.from_hsv(bg.h, sat, base_v, 1.0)
	return _ensure_contrast(bg, text_color, 4.5)

func _theme_label(label: Control) -> void:
	var bg := _sample_bg_under_label(label)
	var c := _text_color_from_bg(bg)
	if label is RichTextLabel:
		label.add_theme_color_override("default_color", c)
	elif label is Label:
		label.add_theme_color_override("font_color", c)

func _theme_panel(panel: PanelContainer, hue: float, depth: int) -> void:
	var has_text := _has_text_directly(panel)
	var style: StyleBox = panel.get_theme_stylebox("panel")
	if style is StyleBoxFlat:
		if has_text:
			style = ImageColorExtractor.make_text_panel_style(style, hue, depth)
		else:
			style = ImageColorExtractor.make_structural_panel_style(style, hue, depth)
	panel.add_theme_stylebox_override("panel", style)

	if has_text:
		var tint := ImageColorExtractor.get_tint_color(hue, depth)
		_ensure_glass_material(panel, depth, tint)

func _apply_to_ui(target: Node, hue: float, depth: int) -> void:
	if not target:
		return

	for child in target.get_children():
		if child is PanelContainer:
			var d := _calc_panel_depth(child, ui_root)
			_theme_panel(child, hue, d)
		elif child is RichTextLabel or child is Label:
			_theme_label(child)

		var next_depth := depth
		if child is PanelContainer:
			next_depth += 1
		if child.get_child_count() > 0:
			_apply_to_ui(child, hue, next_depth)

func _apply_to_new_nodes(target: Node, hue: float, depth: int) -> void:
	if not target:
		return

	for child in target.get_children():
		var path_id := child.get_path()
		if _themed_nodes.has(path_id):
			continue
		_themed_nodes[path_id] = true

		if child is PanelContainer:
			var d := _calc_panel_depth(child, ui_root)
			_theme_panel(child, hue, d)
		elif child is RichTextLabel or child is Label:
			_theme_label(child)

		var next_depth := depth
		if child is PanelContainer:
			next_depth += 1
		if child.get_child_count() > 0:
			_apply_to_new_nodes(child, hue, next_depth)
