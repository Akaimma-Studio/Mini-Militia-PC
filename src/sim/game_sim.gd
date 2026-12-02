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

## First to this many kills wins the round. 0 plays forever.
var kill_limit: int = 0
var match_over_left: float = 0.0
var winner_id: int = 0

var _idle := InputFrame.new()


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
	pickup_wait.fill(0.0)


func add_player(id: int, player_name: String, is_bot: bool = false) -> PlayerState:
	var p := PlayerState.new()
	p.id = id
	p.name = player_name
	p.is_bot = is_bot
	p.color_index = order.size()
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
			_step_pickups(p, inp)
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
	victim.last_hit_by = attacker_id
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
	p.swap_offer = &""
	WeaponSystem.give_loadout(p, loadout, weapons)
	events.append({"type": &"spawned", "id": p.id, "pos": p.pos})


## Picks the spawn point furthest from every living opponent.
func _pick_spawn(p: PlayerState) -> Vector2:
	if world.spawns.is_empty():
		return world.bounds.get_center()
	var best := world.spawns[0]
	var best_score := -1.0
	var any_enemy := false
	for s in world.spawns:
		var nearest := INF
		for id in order:
			var q: PlayerState = players[id]
			if q == p or not q.alive:
				continue
			any_enemy = true
			nearest = minf(nearest, q.pos.distance_squared_to(s))
		if nearest > best_score:
			best_score = nearest
			best = s
	if not any_enemy:
		return world.spawns[rng.randi_range(0, world.spawns.size() - 1)]
	return best


func _restart_match() -> void:
	winner_id = 0
	match_over_left = 0.0
	projectiles.clear()
	pickup_wait.fill(0.0)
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
		events.append({"type": &"melee", "id": p.id, "pos": origin, "dir": dir, "hit": hit})


## Walking over a pickup takes it when it is useful. A weapon you have no room
## for is offered instead and taken with the use key.
func _step_pickups(p: PlayerState, inp: InputFrame) -> void:
	var use_pressed := inp.use and not p.use_was_down
	p.use_was_down = inp.use
	p.swap_offer = &""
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
		if _take_pickup(p, pk, use_pressed):
			pickup_wait[i] = pk["respawn"]
			events.append({"type": &"pickup", "id": p.id, "kind": pk["kind"], "item": pk["item"], "pos": at, "index": i})


func _take_pickup(p: PlayerState, pk: Dictionary, use_pressed: bool) -> bool:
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
			return _take_weapon(p, weapons.get_def(pk["item"]), use_pressed)
	return false


func _take_weapon(p: PlayerState, def: WeaponDef, use_pressed: bool) -> bool:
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
		var slot := WeaponSystem.add_weapon(p, def)
		WeaponSystem.switch_to(p, slot, tuning.switch_time, events)
		return true
	# No room: swap out the weapon in hand, but never the unlimited sidearm.
	p.swap_offer = def.id
	if not use_pressed:
		return false
	var slot := p.active_slot
	var held := weapons.get_def(p.inv_ids[slot])
	if held != null and held.reserve_ammo < 0:
		slot = -1
		for i in p.inv_ids.size():
			var d := weapons.get_def(p.inv_ids[i])
			if d != null and d.reserve_ammo >= 0:
				slot = i
				break
		if slot < 0:
			return false
	WeaponSystem.replace_weapon(p, slot, def)
	if slot != p.active_slot:
		WeaponSystem.switch_to(p, slot, tuning.switch_time, events)
	else:
		p.cooldown = tuning.switch_time
		events.append({"type": &"switch", "id": p.id, "weapon": p.weapon_id})
	p.swap_offer = &""
	return true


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

	var seg := pr.pos.distance_to(to)
	if best_t <= 1.0:
		var at := pr.pos.lerp(to, best_t)
		var dir := pr.vel.normalized()
		pr.travelled += seg * best_t
		if pr.kind == &"rocket":
			_explode(at - dir * 6.0, def, pr.owner_id)
		elif hit_player != null:
			var dmg := pr.damage * falloff(def, pr.travelled)
			if head:
				dmg *= tuning.head_damage_mult
			events.append({"type": &"impact", "surface": &"player", "pos": at, "dir": dir, "id": hit_player.id, "head": head})
			apply_damage(hit_player, dmg, pr.owner_id, pr.weapon_id, at, dir, head)
		else:
			events.append({"type": &"impact", "surface": &"wall", "pos": at, "dir": dir, "normal": wall_normal})
		return true

	pr.pos = to
	pr.travelled += seg
	pr.life -= dt
	if pr.life <= 0.0:
		if pr.kind == &"rocket":
			_explode(pr.pos, def, pr.owner_id)
		return true
	return false
