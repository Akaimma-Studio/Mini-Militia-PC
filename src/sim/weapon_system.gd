class_name WeaponSystem
extends RefCounted
## Inventory, firing, magazines and reloading for whatever weapon a player
## holds. Behaviour comes from the WeaponDef; nothing here is specific to one weapon.


## Replaces the whole inventory and draws the first weapon.
static func give_loadout(p: PlayerState, ids: Array[StringName], db: WeaponDB) -> void:
	p.inv_ids.clear()
	p.inv_ammo.clear()
	p.inv_reserve.clear()
	for id in ids:
		var def := db.get_def(id)
		if def != null and def.is_slot_weapon():
			add_weapon(p, def)
	p.active_slot = 0
	p.cooldown = 0.0
	p.reload_left = 0.0
	if p.inv_ids.is_empty():
		p.weapon_id = &""
		p.ammo = 0
		p.reserve = 0
	else:
		_load(p, 0)


static func add_weapon(p: PlayerState, def: WeaponDef) -> int:
	p.inv_ids.append(def.id)
	p.inv_ammo.append(def.mag_size)
	p.inv_reserve.append(def.reserve_ammo)
	return p.inv_ids.size() - 1


## Swaps the weapon in a slot for a fresh one.
static func replace_weapon(p: PlayerState, slot: int, def: WeaponDef) -> void:
	p.inv_ids[slot] = def.id
	p.inv_ammo[slot] = def.mag_size
	p.inv_reserve[slot] = def.reserve_ammo
	if slot == p.active_slot:
		_load(p, slot)
		p.reload_left = 0.0


static func stash(p: PlayerState) -> void:
	if p.active_slot < p.inv_ids.size():
		p.inv_ammo[p.active_slot] = p.ammo
		p.inv_reserve[p.active_slot] = p.reserve


static func switch_to(p: PlayerState, slot: int, switch_time: float, events: Array[Dictionary]) -> void:
	if slot < 0 or slot >= p.inv_ids.size() or slot == p.active_slot:
		return
	stash(p)
	p.last_slot = p.active_slot
	_load(p, slot)
	p.reload_left = 0.0
	p.cooldown = switch_time
	events.append({"type": &"switch", "id": p.id, "weapon": p.weapon_id})


static func _load(p: PlayerState, slot: int) -> void:
	p.active_slot = slot
	p.weapon_id = p.inv_ids[slot]
	p.ammo = p.inv_ammo[slot]
	p.reserve = p.inv_reserve[slot]


static func step(p: PlayerState, inp: InputFrame, def: WeaponDef, rng: RandomNumberGenerator,
		projectiles: Array[Projectile], events: Array[Dictionary], dt: float, spread_mult: float = 1.0) -> void:
	var fire_pressed := inp.fire and not p.fire_was_down
	p.fire_was_down = inp.fire
	if def == null:
		return

	# Cooldown keeps the part of a tick it overshot by, so sustained fire holds
	# the exact rate from the data even when the interval is not a whole number of ticks.
	p.cooldown -= dt
	var carry := 0.0
	if p.cooldown < 0.00001:
		if p.cooldown > -dt + 0.00001:
			carry = minf(p.cooldown, 0.0)
		p.cooldown = 0.0

	# Reload in progress
	if p.reload_left > 0.0:
		p.reload_left -= dt
		if p.reload_left <= 0.0:
			p.reload_left = 0.0
			var need := def.mag_size - p.ammo
			if p.reserve >= 0:
				need = mini(need, p.reserve)
				p.reserve -= need
			p.ammo += need
			events.append({"type": &"reload_done", "id": p.id})
		return

	var wants_reload := inp.reload and p.ammo < def.mag_size
	# An empty magazine reloads by itself when there are rounds to load.
	if (wants_reload or p.ammo <= 0) and p.reserve != 0:
		p.reload_left = def.reload_time
		events.append({"type": &"reload_start", "id": p.id, "time": def.reload_time})
		return

	var trigger := inp.fire if def.auto else fire_pressed
	if not trigger or p.cooldown > 0.0:
		return
	if p.ammo <= 0:
		if fire_pressed:
			events.append({"type": &"dry_fire", "id": p.id})
		return

	p.ammo -= 1
	p.cooldown = carry + def.fire_interval
	var origin := p.shoulder()
	var aim_dir := Vector2.from_angle(p.aim_angle)
	var spread := deg_to_rad(def.spread_deg) * spread_mult
	var life := def.range / maxf(def.projectile_speed, 1.0)
	for i in def.pellets:
		var angle := p.aim_angle + rng.randf_range(-spread, spread)
		var pr := Projectile.new()
		pr.kind = StringName(def.kind)
		pr.owner_id = p.id
		pr.weapon_id = def.id
		pr.pos = origin
		pr.prev_pos = origin
		pr.spawn_pos = origin
		pr.vel = Vector2.from_angle(angle) * def.projectile_speed
		pr.gravity = def.projectile_gravity
		pr.damage = def.damage
		pr.life = life
		projectiles.append(pr)
	p.vel -= aim_dir * def.recoil_push
	events.append({
		"type": &"shot", "id": p.id, "weapon": def.id,
		"pos": origin + aim_dir * def.muzzle_length, "dir": aim_dir,
	})
