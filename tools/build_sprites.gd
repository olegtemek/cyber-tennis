extends SceneTree
# Packs the hand-drawn fox sheets into one atlas and splits out the recolorable parts.
# Magenta becomes the shirt mask and green the headband mask, so the game can tint each
# one with a plain modulate color.
#
# Run from the project folder after changing a sheet:
#   godot --headless --path . --script res://tools/build_sprites.gd
#   godot --headless --path . --import

const SOURCE := "res://assets/sprites/source/"
const OUTPUT := "res://assets/sprites/"
const CELL := 256
const COLUMNS := 8
# Row order must match the ROW_* constants in tennis_view.gd.
const ANIMATIONS := ["idle", "run", "swing", "serve", "roll", "hold", "runhold", "toss"]
const VIEWS := ["back", "front"]


func _init() -> void:
	var size := Vector2i(COLUMNS * CELL, ANIMATIONS.size() * VIEWS.size() * CELL)
	var atlas := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var row := 0
	for view: String in VIEWS:
		for animation: String in ANIMATIONS:
			var path := "%s%s_%s.png" % [SOURCE, animation, view]
			var sheet := Image.load_from_file(ProjectSettings.globalize_path(path))
			if sheet == null or sheet.get_height() != CELL or sheet.get_width() > size.x:
				push_error("Bad sprite sheet: " + path)
				quit(1)
				return
			sheet.convert(Image.FORMAT_RGBA8)
			atlas.blit_rect(sheet, Rect2i(Vector2i.ZERO, sheet.get_size()), Vector2i(0, row * CELL))
			row += 1
	_split(atlas, size)
	quit()


func _split(atlas: Image, size: Vector2i) -> void:
	var base := atlas.get_data()
	var shirt := PackedByteArray()
	shirt.resize(base.size())
	shirt.fill(255)
	var band := shirt.duplicate()
	for i in range(0, base.size(), 4):
		var alpha := base[i + 3]
		var shirt_part := 0
		var band_part := 0
		if alpha > 0:
			var r := base[i]
			var g := base[i + 1]
			var b := base[i + 2]
			shirt_part = maxi(0, mini(r, b) - g)
			band_part = maxi(0, g - maxi(r, b))
			# Ignore the faint tints of ordinary colors.
			if shirt_part < 12:
				shirt_part = 0
			if band_part < 12:
				band_part = 0
			var rest := 255 - shirt_part - band_part
			if rest < 255:
				# Undo the blend with the key color, leaving only the ink underneath.
				var scale := 255.0 / maxf(rest, 1.0)
				base[i] = clampi(roundi((r - shirt_part) * scale), 0, 255) if rest > 40 else 28
				base[i + 1] = clampi(roundi((g - band_part) * scale), 0, 255) if rest > 40 else 22
				base[i + 2] = clampi(roundi((b - shirt_part) * scale), 0, 255) if rest > 40 else 20
		shirt[i + 3] = shirt_part * alpha / 255
		band[i + 3] = band_part * alpha / 255
	_save(base, size, "fox_base.png")
	_save(shirt, size, "fox_shirt.png")
	_save(band, size, "fox_band.png")


func _save(data: PackedByteArray, size: Vector2i, file_name: String) -> void:
	var image := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, data)
	var error := image.save_png(ProjectSettings.globalize_path(OUTPUT + file_name))
	print(file_name, " ", error_string(error))
