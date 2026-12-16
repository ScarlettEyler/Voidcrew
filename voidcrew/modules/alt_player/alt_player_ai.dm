/// The alt-player's target is fixed for the whole event.
#define BB_ALT_PLAYER_TARGET "alt_player_target"
/// The monkey attack behavior clears its own target key when it finishes, so it
/// must use a separate key from the long-lived target.
#define BB_ALT_PLAYER_ATTACK_TARGET "alt_player_attack_target"
#define ALT_PLAYER_ACTION_ATTACK 1
#define ALT_PLAYER_ACTION_FLEE 2
#define ALT_PLAYER_TRAINING_STEP 0.4 SECONDS

GLOBAL_LIST_INIT(alt_player_training_directions, list(
	NORTH, NORTHEAST, EAST, SOUTHEAST, SOUTH, SOUTHWEST, WEST, NORTHWEST,
))

/**
 * Monkey controllers that can be driven when no player is on the z level.
 * Normal monkey AI goes idle without nearby clients; offline training duels run
 * without a client and still need planning and movement to happen.
 */
/datum/ai_controller/monkey/offline
	idle_behavior = null
	can_idle = FALSE
	var/force_processing = FALSE

/datum/ai_controller/monkey/offline/get_expected_ai_status()
	if(force_processing)
		if(QDELETED(pawn) || !isliving(pawn))
			return ..()
		var/mob/living/living_pawn = pawn
		if(living_pawn.stat == DEAD || !able_to_run || on_failed_planning_timeout)
			return AI_STATUS_OFF
		return AI_STATUS_ON
	return ..()

/**
 * A humanoid controller for the duplicate. It borrows the monkey controller's
 * possession, movement and monkey_attack_mob behavior, but its planner is the
 * learned policy instead of monkey combat.
 */
/datum/ai_controller/monkey/offline/alt_player
	planning_subtrees = list(/datum/ai_planning_subtree/alt_player_policy)
	var/alt_goal = ALT_PLAYER_GOAL_KILL

/datum/ai_controller/monkey/offline/alt_player/proc/set_alt_target(mob/living/carbon/human/target, goal)
	alt_goal = goal
	set_blackboard_key(BB_ALT_PLAYER_TARGET, target)
	var/list/enemies = blackboard[BB_MONKEY_ENEMIES]
	if(!islist(enemies))
		enemies = list()
		set_blackboard_key(BB_MONKEY_ENEMIES, enemies)
	enemies[target] = 999
	set_blackboard_key(BB_MONKEY_AGGRESSIVE, TRUE)
	set_blackboard_key(BB_TARGET_MINIMUM_STAT, DEAD)
	set_blackboard_key(BB_MONKEY_GUN_NEURONS_ACTIVATED, TRUE)

/// The four features expected by the policy network.
/datum/ai_controller/monkey/offline/alt_player/proc/get_policy_input()
	var/mob/living/carbon/human/self = pawn
	var/mob/living/carbon/human/target = blackboard[BB_ALT_PLAYER_TARGET]
	var/self_hp = self?.maxHealth ? clamp(self.health / self.maxHealth, 0, 1) : 0
	var/target_hp = 0
	var/distance = 1
	if(!QDELETED(target))
		target_hp = target.maxHealth ? clamp(target.health / target.maxHealth, 0, 1) : 0
		distance = clamp(get_dist(self, target) / 8, 0, 1)
	return list(self_hp, target_hp, distance, alt_goal == ALT_PLAYER_GOAL_KILL ? 1 : 0)

/datum/ai_controller/monkey/offline/alt_player/proc/choose_policy_action()
	return GLOB.alt_player_policy.choose_action(get_policy_input())

/// Hooks for the low-level spatial training controller. High-level events do nothing.
/datum/ai_controller/monkey/offline/alt_player/proc/begin_training()
	return

/datum/ai_controller/monkey/offline/alt_player/proc/on_alt_player_event_finished(outcome)
	return

/datum/ai_planning_subtree/alt_player_policy/SelectBehaviors(datum/ai_controller/monkey/offline/alt_player/controller, seconds_per_tick)
	var/mob/living/target = controller.blackboard[BB_ALT_PLAYER_TARGET]
	if(QDELETED(target))
		return
	controller.set_blackboard_key(BB_ALT_PLAYER_ATTACK_TARGET, target)
	var/action = controller.choose_policy_action()
	if(action == ALT_PLAYER_ACTION_FLEE)
		controller.queue_behavior(/datum/ai_behavior/alt_player_flee)
		return SUBTREE_RETURN_FINISH_PLANNING
	controller.queue_behavior(/datum/ai_behavior/monkey_attack_mob, BB_ALT_PLAYER_ATTACK_TARGET)
	return SUBTREE_RETURN_FINISH_PLANNING

/// Fixed-opponent controller used by training and the visible AI duel arena.
/datum/ai_controller/monkey/offline/training_opponent
	planning_subtrees = list(/datum/ai_planning_subtree/monkey_combat)

/// Always moves away when the policy says so, unlike monkey_flee, which only
/// flees below a hard-coded health threshold.
/datum/ai_behavior/alt_player_flee/perform(seconds_per_tick, datum/ai_controller/controller)
	var/mob/living/carbon/human/living_pawn = controller.pawn
	var/mob/living/target = controller.blackboard[BB_ALT_PLAYER_TARGET]
	if(QDELETED(target))
		return AI_BEHAVIOR_SUCCEEDED
	GLOB.move_manager.move_away(living_pawn, target, max_dist = 8, delay = 5)
	return AI_BEHAVIOR_DELAY

/**
 * Low-level spatial policy controller for the real-BYOND training loop.
 * It decides every 0.4 s: move one tile in one of eight directions, attack the
 * current target, or wait. Movement is direct - no monkey combat and no A*.
 * After each episode the output layer is updated from the episode's returns.
 */
/datum/ai_controller/monkey/offline/alt_player/training
	planning_subtrees = list()
	var/active_training = FALSE
	var/timer_id
	var/list/history = list()
	/// Optional per-controller override for tests or parallel trainers.
	var/datum/alt_player_spatial_policy/policy

/datum/ai_controller/monkey/offline/alt_player/training/proc/get_spatial_policy()
	return policy || GLOB.alt_player_spatial_policy

/datum/ai_controller/monkey/offline/alt_player/training/Destroy()
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	active_training = FALSE
	return ..()

/datum/ai_controller/monkey/offline/alt_player/training/begin_training()
	if(timer_id || QDELETED(pawn))
		return
	active_training = TRUE
	timer_id = addtimer(CALLBACK(src, PROC_REF(training_tick)), ALT_PLAYER_TRAINING_STEP, TIMER_LOOP | TIMER_STOPPABLE)

/datum/ai_controller/monkey/offline/alt_player/training/proc/training_tick()
	if(!active_training || QDELETED(pawn))
		return
	var/mob/living/carbon/human/living_pawn = pawn
	if(living_pawn.stat > CONSCIOUS)
		return
	var/list/observation = get_training_observation()
	if(!length(observation))
		return
	var/action = get_spatial_policy().sample_action(observation)
	history += list(list(observation, action))
	perform_training_action(action)

/datum/ai_controller/monkey/offline/alt_player/training/proc/get_training_observation()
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
	observation += (alt_goal == ALT_PLAYER_GOAL_KILL ? 1 : 0)
	observation += self_has_gun
	observation += self_gun_can_shoot
	observation += target_has_gun
	observation += target_adjacent

	for(var/grid_x in -2 to 2)
		for(var/grid_y in -2 to 2)
			var/turf/tile = locate(living_pawn.x + grid_x, living_pawn.y + grid_y, living_pawn.z)
			observation += (tile && !tile.is_blocked_turf(TRUE)) ? 1 : 0
	return observation

/datum/ai_controller/monkey/offline/alt_player/training/proc/perform_training_action(action)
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

/datum/ai_controller/monkey/offline/alt_player/training/on_alt_player_event_finished(outcome)
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	active_training = FALSE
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
	if(outcome == "alt")
		terminal_reward = 1
	else if(outcome == "owner")
		terminal_reward = -1
	rewards[step_count] += terminal_reward
	var/list/returns = list()
	var/running = 0
	var/return_index = step_count
	while(return_index >= 1)
		running = rewards[return_index] + 0.95 * running
		returns.Insert(1, running)
		return_index--
	get_spatial_policy().update_from_episode(history, returns, 0.005)