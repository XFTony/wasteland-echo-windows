extends SceneTree
## Real viewport events verify every card, stable hit areas and input modality.

var _checks: int = 0
var _failures: Array[String] = []
var _commands: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	# Desktop cursor resets during resizing can interleave with injected viewport events.
	# Only the standalone QA window uses synthetic input exclusively.
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_input_event_callback(func(_event: InputEvent) -> void: pass)
	var packed: PackedScene = load("res://scenes/game_root.tscn") as PackedScene
	var game: Node = packed.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	var session: GameSession = game.get("session")
	session.save_data.tutorialSkipped = true
	session.action("deploy")
	var model: RunSimulation = game.get("simulation")
	model.run.player.xp = model.run.player.xpNext
	model.check_level_up()
	var battle: BattleView = game.get("battle")
	battle.action_requested.disconnect(Callable(game, "_handle_action"))
	battle.action_requested.connect(func(command: String) -> void: _commands.append(command))
	for dimensions: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(640, 360)]:
		var prior: Control = root.gui_get_focus_owner()
		var prior_id: String = str(prior.option.id) if prior is UpgradeCard else ""
		root.size = dimensions
		battle.refresh()
		await process_frame
		await process_frame
		var cards: Array[UpgradeCard] = _cards(battle)
		if not prior_id.is_empty():
			var focused: Control = root.gui_get_focus_owner()
			_check(focused is UpgradeCard and str(focused.option.id) == prior_id, str(dimensions) + " resize preserves selected upgrade")
		cards[0].grab_focus()
		_check(cards.size() == 4, str(dimensions) + " has all four cards")
		_mouse(Vector2(-100, -100))
		await process_frame
		_settle(cards)
		_check(cards[0].has_focus() and not cards[0].interaction_active(), str(dimensions) + " default focus does not latch mouse hover")
		await _snapshot("cards-%dx%d-idle" % [dimensions.x, dimensions.y])
		for index: int in range(cards.size()):
			var card: UpgradeCard = cards[index]
			var before: Rect2 = card.get_global_rect()
			_mouse(before.get_center())
			await process_frame
			_settle(cards)
			_check(card.interaction_active() and card._hover > 0.98, str(dimensions) + " card " + str(index + 1) + " enters hover")
			_check(before == card.get_global_rect(), str(dimensions) + " card hit area stays still")
			_check(_active_count(cards) == 1, str(dimensions) + " pointer has only one active card")
			if dimensions == Vector2i(1280, 720):
				await _snapshot("cards-720-hover-" + str(index + 1))
			_mouse(before.end - Vector2(2, 2))
			await process_frame
			_settle(cards)
			_check(card.interaction_active(), str(dimensions) + " hover remains stable at slot edge")
			var count: int = _commands.size()
			_click(before.get_center())
			await process_frame
			_check(_commands.size() == count + 1 and _commands.back() == "upgrade:" + str(card.option.id), str(dimensions) + " click emits matching option")
			_mouse(Vector2(-100, -100))
			await process_frame
			_settle(cards)
			_check(not card.interaction_active() and card._hover < 0.01, str(dimensions) + " card returns after pointer exits")
		cards[1].grab_focus()
		var key := InputEventKey.new()
		key.physical_keycode = KEY_TAB
		key.keycode = KEY_TAB
		key.pressed = true
		root.push_input(key)
		await process_frame
		_check(_active_count(cards) == 1 and battle._navigation_focus_enabled, str(dimensions) + " keyboard navigation activates current focus only")
		_mouse(cards[0].get_global_rect().get_center())
		await process_frame
		_settle(cards)
		_check(cards[0].interaction_active() and _active_count(cards) == 1, str(dimensions) + " pointer takes over from keyboard")
	model.save.settings.reducedMotion = true
	battle.refresh()
	await process_frame
	var reduced_cards: Array[UpgradeCard] = _cards(battle)
	_mouse(reduced_cards[0].get_global_rect().get_center())
	await process_frame
	_settle(reduced_cards)
	_check(reduced_cards[0].interaction_active(), "reduced motion retains visible active feedback")
	await _snapshot("cards-reduced-motion")
	for card: UpgradeCard in reduced_cards:
		_check(card.visual_transform.is_equal_approx(Transform2D.IDENTITY) and card.modulate.a == 1, "reduced motion has no lift, tilt, scale or reveal fade")
	model.save.settings.gamepadEnabled = true
	var joy := InputEventJoypadMotion.new()
	joy.axis = JOY_AXIS_LEFT_X
	joy.axis_value = 0.8
	root.push_input(joy)
	await process_frame
	_check(battle._navigation_focus_enabled and _active_count(reduced_cards) == 1, "gamepad modality uses navigation focus without retaining pointer highlight")
	game.call("_return_to_menu")
	await process_frame
	session.save_data.settings.reducedMotion = false
	game.call("_play_startup")
	var normal_intro: StartupView = game.get("startup")
	normal_intro._process(0.5)
	_check(not normal_intro._finished, "normal startup retains its animated duration")
	await _snapshot("startup-normal")
	normal_intro.skip()
	_check(game.get("startup") == null, "normal startup can be skipped")
	session.save_data.settings.reducedMotion = true
	session.save_data.settings.gamepadEnabled = false
	game.call("_play_startup")
	var quiet_intro: StartupView = game.get("startup")
	quiet_intro._process(0.1)
	_check(quiet_intro.reduced_motion and not quiet_intro._finished, "startup receives the reduced motion preference")
	var disabled_button := InputEventJoypadButton.new()
	disabled_button.button_index = JOY_BUTTON_A
	disabled_button.pressed = true
	quiet_intro._input(disabled_button)
	_check(not quiet_intro._finished, "disabled gamepad cannot skip the startup overlay")
	await _snapshot("startup-reduced-motion")
	quiet_intro._process(0.7)
	_check(game.get("startup") == null, "reduced motion startup finishes after the shorter static interval")
	await _test_counter(game, session)
	await _test_menu_settings(game, session)
	game.set_process(false)
	var audio: NativeAudio = game.get("audio")
	audio.shutdown()
	game.queue_free()
	await process_frame
	await create_timer(0.25).timeout
	print("GODOT_UI_INTERACTION " + JSON.stringify({"checks": _checks, "resolutions": 5, "failures": _failures,
		"scope": "Native viewport pointer, click and navigation events; not physical device acceptance"}))
	quit(0 if _failures.is_empty() else 1)


func _test_counter(game: Node, session: GameSession) -> void:
	var menu: MenuView = game.get("menu")
	var original: Dictionary = session.save_data.duplicate(true)
	original.settings.reducedMotion = false
	for dimensions: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		root.size = dimensions
		session.save_data.settings.uiScale = 1.2 if dimensions.x == 960 else 1.0
		session.action("shop")
		session.action("stockTab:weapon")
		await process_frame
		await process_frame
		var item: Dictionary = menu.page_data.items[1]
		var balance: int = session.save_data.currencies.copper
		await _click_action(menu, "inspectStock:" + item.id)
		_check(menu.page_data.chosen.id == item.id and session.save_data.currencies.copper == balance, "inspect without paying")
		await _snapshot("front-stock-%d" % dimensions.y)
		await _click_action(menu, "stockTab:equipment")
		_check(menu.page_data.chosen.category == "equipment", "direct armor tab")
		var before: Dictionary = session.save_data.duplicate(true)
		var trial: String = ItemPresentation.fitting(session, menu.page_data.definition)
		_check(session.save_data == before and trial.contains("生命"), "try on without modifying equipment or balance")
		_check(_action(menu, "buy:" + menu.page_data.chosen.id).disabled, "insufficient funds prevent checkout")
		await _snapshot("front-armor-%d" % dimensions.y)
		session.save_data.currencies.copper = 2000
		session.action("stockTab:equipment")
		await process_frame
		await process_frame
		var coat: Dictionary = menu.page_data.chosen
		await _click_action(menu, "buy:" + coat.id)
		_check(session.save_data.equippedEquipment[menu.page_data.definition.slot] == coat.grantId, "equipment purchase wears displayed slot")
		session.save_data.currencies.copper = balance
		await _click_action(menu, "stockTab:outfit")
		_check(menu.page_data.chosen.category == "outfit", "direct outfit tab")
		await _click_action(menu, "stockTab:weapon")
		await _click_action(menu, "shopPage:1")
		_check(menu.page_data.page == 1, "next shelf")
		await _click_action(menu, "shopPage:0")
		await _click_action(menu, "inspectStock:" + item.id)
		await _click_action(menu, "buy:" + item.id)
		_check(session.save_data.currencies.copper == balance - int(item.price), "precise receipt")
		_check(menu.gesture == "stamp", "purchase gives receipt stamp")
		await _snapshot("front-paid-%d" % dimensions.y)
		_check(_action(menu, "buy:" + item.id) == null, "owned goods cannot be bought twice")
		await _click_action(menu, "selectWeapon:" + item.grantId)
		_check(session.selected("Weapon") == item.grantId, "direct swap")
		session.save_data.unlockedWeapons = session.catalog.all("weapons").keys()
		session.action("inventory")
		await process_frame
		await process_frame
		await _snapshot("front-bag-%d" % dimensions.y)
		await _click_action(menu, "inventoryPage:1")
		await _snapshot("front-bag-second-%d" % dimensions.y)
		_check(menu.page_data.page == 1, "second pocket page")
		session.save_data.clear()
		session.save_data.merge(original.duplicate(true))
		session.inventory_page = 0
		session.action("back")
		session.action("back")
	session.store.persist()


func _test_menu_settings(game: Node, session: GameSession) -> void:
	var menu: MenuView = game.get("menu")
	session.save_data.settings.gamepadEnabled = true
	for dimensions: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		root.size = dimensions
		session.save_data.settings.uiScale = 1.2 if dimensions.x == 960 else 1.0
		session.action("back")
		await process_frame
		await process_frame
		await _snapshot("front-home-%d" % dimensions.y)
		await _click_action(menu, "start")
		_check(session.page == GameSession.Page.DEPLOYMENT, "the main action opens deployment")
		session.action("back")
		await process_frame
		await process_frame
		await _click_action(menu, "settings")
		_check(session.page == GameSession.Page.SETTINGS and _action(menu, "adjust:music:1") != null,
			"%s home opens the audio and display settings" % dimensions)
		await _snapshot("front-settings-%d" % dimensions.y)
		await _click_action(menu, "toggle:obliqueView")
		_check(not session.save_data.settings.obliqueView, "flat view selection")
		await _click_action(menu, "toggle:obliqueView")
		_check(session.save_data.settings.obliqueView, "restore oblique projection")
		var tab: RadioButton = _action(menu, "settingsSection:assists")
		var tab_position: Vector2 = tab.position if tab != null else Vector2.ZERO
		await _click_action(menu, "settingsSection:assists")
		_check(session.settings_section == 1 and _action(menu, "toggle:gamepadEnabled") != null,
			"%s assist and gamepad controls are reachable" % dimensions)
		tab = _action(menu, "settingsSection:assists")
		_check(tab != null and tab.position == tab_position, "section changes keep navigation in place")
		await _click_action(menu, "toggle:reducedMotion")
		_check(session.save_data.settings.reducedMotion, "reduced motion available for legacy settings")
		menu.feedback("shopPage:1", "page")
		_check(menu.motion == 1.0, "no visual offset in reduced mode")
		await _snapshot("front-assists-%d" % dimensions.y)
		await _click_action(menu, "toggle:reducedMotion")
		await _click_action(menu, "settingsSection:controls")
		var bind_count: int = 0
		for region: Dictionary in menu.action_regions():
			if str(region.action).begins_with("bind:"):
				bind_count += 1
			var rect := Rect2(region.x, region.y, region.w, region.h)
			_check(root.get_visible_rect().encloses(rect), "%s %s stays in the viewport" % [dimensions, region.action])
		_check(bind_count == SaveCodec.BINDING_ORDER.size(), "all keyboard bindings remain available")
		await _snapshot("front-keys-%d" % dimensions.y)
		await _click_action(menu, "back")
		session.settings_section = 0
	session.action("deploy")
	await process_frame
	var model: RunSimulation = game.get("simulation")
	var battle: BattleView = game.get("battle")
	model.toggle_pause()
	await process_frame
	await _snapshot("front-pause")
	var elapsed: float = model.run.elapsed
	await _click_action(battle, "pauseSettings")
	_check(model.screen == GameSession.Screen.PAUSED and menu.visible and not battle.visible, "pause opens settings without resuming")
	var replay: RadioButton = _action(menu, "replayStartup")
	_check(replay != null and replay.disabled, "startup replay is safely disabled in a run")
	await _snapshot("front-in-run-settings")
	var music: float = session.save_data.settings.music
	await _click_action(menu, "adjust:music:-1")
	_check(float(model.save.settings.music) < music and model.run.elapsed == elapsed, "audio changes apply during a frozen run")
	var focus: Control = root.gui_get_focus_owner()
	_check(focus is RadioButton and focus.action_id == "adjust:music:-1", "focus stays on the changed numeric control")
	await _click_action(menu, "settingsSection:controls")
	await _click_action(menu, "bind:fire")
	_press_key(KEY_ENTER)
	await process_frame
	_check(session.pending_binding == "fire", "Enter is routed to binding validation instead of activating a button")
	_press_key(KEY_Z)
	await process_frame
	_check(session.pending_binding.is_empty() and session.save_data.keyBindings.fire == "KeyZ", "focused binding accepts a new key in a paused run")
	await _click_action(menu, "bind:moveUp")
	_press_key(KEY_ESCAPE)
	await process_frame
	_check(menu.visible and session.pending_binding.is_empty(), "Escape first cancels a binding")
	_press_key(KEY_ESCAPE)
	await process_frame
	_check(not menu.visible and battle.visible and model.screen == GameSession.Screen.PAUSED, "Escape returns only to pause")
	await _click_action(battle, "pauseSettings")
	var owner: Control = root.gui_get_focus_owner()
	if owner != null:
		owner.release_focus()
	_press_joy(JOY_BUTTON_DPAD_DOWN)
	await process_frame
	_check(root.gui_get_focus_owner() in menu.get_children(), "gamepad direction enters settings focus")
	_press_joy(JOY_BUTTON_B)
	await process_frame
	_check(battle.visible and not menu.visible and model.screen == GameSession.Screen.PAUSED, "gamepad return preserves pause")
	await _click_action(battle, "resume")
	_check(model.screen == GameSession.Screen.RUNNING and model.run.elapsed == elapsed, "closing settings preserves the active run")


func _action(view: Control, id: String) -> RadioButton:
	for child: Node in view.get_children():
		if child is RadioButton and child.action_id == id:
			return child
	return null


func _click_action(view: Control, id: String) -> void:
	var button: RadioButton = _action(view, id)
	if button == null or button.disabled:
		_check(false, "enabled button missing: " + id)
		return
	_click(button.get_global_rect().get_center())
	await process_frame
	await process_frame


func _press_key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		root.push_input(event)


func _press_joy(index: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = index
		event.pressed = pressed
		root.push_input(event)


func _cards(battle: BattleView) -> Array[UpgradeCard]:
	var cards: Array[UpgradeCard] = []
	for control: Control in battle._buttons:
		if control is UpgradeCard:
			cards.append(control)
	return cards


func _settle(cards: Array[UpgradeCard]) -> void:
	for step: int in range(14):
		for card: UpgradeCard in cards:
			card._process(0.1)


func _active_count(cards: Array[UpgradeCard]) -> int:
	var count: int = 0
	for card: UpgradeCard in cards:
		if card.interaction_active():
			count += 1
	return count


func _mouse(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event)


func _click(point: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _snapshot(name: String) -> void:
	var is_front_end: bool = name.begins_with("front-")
	var flag: String = "--qa-front-end-visual" if is_front_end else "--qa-ui-visual"
	if flag not in OS.get_cmdline_user_args():
		return
	await RenderingServer.frame_post_draw
	var relative: String = "front-end-ui/screenshots" if is_front_end else "echo-ground-ui"
	var directory: String = ProjectSettings.globalize_path("res://../output/" + relative)
	DirAccess.make_dir_recursive_absolute(directory)
	_check(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "screenshot " + name)
