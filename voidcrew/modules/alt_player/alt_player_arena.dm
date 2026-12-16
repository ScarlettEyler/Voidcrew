/**
 * A visible AI-vs-AI duel arena, and the seed of the real-BYOND training loop.
 *
 * It uses real humans, clothing, weapons, movement, attacks and damage. Two
 * synthetic combatants are created, the duplicate is the normal alt-player copy
 * with its neural controller, and the original is driven by a fixed monkey
 * melee controller. Episodes alternate between the two goal directions.
 *
 * The arena is only for observation/development right now. The training loop can
 * later drive the same episode machine with externally updated weights.
 */

GLOBAL_LIST_EMPTY(alt_player_arenas)

/// Open deathmatch arenas for the spatial policy. These have no doors that would
/// need a learned "open door" action; they still have cover, range and spawn separation.
GLOBAL_LIST_INIT(alt_player_training_maps, list(
	/datum/lazy_template/deathmatch/shooting_range,
	/datum/lazy_template/deathmatch/ragecage,
))
GLOBAL_LIST_INIT(alt_player_training_map_names, list(
	/datum/lazy_template/deathmatch/shooting_range = "Shooting Range",
	/datum/lazy_template/deathmatch/ragecage = "Ragecage",
))
// Sunrise is excluded: loading it reports its spawned animals on no-air turfs.

/// Finds two adjacent free floor tiles in one area near center.
/// Returns list(owner turf, alt turf) or null.
/proc/alt_player_arena_tiles(turf/center, radius = 8)
	if(!center)
		return null
	for(var/turf/tile as anything in range(radius, center))
		if(tile.z != center.z || !istype(tile, /turf/open/floor))
			continue
		if(tile.is_blocked_turf(FALSE))
			continue
		for(var/direction in GLOB.cardinals)
			var/turf/neighbor = get_step(tile, direction)
			if(!istype(neighbor, /turf/open/floor) || neighbor.is_blocked_turf(FALSE))
				continue
			if(get_area(neighbor) != get_area(tile))
				continue
			return list(tile, neighbor)
	return null

/datum/alt_player_arena
	var/turf/center
	var/episodes_total = 1
	var/episodes_done = 0
	var/episodes_left = 1
	var/episode_duration = 45 SECONDS
	var/active = FALSE
	var/failure_reason
	/// One outcome per finished episode ("owner", "alt", "draw" or "cancelled").
	var/list/results = list()
	var/list/arena_atoms = list()
	var/turf/owner_turf
	var/turf/alt_turf
	var/mob/living/carbon/human/current_owner
	var/datum/alt_player_event/current_event
	var/datum/weakref/admin_ref
	var/timer_id
	var/alt_goal = ALT_PLAYER_GOAL_KILL
	/// Set once prepare_environment() has loaded whatever this arena needs.
	var/environment_ready = FALSE

/datum/alt_player_arena/New(turf/new_center, episodes = 1, client/admin = null)
	. = ..()
	center = new_center
	episodes_total = max(1, round(episodes))
	episodes_left = episodes_total
	if(admin)
		admin_ref = WEAKREF(admin)

/datum/alt_player_arena/Destroy()
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	GLOB.alt_player_arenas -= src
	cleanup_episode()
	cleanup_environment()
	active = FALSE
	return ..()

/datum/alt_player_arena/proc/prepare_environment()
	if(!alt_player_arena_tiles(center))
		failure_reason = "No two adjacent free floor tiles were found near you."
		return FALSE
	return TRUE

/datum/alt_player_arena/proc/get_episode_tiles()
	return alt_player_arena_tiles(center)

/datum/alt_player_arena/proc/prepare_episode_owner(mob/living/carbon/human/owner)
	var/obj/item/clothing/under/color/red/uniform = new(owner_turf)
	arena_atoms += uniform
	owner.equip_to_slot_or_del(uniform, ITEM_SLOT_ICLOTHING)
	var/obj/item/clothing/shoes/sneakers/black/shoes = new(owner_turf)
	arena_atoms += shoes
	owner.equip_to_slot_or_del(shoes, ITEM_SLOT_FEET)
	var/obj/item/claymore/sword = new(owner_turf)
	arena_atoms += sword
	owner.put_in_hands(sword)

/datum/alt_player_arena/proc/cleanup_environment()
	environment_ready = FALSE

/datum/alt_player_arena/proc/start()
	if(active)
		failure_reason = "The arena is already running."
		return FALSE
	if(!prepare_environment())
		return FALSE
	environment_ready = TRUE
	active = TRUE
	episodes_left = episodes_total
	GLOB.alt_player_arenas += src
	if(!begin_episode())
		active = FALSE
		GLOB.alt_player_arenas -= src
		cleanup_environment()
		return FALSE
	timer_id = addtimer(CALLBACK(src, TYPE_PROC_REF(/datum/alt_player_arena, check_episode)), 1 SECONDS, TIMER_LOOP | TIMER_STOPPABLE)
	notify_admin("The alt-player training arena started for [episodes_total] episode(s).")
	log_game("ALT PLAYER ARENA: started [episodes_total] real-duel episode(s) at [AREACOORD(center)].")
	return TRUE

/datum/alt_player_arena/proc/begin_episode()
	if(!active || episodes_left <= 0)
		return FALSE
	cleanup_episode()
	var/list/tiles = get_episode_tiles()
	if(!tiles)
		failure_reason = "No two suitable spawn tiles were found for the next episode."
		return FALSE
	owner_turf = tiles[1]
	alt_turf = tiles[2]
	alt_goal = (episodes_done % 2 == 0) ? ALT_PLAYER_GOAL_KILL : ALT_PLAYER_GOAL_SURVIVE

	current_owner = new /mob/living/carbon/human/consistent(owner_turf)
	current_owner.real_name = "Alt-Player Duelist"
	current_owner.name = current_owner.real_name
	arena_atoms += current_owner
	prepare_episode_owner(current_owner)

	current_event = new(current_owner, alt_goal)
	current_event.requires_client = FALSE
	current_event.training_mode = TRUE
	current_event.defeat_on_incapacitation = TRUE
	current_event.duration = episode_duration
	current_event.spawn_turf_override = alt_turf
	if(!current_event.start())
		failure_reason = current_event.failure_reason || "The duel event could not start."
		cleanup_episode()
		return FALSE

	// The copy was made from an unmarked original. Once the copy exists, the
	// synthetic original and its gear must not be picked up by an autosave.
	flag_for_save_exclusion(current_owner)
	return TRUE

/datum/alt_player_arena/proc/check_episode()
	if(!active || !current_event)
		return
	if(!current_event.finished)
		return
	var/outcome = current_event.outcome || "cancelled"
	results += outcome
	episodes_done++
	episodes_left--
	var/goal_name = alt_goal == ALT_PLAYER_GOAL_KILL ? "kill" : "survive"
	notify_admin("Alt-player arena: episode [episodes_done]/[episodes_total] ([goal_name] goal) — [result_text(outcome)].")
	cleanup_episode()
	if(episodes_left > 0)
		if(!begin_episode())
			finish_arena()
		return
	finish_arena()

/datum/alt_player_arena/proc/finish_arena()
	if(!active && !timer_id)
		return
	active = FALSE
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	GLOB.alt_player_arenas -= src
	cleanup_episode()
	cleanup_environment()
	notify_admin("Alt-player arena finished: [episodes_done] episode(s).")
	log_game("ALT PLAYER ARENA: finished [episodes_done] episode(s) at [AREACOORD(center)].")

/datum/alt_player_arena/proc/abort()
	abort_episode("The alt-player arena was stopped.")
	active = FALSE
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	GLOB.alt_player_arenas -= src
	cleanup_environment()
	notify_admin("The alt-player arena was stopped.")
	log_game("ALT PLAYER ARENA: stopped by an admin.")

/datum/alt_player_arena/proc/abort_episode(message)
	if(current_event && !current_event.finished)
		current_event.finish_event(message, "cancelled")
	cleanup_episode()

/datum/alt_player_arena/proc/cleanup_episode()
	if(current_event)
		if(!QDELETED(current_event))
			qdel(current_event)
		current_event = null
	if(!QDELETED(current_owner))
		qdel(current_owner)
	current_owner = null
	for(var/atom/thing as anything in arena_atoms)
		if(!QDELETED(thing))
			qdel(thing)
	arena_atoms.Cut()
	owner_turf = null
	alt_turf = null

/// Stage-only atoms must not be captured by the ship autosave.
/datum/alt_player_arena/proc/flag_for_save_exclusion(atom/target)
	if(QDELETED(target))
		return
	target.flags_1 |= HOLOGRAM_1
	for(var/atom/movable/thing as anything in target.contents)
		if(isatom(thing))
			flag_for_save_exclusion(thing)

/datum/alt_player_arena/proc/notify_admin(message)
	if(!admin_ref)
		return
	var/client/admin = admin_ref.resolve()
	if(admin && admin.mob)
		to_chat(admin.mob, span_notice(message))

/datum/alt_player_arena/proc/result_text(outcome)
	switch(outcome)
		if("owner")
			return "the original won"
		if("alt")
			return "the hologram won"
		if("draw")
			return "both fell"
		if("cancelled")
			return "cancelled"
	return outcome

/**
 * Real arena maps. Episodes use deathmatch player-spawn landmarks and loadouts.
 * The map stays loaded for the whole arena run and is cleared afterwards.
 */
/datum/alt_player_arena/deathmatch
	var/datum/lazy_template/deathmatch/loaded_map
	var/datum/turf_reservation/location
	var/list/spawn_turfs = list()
	var/list/loadouts = list()
	/// Test override; production picks from the configured map pool.
	var/map_type_override

/datum/alt_player_arena/deathmatch/New(episodes = 1, client/admin = null)
	..(null, episodes, admin)

/datum/alt_player_arena/deathmatch/prepare_environment()
	var/map_type = map_type_override || pick(GLOB.alt_player_training_maps)
	loaded_map = new map_type
	var/previous_air_can_fire = SSair.can_fire
	SSair.can_fire = FALSE
	location = loaded_map.lazy_load()
	if(islist(location?.reserved_turfs))
		for(var/turf/tile as anything in location.reserved_turfs)
			if(istype(tile, /turf/open))
				SSair.remove_from_active(tile)
	SSair.can_fire = previous_air_can_fire
	if(!location)
		failure_reason = "Could not reserve space for arena map [loaded_map.name]."
		cleanup_environment()
		return FALSE
	loaded_map.template_in_use = TRUE

	for(var/turf/tile as anything in location.reserved_turfs)
		var/obj/effect/landmark/deathmatch_player_spawn/spawn_point = locate() in tile
		if(spawn_point)
			spawn_turfs += tile
			qdel(spawn_point)

	if(length(spawn_turfs) < 2)
		failure_reason = "Arena map [loaded_map.name] has fewer than two player spawns."
		cleanup_environment()
		return FALSE

	loadouts = loaded_map.allowed_loadouts
	if(!length(loadouts))
		loadouts = list(
			/datum/outfit/deathmatch_loadout/operative/ranged,
			/datum/outfit/deathmatch_loadout/operative/melee,
			/datum/outfit/deathmatch_loadout/assistant,
		)
	center = pick(spawn_turfs)
	return TRUE

/datum/alt_player_arena/deathmatch/get_episode_tiles()
	if(length(spawn_turfs) < 2)
		return null
	var/list/far_pairs = list()
	var/max_distance = 0
	for(var/i in 1 to length(spawn_turfs))
		var/turf/first = spawn_turfs[i]
		if(QDELETED(first) || first.is_blocked_turf(FALSE))
			continue
		for(var/j in 1 to length(spawn_turfs))
			if(j <= i)
				continue
			var/turf/second = spawn_turfs[j]
			if(QDELETED(second) || second.is_blocked_turf(FALSE) || first.z != second.z)
				continue
			var/distance = get_dist(first, second)
			if(distance > max_distance)
				max_distance = distance
			far_pairs += list(list(first, second, distance))
	if(!length(far_pairs) || max_distance < 3)
		return null
	var/min_distance = max(3, floor(max_distance * 0.6))
	var/list/candidates = list()
	for(var/list/pair as anything in far_pairs)
		if(pair[3] >= min_distance)
			candidates += list(pair)
	if(!length(candidates))
		return null
	var/list/picked = pick(candidates)
	return list(picked[1], picked[2])

/datum/alt_player_arena/deathmatch/prepare_episode_owner(mob/living/carbon/human/owner)
	var/loadout = pick(loadouts)
	owner.name = "Alt-Player Duelist"
	owner.real_name = owner.name
	owner.equipOutfit(loadout)
	for(var/atom/thing as anything in owner.get_all_contents())
		if(istype(thing, /obj/item))
			arena_atoms += thing

/datum/alt_player_arena/deathmatch/cleanup_environment()
	if(location)
		var/datum/turf_reservation/old_location = location
		// Release first so the atmosphere subsystem disconnect of every reserved
		// turf happens before the map contents are deleted. Emptying first left
		// active LINDA turfs pointing at closed neighbours during teardown.
		var/list/old_turfs = islist(old_location.reserved_turfs) ? old_location.reserved_turfs.Copy() : list()
		var/previous_air_can_fire = SSair.can_fire
		SSair.can_fire = FALSE
		for(var/turf/tile as anything in old_turfs)
			if(QDELETED(tile))
				continue
			tile.blocks_air = TRUE
			if(istype(tile, /turf/open))
				SSair.remove_from_active(tile)
		old_location.Release()
		if(loaded_map)
			loaded_map.reservations -= old_location
		qdel(old_location)
		location = null
		for(var/turf/tile as anything in old_turfs)
			if(!QDELETED(tile))
				tile.empty()
				if(istype(tile, /turf/open))
					SSair.remove_from_active(tile)
		SSair.can_fire = previous_air_can_fire
	if(loaded_map)
		loaded_map.template_in_use = FALSE
		loaded_map = null
	spawn_turfs.Cut()
	loadouts.Cut()
	environment_ready = FALSE


