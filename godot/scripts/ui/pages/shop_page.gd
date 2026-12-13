class_name ShopPage
extends RefCounted
## Inspect on the shelves, spend only at the counter.

const LABELS: Dictionary = {"weapon": "武器", "outfit": "服饰", "equipment": "护具"}
const TABLES: Dictionary = {"weapon": "weapons", "skin": "skins", "equipment": "equipment"}
const PER_PAGE: int = 6
const RUST := Color("853e26")


static func layout(view: MenuView) -> Dictionary:
	var compact: bool = view.size.y < 620 or view.size.x < 1000
	var pad: float = 12 if compact else 28
	var top: float = 105 if compact else 146
	var width: float = floorf((view.size.x - pad * 3) * 0.56)
	var shelves := Rect2(pad, top, width, view.size.y - top - pad - (42 if compact else 55))
	var ledger := Rect2(shelves.end.x + pad, top, view.size.x - width - pad * 3, view.size.y - top - pad)
	var stock: Array[Dictionary] = []
	for id: String in view.session.catalog.all("shopItems"):
		var item: Dictionary = view.session.catalog.parameters("shopItems", id)
		if item.category == view.session.shop_category:
			stock.append(item)
	var pages: int = maxi(1, ceili(stock.size() / float(PER_PAGE)))
	var page: int = clampi(view.session.shop_page, 0, pages - 1)
	var items: Array[Dictionary] = stock.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
	var chosen: Dictionary = items[0] if not items.is_empty() else {}
	for item: Dictionary in items:
		if item.id == view.session.shop_item:
			chosen = item
	return {"compact": compact, "pad": pad, "shelves": shelves, "ledger": ledger,
		"items": items, "chosen": chosen, "page": page, "pages": pages}


static func _price(item: Dictionary) -> String:
	return "%d %s" % [int(item.price), "金币" if item.currency == "gold" else "铜币"]


static func build(view: MenuView) -> void:
	var data: Dictionary = layout(view)
	view.page_data = data
	var pad: float = data.pad
	var shelf: Rect2 = data.shelves
	var ledger: Rect2 = data.ledger
	var compact: bool = data.compact
	view.add_action_button("back", "返回营地", Rect2(ledger.end.x - 121, pad, 121, 38))
	var stride: float = minf(140, shelf.size.x / 3)
	var i: int = 0
	for category: String in LABELS:
		view.add_action_button("stockTab:" + category, LABELS[category],
			Rect2(pad + i * stride, shelf.position.y - 44, stride - 8, 35),
			view.session.shop_category == category)
		i += 1
	var w: float = (shelf.size.x - 22) / 3
	var h: float = (shelf.size.y - 12) / 2
	for index: int in range(data.items.size()):
		var item: Dictionary = data.items[index]
		var state: Dictionary = EconomyRules.shop_state(view.session.save_data, item, 3)
		var rect := Rect2(shelf.position + Vector2(11 + index % 3 * w, 11 + floori(index / 3.0) * h),
			Vector2(w, h - 12))
		var detail: String = "已拥有" if state.owned else _price(item)
		if state.status in ["locked", "ruleLocked"]:
			detail = "锁定 · " + detail
		var card: RadioButton = view.add_action_button("inspectStock:" + item.id, item.name, rect, false, false, detail)
		card.equipped = item.id == data.chosen.id
		card.item_image = view.assets.item_texture(item.grantType, item.grantId)
	if data.pages > 1:
		for step: int in [-1, 1]:
			var x: float = pad if step < 0 else shelf.end.x - 114
			view.add_action_button("shopPage:%d" % posmod(data.page + step, data.pages),
				"‹ 上一页" if step < 0 else "下一页 ›", Rect2(x, view.size.y - pad - 34, 114, 34))
	if data.chosen.is_empty():
		return
	var chosen: Dictionary = data.chosen
	var kind: String = chosen.grantType
	var status: Dictionary = EconomyRules.shop_state(view.session.save_data, chosen, 3)
	var definition: Dictionary = view.session.catalog.parameters(TABLES[kind], chosen.grantId)
	var current: Dictionary = ItemPresentation.wearing(view.session, kind, definition)
	data["current"] = current
	data["definition"] = definition
	data["status"] = status
	var action: String = "buy:" + str(chosen.id)
	var label: String = "购入并穿戴" if kind == "equipment" else "购入"
	if status.owned:
		action = str({"equipment": "equip:", "weapon": "selectWeapon:", "skin": "selectSkin:"}[kind]) + str(chosen.grantId)
		label = "正在使用" if current.get("id") == chosen.grantId else "换上这件"
	elif status.status != "available":
		label = "余额不足" if status.status == "insufficient" else "尚未解锁"
	else:
		label += "  ·  " + _price(chosen)
	var enabled: bool = status.status == "available" or (status.owned and current.get("id") != chosen.grantId)
	var button: RadioButton = view.add_action_button(action, label, Rect2(ledger.position.x + 24, ledger.end.y - (58 if compact else 73),
		ledger.size.x - 48, 39 if compact else 50), false)
	button.disabled = not enabled


static func paint(view: MenuView) -> void:
	var data: Dictionary = view.page_data
	if not data.has("shelves"):
		return
	var shelf: Rect2 = data.shelves
	var ledger: Rect2 = data.ledger
	var pad: float = data.pad
	var compact: bool = data.compact
	var fonts: UiFonts = view.fonts
	var wallet: Dictionary = view.session.save_data.currencies
	var title_y: float = pad + 19
	view.draw_rect(Rect2(0, 0, view.size.x, title_y + 27), Color("14110cd9"))
	RadioPaint.radio_mark(view, Vector2(pad, title_y - 13), RadioPaint.GOLD, 1.1)
	fonts.title(view, "拾荒者商栈", Vector2(pad + 36, title_y), 27 if compact else 36)
	fonts.fit(view, "铜币  %d    金币  %d" % [wallet.copper, wallet.gold],
		Vector2(ledger.end.x - 145, title_y), 16, view.size.x - 2 * pad - 388, RadioPaint.GOLD, "right", 900)
	var hint: String = view.session.message if not view.session.message.is_empty() else "选中货签查看详情，确认购入才扣款"
	fonts.fit(view, hint, Vector2(ledger.end.x, ledger.position.y - 25), 14, ledger.size.x,
		RadioPaint.PAPER_LIGHT, "right", 800)
	view.draw_rect(shelf, Color("1d1611ee"))
	for i: int in range(4):
		var x: float = shelf.position.x + 6 + i * (shelf.size.x - 12) / 3
		view.draw_rect(Rect2(x - 4, shelf.position.y, 8, shelf.size.y), Color("442718"))
		view.draw_rect(Rect2(x - 4, shelf.position.y, 2, shelf.size.y), Color("70442b"))
	for i: int in range(3):
		var y: float = shelf.position.y + i * (shelf.size.y - 12) / 2
		RadioPaint.timber(view, Rect2(shelf.position.x, y, shelf.size.x, 12))
	if data.pages > 1:
		RadioPaint.surface(view, Rect2(shelf.get_center().x - 47, view.size.y - pad - 32, 94, 30))
		fonts.text(view, "%d / %d" % [data.page + 1, data.pages], Vector2(shelf.get_center().x, view.size.y - pad - 17),
			14, RadioPaint.PAPER_LIGHT, "center", 900, "mono")
	if not data.chosen.is_empty():
		var remaining: float = 1.0 - view.motion
		if view.gesture in ["slip", "page"]:
			ledger.position.y -= 14 * remaining * remaining
		_receipt(view, ledger, data)
		if view.gesture == "page" and remaining > 0:
			RadioPaint.fold(view, ledger, remaining)


static func _receipt(view: MenuView, rect: Rect2, data: Dictionary) -> void:
	var item: Dictionary = data.chosen
	var status: Dictionary = data.status
	var current: Dictionary = data.current
	var definition: Dictionary = data.definition
	var kind: String = item.grantType
	var fonts: UiFonts = view.fonts
	var small: bool = data.compact
	var p := rect.position + Vector2(25, 0)
	var width: float = rect.size.x - 50
	var body: float = rect.size.y - (65 if small else 82)
	RadioPaint.surface(view, rect, true, true, false, Color("e1cda4"))
	RadioPaint.paper_clip(view, rect.position + Vector2(rect.size.x - 64, -4), 32)
	for i: int in range(3):
		var hole := Vector2(rect.position.x + 9, rect.position.y + rect.size.y * (0.18 + 0.31 * i))
		view.draw_circle(hole, 5, RadioPaint.PAPER_EDGE)
		view.draw_circle(hole, 3, RadioPaint.INK)
	for ratio: float in [0.24, 0.53, 0.79]:
		var y: float = p.y + body * ratio
		view.draw_dashed_line(Vector2(p.x, y), Vector2(p.x + width, y), RadioPaint.PAPER_EDGE, 1, 5)
	fonts.fit(view, ItemPresentation.meta(kind, definition, view.session.catalog), p + Vector2(0, body * 0.065),
		13, width - 38, RUST, "left", 800)
	fonts.fit(view, item.name, p + Vector2(0, body * 0.16), 22 if small else 30, width * 0.59, RadioPaint.INK, "left", 900)
	fonts.fit(view, _price(item), p + Vector2(width, body * 0.16), 17, width * 0.4, RUST, "right", 900)
	fonts.fit(view, ItemPresentation.stats(kind, definition), p + Vector2(0, body * 0.33),
		15 if small else 17, width, RadioPaint.INK, "left", 900)
	if kind == "equipment":
		fonts.fit(view, ItemPresentation.fitting(view.session, definition), p + Vector2(0, body * 0.435),
			14, width, RUST, "left", 800)
	elif kind == "weapon":
		var signature: Array = RunSimulation.Styles.TRAITS[item.grantId]
		fonts.fit(view, signature[0] + " · " + signature[1], p + Vector2(0, body * 0.435), 14, width, Color("58452e"), "left", 600)
	var worn: String = "空槽" if current.is_empty() else current.name
	fonts.fit(view, "当前  /  " + worn, p + Vector2(0, body * 0.60), 15, width, RUST, "left", 900)
	if not current.is_empty():
		fonts.fit(view, ItemPresentation.stats(kind, current), p + Vector2(0, body * 0.71),
			14, width, RadioPaint.INK, "left", 700)
	var currency: String = "金币" if item.currency == "gold" else "铜币"
	var note: String = "购入后剩余 %d %s" % [int(status.balance - item.price), currency]
	if status.owned:
		var mark := Vector2(p.x + width - 43, p.y + body * 0.89)
		var press: float = 1.0 - view.motion if view.gesture == "stamp" else 0.0
		view.draw_set_transform(mark, -0.09, Vector2.ONE * (1.0 + 0.25 * press))
		view.draw_rect(Rect2(-35, -14, 70, 28), RUST, false, 2)
		view.draw_rect(Rect2(-32, -11, 64, 22), RUST, false, 1)
		fonts.text(view, "已入账", Vector2.ZERO, 12, RUST, "center", 900)
		view.draw_set_transform_matrix(Transform2D.IDENTITY)
		note = "已收入背包，换装不扣款"
	elif status.ruleLocked:
		note = str(view.session.catalog.parameters("unlockRules", item.unlockRuleId).get("description", "取得蓝图后开放"))
	elif status.status == "locked":
		note = "第 %d 章开放" % item.unlockStage
	elif status.status == "insufficient":
		note = "还差 %d %s" % [int(item.price - status.balance), currency]
	fonts.fit(view, note, p + Vector2(0, body * 0.895), 15, width - (96 if status.owned else 0), RUST, "left", 900)
