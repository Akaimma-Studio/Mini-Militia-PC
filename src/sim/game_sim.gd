class_name GameSim
extends RefCounted
## The authoritative game state and its fixed-rate step.
##
## Nothing in here touches Input, nodes or rendering. A match is advanced by
## calling step() with one InputFrame per player; everything that happened is
## reported through `events`, which the presentation layer (and later the
## network layer) reads after each step.

var tuning: Tuning
var weapons: WeaponDB
var world: World

var players: Dictionary = {}  # id -> PlayerState
var order: Array[int] = []  # stable iteration order
var projectiles: Array[Projectile] = []
var events: Array[Dictionary] = []
var tick: int = 0
var rng := RandomNumberGenerator.new()

## Weapons every player spawns with; the first is drawn.
var loadout: Array[StringName] = []
var melee_id: StringName = &"melee"
var grenade_id: StringName = &"grenade"

## Seconds until each map pickup is available again (0 = lying there now).
var pickup_wait := PackedFloat32Array()

# Live state of the map's interactive objects, parallel to the lists in World.
var barrel_hp := PackedFloat32Array()
## Seconds until a destroyed barrel returns (0 = standing there now).
var barrel_wait := PackedFloat32Array()
## Seconds until a lit barrel goes off (0 = not lit).
var barrel_fuse := PackedFloat32Array()
var barrel_lit_by := PackedInt32Array()
var crate_hp := PackedFloat32Array()
var crate_wait := PackedFloat32Array()
## Where each platform is on its track, in ticks. Not derived from `tick`,
## because a platform waits when something is in its way.
var platform_phase := PackedInt32Array()

## First to this many kills wins the round. 0 plays forever.
var kill_limit: int = 0
var match_over_left: float = 0.0
var winner_id: int = 0

var _idle := InputFrame.new()
var _plat_travel := PackedInt32Array()
var _plat_hold := PackedInt32Array()
var _slot_crate: Dictionary = {}  # dynamic slot -> crate index
## For a crate stacked on another: the index of the one it rests on, else -1.
var _crate_support := PackedInt32Array()


func _init(p_tuning: Tuning, p_weapons: WeaponDB, p_world: World, p_seed: int = 1) -> void:
	tuning = p_tuning
	weapons = p_weapons
	world = p_world
	rng.seed = p_seed
	kill_limit = tuning.kill_limit
	for w: String in tuning.spawn_weapons:
		if weapons.has(StringName(w)):
			loadout.append(StringName(w))
	pickup_wait.resize(world.pickups.size())
	barrel_hp.resize(world.barrels.size())
	barrel_wait.resize(world.barrels.size())
	barrel_fuse.resize(world.barrels.size())
	barrel_lit_by.resize(world.barrels.size())
	crate_hp.resize(world.crates.size())
	crate_wait.resize(world.crates.size())
	platform_phase.resize(world.platforms.size())
	for i in world.crates.size():
		_slot_crate[world.crates[i]["slot"]] = i
		var mine: Rect2 = world.crates[i]["rect"]
		var under := -1
		for j in world.crates.size():
			var other: Rect2 = world.crates[j]["rect"]
			if j != i and absf(mine.end.y - other.position.y) < 1.0 and mine.end.x > other.position.x and mine.position.x < other.end.x:
				under = j
		_crate_support.append(under)
	for def in world.platforms:
		_plat_travel.append(MapObjects.platform_travel(def, tuning.tick_rate))
		_plat_hold.append(MapObjects.platform_hold(def, tuning.tick_rate))
	_reset_objects()


func add_player(id: int, player_name: String, is_bot: bool = false) -> PlayerState:
	var p := PlayerState.new()
	p.id = id
	p.name = player_name
	p.is_bot = is_bot
	# The first colour nobody is wearing (people come and go in a network game).
	var worn := {}
	for other: int in order:
		worn[(players[other] as PlayerState).color_index] = true
	while worn.has(p.color_index):
		p.color_index += 1
	players[id] = p
	order.append(id)
	_spawn(p)
	return p


func remove_player(id: int) -> void:
	players.erase(id)
	order.erase(id)


func get_player(id: int) -> PlayerState:
	return players.get(id)


func step(inputs: Dictionary) -> void:
	events.clear()
	tick += 1
	var dt := tuning.dt()

	# Between rounds everything holds still while the result is shown.
	if match_over_left > 0.0:
		match_over_left -= dt
		if match_over_left <= 0.0:
			_restart_match()
		return

	_step_platforms()
	for id in order:
		var p: PlayerState = players[id]
		if p.alive:
			var inp: InputFrame = inputs.get(id, _idle)
			p.aim_angle = inp.aim_angle
			PlayerController.step(p, inp, world, tuning, dt, events)
			if inp.slot != p.active_slot:
				WeaponSystem.switch_to(p, inp.slot, tuning.switch_time, events)
			var spread_mult := tuning.crouch_spread_mult if p.crouching else 1.0
			WeaponSystem.step(p, inp, weapons.get_def(p.weapon_id), rng, projectiles, events, dt, spread_mult)
			_step_actions(p, inp, dt)
			_step_zones(p, dt)
			_step_hazards(p, dt)
			if p.alive:
				_step_pickups(p)
				_step_vitals(p, dt)
		else:
			p.respawn_left -= dt
			if p.respawn_left <= 0.0:
				_spawn(p)
	for i in pickup_wait.size():
		if pickup_wait[i] > 0.0:
			pickup_wait[i] = maxf(0.0, pickup_wait[i] - dt)
			if pickup_wait[i] == 0.0:
				events.append({"type": &"pickup_ready", "index": i, "pos": world.pickups[i]["pos"]})
	_step_objects(dt)
	_step_projectiles(dt)


# --- Damage -----------------------------------------------------------------

## The only way health is removed. Returns true when the hit landed.
func apply_damage(victim: PlayerState, amount: float, attacker_id: int, weapon_id: StringName,
		at: Vector2, dir: Vector2, head: bool = false) -> bool:
	if not victim.alive or victim.protect_left > 0.0 or match_over_left > 0.0:
		return false
	var absorbed := 0.0
	if victim.armor > 0.0:
		absorbed = minf(victim.armor, amount * tuning.armor_absorb)
		victim.armor -= absorbed
	var taken := amount - absorbed
	victim.health -= taken
	victim.hurt_wait = tuning.health_regen_delay
	# Remember who hurt them last, so a fall into a hazard can be credited.
	if attacker_id != 0 and attacker_id != victim.id:
		victim.last_hit_by = attacker_id
		victim.last_hit_tick = tick
	events.append({
		"type": &"damaged", "id": victim.id, "by": attacker_id, "amount": taken, "armor": absorbed,
		"pos": at, "dir": dir, "weapon": weapon_id, "head": head,
	})
	if victim.health <= 0.0:
		_kill(victim, attacker_id, weapon_id, head)
	return true


## Full damage out to half the weapon's range, then a slide down to falloff_min.
func falloff(def: WeaponDef, distance: float) -> float:
	if def == null or def.range <= 0.0:
		return 1.0
	var half := def.range * 0.5
	if distance <= half:
		return 1.0
	return lerpf(1.0, tuning.falloff_min, clampf((distance - half) / half, 0.0, 1.0))


func _kill(victim: PlayerState, killer_id: int, weapon_id: StringName, head: bool) -> void:
	victim.alive = false
	victim.health = 0.0
	victim.jetting = false
	victim.crouching = false
	victim.deaths += 1
	victim.multi_count = 0
	victim.respawn_left = tuning.respawn_delay
	events.append({
		"type": &"died", "id": victim.id, "by": killer_id, "weapon": weapon_id,
		"pos": victim.pos, "vel": victim.vel, "head": head,
	})
	var killer: PlayerState = players.get(killer_id)
	if killer == null or killer == victim:
		return
	killer.kills += 1
	killer.multi_count = killer.multi_count + 1 if killer.multi_left > 0.0 else 1
	killer.multi_left = tuning.multi_kill_window
	if killer.multi_count >= 2:
		events.append({"type": &"streak", "id": killer.id, "count": killer.multi_count})
	if kill_limit > 0 and killer.kills >= kill_limit:
		winner_id = killer.id
		match_over_left = tuning.match_over_time
		events.append({"type": &"match_over", "id": killer.id})


func _explode(at: Vector2, def: WeaponDef, owner_id: int) -> void:
	events.append({"type": &"explosion", "pos": at, "radius": def.blast_radius, "weapon": def.id})
	for id in order:
		var q: PlayerState = players[id]
		if not q.alive:
			continue
		var b := q.box(tuning)
		var nearest := Vector2(clampf(at.x, b.position.x, b.end.x), clampf(at.y, b.position.y, b.end.y))
		var d := at.distance_to(nearest)
		if d >= def.blast_radius or not world.line_clear(at, q.pos):
			continue
		var k := 1.0 - d / def.blast_radius
		var dmg := def.blast_damage * (0.25 + 0.75 * k)
		if q.crouching:
			dmg *= tuning.crouch_blast_mult
		if id == owner_id:
			dmg *= tuning.self_blast_mult
		var away := q.pos - at
		var dir := away.normalized() if away.length_squared() > 1.0 else Vector2.UP
		q.vel += dir * def.knockback * (0.4 + 0.6 * k) + Vector2(0.0, -def.knockback * 0.25 * k)
		q.on_ground = false
		q.jumping = false
		apply_damage(q, dmg, owner_id, def.id, nearest, dir)

	# Barrels and crates caught in the blast.
	for i in world.barrels.size():
		if barrel_wait[i] > 0.0 or barrel_fuse[i] > 0.0:
			continue
		var r := MapObjects.barrel_rect(world.barrels[i])
		var near_pt := Vector2(clampf(at.x, r.position.x, r.end.x), clampf(at.y, r.position.y, r.end.y))
		var d := at.distance_to(near_pt)
		if d < def.blast_radius and world.line_clear(at, r.get_center()):
			_damage_barrel(i, def.blast_damage * (0.25 + 0.75 * (1.0 - d / def.blast_radius)), owner_id)
	for i in world.crates.size():
		if crate_wait[i] > 0.0:
			continue
		var r: Rect2 = world.crates[i]["rect"]
		var near_pt := Vector2(clampf(at.x, r.position.x, r.end.x), clampf(at.y, r.position.y, r.end.y))
		var d := at.distance_to(near_pt)
		if d >= def.blast_radius:
			continue
		# Clear if nothing is in the way, or the first thing in the way is this crate.
		var t := world.segment_cast(at, r.get_center())
		if t < 0.0 or world.last_dyn == world.crates[i]["slot"]:
			_damage_crate(i, def.blast_damage * (0.25 + 0.75 * (1.0 - d / def.blast_radius)), owner_id)


# --- Spawning and rounds ----------------------------------------------------

func _spawn(p: PlayerState) -> void:
	var feet := _pick_spawn(p)
	p.pos = feet - Vector2(0.0, tuning.body_half_h)
	p.vel = Vector2.ZERO
	p.on_ground = false
	p.crouching = false
	p.alive = true
	p.health = tuning.health_max
	p.armor = 0.0
	p.fuel = tuning.fuel_max
	p.fuel_wait = 0.0
	p.boost_left = 0.0
	p.jetting = false
	p.jumping = false
	p.hurt_wait = 0.0
	p.respawn_left = 0.0
	p.protect_left = tuning.spawn_protection
	p.grenades = tuning.grenades_start
	p.throw_wait = 0.0
	p.melee_wait = 0.0
	p.pad_wait = 0.0
	p.ring_wait = 0.0
	p.tele_wait = 0.0
	p.tele_door = -1
	p.hazard_wait = 0.0
	p.last_hit_by = 0
	p.last_hit_tick = 0
	WeaponSystem.give_loadout(p, loadout, weapons)
	events.append({"type": &"spawned", "id": p.id, "pos": p.pos})


## Picks where to come back in: safely away from every living opponent, but
## as near to the fighting as that allows, so a big map does not mean a long
## empty walk. Falls back to the furthest point when nowhere is safe.
func _pick_spawn(p: PlayerState) -> Vector2:
	if world.spawns.is_empty():
		return world.bounds.get_center()
	var any_enemy := false
	var nearest: Array[float] = []
	var free: Array[int] = []
	var hw := tuning.body_half_w
	var hh := tuning.body_half_h
	for i in world.spawns.size():
		var s := world.spawns[i]
		# A crate or a platform may be sitting on this spot right now.
		if not world.box_blocked(Rect2(s.x - hw + 0.01, s.y - hh * 2.0 + 0.01, hw * 2.0 - 0.02, hh * 2.0 - 0.02)):
			free.append(i)
		var d := INF
		for id in order:
			var q: PlayerState = players[id]
			if q == p or not q.alive:
				continue
			any_enemy = true
			d = minf(d, q.pos.distance_to(s))
		nearest.append(d)
	if free.is_empty():
		for i in world.spawns.size():
			free.append(i)
	if not any_enemy:
		return world.spawns[free[rng.randi_range(0, free.size() - 1)]]

	var closest_safe := INF
	for i in free:
		if nearest[i] >= tuning.spawn_safe_dist:
			closest_safe = minf(closest_safe, nearest[i])
	if closest_safe == INF:
		var best := free[0]
		for i in free:
			if nearest[i] > nearest[best]:
				best = i
		return world.spawns[best]
	var options: Array[int] = []
	for i in free:
		if nearest[i] >= tuning.spawn_safe_dist and nearest[i] <= closest_safe + tuning.spawn_band:
			options.append(i)
	return world.spawns[options[rng.randi_range(0, options.size() - 1)]]


## Starts the round afresh: scores cleared, objects reset, everyone respawned.
func restart_match() -> void:
	_restart_match()


func _restart_match() -> void:
	winner_id = 0
	match_over_left = 0.0
	projectiles.clear()
	pickup_wait.fill(0.0)
	_reset_objects()
	for id in order:
		var p: PlayerState = players[id]
		p.kills = 0
		p.deaths = 0
		p.multi_count = 0
		p.multi_left = 0.0
		p.alive = false  # so spawn choice spreads everyone out
	for id in order:
		_spawn(players[id])
	events.append({"type": &"match_start"})


## Puts every interactive object back to how the map file describes it.
func _reset_objects() -> void:
	pickup_wait.fill(0.0)
	for i in world.barrels.size():
		barrel_hp[i] = world.barrels[i]["health"]
		barrel_wait[i] = 0.0
		barrel_fuse[i] = 0.0
		barrel_lit_by[i] = 0
	for i in world.crates.size():
		crate_hp[i] = world.crates[i]["health"]
		crate_wait[i] = 0.0
		world.dyn_on[world.crates[i]["slot"]] = 1
	for i in world.platforms.size():
		var def := world.platforms[i]
		platform_phase[i] = def["phase"]
		world.dyn[def["slot"]] = Rect2(MapObjects.platform_pos(def, platform_phase[i], _plat_travel[i], _plat_hold[i]), def["size"])


## Puts the collision the world keeps for crates and platforms back in line
## with this simulation's own record of them. Needed after the state has been
## overwritten from a snapshot.
func sync_world() -> void:
	for i in world.crates.size():
		world.dyn_on[world.crates[i]["slot"]] = 1 if crate_wait[i] <= 0.0 else 0
	for i in world.platforms.size():
		var def := world.platforms[i]
		world.dyn[def["slot"]] = Rect2(MapObjects.platform_pos(def, platform_phase[i], _plat_travel[i], _plat_hold[i]), def["size"])


# --- Per-player systems -----------------------------------------------------

func _step_vitals(p: PlayerState, dt: float) -> void:
	p.protect_left = maxf(0.0, p.protect_left - dt)
	p.boost_left = maxf(0.0, p.boost_left - dt)
	p.multi_left = maxf(0.0, p.multi_left - dt)
	if p.hurt_wait > 0.0:
		p.hurt_wait -= dt
	elif p.health < tuning.health_max:
		p.health = minf(tuning.health_max, p.health + tuning.health_regen * dt)


## Grenade throws and melee swings.
func _step_actions(p: PlayerState, inp: InputFrame, dt: float) -> void:
	p.throw_wait = maxf(0.0, p.throw_wait - dt)
	p.melee_wait = maxf(0.0, p.melee_wait - dt)
	var dir := Vector2.from_angle(p.aim_angle)
	var origin := p.shoulder()

	var throw_pressed := inp.grenade and not p.grenade_was_down
	p.grenade_was_down = inp.grenade
	var gdef := weapons.get_def(grenade_id)
	if throw_pressed and gdef != null and p.grenades > 0 and p.throw_wait <= 0.0:
		p.grenades -= 1
		p.throw_wait = gdef.fire_interval
		var g := Projectile.new()
		g.kind = &"grenade"
		g.owner_id = p.id
		g.weapon_id = gdef.id
		g.pos = origin
		g.prev_pos = origin
		g.spawn_pos = origin
		g.vel = dir * gdef.projectile_speed + p.vel * 0.5
		g.gravity = gdef.projectile_gravity
		g.life = gdef.fuse
		projectiles.append(g)
		events.append({"type": &"throw", "id": p.id, "pos": origin, "dir": dir})

	var melee_pressed := inp.melee and not p.melee_was_down
	p.melee_was_down = inp.melee
	var mdef := weapons.get_def(melee_id)
	if melee_pressed and mdef != null and p.melee_wait <= 0.0:
		p.melee_wait = mdef.fire_interval
		var hit := false
		for id in order:
			var q: PlayerState = players[id]
			if q == p or not q.alive:
				continue
			var to := q.pos - origin
			var dist := to.length()
			if dist > mdef.melee_range + tuning.body_half_w:
				continue
			if dist > 22.0 and to.normalized().dot(dir) < 0.25:
				continue  # behind the swing
			if not world.line_clear(origin, q.pos):
				continue
			if apply_damage(q, mdef.damage, p.id, mdef.id, q.pos, dir):
				q.vel += dir * mdef.knockback + Vector2(0.0, -140.0)
				q.on_ground = false
				hit = true
		# Barrels and crates within reach of the swing.
		for i in world.barrels.size():
			if barrel_wait[i] <= 0.0 and barrel_fuse[i] <= 0.0 and _in_swing(origin, dir, MapObjects.barrel_rect(world.barrels[i]), mdef.melee_range):
				_damage_barrel(i, mdef.damage, p.id)
				hit = true
		for i in world.crates.size():
			if crate_wait[i] <= 0.0 and _in_swing(origin, dir, world.crates[i]["rect"], mdef.melee_range):
				_damage_crate(i, mdef.damage, p.id)
				hit = true
		events.append({"type": &"melee", "id": p.id, "pos": origin, "dir": dir, "hit": hit})


func _in_swing(origin: Vector2, dir: Vector2, r: Rect2, reach: float) -> bool:
	var near_pt := Vector2(clampf(origin.x, r.position.x, r.end.x), clampf(origin.y, r.position.y, r.end.y))
	var to := near_pt - origin
	return to.length() <= reach and (to.length() < 8.0 or to.normalized().dot(dir) > 0.25)


## Clears the bits of state that would otherwise swallow a launch: a pending
## jump, or the early-release cut that shortens one.
func _launch(p: PlayerState) -> void:
	p.jumping = false
	p.on_ground = false
	p.coyote = 0.0
	p.jump_buffer = 0.0


## Launch pads, boost rings and teleporters.
func _step_zones(p: PlayerState, dt: float) -> void:
	p.pad_wait = maxf(0.0, p.pad_wait - dt)
	p.ring_wait = maxf(0.0, p.ring_wait - dt)
	p.tele_wait = maxf(0.0, p.tele_wait - dt)
	var b := p.box(tuning)

	if p.pad_wait <= 0.0:
		for i in world.pads.size():
			var pad := world.pads[i]
			if b.intersects(pad["rect"]):
				p.vel = pad["vel"]
				p.pad_wait = pad["delay"]
				_launch(p)
				events.append({"type": &"pad", "id": p.id, "index": i, "pos": p.pos})
				break

	if p.ring_wait <= 0.0:
		for i in world.rings.size():
			var ring := world.rings[i]
			var radius: float = ring["radius"]
			if p.pos.distance_squared_to(ring["pos"]) > radius * radius:
				continue
			var speed := p.vel.length()
			var dir := p.vel / speed if speed > 60.0 else Vector2.UP
			var cap: float = ring["max_speed"]
			# Speed up toward the cap; never slow down someone already faster.
			p.vel = dir * maxf(speed, minf(speed + float(ring["boost"]), cap))
			p.ring_wait = ring["delay"]
			_launch(p)
			events.append({"type": &"ring", "id": p.id, "index": i, "pos": ring["pos"], "dir": dir})
			break

	# After arriving you must step out of the door before any door works again.
	if p.tele_door >= 0:
		var arrived: Dictionary = world.teleporters[p.tele_door / 2]
		var at_door: Vector2 = arrived["b"] if p.tele_door % 2 == 1 else arrived["a"]
		if not b.intersects(MapObjects.door_rect(at_door, arrived["size"])):
			p.tele_door = -1
	if p.tele_wait <= 0.0 and p.tele_door < 0:
		for i in world.teleporters.size():
			var tp := world.teleporters[i]
			for side in 2:
				var here: Vector2 = tp["a"] if side == 0 else tp["b"]
				if not b.intersects(MapObjects.door_rect(here, tp["size"])):
					continue
				var there: Vector2 = tp["b"] if side == 0 else tp["a"]
				var target := there - Vector2(0.0, tuning.body_half_h)
				if world.box_blocked(Rect2(target.x - tuning.body_half_w, target.y - tuning.body_half_h,
						tuning.body_half_w * 2.0, tuning.body_half_h * 2.0)):
					continue  # something is standing in the way at the far end
				var from := p.pos
				p.pos = target
				p.tele_wait = tp["delay"]
				p.tele_door = i * 2 + (1 - side)
				events.append({"type": &"teleport", "id": p.id, "index": i, "from": from, "to": target})
				return


## Lava and the like. Damage comes in beats, not every tick. A kill is credited
## to whoever hit the victim last, if that was recent; otherwise nobody.
func _step_hazards(p: PlayerState, dt: float) -> void:
	p.hazard_wait = maxf(0.0, p.hazard_wait - dt)
	if p.hazard_wait > 0.0 or world.hazards.is_empty():
		return
	var b := p.box(tuning)
	for h in world.hazards:
		if not b.intersects(h["rect"]):
			continue
		var recent := p.last_hit_by != 0 and (tick - p.last_hit_tick) <= int(tuning.hazard_credit_time * tuning.tick_rate)
		var by := p.last_hit_by if recent else p.id
		p.hazard_wait = h["interval"]
		apply_damage(p, 100000.0 if h["kill"] else float(h["damage"]), by, &"hazard", p.pos, Vector2.UP)
		return


func hazard_at(box: Rect2) -> bool:
	for h in world.hazards:
		if box.intersects(h["rect"]):
			return true
	return false


## Walking over a pickup takes it when it is useful. No key is involved.
func _step_pickups(p: PlayerState) -> void:
	if world.pickups.is_empty():
		return
	var b := p.box(tuning)
	for i in world.pickups.size():
		if pickup_wait[i] > 0.0:
			continue
		var pk: Dictionary = world.pickups[i]
		var at: Vector2 = pk["pos"]
		if not b.intersects(Rect2(at.x - 24.0, at.y - 52.0, 48.0, 56.0)):
			continue
		if _take_pickup(p, pk):
			pickup_wait[i] = pk["respawn"]
			events.append({"type": &"pickup", "id": p.id, "kind": pk["kind"], "item": pk["item"], "pos": at, "index": i})


func _take_pickup(p: PlayerState, pk: Dictionary) -> bool:
	var kind: StringName = pk["kind"]
	match kind:
		&"health":
			if p.health >= tuning.health_max:
				return false
			p.health = minf(tuning.health_max, p.health + tuning.health_pack)
			return true
		&"armor":
			if p.armor >= tuning.armor_max:
				return false
			p.armor = tuning.armor_max
			return true
		&"boost":
			p.boost_left = tuning.boost_time
			p.fuel = tuning.fuel_max
			return true
		&"grenades":
			if p.grenades >= tuning.grenades_max:
				return false
			p.grenades = mini(tuning.grenades_max, p.grenades + 2)
			return true
		&"weapon":
			return _take_weapon(p, weapons.get_def(pk["item"]))
	return false


func _take_weapon(p: PlayerState, def: WeaponDef) -> bool:
	if def == null:
		return false
	WeaponSystem.stash(p)
	var owned := p.inv_ids.find(def.id)
	if owned >= 0:
		# Already carried: it is an ammo refill.
		if def.reserve_ammo < 0 or p.inv_reserve[owned] >= def.reserve_ammo:
			return false
		p.inv_reserve[owned] = def.reserve_ammo
		if owned == p.active_slot:
			p.reserve = def.reserve_ammo
		return true
	if p.inv_ids.size() < tuning.max_weapons:
		var free_slot := WeaponSystem.add_weapon(p, def)
		WeaponSystem.switch_to(p, free_slot, tuning.switch_time, events)
		return true
	# No room: a carried gun makes way for the new one. Never the unlimited
	# sidearm, and the gun in hand only when there is nothing else to drop.
	var slot := -1
	for i in p.inv_ids.size():
		var d := weapons.get_def(p.inv_ids[i])
		if d == null or d.reserve_ammo < 0:
			continue
		slot = i
		if i != p.active_slot:
			break
	if slot < 0:
		return false
	WeaponSystem.replace_weapon(p, slot, def)
	if slot != p.active_slot:
		WeaponSystem.switch_to(p, slot, tuning.switch_time, events)
	else:
		p.cooldown = tuning.switch_time
		events.append({"type": &"switch", "id": p.id, "weapon": p.weapon_id})
	return true


# --- Map objects ------------------------------------------------------------

## Moves every platform one tick along its track, carrying whoever stands on
## it. A platform never pushes or crushes: if a rider would be carried into
## something, or anyone is in the way, it waits where it is.
func _step_platforms() -> void:
	if world.platforms.is_empty():
		return
	var hw := tuning.body_half_w
	var hh := tuning.body_half_h
	for i in world.platforms.size():
		var def := world.platforms[i]
		var slot: int = def["slot"]
		var old := world.dyn[slot]
		var next := Rect2(MapObjects.platform_pos(def, platform_phase[i] + 1, _plat_travel[i], _plat_hold[i]), def["size"])
		if next.position == old.position:
			platform_phase[i] += 1
			continue
		var delta := next.position - old.position

		var riders: Array[PlayerState] = []
		for id in order:
			var p: PlayerState = players[id]
			if p.alive and p.on_ground and absf(p.pos.y + hh - old.position.y) < 0.5 \
					and p.pos.x + hw > old.position.x and p.pos.x - hw < old.end.x:
				riders.append(p)

		# Commit first: free-space tests below must see the platform where it will be.
		world.dyn[slot] = next
		var blocked := false
		var targets: Array[Vector2] = []
		for p in riders:
			var ty := next.position.y - hh
			var tx := p.pos.x + delta.x
			if world.box_blocked(Rect2(tx - hw, ty - hh, hw * 2.0, hh * 2.0)):
				tx = p.pos.x  # cannot be carried sideways: the platform slides out from under
				if world.box_blocked(Rect2(tx - hw, ty - hh, hw * 2.0, hh * 2.0)):
					blocked = true
					break
			targets.append(Vector2(tx, ty))
		if not blocked:
			for id in order:
				var q: PlayerState = players[id]
				if q.alive and not riders.has(q) and q.box(tuning).intersects(next):
					blocked = true
					break
		if blocked:
			world.dyn[slot] = old
			continue

		for k in riders.size():
			riders[k].pos = targets[k]
		platform_phase[i] += 1
		# Grenades lying where the platform now is are nudged to its leading face.
		for pr in projectiles:
			if pr.kind == &"grenade" and next.has_point(pr.pos):
				if absf(delta.y) >= absf(delta.x):
					pr.pos.y = (next.position.y - 0.6) if delta.y < 0.0 else (next.end.y + 0.6)
				else:
					pr.pos.x = (next.end.x + 0.6) if delta.x > 0.0 else (next.position.x - 0.6)
		if next.position == def["from"] or next.position == def["to"]:
			events.append({"type": &"platform_stop", "index": i, "pos": next.get_center()})


func _damage_barrel(i: int, amount: float, by: int) -> void:
	if barrel_wait[i] > 0.0 or barrel_fuse[i] > 0.0:
		return
	barrel_hp[i] -= amount
	if barrel_hp[i] <= 0.0:
		# A short fuse rather than an instant blast, so a row of barrels goes
		# off one after another, and credit passes down the chain.
		barrel_fuse[i] = tuning.barrel_fuse
		barrel_lit_by[i] = by
		events.append({"type": &"barrel_lit", "index": i, "pos": MapObjects.barrel_rect(world.barrels[i]).get_center(), "by": by})


func _damage_crate(i: int, amount: float, by: int) -> void:
	if crate_wait[i] > 0.0:
		return
	crate_hp[i] -= amount
	if crate_hp[i] <= 0.0:
		var def := world.crates[i]
		world.dyn_on[def["slot"]] = 0
		crate_wait[i] = def["respawn"]
		var r: Rect2 = def["rect"]
		events.append({"type": &"object_destroyed", "kind": &"crate", "index": i, "pos": r.get_center(), "by": by})
		# Anything stacked on it goes too, rather than hanging in the air.
		for j in world.crates.size():
			if _crate_support[j] == i and crate_wait[j] <= 0.0:
				_damage_crate(j, crate_hp[j] + 1.0, by)


## Fuses burning down, and broken things coming back.
func _step_objects(dt: float) -> void:
	for i in world.barrels.size():
		if barrel_fuse[i] > 0.0:
			barrel_fuse[i] -= dt
			if barrel_fuse[i] <= 0.0:
				barrel_fuse[i] = 0.0
				barrel_hp[i] = 0.0
				barrel_wait[i] = world.barrels[i]["respawn"]
				var at := MapObjects.barrel_rect(world.barrels[i]).get_center()
				events.append({"type": &"object_destroyed", "kind": &"barrel", "index": i, "pos": at, "by": barrel_lit_by[i]})
				var def := weapons.get_def(&"barrel")
				if def != null:
					_explode(at, def, barrel_lit_by[i])
		elif barrel_wait[i] > 0.0:
			barrel_wait[i] -= dt
			if barrel_wait[i] <= 0.0:
				barrel_wait[i] = 0.0
				barrel_hp[i] = world.barrels[i]["health"]
				events.append({"type": &"object_respawned", "kind": &"barrel", "index": i, "pos": world.barrels[i]["pos"]})
	for i in world.crates.size():
		if crate_wait[i] <= 0.0:
			continue
		crate_wait[i] -= dt
		if crate_wait[i] > 0.0:
			continue
		# Never reappear around somebody, or before the crate it stands on.
		var r: Rect2 = world.crates[i]["rect"]
		var occupied := _crate_support[i] >= 0 and crate_wait[_crate_support[i]] > 0.0
		for id in order:
			var q: PlayerState = players[id]
			if q.alive and q.box(tuning).intersects(r):
				occupied = true
				break
		if occupied:
			crate_wait[i] = 0.25
			continue
		crate_wait[i] = 0.0
		crate_hp[i] = world.crates[i]["health"]
		world.dyn_on[world.crates[i]["slot"]] = 1
		events.append({"type": &"object_respawned", "kind": &"crate", "index": i, "pos": r.get_center()})


# --- Projectiles ------------------------------------------------------------

func _step_projectiles(dt: float) -> void:
	var i := 0
	while i < projectiles.size():
		var pr := projectiles[i]
		var def := weapons.get_def(pr.weapon_id)
		pr.prev_pos = pr.pos
		pr.vel.y += pr.gravity * dt
		var to := pr.pos + pr.vel * dt
		var finished := false

		if pr.kind == &"grenade":
			finished = _step_grenade(pr, def, to, dt)
		else:
			finished = _step_shot(pr, def, to, dt)

		if finished:
			projectiles.remove_at(i)
		else:
			i += 1


## Grenades bounce off the map and go off when the fuse runs out.
func _step_grenade(pr: Projectile, def: WeaponDef, to: Vector2, dt: float) -> bool:
	var t := world.segment_cast(pr.pos, to)
	if t >= 0.0:
		var n := world.last_normal
		var speed := pr.vel.length()
		var reflected := pr.vel.bounce(n)
		var along_n := reflected.dot(n)
		pr.vel = n * along_n * def.bounce + (reflected - n * along_n) * 0.8
		pr.pos = pr.pos.lerp(to, t) + n * 0.5
		if speed > 220.0:
			events.append({"type": &"bounce", "pos": pr.pos})
	else:
		pr.pos = to
	pr.life -= dt
	if pr.life <= 0.0:
		_explode(pr.pos, def, pr.owner_id)
		return true
	return false


## Bullets and rockets: a swept test, so fast shots cannot pass through thin
## walls or players. The head zone is checked separately from the body.
func _step_shot(pr: Projectile, def: WeaponDef, to: Vector2, dt: float) -> bool:
	var best_t := 2.0
	var hit_player: PlayerState = null
	var head := false
	var wall_t := world.segment_cast(pr.pos, to)
	var wall_normal := world.last_normal
	var wall_slot := world.last_dyn
	if wall_t >= 0.0:
		best_t = wall_t
	for id in order:
		if id == pr.owner_id:
			continue
		var q: PlayerState = players[id]
		if not q.alive:
			continue
		var t := World.segment_rect_t(pr.pos, to, q.body_zone())
		var is_head := false
		if not q.crouching:
			var th := World.segment_rect_t(pr.pos, to, q.head_zone())
			if th >= 0.0 and (t < 0.0 or th <= t):
				t = th
				is_head = true
		if t >= 0.0 and t < best_t:
			best_t = t
			hit_player = q
			head = is_head
	# Barrels stop shots but are not part of the terrain.
	var hit_barrel := -1
	for i in world.barrels.size():
		if barrel_wait[i] > 0.0:
			continue
		var tb := World.segment_rect_t(pr.pos, to, MapObjects.barrel_rect(world.barrels[i]))
		if tb >= 0.0 and tb < best_t:
			best_t = tb
			hit_barrel = i
			hit_player = null

	var seg := pr.pos.distance_to(to)
	if best_t <= 1.0:
		var at := pr.pos.lerp(to, best_t)
		var dir := pr.vel.normalized()
		pr.travelled += seg * best_t
		if pr.kind == &"rocket":
			_explode(at - dir * 6.0, def, pr.owner_id)
		elif hit_barrel >= 0:
			events.append({"type": &"impact", "surface": &"wall", "pos": at, "dir": dir, "normal": -dir, "object": &"barrel", "index": hit_barrel})
			_damage_barrel(hit_barrel, pr.damage * falloff(def, pr.travelled), pr.owner_id)
		elif hit_player != null:
			var dmg := pr.damage * falloff(def, pr.travelled)
			if head:
				dmg *= tuning.head_damage_mult
			events.append({"type": &"impact", "surface": &"player", "pos": at, "dir": dir, "id": hit_player.id, "head": head})
			apply_damage(hit_player, dmg, pr.owner_id, pr.weapon_id, at, dir, head)
		else:
			var e := {"type": &"impact", "surface": &"wall", "pos": at, "dir": dir, "normal": wall_normal}
			if wall_slot >= 0 and _slot_crate.has(wall_slot):
				var ci: int = _slot_crate[wall_slot]
				e["object"] = &"crate"
				e["index"] = ci
				_damage_crate(ci, pr.damage * falloff(def, pr.travelled), pr.owner_id)
			events.append(e)
		return true

	pr.pos = to
	pr.travelled += seg
	pr.life -= dt
	if pr.life <= 0.0:
		if pr.kind == &"rocket":
			_explode(pr.pos, def, pr.owner_id)
		return true
	return false
