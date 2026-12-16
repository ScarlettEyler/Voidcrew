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

/// Ready-made combat arenas from the deathmatch minigame. They bring cover, doors,
/// lights and player-spawn landmarks, so the AI has to actually navigate.
GLOBAL_LIST_INIT(alt_player_deathmatch_maps, list(
	/datum/lazy_template/deathmatch/shooting_range,
	/datum/lazy_template/deathmatch/maintenance,
	/datum/lazy_template/deathmatch/the_brig,
	/datum/lazy_template/deathmatch/backalley,
	/datum/lazy_template/deathmatch/securing,
))

/// Open deathmatch arenas for the low-level policy. These have no doors that would
/// need a learned "open door" action; they still have cover, range and spawn separation.
GLOBAL_LIST_INIT(alt_player_training_maps, list(
	/datum/lazy_template/deathmatch/shooting_range,
	/datum/lazy_template/deathmatch/ragecage,
))
// Sunrise is excluded: loading it reports its spawned animals on no-air turfs.
// The high-level map list above is only for the visible arena and can still use big maps.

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
	var/datum/ai_controller/monkey/offline/training_opponent/opponent_controller
	var/datum/weakref/admin_ref
	var/timer_id
	var/alt_goal = ALT_PLAYER_GOAL_KILL
	/// Set once prepare_environment() has loaded whatever this arena needs.
	var/environment_ready = FALSE
	/// Use the low-level spatial controller and its training update loop.
	var/use_low_level_policy = FALSE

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
	if(length(GLOB.alt_player_events))
		failure_reason = "An alt-player event is already running."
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
	notify_admin("The alt-player AI arena started for [episodes_total] episode(s).")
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
	current_event.low_level_policy = use_low_level_policy
	current_event.duration = episode_duration
	current_event.spawn_turf_override = alt_turf
	if(!current_event.start())
		failure_reason = current_event.failure_reason || "The duel event could not start."
		cleanup_episode()
		return FALSE

	// The copy was made from an unmarked original. Once the copy exists, the
	// synthetic original and its gear must not be picked up by an autosave.
	flag_for_save_exclusion(current_owner)

	var/mob/living/carbon/human/alt = current_event.alt
	opponent_controller = new /datum/ai_controller/monkey/offline/training_opponent(current_owner)
	opponent_controller.force_processing = TRUE
	opponent_controller.set_blackboard_key(BB_MONKEY_AGGRESSIVE, TRUE)
	var/list/enemies = opponent_controller.blackboard[BB_MONKEY_ENEMIES]
	if(!islist(enemies))
		enemies = list()
		opponent_controller.set_blackboard_key(BB_MONKEY_ENEMIES, enemies)
	enemies[alt] = 999
	opponent_controller.set_blackboard_key(BB_MONKEY_CURRENT_ATTACK_TARGET, alt)
	opponent_controller.set_blackboard_key(BB_MONKEY_RECRUIT_COOLDOWN, world.time + 1 HOURS)
	opponent_controller.reset_ai_status()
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
	opponent_controller = null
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
	var/list/map_choices = use_low_level_policy ? GLOB.alt_player_training_maps : GLOB.alt_player_deathmatch_maps
	var/map_type = map_type_override || pick(map_choices)
	loaded_map = new map_type
	var/previous_air_can_fire = SSair.can_fire
	SSair.can_fire = FALSE
	location = loaded_map.lazy_load()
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
		old_location.Release()
		if(loaded_map)
			loaded_map.reservations -= old_location
		qdel(old_location)
		location = null
		for(var/turf/tile as anything in old_turfs)
			if(!QDELETED(tile))
				tile.empty()
		SSair.can_fire = previous_air_can_fire
	if(loaded_map)
		loaded_map.template_in_use = FALSE
		loaded_map = null
	spawn_turfs.Cut()
	loadouts.Cut()
	environment_ready = FALSE

ADMIN_VERB(alt_player_map_arena, R_ADMIN, "Alt-Player AI Arena", "Load a real deathmatch arena map and run AI-vs-AI duels there.", ADMIN_CATEGORY_EVENTS)
	if(length(GLOB.alt_player_arenas))
		to_chat(user, span_warning("An alt-player arena is already running."))
		return
	var/count = input(user, "How many episodes? (1-20)", "Alt-Player AI Arena", 1) as num|null
	if(isnull(count))
		return
	count = clamp(round(count), 1, 20)
	var/datum/alt_player_arena/deathmatch/arena = new(count, user)
	if(!arena.start())
		to_chat(user, span_warning(arena.failure_reason || "Could not start the arena."))
		qdel(arena)
		return
	to_chat(user, span_notice("Loaded [arena.loaded_map ? arena.loaded_map.name : "an arena"] and started [count] episode(s). Use 'Jump to Alt-Player Arena' to watch."))
	BLACKBOX_LOG_ADMIN_VERB("Alt-Player AI Arena")

ADMIN_VERB(alt_player_arena_jump, R_ADMIN, "Jump to Alt-Player Arena", "Move your mob to the active alt-player arena.", ADMIN_CATEGORY_EVENTS)
	if(!length(GLOB.alt_player_arenas))
		to_chat(user, span_warning("No alt-player arena is running."))
		return
	var/datum/alt_player_arena/arena = GLOB.alt_player_arenas[1]
	if(QDELETED(arena.center))
		to_chat(user, span_warning("The arena has no valid location."))
		return
	user.mob.forceMove(arena.center)
	to_chat(user, span_notice("You move to the arena."))
	BLACKBOX_LOG_ADMIN_VERB("Jump to Alt-Player Arena")

ADMIN_VERB(alt_player_training_arena, R_ADMIN, "Alt-Player Training Arena", "Run real arena episodes and train the spatial policy in-game.", ADMIN_CATEGORY_EVENTS)
	if(length(GLOB.alt_player_arenas))
		to_chat(user, span_warning("An alt-player arena is already running."))
		return
	var/count = input(user, "How many training episodes? (1-100)", "Alt-Player Training Arena", 20) as num|null
	if(isnull(count))
		return
	count = clamp(round(count), 1, 100)
	var/datum/alt_player_arena/deathmatch/arena = new(count, user)
	arena.use_low_level_policy = TRUE
	arena.episode_duration = 30 SECONDS
	if(!arena.start())
		to_chat(user, span_warning(arena.failure_reason || "Could not start the training arena."))
		qdel(arena)
		return
	to_chat(user, span_notice("Loaded [arena.loaded_map ? arena.loaded_map.name : "an arena"] — [count] training episode(s) with the spatial policy. Weights are updated after every episode."))
	BLACKBOX_LOG_ADMIN_VERB("Alt-Player Training Arena")

ADMIN_VERB(stop_alt_player_ai_arena, R_ADMIN, "Stop Alt-Player AI Arena", "Stop any running alt-player AI arena.", ADMIN_CATEGORY_EVENTS)
	if(!length(GLOB.alt_player_arenas))
		to_chat(user, span_warning("No alt-player arena is running."))
		return
	for(var/datum/alt_player_arena/arena as anything in GLOB.alt_player_arenas.Copy())
		arena.abort()
	to_chat(user, span_notice("The alt-player arena was stopped."))
	BLACKBOX_LOG_ADMIN_VERB("Stop Alt-Player AI Arena")
