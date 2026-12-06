class_name Hud
extends Control
## In-game overlay: vitals, weapons, round score, kill feed, banners, crosshair.
## Reads the simulation and the view; holds no game rules.

const INK := Color("151827")
const PANEL := Color(0.08, 0.09, 0.16, 0.74)
const TEXT := Color("eef1ff")
const DIM := Color("a9b1d6")
const HP_GOOD := Color("7ee06a")
const HP_BAD := Color("ff5a4f")
const ARMOR := Color("7fc8ff")
const FUEL := Color("58d7ff")
const FUEL_LOW := Color("ffb347")
const BOOST := Color("ffd23f")
const AMMO := Color("ffd93b")
const GOLD := Color("ffd23f")
const MARGIN := 36.0
const STREAK_NAMES: Array[String] = ["", "", "DOUBLE KILL", "TRIPLE KILL", "QUAD KILL", "RAMPAGE"]

var sim: GameSim
var view: GameView
var local_id: int = 0
var paused: bool = false
var show_debug: bool = false
var show_scores: bool = false
## Crosshair position in viewport coordinates.
var crosshair: Vector2 = Vector2.ZERO
var show_crosshair: bool = true
## True when other people are (or can be) in this game: the pause screen then
## says the match carries on, and offers the way back to the menu.
var networked: bool = false
## Join codes for a host, connection details for a client. Shown on the pause screen.
var net_lines: Array[String] = []
## A short confirmation under those lines ("Copied ...").
var net_note: String = ""
## On-screen controls are in use: different hints, and the menu's buttons are
## drawn by the controls themselves.
var touch: bool = false
## Shown with the opening control hints: how others get in.
var net_hint: String = ""

var _feed: Array[Dictionary] = []
var _font: Font
var _panel: StyleBoxFlat
var _slot_box: StyleBoxFlat
var _slot_box_on: StyleBoxFlat
var _time: float = 0.0
var _hint_left: float = 16.0
var _bloom: float = 0.0
var _killed_by: String = ""
var _banner: String = ""
var _banner_left: float = 0.0
var _banner_color: Color = GOLD
var _map_tex: ImageTexture


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	_panel = _make_box(PANEL, INK, 14, 3)
	_slot_box = _make_box(Color(0.08, 0.09, 0.16, 0.6), INK, 10, 3)
	_slot_box_on = _make_box(Color(0.16, 0.18, 0.3, 0.9), AMMO, 10, 3)


func _make_box(bg: Color, border: Color, radius: int, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(width)
	return sb


## Call once after every simulation step.
func on_tick() -> void:
	for e in sim.events:
		var type: StringName = e["type"]
		match type:
			&"died":
				var victim: PlayerState = sim.players.get(e["id"])
				var killer: PlayerState = sim.players.get(e["by"])
				if victim == null:
					continue
				var def := sim.weapons.get_def(e["weapon"])
				_feed.push_front({
					"killer": killer, "victim": victim, "age": 0.0,
					"weapon": def.display_name if def != null else "", "head": e.get("head", false),
				})
				if _feed.size() > 6:
					_feed.pop_back()
				if victim.id == local_id:
					_killed_by = killer.name if killer != null and killer != victim else ""
				elif killer != null and killer.id == local_id and e.get("head", false):
					_show_banner("HEADSHOT", GOLD, 1.2)
			&"shot":
				if e["id"] == local_id:
					var def := sim.weapons.get_def(e["weapon"])
					_bloom = minf(1.0, _bloom + (0.22 if def == null else clampf(def.shake / 9.0, 0.15, 0.9)))
			&"streak":
				if e["id"] == local_id:
					var n: int = mini(e["count"], STREAK_NAMES.size() - 1)
					_show_banner(STREAK_NAMES[n] + "!", GOLD, 2.2)
			&"match_start":
				_show_banner("FIGHT!", TEXT, 1.6)
				_feed.clear()
			&"joined":
				_note("%s joined" % e["name"])
			&"left":
				_note("%s left" % e["name"])


## A plain line in the feed, for comings and goings.
func _note(text: String) -> void:
	_feed.push_front({"note": text, "age": 0.0})
	if _feed.size() > 6:
		_feed.pop_back()


func _show_banner(text: String, color: Color, seconds: float) -> void:
	_banner = text
	_banner_color = color
	_banner_left = seconds


func _process(delta: float) -> void:
	_time += delta
	_hint_left = maxf(0.0, _hint_left - delta)
	_bloom = maxf(0.0, _bloom - delta * 3.5)
	_banner_left = maxf(0.0, _banner_left - delta)
	for item in _feed:
		item["age"] += delta
	while not _feed.is_empty() and _feed[_feed.size() - 1]["age"] > 6.0:
		_feed.pop_back()
	queue_redraw()


# --- Drawing helpers ---------------------------------------------------------

func _text_width(text: String, fs: int) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## Draws outlined text. `align`: -1 left, 0 centred, 1 right of `at` (the baseline).
func _text(at: Vector2, text: String, fs: int, color: Color, align: int = -1) -> float:
	var w := _text_width(text, fs)
	var p := at
	if align == 0:
		p.x -= w * 0.5
	elif align == 1:
		p.x -= w
	draw_string_outline(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(4, fs / 4), Color(INK, color.a))
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
	return w


func _bar(rect: Rect2, frac: float, fill: Color, segments: int = 0) -> void:
	draw_rect(rect.grow(3.0), INK)
	draw_rect(rect, Color(0.16, 0.17, 0.28, 0.95))
	var w := rect.size.x * clampf(frac, 0.0, 1.0)
	if w > 0.0:
		draw_rect(Rect2(rect.position, Vector2(w, rect.size.y)), fill)
		draw_rect(Rect2(rect.position, Vector2(w, rect.size.y * 0.35)), Color(1, 1, 1, 0.22))
	for i in range(1, segments):
		var x := rect.position.x + rect.size.x * float(i) / float(segments)
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(INK, 0.55), 2.0)


# --- Layout ------------------------------------------------------------------

func _draw() -> void:
	if sim == null:
		return
	var me: PlayerState = sim.players.get(local_id)
	if me == null:
		return
	var w := size.x
	var h := size.y

	_draw_hurt(me, w, h)
	_draw_vitals(me, h)
	_draw_weapon(me, w, h)
	_draw_slots(me, w, h)
	_draw_score(me)
	_draw_minimap(me)
	_draw_round(w)
	_draw_feed(w)

	if sim.match_over_left > 0.0:
		_draw_match_over(w, h)
	elif not me.alive:
		_draw_death(me, w, h)
	else:
		if _hint_left > 0.0:
			var a := clampf(_hint_left / 1.5, 0.0, 1.0)
			if net_hint != "":
				_text(Vector2(w * 0.5, h - 196.0), net_hint, 26, Color(GOLD, a), 0)
			if touch:
				_text(Vector2(w * 0.5, h * 0.36), "Left thumb: move, push up to fly, down to crouch", 30, Color(TEXT, a), 0)
				_text(Vector2(w * 0.5, h * 0.36 + 40.0), "Right thumb: aim, push further to shoot", 30, Color(TEXT, a), 0)
			elif Controls.pad_connected():
				_text(Vector2(w * 0.5, h - 150.0), "Left stick  move, up to fly      A  fly      Right stick  aim      RT  shoot      LT  grenade", 20, Color(TEXT, a), 0)
				_text(Vector2(w * 0.5, h - 120.0), "B  melee      RB / LB  switch weapon      X  reload      Start  all controls", 20, Color(TEXT, a), 0)
			else:
				_text(Vector2(w * 0.5, h - 150.0),
						"W or Space  fly      A / D  move      S  crouch or dive      Mouse  aim      Left button  shoot",
						20, Color(TEXT, a), 0)
				_text(Vector2(w * 0.5, h - 120.0),
						"Right button  grenade      Middle button or V  melee      Wheel or 1 2 3  switch weapon      Esc  all controls",
					20, Color(TEXT, a), 0)
	if _banner_left > 0.0 and sim.match_over_left <= 0.0:
		var a := clampf(_banner_left / 0.4, 0.0, 1.0)
		_text(Vector2(w * 0.5, h * 0.27), _banner, 62, Color(_banner_color, a), 0)

	if show_scores:
		_draw_scores(w, h)
	if show_debug:
		_draw_debug(me)
	if paused:
		draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.05, 0.1, 0.62))
		_text(Vector2(w * 0.5, h * 0.2), "MENU" if networked else "PAUSED", 84, TEXT, 0)
		if Controls.pad_connected() and not touch:
			_text(Vector2(w * 0.5, h * 0.2 + 52.0), "Start  resume          Back  main menu          (Esc, M and Q on the keyboard)", 24, DIM, 0)
		elif not touch:
			_text(Vector2(w * 0.5, h * 0.2 + 52.0), "Esc  resume          M  main menu          Q  quit to desktop", 24, DIM, 0)
		var y := h * 0.2 + 130.0
		if networked:
			_text(Vector2(w * 0.5, y - 36.0), "The match carries on while this is open.", 20, DIM, 0)
			for line in net_lines:
				_text(Vector2(w * 0.5, y + 8.0), line, 28, GOLD, 0)
				y += 40.0
			if net_note != "":
				_text(Vector2(w * 0.5, y + 8.0), net_note, 22, TEXT, 0)
				y += 36.0
			y += 30.0
		for row: Array in (Controls.TOUCH_HELP if touch else (Controls.PAD_HELP if Controls.pad_connected() else Controls.HELP)):
			_text(Vector2(w * 0.5 - 24.0, y), row[0], 24, AMMO, 1)
			_text(Vector2(w * 0.5 + 24.0, y), row[1], 24, TEXT)
			y += 40.0
	elif show_crosshair and me.alive and sim.match_over_left <= 0.0:
		_draw_crosshair()


func _draw_vitals(me: PlayerState, h: float) -> void:
	var t := sim.tuning
	var box := Rect2(MARGIN, h - MARGIN - 120.0, 430.0, 120.0)
	draw_style_box(_panel, box)

	var hp := clampf(me.health / t.health_max, 0.0, 1.0)
	var hp_col := HP_GOOD.lerp(HP_BAD, clampf((0.6 - hp) / 0.4, 0.0, 1.0))
	if hp < 0.3 and me.alive:
		hp_col = hp_col.lerp(Color.WHITE, 0.35 + 0.35 * sin(_time * 12.0))
	_text(box.position + Vector2(18.0, 42.0), "HP", 22, DIM)
	_bar(Rect2(box.position + Vector2(78.0, 20.0), Vector2(270.0, 26.0)), hp, hp_col, 4)
	_text(box.position + Vector2(412.0, 43.0), str(int(ceil(me.health))), 28, TEXT, 1)

	# Armor sits right under the health bar and only lights up when you have some.
	_bar(Rect2(box.position + Vector2(78.0, 54.0), Vector2(270.0, 8.0)), me.armor / t.armor_max, ARMOR)
	if me.armor > 0.0:
		_text(box.position + Vector2(412.0, 66.0), "+%d" % int(ceil(me.armor)), 18, ARMOR, 1)

	var fuel := clampf(me.fuel / t.fuel_max, 0.0, 1.0)
	var fuel_col := FUEL
	var label := "JET"
	var right := "%d%%" % int(round(fuel * 100.0))
	if me.boost_left > 0.0:
		fuel_col = BOOST.lerp(Color.WHITE, 0.25 + 0.25 * sin(_time * 10.0))
		label = "BOOST"
		right = "%.0fs" % ceil(me.boost_left)
		fuel = 1.0
	elif t.jet_unlimited:
		right = "FREE"
		fuel = 1.0
		fuel_col = FUEL.lightened(0.3) if me.jetting else FUEL
	elif fuel < 0.2:
		fuel_col = FUEL_LOW.lerp(Color.WHITE, 0.3 + 0.3 * sin(_time * 14.0))
	elif me.jetting:
		fuel_col = FUEL.lightened(0.25)
	_text(box.position + Vector2(18.0, 100.0), label, 20 if label == "BOOST" else 22, BOOST if label == "BOOST" else DIM)
	_bar(Rect2(box.position + Vector2(78.0, 82.0), Vector2(270.0, 18.0)), fuel, fuel_col)
	_text(box.position + Vector2(412.0, 100.0), right, 20, DIM, 1)


func _draw_weapon(me: PlayerState, w: float, h: float) -> void:
	var def := sim.weapons.get_def(me.weapon_id)
	var box := Rect2(w - MARGIN - 320.0, h - MARGIN - 120.0, 320.0, 120.0)
	draw_style_box(_panel, box)

	# Grenades
	for i in sim.tuning.grenades_max:
		var c := box.position + Vector2(26.0 + i * 24.0, 96.0)
		var have := i < me.grenades
		draw_circle(c, 9.5, INK)
		draw_circle(c, 7.0, Color("6f9450") if have else Color(0.2, 0.22, 0.32))
		if have:
			draw_rect(Rect2(c.x - 2.5, c.y - 12.0, 5.0, 5.0), Color("c9ccd6"))
	if def == null:
		return
	_text(box.position + Vector2(18.0, 32.0), def.display_name, 20, DIM)
	var low := me.ammo <= def.mag_size / 5
	var ammo_col := AMMO if not low else HP_BAD.lerp(Color.WHITE, 0.3 + 0.3 * sin(_time * 12.0))
	var reserve := "INF" if me.reserve < 0 else str(me.reserve)
	_text(box.position + Vector2(302.0, 100.0), "/ " + reserve, 24, DIM, 1)
	var rw := _text_width("/ " + reserve, 24)
	_text(box.position + Vector2(302.0 - rw - 12.0, 102.0), str(me.ammo), 58, ammo_col, 1)
	if not me.alive:
		return
	if me.reload_left > 0.0:
		var k := 1.0 - me.reload_left / def.reload_time
		_bar(Rect2(box.position + Vector2(18.0, 46.0), Vector2(110.0, 10.0)), k, AMMO)
		_text(box.position + Vector2(18.0, 76.0), "RELOAD", 16, AMMO)
	elif me.ammo == 0:
		_text(box.position + Vector2(18.0, 66.0), "EMPTY" if me.reserve == 0 else "PRESS R", 18, HP_BAD)


## One small box per carried weapon, above the ammo panel.
func _draw_slots(me: PlayerState, w: float, h: float) -> void:
	var count := me.inv_ids.size()
	var bw := 100.0
	var gap := 10.0
	var x := w - MARGIN - count * bw - (count - 1) * gap
	var y := h - MARGIN - 120.0 - 60.0
	for i in count:
		var box := Rect2(x + i * (bw + gap), y, bw, 48.0)
		var on := i == me.active_slot
		draw_style_box(_slot_box_on if on else _slot_box, box)
		var def := sim.weapons.get_def(me.inv_ids[i])
		if def == null:
			continue
		var style := def.view_style
		var s := minf(1.15, 62.0 / GunArt.length(style))
		draw_set_transform_matrix(Transform2D(0.0, Vector2(s, s), 0.0, box.position + Vector2(30.0, 27.0)))
		GunArt.draw(self, style, Vector2.ZERO, AMMO if on else DIM)
		draw_set_transform_matrix(Transform2D.IDENTITY)
		_text(box.position + Vector2(9.0, 20.0), str(i + 1), 16, AMMO if on else DIM)
		var rounds := me.ammo if on else me.inv_ammo[i]
		var spare := me.reserve if on else me.inv_reserve[i]
		if rounds == 0 and spare == 0:
			draw_line(box.position + Vector2(8.0, 40.0), box.end - Vector2(8.0, 40.0), HP_BAD, 3.0)


func _draw_score(me: PlayerState) -> void:
	var box := Rect2(MARGIN, MARGIN, 250.0, 58.0)
	draw_style_box(_panel, box)
	_text(box.position + Vector2(18.0, 39.0), "KILLS", 18, DIM)
	_text(box.position + Vector2(86.0, 41.0), str(me.kills), 30, TEXT)
	_text(box.position + Vector2(140.0, 39.0), "DEATHS", 18, DIM)
	_text(box.position + Vector2(222.0, 41.0), str(me.deaths), 30, TEXT, 0)


## A small picture of the whole map: rock, lava, weapons lying around, and
## where everyone is. Built once from the terrain itself.
func _build_minimap() -> void:
	var b := sim.world.bounds
	var cell := maxf(8.0, b.size.x / 400.0)
	var iw := int(ceil(b.size.x / cell))
	var ih := int(ceil(b.size.y / cell))
	var img := Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.42, 0.66, 0.9, 0.5))
	var rock := Color(0.36, 0.27, 0.21, 0.96)
	for y in ih:
		for x in iw:
			if sim.world.is_solid(b.position + Vector2((x + 0.5) * cell, (y + 0.5) * cell)):
				img.set_pixel(x, y, rock)
	_map_tex = ImageTexture.create_from_image(img)


func _draw_minimap(me: PlayerState) -> void:
	if _map_tex == null:
		_build_minimap()
	var b := sim.world.bounds
	var mw := 380.0
	var area := Rect2(MARGIN, MARGIN + 72.0, mw, mw * b.size.y / b.size.x)
	var k := mw / b.size.x
	draw_rect(area.grow(4.0), INK)
	draw_texture_rect(_map_tex, area, false)
	for h in sim.world.hazards:
		var hr: Rect2 = h["rect"]
		var r := Rect2(area.position + (hr.position - b.position) * k, hr.size * k).intersection(area)
		draw_rect(r, Color("f2711c"))
	for i in sim.world.pickups.size():
		var pk: Dictionary = sim.world.pickups[i]
		if pk["kind"] == &"weapon" and sim.pickup_wait[i] <= 0.0:
			var at := area.position + ((pk["pos"] as Vector2) - b.position) * k
			draw_rect(Rect2(at.x - 2.0, at.y - 4.0, 4.0, 4.0), AMMO)
	if view != null:
		var vp := get_viewport_rect().size / view.camera.zoom
		var frame := Rect2(area.position + (view.camera.view_centre() - vp * 0.5 - b.position) * k, vp * k).intersection(area)
		draw_rect(frame, Color(1, 1, 1, 0.7), false, 1.5)
	for id in sim.order:
		var p: PlayerState = sim.players[id]
		if not p.alive:
			continue
		var at := area.position + (p.pos - b.position) * k
		if id == local_id:
			draw_circle(at, 6.0, Color.WHITE)
		draw_circle(at, 4.5, INK)
		draw_circle(at, 3.2, PlayerView.color_for(p.color_index))


## Who is ahead, and how far the round has to go.
func _draw_round(w: float) -> void:
	var leader: PlayerState = null
	for id in sim.order:
		var p: PlayerState = sim.players[id]
		if leader == null or p.kills > leader.kills:
			leader = p
	if leader == null:
		return
	var box := Rect2(w * 0.5 - 190.0, MARGIN, 380.0, 58.0)
	draw_style_box(_panel, box)
	var col := PlayerView.color_for(leader.color_index)
	draw_circle(box.position + Vector2(28.0, 29.0), 9.0, INK)
	draw_circle(box.position + Vector2(28.0, 29.0), 6.5, col)
	var who := "Nobody yet" if leader.kills == 0 else leader.name
	_text(box.position + Vector2(48.0, 38.0), who, 22, TEXT)
	if sim.kill_limit > 0:
		_text(box.position + Vector2(362.0, 40.0), "%d / %d" % [leader.kills, sim.kill_limit], 28, AMMO, 1)
		var frac := float(leader.kills) / float(sim.kill_limit)
		draw_rect(Rect2(box.position + Vector2(14.0, 49.0), Vector2(352.0 * frac, 3.0)), col)
	else:
		_text(box.position + Vector2(362.0, 40.0), str(leader.kills), 28, AMMO, 1)


func _draw_feed(w: float) -> void:
	var y := MARGIN + 28.0
	for item in _feed:
		var age: float = item["age"]
		var a := clampf(6.0 - age, 0.0, 1.0)
		if item.has("note"):
			_text(Vector2(w - MARGIN, y), item["note"], 20, Color(DIM, a), 1)
			y += 32.0
			continue
		var killer: PlayerState = item["killer"]
		var victim: PlayerState = item["victim"]
		var x := w - MARGIN
		x -= _text(Vector2(x, y), victim.name, 22, Color(PlayerView.color_for(victim.color_index), a), 1) + 10.0
		var how: String = item["weapon"]
		if item["head"]:
			how += "  HEADSHOT"
		if how == "":
			how = ">>"
		x -= _text(Vector2(x, y - 1.0), how, 16, Color(GOLD if item["head"] else DIM, a), 1) + 10.0
		if killer != null and killer != victim:
			_text(Vector2(x, y), killer.name, 22, Color(PlayerView.color_for(killer.color_index), a), 1)
		y += 32.0


func _draw_death(me: PlayerState, w: float, h: float) -> void:
	var line := "Taken out by %s" % _killed_by if _killed_by != "" else "You went down"
	_text(Vector2(w * 0.5, h * 0.38), line, 44, TEXT, 0)
	_text(Vector2(w * 0.5, h * 0.38 + 46.0), "Back in %.1f" % maxf(0.0, me.respawn_left), 26, DIM, 0)


func _draw_match_over(w: float, h: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.05, 0.1, 0.5))
	var winner: PlayerState = sim.players.get(sim.winner_id)
	var line := "ROUND OVER"
	var col := TEXT
	if winner != null:
		line = "YOU WIN!" if winner.id == local_id else "%s WINS" % winner.name.to_upper()
		col = PlayerView.color_for(winner.color_index).lightened(0.2)
	_text(Vector2(w * 0.5, h * 0.24), line, 96, col, 0)
	_text(Vector2(w * 0.5, h * 0.24 + 54.0), "Next round in %d" % int(ceil(sim.match_over_left)), 28, DIM, 0)
	_draw_scores(w, h)


func _draw_scores(w: float, h: float) -> void:
	var rows: Array = []
	for id in sim.order:
		rows.append(sim.players[id])
	rows.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		return a.kills > b.kills or (a.kills == b.kills and a.deaths < b.deaths))
	var bw := 640.0
	var bh := 96.0 + rows.size() * 42.0
	var box := Rect2((w - bw) * 0.5, (h - bh) * 0.5 + 40.0, bw, bh)
	draw_style_box(_panel, box)
	_text(box.position + Vector2(28.0, 44.0), sim.world.name, 28, TEXT)
	_text(box.position + Vector2(bw - 150.0, 44.0), "K", 20, DIM, 0)
	_text(box.position + Vector2(bw - 60.0, 44.0), "D", 20, DIM, 0)
	var y := box.position.y + 88.0
	for p: PlayerState in rows:
		var col := PlayerView.color_for(p.color_index)
		if p.id == local_id:
			draw_rect(Rect2(box.position.x + 14.0, y - 28.0, bw - 28.0, 38.0), Color(1, 1, 1, 0.08))
		draw_circle(Vector2(box.position.x + 40.0, y - 9.0), 9.0, INK)
		draw_circle(Vector2(box.position.x + 40.0, y - 9.0), 6.5, col)
		_text(Vector2(box.position.x + 62.0, y), p.name, 24, TEXT if p.alive else DIM)
		_text(Vector2(box.position.x + bw - 150.0, y), str(p.kills), 24, TEXT, 0)
		_text(Vector2(box.position.x + bw - 60.0, y), str(p.deaths), 24, DIM, 0)
		y += 42.0


func _draw_hurt(me: PlayerState, w: float, h: float) -> void:
	var a := view.hurt_flash * 0.5 if view != null else 0.0
	if me.alive and me.health < sim.tuning.health_max * 0.3:
		a = maxf(a, 0.14 + 0.08 * sin(_time * 6.0))
	if a <= 0.01:
		return
	var c := Color(0.95, 0.12, 0.12, a)
	var z := Color(0.95, 0.12, 0.12, 0.0)
	var d := 170.0
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, d), Vector2(0, d)]), PackedColorArray([c, c, z, z]))
	draw_polygon(PackedVector2Array([Vector2(0, h - d), Vector2(w, h - d), Vector2(w, h), Vector2(0, h)]), PackedColorArray([z, z, c, c]))
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(d, 0), Vector2(d, h), Vector2(0, h)]), PackedColorArray([c, z, z, c]))
	draw_polygon(PackedVector2Array([Vector2(w - d, 0), Vector2(w, 0), Vector2(w, h), Vector2(w - d, h)]), PackedColorArray([z, c, c, z]))


func _draw_crosshair() -> void:
	var c := crosshair
	var gap := 8.0 + _bloom * 14.0
	var length := 10.0
	for dir: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + dir * (gap - 2.0), c + dir * (gap + length + 2.0), INK, 7.0)
	for dir: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + dir * gap, c + dir * (gap + length), Color.WHITE, 3.0)
	draw_circle(c, 3.5, INK)
	draw_circle(c, 2.0, Color.WHITE)
	if view == null:
		return
	var mark := maxf(view.hit_marker, view.kill_marker)
	if mark > 0.0:
		var col := Color(1.0, 1.0, 1.0, mark)
		if view.kill_marker > 0.0:
			col = Color(1.0, 0.3, 0.25, mark)
		elif view.head_marker > 0.0:
			col = Color(GOLD, mark)
		var r0 := 9.0 + (1.0 - mark) * 4.0
		var r1 := r0 + 11.0
		for dir: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n := dir.normalized()
			draw_line(c + n * r0, c + n * r1, Color(INK, mark), 6.0)
			draw_line(c + n * r0, c + n * r1, col, 3.0)


func _draw_debug(me: PlayerState) -> void:
	var lines := [
		"%d fps   tick %d" % [int(Engine.get_frames_per_second()), sim.tick],
		"pos %.0f, %.0f   vel %.0f, %.0f" % [me.pos.x, me.pos.y, me.vel.x, me.vel.y],
		"ground %s   crouch %s   jet %s   fuel %.0f" % [me.on_ground, me.crouching, me.jetting, me.fuel],
		"projectiles %d   particles %d" % [sim.projectiles.size(), (view.fx.count() + view.glow.count()) if view != null else 0],
	]
	var y := MARGIN + 220.0
	for line: String in lines:
		_text(Vector2(MARGIN, y), line, 18, DIM)
		y += 24.0
