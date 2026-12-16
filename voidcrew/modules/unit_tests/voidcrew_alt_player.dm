// Runtime smoke tests for the first alt-player slice.
// The event start path needs a real client, but cloning, hologram marking,
// save exclusion and policy inference can all be exercised without one.

/// Deterministic test policy: both combatants wait, so no movement or door bumps
/// interfere with the policy-update assertions.
/datum/alt_player_spatial_policy/checkpoint_wait
	save_enabled = FALSE

/datum/alt_player_spatial_policy/checkpoint_wait/sample_action(role, list/input)
	return 10

/datum/alt_player_spatial_policy/checkpoint_wait/choose_greedy_action(role, list/input)
	return 10

/datum/alt_player_spatial_policy/checkpoint_wait/uses_teacher(role)
	return FALSE

/// Deterministic test policy: both adjacent combatants attack without moving.
/datum/alt_player_spatial_policy/checkpoint_attack
	save_enabled = FALSE

/datum/alt_player_spatial_policy/checkpoint_attack/sample_action(role, list/input)
	return 9

/datum/alt_player_spatial_policy/checkpoint_attack/choose_greedy_action(role, list/input)
	return 9

/datum/alt_player_spatial_policy/checkpoint_attack/uses_teacher(role)
	return FALSE

/datum/unit_test/voidcrew_alt_player_event
	var/obj/structure/overmap/ship/ship
	var/mob/living/carbon/human/consistent/owner
	var/mob/living/carbon/human/alt
	var/obj/item/gun/energy/laser/owner_gun
	var/datum/alt_player_event/event

/datum/unit_test/voidcrew_alt_player_event/Destroy()
	if(event)
		qdel(event)
	if(!QDELETED(alt))
		qdel(alt)
	if(!QDELETED(owner))
		qdel(owner)
	if(!QDELETED(ship))
		qdel(ship)
	return ..()

/datum/unit_test/voidcrew_alt_player_event/Run()
	ship = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(ship, "Could not create the test hull")
	var/list/turfs = checkpoint_test_floor_turfs(ship, 2)
	TEST_ASSERT(length(turfs) >= 2, "The test hull needs two free floor tiles")

	owner = allocate(/mob/living/carbon/human/consistent, turfs[1])
	TEST_ASSERT_NOTNULL(owner, "Could not create the owner")
	owner.real_name = "Alt Player Test"
	owner.name = "Alt Player Test"
	owner_gun = allocate(/obj/item/gun/energy/laser, turfs[1])
	TEST_ASSERT_NOTNULL(owner_gun, "Could not create the test gun")
	owner.put_in_hands(owner_gun)
	TEST_ASSERT(owner_gun.loc == owner, "The test gun was not held by the owner")

	alt = new /mob/living/carbon/human(turfs[2])
	alt.mind = new /datum/mind()
	alt.mind.current = alt
	event = new(owner)
	event.alt = alt
	event.alt_mind = alt.mind
	TEST_ASSERT(event.copy_player_into(alt), "The player could not be copied")

	var/obj/item/gun/energy/laser/alt_gun = locate() in alt.get_all_contents()
	TEST_ASSERT_NOTNULL(alt_gun, "The copied gun was not restored")
	TEST_ASSERT(alt_gun != owner_gun, "The duplicate shares the owner's gun object")
	event.mark_hologram(alt)

	var/list/copied_atoms = alt.get_all_contents()
	copied_atoms += alt
	for(var/atom/copied as anything in copied_atoms)
		TEST_ASSERT(copied.flags_1 & HOLOGRAM_1, "[copied.type] was not marked as a hologram")
	TEST_ASSERT(!(owner.flags_1 & HOLOGRAM_1), "The real owner was marked as a hologram")
	TEST_ASSERT(!(owner_gun.flags_1 & HOLOGRAM_1), "The owner's gun was marked as a hologram")

	var/datum/ship_checkpoint/item_capture = new
	TEST_ASSERT_NULL(item_capture.capture_player_item(alt_gun), "A holographic copied item was captured by the player saver")
	qdel(item_capture)

	var/datum/ship_checkpoint/mob_capture = new
	mob_capture.preserve_fixtures = TRUE
	mob_capture.capture_hull_mobs(ship)
	for(var/list/entry as anything in mob_capture.mobs)
		TEST_ASSERT(entry["type"] != "[alt.type]", "A holographic mob was captured by the ship saver")
	qdel(mob_capture)

	GLOB.alt_player_spatial_policy.load_policy()
	for(var/role in list("kill", "survive"))
		var/list/model = GLOB.alt_player_spatial_policy.get_model(role)
		TEST_ASSERT(islist(model) && length(model["layers"]) > 0, "The [role] spatial policy weights were not loaded")
	var/list/observation = list()
	for(var/index in 1 to 36)
		observation += 0.5
	var/action = GLOB.alt_player_spatial_policy.choose_greedy_action("kill", observation)
	TEST_ASSERT(action >= 1 && action <= 10, "The spatial policy returned an invalid action: [action]")

	event.cleanup_alt()
	TEST_ASSERT(QDELETED(alt), "The duplicate was not deleted during cleanup")
	TEST_ASSERT(QDELETED(alt_gun), "The copied gun was not deleted during cleanup")
	alt = null
	var/datum/alt_player_event/start_event = new(owner, "kill")
	start_event.requires_client = FALSE
	TEST_ASSERT(start_event.start(), "The event could not start: [start_event.failure_reason]")
	TEST_ASSERT_NOTNULL(start_event.alt, "The event did not create a duplicate")
	var/mob/living/carbon/human/started_alt = start_event.alt
	TEST_ASSERT(started_alt.flags_1 & HOLOGRAM_1, "The spawned duplicate was not marked as a hologram")
	TEST_ASSERT_NOTNULL(started_alt.ai_controller, "The spawned duplicate has no AI controller")
	var/datum/ai_controller/alt_player_spatial/started_controller = started_alt.ai_controller
	TEST_ASSERT(istype(started_controller), "The spawned duplicate has no spatial controller")
	TEST_ASSERT(started_controller.active_control, "The live spatial controller did not start its loop")
	TEST_ASSERT_EQUAL(length(started_controller.get_training_observation()), 36, "The controller built the wrong observation size")
	start_event.finish_event("Test event finished.")
	TEST_ASSERT(QDELETED(started_alt), "The event did not delete its duplicate on finishing")
	qdel(start_event)

/// A real BYOND episode: both combatants are AI-controlled and use real melee
/// combat against each other. This is the seed of the in-game training loop.
/datum/unit_test/voidcrew_alt_player_real_duel
	var/obj/structure/overmap/ship/ship
	var/mob/living/carbon/human/consistent/owner
	var/obj/item/claymore/opponent_weapon
	var/datum/alt_player_event/event

/datum/unit_test/voidcrew_alt_player_real_duel/Destroy()
	if(event)
		qdel(event)
	if(!QDELETED(owner))
		qdel(owner)
	if(!QDELETED(ship))
		qdel(ship)
	return ..()

/datum/unit_test/voidcrew_alt_player_real_duel/Run()
	ship = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(ship, "Could not create the test hull")

	var/turf/owner_turf
	var/turf/alt_turf
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		if(!istype(tile, /turf/open/floor) || tile.is_blocked_turf(TRUE))
			continue
		if(!(get_area(tile) in ship.shuttle.shuttle_areas))
			continue
		for(var/direction in GLOB.cardinals)
			var/turf/neighbor = get_step(tile, direction)
			if(!istype(neighbor, /turf/open/floor) || neighbor.is_blocked_turf(TRUE))
				continue
			if(get_area(neighbor) != get_area(tile))
				continue
			if(!(get_area(neighbor) in ship.shuttle.shuttle_areas))
				continue
			owner_turf = tile
			alt_turf = neighbor
			break
		if(owner_turf)
			break
	TEST_ASSERT_NOTNULL(owner_turf, "Could not find two adjacent floor tiles for the real duel")
	TEST_ASSERT_NOTNULL(alt_turf, "Could not find a second floor tile for the real duel")

	owner = allocate(/mob/living/carbon/human/consistent, owner_turf)
	TEST_ASSERT_NOTNULL(owner, "Could not create the AI opponent")
	owner.real_name = "Alt Player Opponent"
	owner.name = "Alt Player Opponent"
	opponent_weapon = allocate(/obj/item/claymore, owner_turf)
	TEST_ASSERT_NOTNULL(opponent_weapon, "Could not create the test weapon")
	owner.put_in_hands(opponent_weapon)
	TEST_ASSERT(opponent_weapon.loc == owner, "The AI opponent is not holding its weapon")

	event = new(owner, "kill")
	event.requires_client = FALSE
	event.training_mode = TRUE
	event.defeat_on_incapacitation = TRUE
	event.duration = 30 SECONDS
	event.spawn_turf_override = alt_turf
	TEST_ASSERT(event.start(), "The training episode could not start: [event.failure_reason]")
	TEST_ASSERT_NOTNULL(event.alt, "The training episode did not spawn the duplicate")

	TEST_ASSERT(istype(event.controller, /datum/ai_controller/alt_player_spatial), "The training episode has no alt spatial controller")
	TEST_ASSERT(istype(event.owner_controller, /datum/ai_controller/alt_player_spatial), "The training episode has no owner spatial controller")
	TEST_ASSERT(event.controller.training_enabled && event.owner_controller.training_enabled, "Training self-play is not enabled on both sides")
	TEST_ASSERT(event.controller.role != event.owner_controller.role, "Both training roles have the same goal")
	var/datum/alt_player_spatial_policy/local_policy = new /datum/alt_player_spatial_policy/checkpoint_attack
	local_policy.save_enabled = FALSE
	local_policy.load_policy()
	var/base_episodes = local_policy.training_episodes
	event.controller.policy = local_policy
	event.owner_controller.policy = local_policy

	var/deadline = world.time + 35 SECONDS
	while(!event.finished && world.time < deadline)
		sleep(0.5 SECONDS)
	TEST_ASSERT(event.finished, "The real AI duel did not finish in time")
	TEST_ASSERT(event.outcome == "owner" || event.outcome == "alt" || event.outcome == "draw", "Unexpected duel outcome: [event.outcome]")
	TEST_ASSERT_EQUAL(local_policy.training_episodes, base_episodes + 2, "Both roles did not learn from the episode")

/// The visible/admin arena must create real staged combatants and tear them all
/// down again. It is stopped before the first fight finishes so this stays fast.
/datum/unit_test/voidcrew_alt_player_arena
	var/obj/structure/overmap/ship/ship
	var/datum/alt_player_arena/arena

/datum/unit_test/voidcrew_alt_player_arena/Destroy()
	if(arena)
		qdel(arena)
	if(!QDELETED(ship))
		qdel(ship)
	return ..()

/datum/unit_test/voidcrew_alt_player_arena/Run()
	ship = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(ship, "Could not create the test hull")
	var/list/turfs = checkpoint_test_floor_turfs(ship, 1)
	TEST_ASSERT(length(turfs) >= 1, "The test hull needs a floor tile")

	arena = new(turfs[1], 3)
	TEST_ASSERT(arena.start(), "The arena could not start: [arena.failure_reason]")
	TEST_ASSERT(arena.active, "The arena did not become active")
	TEST_ASSERT(arena in GLOB.alt_player_arenas, "The arena was not registered")
	TEST_ASSERT_NOTNULL(arena.current_event, "The arena did not start a duel event")
	var/mob/living/carbon/human/owner = arena.current_owner
	var/mob/living/carbon/human/alt = arena.current_event.alt
	TEST_ASSERT_NOTNULL(owner, "The arena did not create an original")
	TEST_ASSERT_NOTNULL(alt, "The arena did not create a duplicate")
	TEST_ASSERT(alt.flags_1 & HOLOGRAM_1, "The arena duplicate is not a hologram")
	TEST_ASSERT(owner.flags_1 & HOLOGRAM_1, "The synthetic original is not excluded from saves")
	TEST_ASSERT(istype(arena.current_event.controller, /datum/ai_controller/alt_player_spatial), "The arena did not create the alt spatial controller")
	TEST_ASSERT(istype(arena.current_event.owner_controller, /datum/ai_controller/alt_player_spatial), "The arena did not create the owner spatial controller")
	TEST_ASSERT(arena.current_event.controller.training_enabled && arena.current_event.owner_controller.training_enabled, "The arena did not enable training on both sides")
	var/datum/ai_controller/alt_player_spatial/training_controller = arena.current_event.controller
	TEST_ASSERT(training_controller.active_control, "The spatial training controller did not start its loop")
	TEST_ASSERT_EQUAL(length(training_controller.get_training_observation()), 36, "The spatial controller built the wrong observation size")
	var/datum/alt_player_spatial_policy/local_policy = new /datum/alt_player_spatial_policy/checkpoint_wait
	local_policy.save_enabled = FALSE
	local_policy.load_policy()
	var/base_episodes = local_policy.training_episodes
	training_controller.policy = local_policy
	arena.current_event.owner_controller.policy = local_policy
	training_controller.training_tick()
	TEST_ASSERT(length(training_controller.history) > 0, "The spatial training controller did not record a decision")

	arena.abort()
	TEST_ASSERT_EQUAL(local_policy.training_episodes, base_episodes, "A cancelled episode updated the training policy")
	TEST_ASSERT(!arena.active, "The arena stayed active after abort")
	TEST_ASSERT(!(arena in GLOB.alt_player_arenas), "The aborted arena stayed registered")
	TEST_ASSERT(QDELETED(owner), "The arena original survived cleanup")
	TEST_ASSERT(QDELETED(alt), "The arena duplicate survived cleanup")
	qdel(arena)
	arena = null

/// Loading a real deathmatch map must give two separated spawns and real
/// loadout gear, then release its reserved z-level on cleanup.
/datum/unit_test/voidcrew_alt_player_map_arena
	var/datum/alt_player_arena/deathmatch/arena

/datum/unit_test/voidcrew_alt_player_map_arena/Destroy()
	if(arena)
		qdel(arena)
	return ..()

/datum/unit_test/voidcrew_alt_player_map_arena/Run()
	arena = new(1)
	TEST_ASSERT(arena.start(), "The map arena could not start: [arena.failure_reason]")
	TEST_ASSERT_NOTNULL(arena.loaded_map, "The arena did not load a deathmatch map")
	TEST_ASSERT_NOTNULL(arena.location, "The arena did not reserve a map z-level")
	TEST_ASSERT(length(arena.spawn_turfs) >= 2, "The arena map has fewer than two spawns")
	TEST_ASSERT_NOTNULL(arena.owner_turf, "The arena did not pick an original spawn")
	TEST_ASSERT_NOTNULL(arena.alt_turf, "The arena did not pick an alt spawn")
	TEST_ASSERT(arena.owner_turf.z == arena.alt_turf.z, "The duel spawns are on different z-levels")
	TEST_ASSERT(get_dist(arena.owner_turf, arena.alt_turf) >= 3, "The duel spawns are too close together")
	TEST_ASSERT_NOTNULL(arena.current_owner, "The map arena did not create an original")
	TEST_ASSERT_NOTNULL(arena.current_event, "The map arena did not create a duel event")
	TEST_ASSERT_NOTNULL(arena.current_event.alt, "The map arena did not create a duplicate")
	TEST_ASSERT(length(arena.current_owner.get_all_contents()) > 1, "The map arena did not equip the original")
	TEST_ASSERT(istype(arena.current_event.owner_controller, /datum/ai_controller/alt_player_spatial), "The map arena opponent has no spatial controller")

	var/datum/turf_reservation/location = arena.location
	arena.abort()
	TEST_ASSERT(isnull(arena.loaded_map), "The map arena did not unload its map")
	TEST_ASSERT(QDELETED(location), "The map arena did not release its reservation")
	TEST_ASSERT(isnull(arena.location), "The map arena kept its reservation reference")
	TEST_ASSERT(isnull(arena.current_owner), "The map arena kept its original after abort")
	qdel(arena)
	arena = null

/// The low-level training arena must actually resolve to one of the open
/// deathmatch maps, with two separated spawns and the spatial controller.
/datum/unit_test/voidcrew_alt_player_map_training
	var/datum/alt_player_arena/deathmatch/arena

/datum/unit_test/voidcrew_alt_player_map_training/Destroy()
	if(arena)
		qdel(arena)
	return ..()

/datum/unit_test/voidcrew_alt_player_map_training/Run()
	for(var/map_type in GLOB.alt_player_training_maps)
		arena = new(1)
		arena.map_type_override = map_type
		TEST_ASSERT(arena.start(), "The map training arena could not start on [map_type]: [arena.failure_reason]")
		TEST_ASSERT_NOTNULL(arena.loaded_map, "The training arena did not load a deathmatch map")
		TEST_ASSERT(arena.loaded_map.type == map_type, "The training arena loaded [arena.loaded_map.type] instead of [map_type]")
		TEST_ASSERT(arena.loaded_map.type in GLOB.alt_player_training_maps, "The training arena used a map outside the training pool")
		TEST_ASSERT(length(arena.spawn_turfs) >= 2, "The training map [map_type] has fewer than two spawn points")
		TEST_ASSERT(get_dist(arena.owner_turf, arena.alt_turf) >= 3, "The training map [map_type] spawns are too close together")
		TEST_ASSERT(istype(arena.current_event.controller, /datum/ai_controller/alt_player_spatial), "The map training arena did not create the alt spatial controller")
		TEST_ASSERT(istype(arena.current_event.owner_controller, /datum/ai_controller/alt_player_spatial), "The map training arena did not create the owner spatial controller")
		var/datum/turf_reservation/location = arena.location
		arena.abort()
		TEST_ASSERT(isnull(arena.loaded_map), "The map training arena did not unload [map_type]")
		TEST_ASSERT(QDELETED(location), "The map training arena did not release [map_type]'s reservation")
		qdel(arena)
		arena = null

/// Repeated arena map teardown must not leave LINDA active turfs pointing at
/// closed neighbours; give the atmosphere subsystem several ticks to notice.
/datum/unit_test/voidcrew_alt_player_map_cleanup/Run()
	var/maps = list(
		/datum/lazy_template/deathmatch/shooting_range,
		/datum/lazy_template/deathmatch/ragecage,
	)
	for(var/index in 1 to 3)
		var/datum/alt_player_arena/deathmatch/arena = new(1)
		arena.map_type_override = maps[(index == 2) ? 2 : 1]
		TEST_ASSERT(arena.start(), "Arena [index] could not start: [arena.failure_reason]")
		arena.abort()
		qdel(arena)
	sleep(50 SECONDS)

/// A copied magazine must keep its starting-round type paths, not turn them into
/// text that its Destroy later tries to qdel.
/datum/unit_test/voidcrew_alt_player_multi_arena
	var/list/arenas = list()

/datum/unit_test/voidcrew_alt_player_multi_arena/Destroy()
	for(var/datum/alt_player_arena/deathmatch/arena as anything in arenas)
		if(!QDELETED(arena))
			arena.abort()
			qdel(arena)
	arenas.Cut()
	return ..()

/datum/unit_test/voidcrew_alt_player_multi_arena/Run()
	var/map_type = /datum/lazy_template/deathmatch/shooting_range
	for(var/index in 1 to 2)
		var/datum/alt_player_arena/deathmatch/arena = new(1)
		arena.map_type_override = map_type
		TEST_ASSERT(arena.start(), "Arena [index] could not start: [arena.failure_reason]")
		TEST_ASSERT(arena in GLOB.alt_player_arenas, "Arena [index] was not registered")
		TEST_ASSERT(istype(arena.current_event.controller, /datum/ai_controller/alt_player_spatial), "Arena [index] has no alt spatial controller")
		TEST_ASSERT(istype(arena.current_event.owner_controller, /datum/ai_controller/alt_player_spatial), "Arena [index] has no owner spatial controller")
		arenas += arena
	TEST_ASSERT_EQUAL(length(arenas), 2, "The test did not keep both arenas")
	TEST_ASSERT(arenas[1] != arenas[2], "The test created the same arena twice")
	TEST_ASSERT(length(GLOB.alt_player_arenas) >= 2, "Two arenas did not run at the same time")
	TEST_ASSERT(arenas[1] in GLOB.alt_player_arenas, "The first arena was dropped when the second started")
	TEST_ASSERT(arenas[2] in GLOB.alt_player_arenas, "The second arena is not registered")
	TEST_ASSERT(arenas[1].current_event.controller != arenas[2].current_event.controller, "Two arenas share one alt controller")

/datum/unit_test/voidcrew_alt_player_ammo_copy
	Run()
		var/obj/item/ammo_box/magazine/m9mm/magazine = allocate(/obj/item/ammo_box/magazine/m9mm)
		TEST_ASSERT_NOTNULL(magazine, "Could not create the test magazine")
		TEST_ASSERT(length(magazine.stored_ammo) > 0, "The test magazine started empty")
		TEST_ASSERT(ispath(magazine.stored_ammo[1]), "The test magazine did not start with path rounds")
		var/datum/ship_checkpoint/capture = new
		var/list/node = capture.capture_player_item(magazine)
		TEST_ASSERT(islist(node), "The magazine could not be captured")
		var/obj/item/ammo_box/magazine/m9mm/restored = restore_player_item(node, get_turf(magazine))
		TEST_ASSERT_NOTNULL(restored, "The magazine could not be restored")
		TEST_ASSERT_EQUAL(length(restored.stored_ammo), length(magazine.stored_ammo), "The copied magazine lost its rounds")
		TEST_ASSERT(ispath(restored.stored_ammo[1]), "The copied magazine's stored rounds became text")
		qdel(restored)
		qdel(capture)
		qdel(magazine)

/// The spatial network loads with the expected shape, samples legal actions,
/// and its output layer can be updated by a policy-gradient step.
/datum/unit_test/voidcrew_alt_player_spatial_policy
	Run()
		var/datum/alt_player_spatial_policy/policy = new
		policy.save_enabled = FALSE
		policy.load_policy()
		var/base_episodes = policy.training_episodes
		var/list/kill_layers = policy.get_layers("kill")
		var/list/survive_layers = policy.get_layers("survive")
		TEST_ASSERT_EQUAL(length(kill_layers), 3, "Unexpected kill policy layer count")
		TEST_ASSERT_EQUAL(length(survive_layers), 3, "Unexpected survive policy layer count")
		TEST_ASSERT_EQUAL(policy.input_size, 36, "Unexpected spatial policy input size")
		TEST_ASSERT_EQUAL(policy.output_size, 10, "Unexpected spatial policy output size")

		var/list/observation = list()
		for(var/index in 1 to 36)
			observation += ((index * 7) % 11) / 10
		var/action = policy.sample_action("kill", observation)
		TEST_ASSERT(action >= 1 && action <= policy.output_size, "The spatial policy returned an invalid action: [action]")

		var/list/forward = policy.forward_with_hidden("kill", observation)
		var/list/hidden = forward[2]
		var/hidden_index = 1
		while(hidden_index <= length(hidden) && hidden[hidden_index] == 0)
			hidden_index++
		if(hidden_index > length(hidden))
			hidden_index = 1
		var/list/last_layer = kill_layers[length(kill_layers)]
		var/list/weights = last_layer["weights"]
		var/weight_before = weights[1][hidden_index]
		policy.update_from_episode("kill", list(list(observation, action)), list(2.0), 0.05)
		TEST_ASSERT_EQUAL(policy.training_episodes, base_episodes + 1, "The spatial policy did not count its training episode")
		TEST_ASSERT(weights[1][hidden_index] != weight_before, "The spatial policy output layer did not update")

/// The control panel must be able to build its data without an open client.
/datum/unit_test/voidcrew_alt_player_control/Run()
	var/list/data = GLOB.alt_player_control.ui_data(null)
	TEST_ASSERT(islist(data), "The control panel did not build data")
	TEST_ASSERT(islist(data["maps"]) && length(data["maps"]) >= length(GLOB.alt_player_training_maps) + 1, "The control panel has no map choices")
	TEST_ASSERT(islist(data["policy"]) && data["policy"]["kill_episodes"] >= 0 && data["policy"]["survive_episodes"] >= 0, "The control panel has no policy statistics")
	TEST_ASSERT(islist(data["settings"]) && islist(data["arenas"]), "The control panel is missing settings or arena data")

/// Behaviour cloning must raise the probability of a demonstrated action.
/datum/unit_test/voidcrew_alt_player_demonstration/Run()
	var/datum/alt_player_spatial_policy/policy = new
	policy.save_enabled = FALSE
	policy.load_policy()
	policy.reset_models()
	var/list/observation = list()
	for(var/index in 1 to 36)
		observation += ((index * 5) % 13) / 12
	var/list/forward = policy.forward_with_hidden("kill", observation)
	TEST_ASSERT(islist(forward) && islist(forward[1]), "The policy could not score a demonstration observation")
	var/list/probabilities = policy.softmax(forward[1])
	TEST_ASSERT_EQUAL(length(probabilities), 10, "Unexpected policy action count")
	var/action = 1
	for(var/index in 2 to length(probabilities))
		if(probabilities[index] < probabilities[action])
			action = index
	var/probability_before = probabilities[action]
	TEST_ASSERT(policy.update_from_demonstration("kill", list(list(observation, action)), 0.05, 3), "The demonstration update failed")
	var/list/after_forward = policy.forward_with_hidden("kill", observation)
	var/list/after_probabilities = policy.softmax(after_forward[1])
	TEST_ASSERT(after_probabilities[action] > probability_before, "Demonstration training did not increase the target action probability")
	TEST_ASSERT(policy.uses_teacher("kill"), "A one-episode model should still be in teacher warm-up")

/// A complete timed episode on the real arena must tick the low-level controller
/// and update its policy when the event ends, without touching the shared weights.
/datum/unit_test/voidcrew_alt_player_training_loop
	var/obj/structure/overmap/ship/ship
	var/datum/alt_player_arena/arena
	var/datum/alt_player_spatial_policy/policy

/datum/unit_test/voidcrew_alt_player_training_loop/Destroy()
	if(arena)
		qdel(arena)
	if(!QDELETED(ship))
		qdel(ship)
	return ..()

/datum/unit_test/voidcrew_alt_player_training_loop/Run()
	ship = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(ship, "Could not create the test hull")
	var/list/turfs = checkpoint_test_floor_turfs(ship, 1)
	TEST_ASSERT(length(turfs) >= 1, "The test hull needs a floor tile")

	arena = new(turfs[1], 1)
	arena.episode_duration = 3 SECONDS
	TEST_ASSERT(arena.start(), "The training arena could not start: [arena.failure_reason]")
	var/datum/ai_controller/alt_player_spatial/controller = arena.current_event.controller
	TEST_ASSERT(istype(controller), "The training arena did not create the alt spatial controller")
	var/datum/ai_controller/alt_player_spatial/owner_controller = arena.current_event.owner_controller
	TEST_ASSERT(istype(owner_controller), "The training arena did not create the owner spatial controller")
	policy = new /datum/alt_player_spatial_policy/checkpoint_wait
	policy.save_enabled = FALSE
	policy.load_policy()
	var/base_episodes = policy.training_episodes
	controller.policy = policy
	owner_controller.policy = policy

	sleep(5 SECONDS)
	TEST_ASSERT_EQUAL(policy.training_episodes, base_episodes + 2, "The training loop did not update both role policies at episode end")
	TEST_ASSERT(length(arena.results) == 1, "The arena did not record the finished episode")
	TEST_ASSERT(!arena.active, "The arena did not finish after its episode")


