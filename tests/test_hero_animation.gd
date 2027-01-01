extends SceneTree

## Этап H1: витрина и воспроизведение анимаций авторского героя (HeroShowcase).
## Проверяет fps/loop/кадры/события по манифесту animations.json, детерминизм
## advance(delta), nearest-фильтрацию и загрузку identity/кадров через AssetLibrary.

const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroShowcase = preload("res://scripts/presentation/ui/hero_showcase.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var session = GameSession.new("", MemorySaveRepository.new())
	session.new_game_seed = 424242
	session.load_or_create()
	var view: Dictionary = session.get_authored_hero_view("magnus")
	if view.is_empty():
		printerr("FAIL: Magnus authored view unavailable")
		quit(1)
		return
	_test_show_and_identity(view)
	_test_idle_loop_and_determinism(view)
	_test_attack_non_loop_and_event(view)
	_test_skill_cast_event(view)
	_test_hurt_death_walk(view)
	_test_buttons_and_edge_cases(view)
	_test_large_delta_and_invalid_frames(view)
	print("\nHero animation tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _new_showcase(view: Dictionary) -> Dictionary:
	var showcase = HeroShowcase.new()
	showcase.set_assets(AssetLibrary.new())
	var frames: Array = []
	var events: Array = []
	var finished: Array = []
	showcase.frame_changed.connect(func(animation: String, frame_index: int) -> void:
		frames.append("%s:%d" % [animation, frame_index])
	)
	showcase.event_triggered.connect(func(animation: String, event: Dictionary) -> void:
		events.append("%s:%s@%d" % [animation, String(event.get("type", "")), int(event.get("frame", -1))])
	)
	showcase.animation_finished.connect(func(animation: String) -> void:
		finished.append(animation)
	)
	showcase.show_hero(view)
	return {"showcase": showcase, "frames": frames, "events": events, "finished": finished}

func _test_show_and_identity(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	_check(showcase.has_hero(), "showcase: hero available")
	_check(not showcase.empty_label_visible(), "showcase: empty label hidden when hero present")
	_check(showcase.available_animations() == ["idle", "walk", "attack", "skill", "hurt", "death"], "showcase: six standard animations in order (%s)" % str(showcase.available_animations()))
	_check(showcase.animation_buttons_count() == 6, "showcase: six animation buttons")
	_check(showcase.current_animation() == "idle", "showcase: starts with idle")
	_check(showcase.current_frame() == 0, "showcase: starts at frame 0")
	_check(showcase.current_fps() == 6, "showcase: idle fps 6 (got %d)" % showcase.current_fps())
	_check(showcase.frame_count() == 4, "showcase: idle has 4 frames")
	_check(showcase.is_playing() and not showcase.is_finished(), "showcase: idle playing, not finished")
	_check(showcase.uses_nearest_filter(), "showcase: nearest texture filter for pixel art")
	_check(showcase.status_text().contains("Покой") and showcase.status_text().contains("6 FPS"), "showcase: status text describes playback (%s)" % showcase.status_text())
	var icon: Texture2D = showcase.icon_texture()
	var card: Texture2D = showcase.card_texture()
	var full_art: Texture2D = showcase.full_art_texture()
	var sprite: Texture2D = showcase.sprite_texture()
	_check(icon != null and icon.get_size() == Vector2(24, 24), "showcase: icon 24x24 loaded")
	_check(card != null and card.get_size() == Vector2(96, 128), "showcase: card 96x128 loaded")
	_check(full_art != null and full_art.get_size() == Vector2(480, 519), "showcase: full_art 480x519 from owner art loaded (got %s)" % (str(full_art.get_size()) if full_art != null else "null"))
	_check(sprite != null and sprite.get_size() == Vector2(48, 48), "showcase: sprite frame 48x48 loaded")
	_check(showcase._name_label.text == "Магнус" and showcase._title_label.text.contains("Паладин") and showcase._title_label.text.contains("SSR") and showcase._title_label.text.contains("5★"), "showcase: name/meta shows owner identity (%s / %s)" % [showcase._name_label.text, showcase._title_label.text])
	_check(showcase._title_label.text.contains("Свет") and showcase._title_label.text.contains("Танк") and showcase._title_label.text.contains("Поддержка"), "showcase: title shows element and roles (%s)" % showcase._title_label.text)
	_check((fixture["frames"] as Array) == ["idle:0"], "showcase: initial frame_changed idle:0 (%s)" % str(fixture["frames"]))
	showcase.free()

func _test_idle_loop_and_determinism(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	var frames: Array = fixture["frames"]
	var finished: Array = fixture["finished"]
	var step := 1.0 / 6.0
	showcase.advance(step)
	_check(showcase.current_frame() == 1, "idle: advance 1/6 -> frame 1")
	showcase.advance(step)
	showcase.advance(step)
	_check(showcase.current_frame() == 3, "idle: advance -> frame 3")
	var tex_frame3: Texture2D = showcase.sprite_texture()
	showcase.advance(step)
	_check(showcase.current_frame() == 0, "idle: loops back to frame 0")
	_check(showcase.is_playing() and not showcase.is_finished(), "idle: still playing after loop")
	_check((finished as Array).is_empty(), "idle: no animation_finished for looping animation")
	_check((frames as Array) == ["idle:0", "idle:1", "idle:2", "idle:3", "idle:0"], "idle: frame sequence deterministic (%s)" % str(frames))
	_check(showcase.sprite_texture() != tex_frame3, "idle: sprite texture changes between frames")
	# Детерминизм: второй экземпляр с теми же delta даёт ту же последовательность.
	var fixture2 := _new_showcase(view)
	var showcase2 = fixture2["showcase"]
	showcase2.advance(0.5)
	_check(showcase2.current_frame() == 3, "idle: 0.5s at 6 fps -> 3 frames (got %d)" % showcase2.current_frame())
	_check((fixture2["frames"] as Array) == ["idle:0", "idle:1", "idle:2", "idle:3"], "idle: large delta deterministic sequence")
	var fixture3 := _new_showcase(view)
	var showcase3 = fixture3["showcase"]
	var frames3: Array = fixture3["frames"]
	for i in range(4):
		showcase3.advance(step)
	_check((frames3 as Array) == ["idle:0", "idle:1", "idle:2", "idle:3", "idle:0"], "idle: repeated small steps match single large delta")
	# Дробные шаги накапливаются до кадра.
	var fixture4 := _new_showcase(view)
	var showcase4 = fixture4["showcase"]
	showcase4.advance(1.0 / 12.0)
	_check(showcase4.current_frame() == 0, "idle: half-frame does not advance")
	showcase4.advance(1.0 / 12.0)
	_check(showcase4.current_frame() == 1, "idle: two half-frames advance one frame")
	showcase.free()
	showcase2.free()
	showcase3.free()
	showcase4.free()

func _test_attack_non_loop_and_event(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	var frames: Array = fixture["frames"]
	var events: Array = fixture["events"]
	var finished: Array = fixture["finished"]
	(frames as Array).clear()
	_check(showcase.play("attack"), "attack: play returns true")
	_check(showcase.current_animation() == "attack" and showcase.current_frame() == 0, "attack: starts at frame 0")
	_check(showcase.current_fps() == 12 and showcase.frame_count() == 5, "attack: 12 fps, 5 frames")
	_check(showcase.status_text().contains("Атака"), "attack: status shows caption")
	var step := 1.0 / 12.0
	showcase.advance(step)
	_check(showcase.current_frame() == 1, "attack: frame 1 after 1/12")
	showcase.advance(step)
	_check(showcase.current_frame() == 2, "attack: frame 2 after 2/12")
	_check((events as Array) == ["attack:hit@2"], "attack: hit event fired once on frame 2 (%s)" % str(events))
	showcase.advance(step)
	showcase.advance(step)
	_check(showcase.current_frame() == 4 and showcase.is_playing() and not showcase.is_finished(), "attack: last frame holds while playing")
	_check((finished as Array).is_empty(), "attack: not finished before last frame duration elapsed")
	showcase.advance(step)
	_check(showcase.current_frame() == 4, "attack: stays on last frame")
	_check(showcase.is_finished() and not showcase.is_playing(), "attack: finished after full duration")
	_check((finished as Array) == ["attack"], "attack: animation_finished emitted once (%s)" % str(finished))
	_check((frames as Array) == ["attack:0", "attack:1", "attack:2", "attack:3", "attack:4"], "attack: frames sequence without repeats (%s)" % str(frames))
	_check((events as Array).size() == 1, "attack: hit event not repeated")
	# Повторный advance после завершения ничего не меняет.
	showcase.advance(1.0)
	_check(showcase.current_frame() == 4 and (finished as Array).size() == 1 and (events as Array).size() == 1, "attack: finished animation is stable")
	# Большой delta завершает анимацию тем же образом.
	showcase.play("attack")
	(events as Array).clear()
	(finished as Array).clear()
	showcase.advance(1.0)
	_check(showcase.is_finished() and showcase.current_frame() == 4, "attack: large delta completes at last frame")
	_check((events as Array) == ["attack:hit@2"] and (finished as Array) == ["attack"], "attack: large delta fires hit and finish once")
	showcase.free()

func _test_skill_cast_event(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	var events: Array = fixture["events"]
	var finished: Array = fixture["finished"]
	_check(showcase.play("skill"), "skill: play returns true")
	_check(showcase.current_fps() == 10 and showcase.frame_count() == 6, "skill: 10 fps, 6 frames")
	var step := 0.1
	showcase.advance(step * 4.0)
	_check(showcase.current_frame() == 4, "skill: frame 4 after 0.4s")
	_check((events as Array) == ["skill:cast@4"], "skill: cast event at frame 4 (%s)" % str(events))
	_check((finished as Array).is_empty(), "skill: not finished mid-animation")
	showcase.advance(step * 2.0)
	_check(showcase.current_frame() == 5 and showcase.is_finished(), "skill: finishes on frame 5")
	_check((finished as Array) == ["skill"], "skill: animation_finished once")
	showcase.free()

func _test_hurt_death_walk(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	var finished: Array = fixture["finished"]
	# hurt: 2 кадра, 10 fps, без цикла
	_check(showcase.play("hurt"), "hurt: play returns true")
	_check(showcase.current_fps() == 10 and showcase.frame_count() == 2, "hurt: 10 fps, 2 frames")
	showcase.advance(0.1)
	_check(showcase.current_frame() == 1 and showcase.is_playing(), "hurt: frame 1 after 0.1s")
	showcase.advance(0.1)
	_check(showcase.is_finished() and showcase.current_frame() == 1, "hurt: finishes on frame 1")
	# death: 5 кадров, 8 fps, без цикла
	_check(showcase.play("death"), "death: play returns true")
	_check(showcase.current_fps() == 8 and showcase.frame_count() == 5, "death: 8 fps, 5 frames")
	showcase.advance(5.0 / 8.0 + 0.0001)
	_check(showcase.current_frame() == 4 and showcase.is_finished() and not showcase.is_playing(), "death: completes after 5 frames")
	_check((finished as Array) == ["hurt", "death"], "hurt/death: animation_finished order (%s)" % str(finished))
	# walk: 6 кадров, 10 fps, цикл
	_check(showcase.play("walk"), "walk: play returns true")
	_check(showcase.current_fps() == 10 and showcase.frame_count() == 6, "walk: 10 fps, 6 frames")
	showcase.advance(0.1 * 6.0)
	_check(showcase.current_frame() == 0 and showcase.is_playing() and not showcase.is_finished(), "walk: loops to frame 0 after 6 frames")
	showcase.advance(0.1)
	_check(showcase.current_frame() == 1, "walk: continues after loop")
	showcase.free()

func _test_buttons_and_edge_cases(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	var finished: Array = fixture["finished"]
	# Переключение анимации кнопкой.
	var attack_button: Button = null
	for child in showcase._animations_row.get_children():
		if child is Button and (child as Button).text == "Атака":
			attack_button = child as Button
	_check(attack_button != null, "buttons: attack button exists")
	if attack_button != null:
		attack_button.pressed.emit()
		_check(showcase.current_animation() == "attack" and showcase.current_frame() == 0 and showcase.is_playing(), "buttons: attack button starts attack from frame 0")
	# Переключение на другую анимацию сбрасывает состояние.
	showcase.advance(0.25)
	_check(showcase.play("idle"), "switch: play idle mid-attack")
	_check(showcase.current_animation() == "idle" and showcase.current_frame() == 0, "switch: reset to idle frame 0")
	_check(showcase.is_playing() and not showcase.is_finished() and (finished as Array).is_empty(), "switch: no completion event on interrupt")
	# Неизвестная анимация не ломает состояние.
	_check(not showcase.play("jump"), "edge: unknown animation returns false")
	_check(showcase.current_animation() == "idle" and showcase.current_frame() == 0, "edge: state kept after unknown animation")
	# Нулевой/отрицательный delta не двигает кадр.
	showcase.advance(0.0)
	showcase.advance(-1.0)
	_check(showcase.current_frame() == 0, "edge: zero/negative delta ignored")
	# Пустой view — пустое состояние витрины.
	showcase.show_hero({})
	_check(not showcase.has_hero(), "edge: empty view -> no hero")
	_check(showcase.empty_label_visible(), "edge: empty label visible")
	_check(showcase.available_animations().is_empty() and showcase.animation_buttons_count() == 0, "edge: no animations for empty view")
	_check(showcase.sprite_texture() == null and showcase.card_texture() == null and showcase.full_art_texture() == null and showcase.icon_texture() == null, "edge: no textures for empty view")
	_check(not showcase.play("idle"), "edge: play on empty view returns false")
	# Повторный показ героя восстанавливает состояние.
	showcase.show_hero(view)
	_check(showcase.has_hero() and showcase.current_animation() == "idle" and showcase.animation_buttons_count() == 6, "edge: hero restored after empty state")
	showcase.free()

func _test_large_delta_and_invalid_frames(view: Dictionary) -> void:
	var fixture := _new_showcase(view)
	var showcase = fixture["showcase"]
	var frames: Array = fixture["frames"]
	_check(showcase.play("idle"), "large delta: play idle")
	(frames as Array).clear()
	showcase.advance(100.25)
	_check(showcase.current_frame() == 1, "large delta: deterministic modulo frame (got %d)" % showcase.current_frame())
	_check(showcase.is_playing() and not showcase.is_finished(), "large delta: loop still playing")
	_check((frames as Array).size() <= 20, "large delta: bounded frame signals (%d)" % (frames as Array).size())
	if not (frames as Array).is_empty():
		_check(String((frames as Array)[(frames as Array).size() - 1]) == "idle:1", "large delta: last emitted frame idle:1")
	# Non-loop при огромном delta завершается на последнем кадре, событие hit — один раз.
	(frames as Array).clear()
	(fixture["events"] as Array).clear()
	(fixture["finished"] as Array).clear()
	_check(showcase.play("attack"), "large delta: play attack")
	(frames as Array).clear()
	showcase.advance(100.0)
	_check(showcase.is_finished() and showcase.current_frame() == 4, "large delta: non-loop finishes at last frame")
	_check((fixture["finished"] as Array) == ["attack"], "large delta: single animation_finished (%s)" % str(fixture["finished"]))
	_check((fixture["events"] as Array) == ["attack:hit@2"], "large delta: hit event once (%s)" % str(fixture["events"]))
	# Повреждённый view (frames=null) не роняет витрину и не оставляет спрайт
	# предыдущего героя (в т.ч. на уже использованной витрине).
	var broken: Dictionary = view.duplicate(true)
	broken["animations"]["idle"]["frames"] = null
	showcase.show_hero(broken)
	_check(showcase.sprite_texture() == null, "broken view: stale sprite cleared when idle frames invalid")
	_check(showcase.is_playing() == false, "broken view: no playback with frames=null")
	var broken_fixture := _new_showcase(broken)
	var broken_showcase = broken_fixture["showcase"]
	_check(not broken_showcase.play("idle"), "broken view: play with frames=null returns false")
	broken_showcase.advance(1.0)
	_check(not broken_showcase.is_playing() or broken_showcase.current_animation() != "idle", "broken view: idle does not play with frames=null")
	_check(broken_showcase.sprite_texture() == null, "broken view: sprite stays empty")
	broken_showcase.free()
	showcase.show_hero(view)
	_check(showcase.view_signature() == HeroShowcase.view_signature_of(view), "view signature: matches same view")
	var changed: Dictionary = view.duplicate(true)
	changed["title"] = "Другой титул"
	_check(showcase.view_signature() != HeroShowcase.view_signature_of(changed), "view signature: changes when title changes")
	showcase.show_hero(changed)
	var changed_class: Dictionary = view.duplicate(true)
	changed_class["class"] = "Магус"
	_check(showcase.view_signature() != HeroShowcase.view_signature_of(changed_class), "view signature: changes when class changes")
	showcase.show_hero(changed_class)
	var changed_event: Dictionary = view.duplicate(true)
	changed_event["animations"]["attack"]["events"] = [{"frame": 3, "type": "hit"}]
	_check(showcase.view_signature() != HeroShowcase.view_signature_of(changed_event), "view signature: changes when animation events change")
	showcase.free()
