/// The alt-player's target is fixed for the whole event.
#define BB_ALT_PLAYER_TARGET "alt_player_target"
#define ALT_PLAYER_TRAINING_STEP 0.4 SECONDS

GLOBAL_LIST_INIT(alt_player_training_directions, list(
	NORTH, NORTHEAST, EAST, SOUTHEAST, SOUTH, SOUTHWEST, WEST, NORTHWEST,
))

/**
 * Spatial policy controller for both the live hologram and arena self-play.
 *
 * It decides every 0.4 s: move one tile in one of eight directions, attack the
 * current target, or wait. Movement is direct - no pathfinding and no doors.
 * In training mode it records decisions and updates its role's policy model
 * when the event finishes.
 */
/datum/ai_controller/alt_player_spatial
	planning_subtrees = list()
	/// "kill" or "survive": which role model this fighter uses.
	var/role = ALT_PLAYER_GOAL_KILL
	/// "alt" or "owner": which side of the event this controller belongs to.
	var/side = "alt"
	/// Record a trajectory and update the role model at episode end.
	var/training_enabled = FALSE
	/// Use greedy inference instead of sampling (used by live duels).
	var/greedy = TRUE
	var/active_control = FALSE
	var/timer_id
	var/list/history = list()
	/// Optional per-controller policy override for tests or parallel trainers.
	var/datum/alt_player_spatial_policy/policy
	/// Human is currently playing this combatant; the AI records their actions.
	var/human_controlled = FALSE
	var/mob/human_original_mob
	var/client/human_client
	var/human_client_ckey = ""
	var/turf/human_last_turf
	var/last_target_health = 0
	/// Human or teacher demonstration steps waiting for a behavior-cloning update.
	var/list/demonstration_history = list()

/datum/ai_controller/alt_player_spatial/Destroy()
	stop_control()
	if(human_controlled)
		end_human_control()
	return ..()

/datum/ai_controller/alt_player_spatial/proc/set_alt_target(mob/living/carbon/human/target, new_role, new_side)
	role = new_role == ALT_PLAYER_GOAL_SURVIVE ? ALT_PLAYER_GOAL_SURVIVE : ALT_PLAYER_GOAL_KILL
	side = new_side
	set_blackboard_key(BB_ALT_PLAYER_TARGET, target)

/datum/ai_controller/alt_player_spatial/proc/get_spatial_policy()
	return policy || GLOB.alt_player_spatial_policy

/datum/ai_controller/alt_player_spatial/proc/begin_control()
	if(timer_id || QDELETED(pawn))
		return
	active_control = TRUE
	timer_id = addtimer(CALLBACK(src, PROC_REF(training_tick)), ALT_PLAYER_TRAINING_STEP, TIMER_LOOP | TIMER_STOPPABLE)

/datum/ai_controller/alt_player_spatial/proc/stop_control()
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	active_control = FALSE

/// Give one admin control of this combatant. The AI stops choosing actions but
/// keeps the 0.4 s recording loop running so the human's behavior can be cloned.
/datum/ai_controller/alt_player_spatial/proc/begin_human_control(mob/admin_user)
	if(human_controlled || QDELETED(pawn))
		return FALSE
	if(!admin_user?.client || !admin_user.ckey)
		return FALSE
	var/mob/living/carbon/human/living_pawn = pawn
	if(QDELETED(living_pawn) || !istype(living_pawn, /mob/living/carbon/human))
		return FALSE
	human_original_mob = admin_user
	human_client = admin_user.client
	human_client_ckey = admin_user.ckey
	human_controlled = TRUE
	human_last_turf = get_turf(living_pawn)
	var/mob/living/carbon/human/target = blackboard[BB_ALT_PLAYER_TARGET]
	last_target_health = QDELETED(target) ? 0 : target.health
	living_pawn.ckey = admin_user.ckey
	to_chat(living_pawn, span_notice("You are demonstrating the [role] role. Move with normal movement keys and attack by clicking the opponent."))
	to_chat(living_pawn, span_notice("The AI records your actions every 0.4 seconds and learns from them at episode end."))
	return TRUE

/datum/ai_controller/alt_player_spatial/proc/end_human_control(restore = TRUE)
	if(!human_controlled && !human_original_mob)
		return FALSE
	var/mob/original_mob = human_original_mob
	var/client/controlling_client = human_client
	var/client_ckey = human_client_ckey
	var/mob/living/carbon/human/living_pawn = pawn
	human_controlled = FALSE
	human_original_mob = null
	human_client = null
	human_client_ckey = ""
	human_last_turf = null
	if(restore && client_ckey && controlling_client && controlling_client.mob == living_pawn)
		if(original_mob && !QDELETED(original_mob))
			original_mob.ckey = client_ckey
		else
			var/mob/dead/observer/fallback = new(get_turf(living_pawn))
			fallback.ckey = client_ckey
	return TRUE

/datum/ai_controller/alt_player_spatial/proc/record_human_step()
	var/mob/living/carbon/human/living_pawn = pawn
	if(QDELETED(living_pawn))
		end_human_control(FALSE)
		return
	if(!human_client || human_client.mob != living_pawn)
		// A disconnected demonstrator must not leave the pawn frozen forever.
		human_controlled = FALSE
		human_original_mob = null
		human_client = null
		human_client_ckey = ""
		human_last_turf = null
		return
	if(living_pawn.stat > CONSCIOUS)
		return
	var/list/observation = get_training_observation()
	if(!length(observation))
		return
	demonstration_history += list(list(observation, get_human_action(living_pawn)))

/datum/ai_controller/alt_player_spatial/proc/get_human_action(mob/living/carbon/human/living_pawn)
	var/turf/current_turf = get_turf(living_pawn)
	var/mob/living/carbon/human/target = blackboard[BB_ALT_PLAYER_TARGET]
	var/target_health = last_target_health
	if(!QDELETED(target))
		target_health = target.health
	var/action = 10
	if(target_health < last_target_health)
		action = 9
	else if(current_turf && human_last_turf && current_turf.z == human_last_turf.z && current_turf != human_last_turf)
		action = direction_action(get_dir(human_last_turf, current_turf))
	last_target_health = target_health
	human_last_turf = current_turf
	return action

/datum/ai_controller/alt_player_spatial/proc/direction_action(direction)
	for(var/index in 1 to length(GLOB.alt_player_training_directions))
		if(GLOB.alt_player_training_directions[index] == direction)
			return index
	return 10

/datum/ai_controller/alt_player_spatial/proc/training_tick()
	if(!active_control || QDELETED(pawn))
		return
	if(human_controlled)
		record_human_step()
		return
	var/mob/living/carbon/human/living_pawn = pawn
	if(living_pawn.stat > CONSCIOUS)
		return
	var/list/observation = get_training_observation()
	if(!length(observation))
		return
	var/datum/alt_player_spatial_policy/spatial = get_spatial_policy()
	var/action
	if(spatial.uses_teacher(role))
		// A freshly reset model follows a basic approach/attack teacher and
		// learns to imitate it instead of flailing around randomly.
		action = spatial.fallback_action(observation)
		if(training_enabled)
			demonstration_history += list(list(observation, action))
	else
		action = training_enabled ? spatial.sample_action(role, observation) : spatial.choose_greedy_action(role, observation)
		if(training_enabled)
			history += list(list(observation, action))
	perform_training_action(action)

/datum/ai_controller/alt_player_spatial/proc/get_training_observation()
	var/list/observation = list()
	var/mob/living/carbon/human/living_pawn = pawn
	if(QDELETED(living_pawn))
		for(var/index in 1 to ALT_PLAYER_SPATIAL_INPUT_SIZE)
			observation += 0
		return observation

	var/mob/living/carbon/human/target = blackboard[BB_ALT_PLAYER_TARGET]
	var/self_hp = living_pawn.maxHealth ? clamp(living_pawn.health / living_pawn.maxHealth, 0, 1) : 0
	var/target_hp = 0
	var/distance = 1
	var/dx = 0
	var/dy = 0
	var/line_of_sight = 0
	var/target_has_gun = 0
	var/target_adjacent = 0
	var/obj/item/gun/self_gun = locate(/obj/item/gun) in living_pawn.held_items
	var/self_has_gun = self_gun ? 1 : 0
	var/self_gun_can_shoot = (self_gun && self_gun.can_shoot()) ? 1 : 0
	var/obj/item/gun/target_gun = null

	if(!QDELETED(target))
		target_hp = target.maxHealth ? clamp(target.health / target.maxHealth, 0, 1) : 0
		distance = clamp(get_dist(living_pawn, target) / 8, 0, 1)
		dx = clamp((target.x - living_pawn.x) / 8, -1, 1)
		dy = clamp((target.y - living_pawn.y) / 8, -1, 1)
		line_of_sight = can_see(living_pawn, target, 64) ? 1 : 0
		target_adjacent = living_pawn.Adjacent(target) ? 1 : 0
		target_gun = locate(/obj/item/gun) in target.held_items
		target_has_gun = target_gun ? 1 : 0

	observation += self_hp
	observation += target_hp
	observation += distance
	observation += dx
	observation += dy
	observation += line_of_sight
	observation += (role == ALT_PLAYER_GOAL_KILL ? 1 : 0)
	observation += self_has_gun
	observation += self_gun_can_shoot
	observation += target_has_gun
	observation += target_adjacent

	for(var/grid_x in -2 to 2)
		for(var/grid_y in -2 to 2)
			var/turf/tile = locate(living_pawn.x + grid_x, living_pawn.y + grid_y, living_pawn.z)
			observation += (tile && !tile.is_blocked_turf(TRUE)) ? 1 : 0
	return observation

/datum/ai_controller/alt_player_spatial/proc/perform_training_action(action)
	var/mob/living/carbon/human/living_pawn = pawn
	if(QDELETED(living_pawn) || living_pawn.stat > CONSCIOUS)
		return
	var/mob/living/carbon/human/target = blackboard[BB_ALT_PLAYER_TARGET]
	switch(action)
		if(1 to 8)
			var/direction = GLOB.alt_player_training_directions[action]
			var/turf/next_turf = get_step(living_pawn, direction)
			if(next_turf)
				living_pawn.Move(next_turf)
		if(9)
			if(QDELETED(target))
				return
			var/obj/item/gun/gun = locate(/obj/item/gun) in living_pawn.held_items
			if(gun && gun.can_shoot() && gun != living_pawn.get_active_held_item())
				living_pawn.swap_hand(living_pawn.get_inactive_hand_index())
			ai_interact(target, TRUE)
		if(10)
			return

/datum/ai_controller/alt_player_spatial/proc/on_alt_player_event_finished(outcome)
	stop_control()
	if(human_controlled)
		end_human_control()
	var/datum/alt_player_spatial_policy/spatial = get_spatial_policy()
	if(outcome == "cancelled")
		history.Cut()
		demonstration_history.Cut()
		return
	if(length(demonstration_history))
		spatial.update_from_demonstration(role, demonstration_history, 0.015, 2)
		demonstration_history.Cut()
	if(!training_enabled || !length(history) || QDELETED(pawn))
		history.Cut()
		return
	var/step_count = length(history)
	if(!step_count)
		return
	var/list/final_observation = get_training_observation()
	var/list/rewards = list()
	for(var/index in 1 to step_count)
		var/list/step_history = history[index]
		var/list/observation = step_history[1]
		var/list/next_observation = (index < step_count) ? history[index + 1][1] : final_observation
		var/target_damage = max(0, observation[2] - next_observation[2])
		var/self_damage = max(0, observation[1] - next_observation[1])
		var/distance_delta = observation[3] - next_observation[3]
		rewards += (target_damage * 3 - self_damage * 1.5 + distance_delta * 0.02 - 0.002)
	var/terminal_reward = 0
	if(outcome == "owner" || outcome == "alt")
		terminal_reward = (outcome == side) ? 1 : -1
	rewards[step_count] += terminal_reward
	var/list/returns = list()
	var/running = 0
	var/return_index = step_count
	while(return_index >= 1)
		running = rewards[return_index] + 0.95 * running
		returns.Insert(1, running)
		return_index--
	spatial.update_from_episode(role, history, returns, 0.005)
	history.Cut()
