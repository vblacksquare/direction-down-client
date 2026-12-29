extends "res://tests/lib/case.gd"
## The logo at the start: the engine's splash is there and on its colour, it goes by itself, and at once on a key.


func run() -> void:
	check(not LogoIntro.wanted(), "nobody to see it here")
	var splash := str(ProjectSettings.get_setting("application/boot_splash/image"))
	check(splash != "" and ResourceLoader.exists(splash), "the engine's picture is there")
	check((ProjectSettings.get_setting("application/boot_splash/bg_color") as Color).is_equal_approx(UiStyle.ink), "on the same colour")
	var logo := LogoIntro.new()
	root.add_child(logo)
	eq(logo.mark.jaw, LogoMark.CLENCHED, "begins with the teeth clenched")
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	root.push_input(key)
	check(logo.time >= LogoIntro.LEAVES, "a key ends it")
	await until(func() -> bool: return not is_instance_valid(logo), 10.0, "gone")
