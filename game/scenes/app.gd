extends Control
## The root of the game: a paper background and one screen at a time (title,
## game or typing test). Screens ask to move on through their `navigate`
## signal. A language change rebuilds the current screen.

const TYPING_TEST := preload("res://scenes/typing/typing_test.tscn")

var _current := ""
var _screen: Node


func _ready() -> void:
	theme = UiKit.theme()
	var background := ColorRect.new()
	background.color = UiKit.PAPER
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	# Floating gains and sparkles (Motion) go on a layer above every screen,
	# so a screen rebuilding itself doesn't cut them short.
	var layer := CanvasLayer.new()
	layer.layer = 10
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.theme = theme
	overlay.add_to_group(Motion.OVERLAY_GROUP)
	layer.add_child(overlay)
	add_child(layer)
	Events.language_changed.connect(func(_locale: String) -> void: show_screen(_current))
	get_window().size_changed.connect(_fit)
	_fit()
	show_screen("title" if Settings.age_confirmed else "first_launch")


## Canvas units per CSS pixel. A roomy screen gets 1, so text is the size of
## a web page's; a little more on a big screen. A phone, or any window under
## 480 CSS pixels across or tall, is scaled down so its shorter side is 480
## units, as the base viewport has it.
static func zoom_for(css: Vector2) -> float:
	var fit := minf(css.x, css.y) / 480.0
	if fit < 1.0:
		return fit
	return clampf(css.y / 800.0, 1.0, 1.35)


## Sizes the canvas from the window's CSS size. Without this the base
## viewport (480x480, "expand") makes any landscape window 480 units tall,
## so a desktop browser showed a phone layout blown up 1.7 times.
func _fit() -> void:
	var win := get_window()
	if win.size.x <= 0 or win.size.y <= 0:
		return
	# On the web this is the browser's devicePixelRatio (1 when HiDPI is off).
	var pixel_ratio := maxf(DisplayServer.screen_get_scale(), 1.0)
	var scale := zoom_for(Vector2(win.size) / pixel_ratio) * pixel_ratio
	var units := Vector2i(maxi(1, roundi(win.size.x / scale)), maxi(1, roundi(win.size.y / scale)))
	if win.content_scale_size != units:
		win.content_scale_size = units


func show_screen(target: String) -> void:
	if _screen:
		remove_child(_screen)
		_screen.queue_free()
	match target:
		"game":
			_screen = GameScreen.new()
		"first_launch":
			_screen = FirstLaunchScreen.new()
		"typing_test":
			_screen = TYPING_TEST.instantiate()
		_:
			target = "title"
			_screen = TitleScreen.new()
	_current = target
	if _screen is Control:
		(_screen as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _screen.has_signal("navigate"):
		_screen.connect("navigate", show_screen)
	add_child(_screen)
