extends Control
## KalorieDnia - dziennik posilkow i kalorii. Dane tylko na telefonie (user://).
## Wyglad czarno-zolty, 3 ekrany + zakladka tworzenia jedzenia.

const MEALS := ["Śniadanie", "Obiad", "Drugie danie", "Przekąski", "Kolacja"]
const MEAL_ICONS := ["☀️", "🍴", "🍽️", "🧁", "🌙"]
const DAYS_SHORT := ["Pon", "Wt", "Śr", "Czw", "Pt", "Sob", "Nd"]
const SAVE_PATH := "user://kaloriednia.json"
const APP_VERSION_CODE := 4
const APP_VERSION_NAME := "1.3"
const UPDATE_CHECK_URL := "https://raw.githubusercontent.com/ToNieBanan/KalorieDnia/main/version.json"
const APK_DOWNLOAD_URL := "https://github.com/ToNieBanan/KalorieDnia/releases/download/v1.0/KalorieDnia.apk"
const GALLERY_DIRS := ["/storage/emulated/0/DCIM/Camera", "/storage/emulated/0/DCIM",
	"/storage/emulated/0/Pictures", "/storage/emulated/0/Pictures/Screenshots",
	"/storage/emulated/0/Download"]

const BG := Color(0.04, 0.04, 0.05)
const CARD := Color(0.11, 0.11, 0.13)
const CARD2 := Color(0.16, 0.16, 0.18)
const YELLOW := Color(1.0, 0.82, 0.12)
const WHITE := Color(0.97, 0.97, 0.97)
const MUTED := Color(0.62, 0.62, 0.66)
const RED := Color(1.0, 0.45, 0.4)

var foods: Array = []  # [{name, category, kcal, icon, ingredients?: [{name, kcal}]}]
var days: Dictionary = {}  # "2026-12-23" -> [{meal, name, kcal, portions, icon, ingredients?}]
var today_key := ""
var view := "day"  # day | add | foods | create | stats
var stats_date := ""
var expanded_meal := -1

# stan formularza dodawania (wybor z utworzonych)
var add_food_idx := -1
var add_portions := 1
var add_category := 0
var add_error := ""
var add_excluded: Array = []  # bool per skladnik wybranego dania (true = odjety)
# stan formularza tworzenia jedzenia
var create_name := ""
var create_kcal := ""
var create_category := 0
var create_icon := "🍽️"
var create_photo := ""  # user://photos/...jpg - kopia zdjecia wybranego z galerii
var gallery_dialog: FileDialog = null
var gallery_thumb_cache: Dictionary = {}
var update_banner: PanelContainer = null
var update_label: Label = null
var update_http: HTTPRequest = null
var photo_cache: Dictionary = {}
var create_error := ""
var create_ingredients: Array = []  # opcjonalnie: [{name: String, kcal: String}]

var root: VBoxContainer
var fab: Button

func _ready() -> void:
	if OS.has_feature("android"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_PORTRAIT)
	today_key = _date_key(Time.get_date_dict_from_system())
	stats_date = today_key
	_load_data()
	_build_base()
	_refresh()
	if get_tree().has_signal("on_request_permissions_result"):
		get_tree().on_request_permissions_result.connect(_on_permission_result)
	if not ("--self-test" in OS.get_cmdline_user_args() or "--shots" in OS.get_cmdline_user_args()):
		_check_for_update()
	if "--self-test" in OS.get_cmdline_user_args():
		_self_test()
	if "--shots" in OS.get_cmdline_user_args():
		_shots()

# ---------- dane ----------
func _date_key(d: Dictionary) -> String:
	return "%04d-%02d-%02d" % [int(d.year), int(d.month), int(d.day)]

func _key_to_unix(key: String) -> int:
	var p := key.split("-")
	return int(Time.get_unix_time_from_datetime_dict({"year": int(p[0]), "month": int(p[1]), "day": int(p[2]), "hour": 12, "minute": 0, "second": 0}))

func _unix_to_key(unix: int) -> String:
	return _date_key(Time.get_date_dict_from_unix_time(unix))

func _pretty_short(key: String) -> String:
	var p := key.split("-")
	return "%02d.%02d.%s" % [int(p[2]), int(p[1]), p[0]]

func _day_month(key: String) -> String:
	var p := key.split("-")
	return "%02d.%02d" % [int(p[2]), int(p[1])]

func monday_of_week(key: String) -> String:
	var unix := _key_to_unix(key)
	var wd := int(Time.get_date_dict_from_unix_time(unix).weekday)  # 0=niedziela
	var offset := (wd + 6) % 7
	return _unix_to_key(unix - offset * 86400)

func week_keys(key: String) -> Array:
	var mon := _key_to_unix(monday_of_week(key))
	var out: Array = []
	for i in 5:  # Pon-Pt jak na grafice
		out.append(_unix_to_key(mon + i * 86400))
	return out

func _map_meal(meal: String) -> String:
	if meal == "Przekąska" or meal == "Przekąska 2":
		return "Przekąski"
	return meal if meal in MEALS else "Przekąski"

func _load_data() -> void:
	foods = []
	days = {}
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		if parsed.has("foods") or parsed.has("days"):
			if parsed.get("foods") is Array:
				foods = parsed["foods"]
			if parsed.get("days") is Dictionary:
				days = parsed["days"]
		else:
			days = parsed  # stary format: same dni
	# migracja nazw kategorii ze starej wersji
	for key in days.keys():
		var arr: Array = days[key] if days[key] is Array else []
		for e in arr:
			if e is Dictionary:
				e["meal"] = _map_meal(str(e.get("meal", "")))
				if not e.has("icon"):
					e["icon"] = "🍽️"
	for fd in foods:
		if fd is Dictionary:
			fd["category"] = _map_meal(str(fd.get("category", "")))

func _save_data() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"foods": foods, "days": days}))

func entries_for(key: String) -> Array:
	var arr = days.get(key, [])
	return arr if arr is Array else []

func total_for(key: String) -> int:
	var sum := 0
	for e in entries_for(key):
		sum += int(e.get("kcal", 0)) * int(e.get("portions", 1))
	return sum

func meal_total(key: String, meal: String) -> int:
	var sum := 0
	for e in entries_for(key):
		if str(e.get("meal", "")) == meal:
			sum += int(e.get("kcal", 0)) * int(e.get("portions", 1))
	return sum

func meal_count(key: String, meal: String) -> int:
	var n := 0
	for e in entries_for(key):
		if str(e.get("meal", "")) == meal:
			n += int(e.get("portions", 1))
	return n

func food_ingredients(fd: Dictionary) -> Array:
	var ing = fd.get("ingredients", [])
	return ing if ing is Array else []

func ingredients_kcal(ingredients: Array, excluded: Array = []) -> int:
	var sum := 0
	for i in ingredients.size():
		if i < excluded.size() and bool(excluded[i]):
			continue
		sum += int(ingredients[i].get("kcal", 0))
	return sum

func food_kcal(fd: Dictionary) -> int:
	# Danie ze skladnikami: kcal porcji = suma skladnikow. Bez: wpisane kcal.
	var ing := food_ingredients(fd)
	return ingredients_kcal(ing) if not ing.is_empty() else int(fd.get("kcal", 0))

func create_food(food_name: String, category: String, kcal: int, icon: String, ingredients: Array = [], photo: String = "") -> bool:
	if food_name.strip_edges() == "" or not (category in MEALS):
		return false
	var clean: Array = []
	for ing in ingredients:
		if ing is Dictionary and str(ing.get("name", "")).strip_edges() != "" and int(ing.get("kcal", 0)) > 0:
			clean.append({"name": str(ing["name"]).strip_edges(), "kcal": int(ing["kcal"])})
	if ingredients.size() != clean.size():
		return false  # skladnik bez nazwy albo bez kcal
	var total := ingredients_kcal(clean) if not clean.is_empty() else kcal
	if total <= 0:
		return false
	var fd := {"name": food_name.strip_edges(), "category": category, "kcal": total, "icon": icon}
	if photo != "":
		fd["photo"] = photo
	if not clean.is_empty():
		fd["ingredients"] = clean
	foods.append(fd)
	_save_data()
	return true

func delete_food(index: int) -> void:
	if index >= 0 and index < foods.size():
		foods.remove_at(index)
		_save_data()

func add_entry_from_food(food_idx: int, category: String, portions: int, excluded: Array = []) -> bool:
	# Dodawac mozna tylko do dzis i tylko z utworzonego jedzenia.
	# excluded: odjete skladniki dania (np. bez mizerii). Bez skladnikow dziala jak wczesniej.
	if view != "add" and view != "day":
		return false
	if food_idx < 0 or food_idx >= foods.size() or portions <= 0 or not (category in MEALS):
		return false
	var fd: Dictionary = foods[food_idx]
	var ing := food_ingredients(fd)
	var kcal := food_kcal(fd)
	var kept: Array = []
	if not ing.is_empty():
		kcal = ingredients_kcal(ing, excluded)
		for i in ing.size():
			if i < excluded.size() and bool(excluded[i]):
				continue
			kept.append({"name": str(ing[i].get("name", "")), "kcal": int(ing[i].get("kcal", 0))})
	if kcal <= 0:
		return false  # odjeto wszystkie skladniki
	var entry := {"meal": category, "name": str(fd.get("name", "")), "kcal": kcal,
		"portions": portions, "icon": str(fd.get("icon", "🍽️"))}
	if str(fd.get("photo", "")) != "":
		entry["photo"] = str(fd["photo"])
	if not kept.is_empty():
		entry["ingredients"] = kept
	var arr := entries_for(today_key).duplicate()
	arr.append(entry)
	days[today_key] = arr
	_save_data()
	return true

func delete_entry(index: int) -> void:
	if view != "day":
		return
	var arr := entries_for(today_key).duplicate()
	if index >= 0 and index < arr.size():
		arr.remove_at(index)
		days[today_key] = arr
		_save_data()

# ---------- style ----------
func _style(color: Color, radius: int = 24, border: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.content_margin_left = 26
	s.content_margin_right = 26
	s.content_margin_top = 18
	s.content_margin_bottom = 18
	if border.a > 0:
		s.set_border_width_all(2)
		s.border_color = border
	return s

func _label(text: String, size: int, color: Color = WHITE, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _button(text: String, bg: Color, fg: Color = WHITE, size: int = 30, radius: int = 24) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 78)
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_stylebox_override("normal", _style(bg, radius))
	b.add_theme_stylebox_override("hover", _style(bg.lightened(0.07), radius))
	b.add_theme_stylebox_override("pressed", _style(bg.darkened(0.08), radius))
	b.focus_mode = Control.FOCUS_NONE
	return b

func _icon_label(icon: String, size: int = 42) -> Label:
	var l := _label(icon, size, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	l.custom_minimum_size = Vector2(68, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _photo_texture(path: String) -> Texture2D:
	if path == "" or not FileAccess.file_exists(path):
		return null
	if photo_cache.has(path):
		return photo_cache[path]
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	photo_cache[path] = tex
	return tex

func _photo_thumb(path: String, w: int, h: int) -> Control:
	# Miniatura zdjecia jedzenia; bez zdjecia placeholder galerii
	var tex := _photo_texture(path)
	if tex == null:
		var l := _label("🖼️", int(h * 0.55), MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		l.custom_minimum_size = Vector2(w, h)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		return l
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = Vector2(w, h)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.clip_contents = true
	return tr

func _card() -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", _style(CARD, 26))
	return c

func _field(placeholder: String, text: String, number: bool = false) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.text = text
	le.custom_minimum_size = Vector2(0, 84)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.add_theme_font_size_override("font_size", 34)
	le.add_theme_color_override("font_color", WHITE)
	le.add_theme_color_override("font_placeholder_color", MUTED)
	le.add_theme_stylebox_override("normal", _style(CARD, 20))
	le.add_theme_stylebox_override("focus", _style(CARD, 20, YELLOW))
	if number:
		le.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	return le

func _category_picker(selected: int) -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(0, 112)
	ob.add_theme_font_size_override("font_size", 40)
	ob.add_theme_color_override("font_color", WHITE)
	ob.add_theme_color_override("font_hover_color", WHITE)
	ob.add_theme_color_override("font_pressed_color", YELLOW)
	ob.add_theme_stylebox_override("normal", _style(CARD, 24))
	ob.add_theme_stylebox_override("hover", _style(CARD2, 24))
	ob.add_theme_stylebox_override("pressed", _style(CARD2, 24))
	ob.focus_mode = Control.FOCUS_NONE
	for i in MEALS.size():
		ob.add_item("%s  %s" % [MEAL_ICONS[i], MEALS[i]], i)
	ob.selected = selected
	# Rozwijane menu kategorii: duze napisy i duze pola do klikania palcem
	var popup := ob.get_popup()
	popup.add_theme_font_size_override("font_size", 42)
	popup.add_theme_color_override("font_color", WHITE)
	popup.add_theme_color_override("font_hover_color", YELLOW)
	popup.add_theme_color_override("font_separator_color", MUTED)
	popup.add_theme_stylebox_override("panel", _style(CARD, 24))
	popup.add_theme_stylebox_override("hover", _style(CARD2, 18))
	popup.add_theme_constant_override("v_separation", 26)
	popup.add_theme_constant_override("item_start_padding", 28)
	popup.add_theme_constant_override("item_end_padding", 28)
	return ob

func _back_button(target: String) -> Button:
	# Duza, wyrazna strzalka wstecz w karcie - latwa do trafienia palcem
	var back := _button("←", CARD, YELLOW, 64, 28)
	back.custom_minimum_size = Vector2(112, 96)
	back.pressed.connect(func() -> void: view = target; _refresh())
	return back

# ---------- baza ----------
func _build_base() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)
	root = VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)
	# Natywny wybor zdjecia z galerii telefonu (Android SAF picker).
	# ACCESS_FILESYSTEM + use_native_dialog = systemowy picker, bez uprawnien aparatu.
	gallery_dialog = FileDialog.new()
	gallery_dialog.title = "Wybierz zdjęcie z galerii"
	gallery_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	gallery_dialog.access = FileDialog.ACCESS_FILESYSTEM
	gallery_dialog.use_native_dialog = true
	gallery_dialog.filters = PackedStringArray([
		"*.jpg,*.jpeg,*.png,*.webp;Zdjęcia;image/jpeg,image/png,image/webp"])
	gallery_dialog.file_selected.connect(_on_gallery_photo_selected)
	add_child(gallery_dialog)
	gallery_dialog.visible = false
	# Powiadomienie o aktualizacji po wejsciu do aplikacji
	update_banner = PanelContainer.new()
	update_banner.add_theme_stylebox_override("panel", _style(CARD2, 24))
	update_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	update_banner.offset_left = 24
	update_banner.offset_right = -24
	update_banner.offset_top = 24
	update_banner.z_index = 100
	var uv := VBoxContainer.new()
	uv.add_theme_constant_override("separation", 12)
	update_banner.add_child(uv)
	update_label = _label("🔄 Jest aktualizacja KalorieDnia!", 34, YELLOW)
	uv.add_child(update_label)
	var uh := HBoxContainer.new()
	uh.add_theme_constant_override("separation", 12)
	uv.add_child(uh)
	var dl := _button("⬇️ Pobierz nowy APK", YELLOW, Color.BLACK, 30, 20)
	dl.custom_minimum_size = Vector2(0, 84)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dl.pressed.connect(func() -> void: OS.shell_open(APK_DOWNLOAD_URL))
	uh.add_child(dl)
	var later := _button("Później", CARD, WHITE, 30, 20)
	later.custom_minimum_size = Vector2(180, 84)
	later.pressed.connect(func() -> void: update_banner.visible = false)
	uh.add_child(later)
	update_banner.visible = false
	add_child(update_banner)
	update_http = HTTPRequest.new()
	update_http.timeout = 10.0
	update_http.request_completed.connect(_on_update_response)
	add_child(update_http)
	# Zolty plus w prawym dolnym rogu, nad dolnymi zakladkami
	fab = _button("+", YELLOW, Color.BLACK, 64, 60)
	fab.custom_minimum_size = Vector2(118, 118)
	fab.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	fab.position = Vector2(-150, -254)
	fab.size = Vector2(118, 118)
	fab.pressed.connect(_on_fab)
	add_child(fab)

func _check_for_update() -> void:
	# Sprawdza version.json w repo; nowszy version_code = powiadomienie.
	if update_http == null:
		return
	var err := update_http.request(UPDATE_CHECK_URL)
	if err != OK:
		pass  # brak internetu - bez powiadomienia, aplikacja dziala dalej

func _on_update_response(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if code != 200:
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return
	if int(data.get("version_code", 0)) > APP_VERSION_CODE:
		var vn := str(data.get("version_name", ""))
		update_label.text = "🔄 Jest aktualizacja KalorieDnia%s!" % ((" " + vn) if vn != "" else "")
		update_banner.visible = true

func _on_permission_result(_permission: String, _granted: bool) -> void:
	if view == "gallery":
		_refresh()

func _on_fab() -> void:
	if view == "foods":
		create_error = ""
		view = "create"
	elif view == "day":
		add_error = ""
		add_portions = 1
		if add_food_idx >= foods.size():
			add_food_idx = -1
		view = "add"
	_refresh()

func _clear_root() -> void:
	for c in root.get_children():
		root.remove_child(c)
		c.free()

func _scroll_box() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	scroll.add_child(v)
	return v

func _bottom_nav(active: String) -> void:
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 8)
	root.add_child(nav)
	var items := [["day", "🏠", "Dzień"], ["foods", "🍽️", "Jedzenie"], ["stats", "📊", "Statystyki"]]
	for it in items:
		var is_active: bool = it[0] == active
		var b := _button("%s\n%s" % [it[1], it[2]], CARD if is_active else BG,
			YELLOW if is_active else MUTED, 29, 20)
		b.custom_minimum_size = Vector2(0, 112)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var target: String = it[0]
		b.pressed.connect(func() -> void: view = target; _refresh())
		nav.add_child(b)

func _refresh() -> void:
	_clear_root()
	fab.visible = view == "day" or view == "foods"
	match view:
		"day":
			_screen_day()
		"add":
			_screen_add()
		"foods":
			_screen_foods()
		"create":
			_screen_create()
		"gallery":
			_screen_gallery()
		"stats":
			_screen_stats()

# ---------- ekran: Dzien ----------
func _screen_day() -> void:
	root.add_child(_label("📅  Dzisiaj, %s  ⌄" % _pretty_short(today_key), 36))
	var v := _scroll_box()
	var entries := entries_for(today_key)
	for mi in MEALS.size():
		var meal: String = MEALS[mi]
		var row := _button("", CARD, WHITE, 32, 24)
		row.custom_minimum_size = Vector2(0, 104)
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 26
		h.offset_right = -26
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 18)
		row.add_child(h)
		h.add_child(_icon_label(MEAL_ICONS[mi]))
		var nl := _label(meal, 34)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(nl)
		var kl := _label("%d kcal  ›" % meal_total(today_key, meal), 29, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		kl.autowrap_mode = TextServer.AUTOWRAP_OFF
		kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(kl)
		var captured: int = mi
		row.pressed.connect(func() -> void:
			expanded_meal = -1 if expanded_meal == captured else captured
			_refresh())
		v.add_child(row)
		if expanded_meal == mi:
			var shown := 0
			for idx in entries.size():
				var e: Dictionary = entries[idx]
				if str(e.get("meal", "")) != meal:
					continue
				shown += 1
				var er := HBoxContainer.new()
				er.add_theme_constant_override("separation", 12)
				v.add_child(er)
				var portions := int(e.get("portions", 1))
				er.add_child(_photo_thumb(str(e.get("photo", "")), 84, 84))
				var txt := str(e.get("name", ""))
				if portions > 1:
					txt += " ×%d" % portions
				var e_ing := food_ingredients(e)
				if not e_ing.is_empty():
					var names: Array = []
					for ing in e_ing:
						names.append(str(ing.get("name", "")))
					txt += "\n      " + " + ".join(names)
				var el := _label("    " + txt, 29)
				el.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				er.add_child(el)
				var ek := _label("%d kcal" % (int(e.get("kcal", 0)) * portions), 28, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
				ek.autowrap_mode = TextServer.AUTOWRAP_OFF
				er.add_child(ek)
				var del := _button("✕", CARD2, RED, 26, 16)
				del.custom_minimum_size = Vector2(62, 58)
				var cap_idx: int = idx
				del.pressed.connect(func() -> void: delete_entry(cap_idx); _refresh())
				er.add_child(del)
			if shown == 0:
				v.add_child(_label("    Nic tu jeszcze nie ma. Dodaj plusem w prawym dolnym rogu.", 26, MUTED))
	var total_card := _card()
	v.add_child(total_card)
	var tv := VBoxContainer.new()
	total_card.add_child(tv)
	tv.add_child(_label("🔥  Łącznie dziś:", 29, MUTED))
	tv.add_child(_label("%d kcal" % total_for(today_key), 58, YELLOW))
	_bottom_nav("day")

# ---------- ekran: Dodaj posilek (wybor z utworzonych) ----------
func _screen_add() -> void:
	var head := HBoxContainer.new()
	root.add_child(head)
	head.add_child(_back_button("day"))
	var ht := _label("Dodaj posiłek", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ht.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(ht)
	var spacer := _label("", 38)
	spacer.custom_minimum_size = Vector2(112, 0)
	head.add_child(spacer)
	var v := _scroll_box()
	var photo_now := ""
	if add_food_idx >= 0 and add_food_idx < foods.size():
		photo_now = str(foods[add_food_idx].get("photo", ""))
	var big := _photo_thumb(photo_now, 300, 300)
	big.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(big)
	if foods.is_empty():
		v.add_child(_label("Nie masz jeszcze utworzonego jedzenia.\nNajpierw utwórz je w zakładce Jedzenie, potem wybierzesz je tutaj.", 30, MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		var go := _button("Utwórz jedzenie", YELLOW, Color.BLACK, 34, 24)
		go.custom_minimum_size = Vector2(0, 92)
		go.pressed.connect(func() -> void: create_error = ""; view = "create"; _refresh())
		v.add_child(go)
		return
	v.add_child(_label("Wybierz jedzenie:", 28, MUTED))
	for i in foods.size():
		var fd: Dictionary = foods[i]
		var sel := i == add_food_idx
		var b := _button("      %s\n      %s • %d kcal / porcja" % [str(fd.get("name", "")),
			str(fd.get("category", "")), food_kcal(fd)],
			CARD2 if sel else CARD, YELLOW if sel else WHITE, 30, 22)
		b.custom_minimum_size = Vector2(0, 116)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var thumb := _photo_thumb(str(fd.get("photo", "")), 92, 92)
		thumb.position = Vector2(14, 12)
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(thumb)
		var cap: int = i
		b.pressed.connect(func() -> void:
			add_food_idx = cap
			add_excluded = []
			add_category = MEALS.find(str(foods[cap].get("category", "Śniadanie")))
			if add_category < 0:
				add_category = 0
			add_error = ""
			_refresh())
		v.add_child(b)
	# skladniki wybranego dania (opcjonalne): mozna odjac np. mizerie
	if add_food_idx >= 0 and add_food_idx < foods.size():
		var sel_ing := food_ingredients(foods[add_food_idx])
		if not sel_ing.is_empty():
			while add_excluded.size() < sel_ing.size():
				add_excluded.append(false)
			v.add_child(_label("Składniki (odznacz, żeby odjąć):", 28, MUTED))
			for i in sel_ing.size():
				var ing: Dictionary = sel_ing[i]
				var off: bool = bool(add_excluded[i])
				var ib := _button("%s  %s — %d kcal" % ["⬜" if off else "✅", str(ing.get("name", "")), int(ing.get("kcal", 0))],
					CARD, MUTED if off else WHITE, 29, 20)
				ib.custom_minimum_size = Vector2(0, 76)
				ib.alignment = HORIZONTAL_ALIGNMENT_LEFT
				var cap_i: int = i
				ib.pressed.connect(func() -> void:
					add_excluded[cap_i] = not bool(add_excluded[cap_i])
					add_error = ""
					_refresh())
				v.add_child(ib)
			v.add_child(_label("Razem porcja: %d kcal" % ingredients_kcal(sel_ing, add_excluded), 30, YELLOW))
	v.add_child(_label("Ilość porcji", 28, MUTED))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 14)
	v.add_child(prow)
	var minus := _button("−", CARD, WHITE, 40, 20)
	minus.custom_minimum_size = Vector2(150, 84)
	minus.pressed.connect(func() -> void: add_portions = maxi(1, add_portions - 1); _refresh())
	prow.add_child(minus)
	var pl := _label(str(add_portions), 42, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prow.add_child(pl)
	var plus := _button("+", CARD, WHITE, 40, 20)
	plus.custom_minimum_size = Vector2(150, 84)
	plus.pressed.connect(func() -> void: add_portions = mini(20, add_portions + 1); _refresh())
	prow.add_child(plus)
	v.add_child(_label("Kategoria", 28, MUTED))
	var picker := _category_picker(add_category)
	picker.item_selected.connect(func(i: int) -> void: add_category = i)
	v.add_child(picker)
	if add_error != "":
		v.add_child(_label(add_error, 27, RED))
	var save := _button("Zapisz", YELLOW, Color.BLACK, 36, 26)
	save.custom_minimum_size = Vector2(0, 96)
	save.pressed.connect(func() -> void:
		if add_food_idx < 0:
			add_error = "Najpierw wybierz jedzenie z listy."
			_refresh()
			return
		if add_entry_from_food(add_food_idx, MEALS[add_category], add_portions, add_excluded):
			view = "day"
			_refresh()
		else:
			add_error = "Zostaw chociaż jeden składnik."
			_refresh())
	v.add_child(save)

# ---------- zakladka: Jedzenie (utworzone) ----------
func _screen_foods() -> void:
	root.add_child(_label("🍽️  Moje jedzenie", 38))
	root.add_child(_label("Utwórz jedzenie raz, potem dodawaj je do dnia plusem.", 27, MUTED))
	var v := _scroll_box()
	if foods.is_empty():
		v.add_child(_label("Nie ma jeszcze żadnego jedzenia.\nNaciśnij żółty plus w prawym dolnym rogu i utwórz pierwsze, np. naleśniki.", 30, MUTED))
	for i in foods.size():
		var fd: Dictionary = foods[i]
		var card := _card()
		v.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		card.add_child(h)
		h.add_child(_photo_thumb(str(fd.get("photo", "")), 104, 104))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(info)
		info.add_child(_label(str(fd.get("name", "")), 34))
		info.add_child(_label("%s • %d kcal / porcja" % [str(fd.get("category", "")), food_kcal(fd)], 27, MUTED))
		var f_ing := food_ingredients(fd)
		if not f_ing.is_empty():
			var parts: Array = []
			for ing in f_ing:
				parts.append("%s %d" % [str(ing.get("name", "")), int(ing.get("kcal", 0))])
			info.add_child(_label(" + ".join(parts) + " kcal", 25, MUTED))
		var del := _button("✕", CARD2, RED, 26, 16)
		del.custom_minimum_size = Vector2(62, 62)
		var cap: int = i
		del.pressed.connect(func() -> void:
			delete_food(cap)
			if add_food_idx == cap:
				add_food_idx = -1
			_refresh())
		h.add_child(del)
	_bottom_nav("foods")

# ---------- ekran: Utworz jedzenie ----------
func _screen_create() -> void:
	var head := HBoxContainer.new()
	root.add_child(head)
	head.add_child(_back_button("foods"))
	var ht := _label("Utwórz jedzenie", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ht.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(ht)
	var spacer := _label("", 38)
	spacer.custom_minimum_size = Vector2(112, 0)
	head.add_child(spacer)
	var v := _scroll_box()
	var big_photo := _photo_thumb(create_photo, 320, 320)
	big_photo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(big_photo)
	var gallery_btn := _button("🖼️  Wybierz zdjęcie z galerii" if create_photo == "" else "🖼️  Zmień zdjęcie z galerii", YELLOW, Color.BLACK, 34, 24)
	gallery_btn.custom_minimum_size = Vector2(0, 96)
	gallery_btn.pressed.connect(func() -> void:
		_request_gallery_permission()
		view = "gallery"
		_refresh())
	v.add_child(gallery_btn)
	if create_photo != "":
		var rm_photo := _button("Usuń zdjęcie", CARD, RED, 28, 20)
		rm_photo.custom_minimum_size = Vector2(0, 72)
		rm_photo.pressed.connect(func() -> void: create_photo = ""; _refresh())
		v.add_child(rm_photo)
	v.add_child(_label("Zdjęcie wybierasz z galerii telefonu. Kopia zapisuje się tylko w aplikacji.", 25, MUTED))
	v.add_child(_label("Nazwa produktu", 28, MUTED))
	var name_field := _field("Naleśniki", create_name)
	name_field.text_changed.connect(func(t: String) -> void: create_name = t)
	v.add_child(name_field)
	if create_ingredients.is_empty():
		v.add_child(_label("Kalorie na porcję", 28, MUTED))
		var kcal_row := HBoxContainer.new()
		kcal_row.add_theme_constant_override("separation", 12)
		v.add_child(kcal_row)
		var kcal_field := _field("350", create_kcal, true)
		kcal_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kcal_field.text_changed.connect(func(t: String) -> void: create_kcal = t)
		kcal_row.add_child(kcal_field)
		var unit := _label("kcal", 30, MUTED)
		unit.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		kcal_row.add_child(unit)
	# skladniki OPCJONALNE: w niektorych daniach nie trzeba
	v.add_child(_label("Składniki (opcjonalnie, np. ziemniaki + mięso + mizeria):", 28, MUTED))
	for i in create_ingredients.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		var ing_name := _field("składnik", str(create_ingredients[i].get("name", "")))
		ing_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_n: int = i
		ing_name.text_changed.connect(func(t: String) -> void: create_ingredients[cap_n]["name"] = t)
		row.add_child(ing_name)
		var ing_kcal := _field("kcal", str(create_ingredients[i].get("kcal", "")), true)
		ing_kcal.custom_minimum_size = Vector2(150, 84)
		ing_kcal.size_flags_horizontal = Control.SIZE_SHRINK_END
		ing_kcal.text_changed.connect(func(t: String) -> void: create_ingredients[cap_n]["kcal"] = t)
		row.add_child(ing_kcal)
		var del_ing := _button("✕", CARD2, RED, 26, 16)
		del_ing.custom_minimum_size = Vector2(62, 84)
		del_ing.pressed.connect(func() -> void:
			create_ingredients.remove_at(cap_n)
			_refresh())
		row.add_child(del_ing)
	var add_ing := _button("+ Dodaj składnik", CARD, YELLOW, 29, 20)
	add_ing.custom_minimum_size = Vector2(0, 76)
	add_ing.pressed.connect(func() -> void:
		create_ingredients.append({"name": "", "kcal": ""})
		create_error = ""
		_refresh())
	v.add_child(add_ing)
	if not create_ingredients.is_empty():
		var ing_sum := 0
		for ing in create_ingredients:
			ing_sum += int(str(ing.get("kcal", "")).strip_edges())
		v.add_child(_label("Razem porcja: %d kcal (suma składników)" % ing_sum, 30, YELLOW))
	v.add_child(_label("Kategoria", 28, MUTED))
	var picker := _category_picker(create_category)
	picker.item_selected.connect(func(i: int) -> void: create_category = i)
	v.add_child(picker)
	if create_error != "":
		v.add_child(_label(create_error, 27, RED))
	var save := _button("Zapisz", YELLOW, Color.BLACK, 36, 26)
	save.custom_minimum_size = Vector2(0, 96)
	save.pressed.connect(func() -> void:
		var kcal := int(create_kcal.strip_edges())
		if create_name.strip_edges() == "":
			create_error = "Wpisz nazwę produktu."
			_refresh()
			return
		var ing_list: Array = []
		for ing in create_ingredients:
			ing_list.append({"name": str(ing.get("name", "")).strip_edges(),
				"kcal": int(str(ing.get("kcal", "")).strip_edges())})
		if ing_list.is_empty() and kcal <= 0:
			create_error = "Wpisz kalorie na porcję, np. 350."
			_refresh()
			return
		if create_food(create_name, MEALS[create_category], kcal, create_icon, ing_list, create_photo):
			create_name = ""
			create_kcal = ""
			create_ingredients = []
			create_photo = ""
			create_error = ""
			view = "foods"
			_refresh()
		else:
			create_error = "Każdy składnik musi mieć nazwę i kalorie."
			_refresh())
	v.add_child(save)


# ---------- galeria: siatka zdjec z aparatu/galerii ----------
func _request_gallery_permission() -> void:
	if OS.get_name() != "Android":
		return
	var granted := OS.get_granted_permissions()
	if not ("android.permission.READ_MEDIA_IMAGES" in granted):
		OS.request_permission("android.permission.READ_MEDIA_IMAGES")

func _scan_gallery_photos() -> Array:
	# Zdjecia z aparatu i galerii (DCIM/Camera, Pictures...), najnowsze pierwsze.
	var found: Dictionary = {}
	for base in GALLERY_DIRS:
		_scan_gallery_dir(base, 0, found)
	var list: Array = found.values()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["time"]) > int(b["time"]))
	return list.slice(0, 60)

func _scan_gallery_dir(dir_path: String, depth: int, found: Dictionary) -> void:
	if depth > 2:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full := dir_path + "/" + name
			if dir.current_is_dir():
				_scan_gallery_dir(full, depth + 1, found)
			elif name.get_extension().to_lower() in ["jpg", "jpeg", "png", "webp"]:
				if not found.has(full):
					found[full] = {"path": full, "time": FileAccess.get_modified_time(full)}
		name = dir.get_next()
	dir.list_dir_end()

func _gallery_thumb(path: String) -> Texture2D:
	if gallery_thumb_cache.has(path):
		return gallery_thumb_cache[path]
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	var scale := 240.0 / maxf(img.get_width(), img.get_height())
	if scale < 1.0:
		img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)),
			Image.INTERPOLATE_BILINEAR)
	var tex := ImageTexture.create_from_image(img)
	gallery_thumb_cache[path] = tex
	return tex

func _screen_gallery() -> void:
	var head := HBoxContainer.new()
	root.add_child(head)
	head.add_child(_back_button("create"))
	var ht := _label("🖼️ Galeria", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ht.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(ht)
	var spacer := _label("", 38)
	spacer.custom_minimum_size = Vector2(112, 0)
	head.add_child(spacer)
	var photos := _scan_gallery_photos()
	if photos.is_empty():
		var v := _scroll_box()
		v.add_child(_label("Nie widzę zdjęć z galerii. Zezwól aplikacji na dostęp do zdjęć, a potem wróć tutaj.", 30, MUTED))
		var perm := _button("Zezwól na zdjęcia", YELLOW, Color.BLACK, 32, 22)
		perm.custom_minimum_size = Vector2(0, 92)
		perm.pressed.connect(func() -> void:
			_request_gallery_permission()
			_refresh())
		v.add_child(perm)
		var files := _button("Otwórz pliki telefonu", CARD, WHITE, 30, 22)
		files.custom_minimum_size = Vector2(0, 84)
		files.pressed.connect(func() -> void: gallery_dialog.popup_centered_ratio(0.92))
		v.add_child(files)
		return
	root.add_child(_label("Wybierz zdjęcie jedzenia:", 28, MUTED))
	var v := _scroll_box()
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var buttons: Array = []
	for item in photos:
		var path: String = item["path"]
		var b := _button("🖼️", CARD, MUTED, 44, 18)
		b.custom_minimum_size = Vector2(205, 205)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var cap: String = path
		b.pressed.connect(func() -> void: _on_gallery_photo_selected(cap))
		grid.add_child(b)
		buttons.append([b, path])
	_load_gallery_thumbs(buttons)

func _load_gallery_thumbs(buttons: Array) -> void:
	# Miniatury doczytywane partiami, zeby siatka pokazala sie od razu.
	for pair in buttons:
		if view != "gallery":
			return
		var b: Button = pair[0]
		if is_instance_valid(b):
			var tex := _gallery_thumb(pair[1])
			if tex != null:
				b.icon = tex
				b.text = ""
		await get_tree().process_frame

# ---------- galeria: import wybranego zdjecia ----------
func _on_gallery_photo_selected(path: String) -> void:
	var imported := _import_gallery_photo(path)
	if imported == "":
		create_error = "Nie udało się wczytać tego zdjęcia. Wybierz inne z galerii (JPG, PNG albo WebP)."
	else:
		create_photo = imported
		create_error = ""
	view = "create"
	_refresh()

func _import_gallery_photo(path: String) -> String:
	# Na Androidzie natywny picker zwraca content:// URI. Czytamy bajty przez
	# FileAccess (Godot obsluguje SAF) i zapisujemy zmniejszona kopie w user://,
	# zeby miniatura dzialala tez po zamknieciu aplikacji.
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var length := f.get_length()
	if length <= 0 or length > 40 * 1024 * 1024:
		return ""
	var bytes := f.get_buffer(length)
	var img := Image.new()
	var err := ERR_INVALID_DATA
	if bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
		if err == OK:
			_apply_exif_orientation(img, _jpeg_exif_orientation(bytes))
	elif bytes.size() >= 8 and bytes[0] == 0x89 and bytes[1] == 0x50:
		err = img.load_png_from_buffer(bytes)
	elif bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" \
			and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(bytes)
	if err != OK or img.is_empty():
		return ""
	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	var scale := minf(1.0, 900.0 / maxf(img.get_width(), img.get_height()))
	if scale < 1.0:
		img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)),
			Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute("user://photos")
	var out := "user://photos/food_%d.jpg" % int(Time.get_unix_time_from_system() * 1000.0)
	if img.save_jpg(out, 0.85) != OK:
		return ""
	photo_cache.erase(out)
	return out

func _jpeg_exif_orientation(bytes: PackedByteArray) -> int:
	# Minimalny odczyt orientacji EXIF z JPEG (tag 0x0112), zeby zdjecia
	# z galerii nie byly obrocane bokiem.
	var i := 2
	while i + 4 <= bytes.size():
		if bytes[i] != 0xFF:
			return 1
		var marker := bytes[i + 1]
		if marker == 0xDA or marker == 0xD9:
			return 1
		var seg_len := (bytes[i + 2] << 8) | bytes[i + 3]
		if seg_len < 2 or i + 2 + seg_len > bytes.size():
			return 1
		if marker == 0xE1 and seg_len >= 14 and bytes.slice(i + 4, i + 8).get_string_from_ascii() == "Exif" \
				and bytes[i + 8] == 0 and bytes[i + 9] == 0:
			return _tiff_orientation(bytes, i + 10)
		i += 2 + seg_len
	return 1

func _tiff_orientation(bytes: PackedByteArray, tiff: int) -> int:
	if tiff + 8 > bytes.size():
		return 1
	var little := bytes[tiff] == 0x49 and bytes[tiff + 1] == 0x49
	var big := bytes[tiff] == 0x4D and bytes[tiff + 1] == 0x4D
	if not little and not big:
		return 1
	var u16 := func(off: int) -> int:
		return (bytes[off] | (bytes[off + 1] << 8)) if little else ((bytes[off] << 8) | bytes[off + 1])
	var u32 := func(off: int) -> int:
		return (bytes[off] | (bytes[off + 1] << 8) | (bytes[off + 2] << 16) | (bytes[off + 3] << 24)) if little \
			else ((bytes[off] << 24) | (bytes[off + 1] << 16) | (bytes[off + 2] << 8) | bytes[off + 3])
	if int(u16.call(tiff + 2)) != 42:
		return 1
	var ifd: int = tiff + int(u32.call(tiff + 4))
	if ifd + 2 > bytes.size():
		return 1
	var count: int = int(u16.call(ifd))
	for n in count:
		var entry: int = ifd + 2 + n * 12
		if entry + 12 > bytes.size():
			return 1
		if int(u16.call(entry)) == 0x0112:
			var value: int = int(u16.call(entry + 8))
			return value if value >= 1 and value <= 8 else 1
	return 1

func _apply_exif_orientation(img: Image, orientation: int) -> void:
	match orientation:
		2:
			img.flip_x()
		3:
			img.rotate_180()
		4:
			img.flip_y()
		5:
			img.flip_x()
			img.rotate_90(CLOCKWISE)
		6:
			img.rotate_90(CLOCKWISE)
		7:
			img.flip_x()
			img.rotate_90(COUNTERCLOCKWISE)
		8:
			img.rotate_90(COUNTERCLOCKWISE)

# ---------- ekran: Statystyki ----------
func _screen_stats() -> void:
	root.add_child(_label("📊  Statystyki", 38))
	var week := HBoxContainer.new()
	week.add_theme_constant_override("separation", 10)
	root.add_child(week)
	var keys := week_keys(today_key)
	for i in keys.size():
		var key: String = keys[i]
		var sel := key == stats_date
		var b := _button("%s\n%s" % [DAYS_SHORT[i], _day_month(key)],
			YELLOW if sel else CARD, Color.BLACK if sel else WHITE, 27, 20)
		b.custom_minimum_size = Vector2(0, 96)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap: String = key
		b.pressed.connect(func() -> void: stats_date = cap; _refresh())
		week.add_child(b)
	var v := _scroll_box()
	var total_card := _card()
	v.add_child(total_card)
	var tv := VBoxContainer.new()
	total_card.add_child(tv)
	tv.add_child(_label("🔥  Suma kalorii — %s" % _pretty_short(stats_date), 28, MUTED))
	tv.add_child(_label("%d kcal" % total_for(stats_date), 56, YELLOW))
	if stats_date != today_key:
		v.add_child(_label("Poprzedni dzień możesz tylko oglądać, bez edycji.", 26, MUTED))
	for mi in MEALS.size():
		var meal: String = MEALS[mi]
		var card := _card()
		v.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		card.add_child(h)
		h.add_child(_icon_label(MEAL_ICONS[mi]))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(info)
		info.add_child(_label(meal, 33))
		info.add_child(_label("%d×" % meal_count(stats_date, meal), 26, MUTED))
		var kl := _label("%d kcal" % meal_total(stats_date, meal), 30, WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		kl.autowrap_mode = TextServer.AUTOWRAP_OFF
		kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(kl)
	# starsze dni spoza tego tygodnia
	var older: Array = []
	for key in days.keys():
		if not (str(key) in keys) and str(key) != today_key:
			older.append(str(key))
	older.sort()
	older.reverse()
	if not older.is_empty():
		v.add_child(_label("Poprzednie dni:", 28, MUTED))
		for key in older:
			var b := _button("%s   •   %d kcal" % [_pretty_short(key), total_for(key)], CARD, WHITE, 29, 20)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var cap: String = key
			b.pressed.connect(func() -> void: stats_date = cap; _refresh())
			v.add_child(b)
	_bottom_nav("stats")

# ---------- screenshoty ----------
func _shots() -> void:
	DirAccess.make_dir_recursive_absolute("user://photos")
	var sample := Image.load_from_file("res://icon.png")
	if sample != null:
		sample.save_jpg("user://photos/sample.jpg", 0.9)
	foods = [
		{"name": "Naleśniki", "category": "Śniadanie", "kcal": 320, "icon": "🥞", "photo": "user://photos/sample.jpg"},
		{"name": "Zupa pomidorowa", "category": "Obiad", "kcal": 640, "icon": "🍲"},
		{"name": "Kotlet z ziemniakami", "category": "Drugie danie", "kcal": 420, "icon": "🍗",
			"ingredients": [{"name": "ziemniaki", "kcal": 180}, {"name": "mięso", "kcal": 200}, {"name": "mizeria", "kcal": 40}]},
		{"name": "Babeczka", "category": "Przekąski", "kcal": 210, "icon": "🧁"},
		{"name": "Kanapki", "category": "Kolacja", "kcal": 390, "icon": "🥪"},
	]
	days = {today_key: [
		{"meal": "Śniadanie", "name": "Naleśniki", "kcal": 320, "portions": 1, "icon": "🥞", "photo": "user://photos/sample.jpg"},
		{"meal": "Obiad", "name": "Zupa pomidorowa", "kcal": 640, "portions": 1, "icon": "🍲"},
		{"meal": "Drugie danie", "name": "Kotlet z ziemniakami", "kcal": 420, "portions": 1, "icon": "🍗"},
		{"meal": "Przekąski", "name": "Babeczka", "kcal": 210, "portions": 1, "icon": "🧁"},
		{"meal": "Kolacja", "name": "Kanapki", "kcal": 390, "portions": 1, "icon": "🥪"},
	]}
	var plan := [["day", "podglad-dzien.png"], ["add", "podglad-dodaj.png"],
		["foods", "podglad-jedzenie.png"], ["stats", "podglad-statystyki.png"],
		["add_ing", "podglad-skladniki.png"], ["create_ing", "podglad-tworzenie-skladniki.png"],
		["create_cat", "podglad-kategoria.png"], ["create_photo", "podglad-zdjecie.png"]]
	for step in plan:
		view = step[0]
		if view == "add":
			add_food_idx = 0
			add_excluded = []
			add_category = 0
			add_portions = 1
		elif view == "add_ing":
			view = "add"
			add_food_idx = 2
			add_excluded = [false, false, true]  # bez mizerii
			add_category = 2
			add_portions = 1
		elif view == "create_ing":
			view = "create"
			create_name = "Kotlet z ziemniakami"
			create_category = 2
			create_icon = "🍗"
			create_ingredients = [{"name": "ziemniaki", "kcal": "180"},
				{"name": "mięso", "kcal": "200"}, {"name": "mizeria", "kcal": "40"}]
		if view == "create_photo":
			view = "create"
			create_name = "Naleśniki"
			create_kcal = "320"
			create_category = 0
			create_ingredients = []
			create_photo = "user://photos/sample.jpg"
		var open_cat := view == "create_cat"
		if open_cat:
			view = "create"
			create_name = "Naleśniki"
			create_kcal = "350"
			create_category = 0
			create_icon = "🥞"
			create_ingredients = []
		_refresh()
		await RenderingServer.frame_post_draw
		if open_cat:
			for node in find_children("*", "ScrollContainer", true, false):
				(node as ScrollContainer).scroll_vertical = 100000
			await RenderingServer.frame_post_draw
			for node in root.find_children("*", "OptionButton", true, false):
				(node as OptionButton).show_popup()
			await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://" + step[1])
		print("SHOT ", step[1])
	get_tree().quit(0)

# ---------- test ----------
func _self_test() -> void:
	var ok := true
	foods = []
	days = {}
	view = "foods"
	ok = ok and create_food("Naleśniki", "Śniadanie", 350, "🥞")
	ok = ok and create_food("Zupa", "Obiad", 300, "🍲")
	ok = ok and not create_food("", "Obiad", 100, "🍲")
	ok = ok and not create_food("X", "Obiad", 0, "🍲")
	ok = ok and not create_food("X", "Podwieczorek", 100, "🍲")
	view = "add"
	ok = ok and add_entry_from_food(0, "Śniadanie", 2)
	ok = ok and add_entry_from_food(1, "Obiad", 1)
	ok = ok and total_for(today_key) == 1000
	ok = ok and meal_total(today_key, "Śniadanie") == 700
	ok = ok and meal_count(today_key, "Śniadanie") == 2
	ok = ok and not add_entry_from_food(99, "Obiad", 1)
	ok = ok and not add_entry_from_food(0, "Obiad", 0)
	# przeszly dzien: tylko podglad, bez edycji
	days["2020-01-06"] = [{"meal": "Kolacja", "name": "kanapka", "kcal": 250, "portions": 1, "icon": "🥪"}]
	view = "stats"
	stats_date = "2020-01-06"
	ok = ok and not add_entry_from_food(0, "Kolacja", 1)
	ok = ok and total_for("2020-01-06") == 250
	ok = ok and monday_of_week("2020-01-08") == "2020-01-06"  # sroda -> poniedzialek
	ok = ok and week_keys("2020-01-08").size() == 5
	ok = ok and week_keys("2020-01-08")[4] == "2020-01-10"  # piatek
	ok = ok and _map_meal("Przekąska 2") == "Przekąski"
	# usuniecie jedzenia nie rusza wpisow dnia
	delete_food(0)
	ok = ok and foods.size() == 1 and total_for(today_key) == 1000
	view = "day"
	delete_entry(0)
	ok = ok and total_for(today_key) == 300
	# skladniki opcjonalne: danie z ziemniakami/miesem/mizeria
	view = "foods"
	ok = ok and create_food("Kotlet z ziemniakami", "Drugie danie", 0, "🍗",
		[{"name": "ziemniaki", "kcal": 180}, {"name": "mięso", "kcal": 200}, {"name": "mizeria", "kcal": 40}])
	var dish_idx := foods.size() - 1
	ok = ok and food_kcal(foods[dish_idx]) == 420
	ok = ok and not create_food("Zle", "Obiad", 0, "🍲", [{"name": "", "kcal": 50}])
	ok = ok and not create_food("Zle", "Obiad", 0, "🍲", [{"name": "cos", "kcal": 0}])
	view = "add"
	ok = ok and add_entry_from_food(dish_idx, "Drugie danie", 1, [false, false, true])  # bez mizerii
	ok = ok and total_for(today_key) == 300 + 380
	ok = ok and food_ingredients(entries_for(today_key)[-1]).size() == 2
	ok = ok and not add_entry_from_food(dish_idx, "Drugie danie", 1, [true, true, true])
	ok = ok and add_entry_from_food(dish_idx, "Drugie danie", 1)  # wszystkie skladniki
	ok = ok and total_for(today_key) == 300 + 380 + 420
	# danie bez skladnikow dalej jak wczesniej (jedna porcja kcal)
	ok = ok and add_entry_from_food(0, "Obiad", 1)
	ok = ok and total_for(today_key) == 300 + 380 + 420 + 300
	# zdjecie z galerii: import kopii, zapisane przy jedzeniu i wpisie dnia
	view = "foods"
	DirAccess.make_dir_recursive_absolute("user://photos")
	var test_img := Image.create(8, 8, false, Image.FORMAT_RGB8)
	test_img.fill(Color(1, 0, 0))
	ok = ok and test_img.save_jpg("user://photos/test.jpg", 0.9) == OK
	ok = ok and create_food("Ze zdjeciem", "Kolacja", 123, "🍽️", [], "user://photos/test.jpg")
	var photo_idx := foods.size() - 1
	ok = ok and str(foods[photo_idx].get("photo", "")) == "user://photos/test.jpg"
	ok = ok and _photo_texture("user://photos/test.jpg") != null
	view = "add"
	ok = ok and add_entry_from_food(photo_idx, "Kolacja", 1)
	ok = ok and str(entries_for(today_key)[-1].get("photo", "")) == "user://photos/test.jpg"
	# wybor z galerii: natywny dialog + import pliku do user://photos
	ok = ok and gallery_dialog != null and gallery_dialog.use_native_dialog
	ok = ok and APP_VERSION_CODE >= 4 and APK_DOWNLOAD_URL.ends_with("KalorieDnia.apk")
	ok = ok and update_banner != null and not update_banner.visible
	_on_update_response(0, 200, PackedStringArray(), JSON.stringify({"version_code": APP_VERSION_CODE + 1, "version_name": "9.9"}).to_utf8_buffer())
	ok = ok and update_banner.visible
	update_banner.visible = false
	_on_update_response(0, 200, PackedStringArray(), JSON.stringify({"version_code": APP_VERSION_CODE}).to_utf8_buffer())
	ok = ok and not update_banner.visible
	ok = ok and _scan_gallery_photos().size() >= 0 and GALLERY_DIRS[0].ends_with("DCIM/Camera")
	ok = ok and gallery_dialog.access == FileDialog.ACCESS_FILESYSTEM
	ok = ok and gallery_dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE
	ok = ok and "image/jpeg" in ",".join(gallery_dialog.filters)
	var gallery_src := Image.create(1200, 600, false, Image.FORMAT_RGB8)
	gallery_src.fill(Color(0, 0.6, 0.2))
	ok = ok and gallery_src.save_png("user://photos/gallery-source.png") == OK
	var imported := _import_gallery_photo("user://photos/gallery-source.png")
	ok = ok and imported.begins_with("user://photos/food_") and imported.ends_with(".jpg")
	ok = ok and _photo_texture(imported) != null
	var imported_img := Image.load_from_file(imported)
	ok = ok and imported_img != null and imported_img.get_width() == 900 and imported_img.get_height() == 450
	ok = ok and _import_gallery_photo("user://photos/nie-ma-takiego.jpg") == ""
	# 3 poprawki: duze menu kategorii, duza strzalka wstecz
	var picker := _category_picker(0)
	ok = ok and picker.custom_minimum_size.y >= 110
	ok = ok and picker.get_popup().get_theme_font_size("font_size") >= 40
	ok = ok and picker.get_popup().get_theme_constant("v_separation") >= 20
	picker.free()
	var back_btn := _back_button("day")
	ok = ok and back_btn.custom_minimum_size.x >= 110 and back_btn.custom_minimum_size.y >= 90
	back_btn.free()
	_load_data()
	view = "day"
	_refresh()
	print("KALORIEDNIA SELF-TEST OK" if ok else "KALORIEDNIA SELF-TEST FAIL")
	get_tree().quit(0 if ok else 1)
