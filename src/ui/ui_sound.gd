class_name UiSound
extends Node
## The game's own interface sounds on every button and slider. A button with the meta "back" sounds like leaving.

const FOLDER := "res://shared/sounds/"

var _players: Dictionary = {}
var _last := 0


func _ready() -> void:
	for name: String in ["ui_hover_01", "ui_click_01", "ui_back_01", "ui_error_01", "ui_slider_01", "ui_click_02"]:
		var player := AudioStreamPlayer.new()
		player.stream = load(FOLDER + name + ".wav")
		player.max_polyphony = 3
		add_child(player)
		_players[name.get_slice("_", 1) + ("2" if name.ends_with("02") else "")] = player
	get_tree().node_added.connect(_wire)


func play(name: String) -> void:
	var player: AudioStreamPlayer = _players.get(name)
	var volume := float(Prefs.values.volume)
	if player == null or volume <= 0.01:
		return
	player.volume_db = linear_to_db(volume) - 6.0
	player.play()


func _wire(node: Node) -> void:
	if node is BaseButton:
		var button: BaseButton = node
		button.pressed.connect(func() -> void:
			play("back" if button.has_meta("back") else "click"))
		for signal_name: String in ["mouse_entered", "focus_entered"]:
			button.connect(signal_name, _hover.bind(button))
	elif node is HSlider:
		(node as HSlider).value_changed.connect(func(_v: float) -> void: play("slider"))


func _hover(button: BaseButton) -> void:
	# A page that builds itself anew gives the focus back: not a sound each time.
	if not button.disabled and Time.get_ticks_msec() - _last > 60 and button.is_visible_in_tree():
		_last = Time.get_ticks_msec()
		play("hover")
