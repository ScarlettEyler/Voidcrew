/**
 * Alt-player event.
 *
 * A player is copied as a holographic duplicate with the same body, skills,
 * quirks and equipment. The duplicate is an AI-controlled human and plays the
 * opposite of the original's goal. The first slice supports the duel family:
 * either the original must destroy the duplicate, or the original must survive
 * while the duplicate tries to kill them.
 *
 * This is deliberately an event, not a round-start role: no part of it is saved
 * by the ship autosave, and the copy is excluded from hull/mob capture.
 */

#define ALT_PLAYER_GOAL_KILL "kill"
#define ALT_PLAYER_GOAL_SURVIVE "survive"
#define ALT_PLAYER_DUEL_MINUTES 5

GLOBAL_LIST_EMPTY(alt_player_events)

/datum/alt_player_event
	/// The real player this event belongs to.
	var/mob/living/carbon/human/owner
	/// The holographic copy.
	var/mob/living/carbon/human/alt
	/// The duplicate's mind; kept only so it can be removed with the copy.
	var/datum/mind/alt_mind
	/// The duplicate's controller.
	var/datum/ai_controller/alt_player_spatial/controller
	/// The synthetic original's controller during training self-play.
	var/datum/ai_controller/alt_player_spatial/owner_controller
	/// Every atom created as part of the copy, including nested items, organs and the mob.
	var/list/event_atoms = list()
	/// What the duplicate is trying to do. The owner's goal is the inverse.
	var/alt_goal = ALT_PLAYER_GOAL_KILL
	/// Whether the event should end when the owner has no client. Training turns this off.
	var/requires_client = TRUE
	/// Training events suppress player notifications and per-episode game logs.
	var/training_mode = FALSE
	/// Maximum episode length.
	var/duration = ALT_PLAYER_DUEL_MINUTES MINUTES
	/// "owner", "alt", "draw", "cancelled", or null while running.
	var/outcome
	/// True when the last episode ended by timer rather than by a death.
	var/timed_out = FALSE
	/// Training/arena episodes treat unconsciousness as defeat instead of waiting for the
	/// slow bleed-out to death. Real events keep the kill condition.
	var/defeat_on_incapacitation = FALSE
	/// Optional training spawn tile for deterministic episode setups.
	var/turf/spawn_turf_override
	/// world.time when the event times out.
	var/end_time = 0
	/// Event ended or aborted.
	var/finished = FALSE
	/// Timer handle for the status check.
	var/timer_id
	/// Why start() failed, for the admin command.
	var/failure_reason

/datum/alt_player_event/New(mob/living/carbon/human/new_owner, new_goal = null)
	. = ..()
	owner = new_owner
	if(new_goal)
		alt_goal = new_goal
	else
		alt_goal = pick(ALT_PLAYER_GOAL_KILL, ALT_PLAYER_GOAL_SURVIVE)

/// Spawns the event. Returns TRUE if the duplicate was created. The client
/// requirement is an instance field so training can run without a client.
/datum/alt_player_event/proc/start()
	if(finished)
		failure_reason = "The event has already ended."
		return FALSE
	if(!training_mode)
		for(var/datum/alt_player_event/running as anything in GLOB.alt_player_events)
			if(!running.training_mode)
				failure_reason = "An alt-player event is already running."
				return FALSE
	if(QDELETED(owner))
		failure_reason = "The target no longer exists."
		return FALSE
	if(requires_client && !owner.client)
		failure_reason = "The target has no active client."
		return FALSE
	if(owner.stat == DEAD)
		failure_reason = "The target is dead."
		return FALSE
	if(istype(owner, /mob/living/carbon/human/npc))
		failure_reason = "The target must be a player-controlled character, not an NPC."
		return FALSE
	var/turf/spawn_turf = find_spawn_turf()
	if(!spawn_turf)
		failure_reason = "No visible, breathable floor turf was found near the target."
		return FALSE
	alt = new /mob/living/carbon/human(spawn_turf)
	if(QDELETED(alt))
		failure_reason = "The duplicate could not be created."
		return FALSE
	alt_mind = new /datum/mind()
	alt_mind.current = alt
	alt_mind.name = owner.real_name
	alt.mind = alt_mind
	if(!copy_player_into(alt))
		failure_reason = "The target's body could not be copied."
		cleanup_alt()
		return FALSE
	mark_hologram(alt)
	controller = new /datum/ai_controller/alt_player_spatial(alt)
	controller.training_enabled = training_mode
	controller.greedy = !training_mode
	controller.set_alt_target(owner, alt_goal, "alt")
	if(training_mode)
		owner_controller = new /datum/ai_controller/alt_player_spatial(owner)
		owner_controller.training_enabled = TRUE
		owner_controller.greedy = FALSE
		var/owner_role = alt_goal == ALT_PLAYER_GOAL_KILL ? ALT_PLAYER_GOAL_SURVIVE : ALT_PLAYER_GOAL_KILL
		owner_controller.set_alt_target(alt, owner_role, "owner")
	controller.begin_control()
	if(owner_controller)
		owner_controller.begin_control()
	end_time = world.time + duration
	GLOB.alt_player_events += src
	timer_id = addtimer(CALLBACK(src, TYPE_PROC_REF(/datum/alt_player_event, check_status)), 1 SECONDS, TIMER_LOOP | TIMER_STOPPABLE)
	if(!training_mode)
		notify_start()
		log_game("ALT PLAYER: [key_name(owner)] started a [alt_goal] event at [AREACOORD(spawn_turf)].")
	return TRUE

/// Copies the owner's physical state and equipment into the fresh human.
/datum/alt_player_event/proc/copy_player_into(mob/living/carbon/human/copy)
	if(QDELETED(copy) || QDELETED(owner))
		return FALSE
	var/datum/ship_checkpoint/capture = new
	capture.preserve_fixtures = TRUE
	var/list/body = capture.capture_player_body(owner)
	qdel(capture)
	if(!islist(body))
		return FALSE
	// The copy must not inherit an account, a client or an antagonist role.
	body["account_id"] = null
	body["bank_key"] = null
	var/list/mind_data = body["mind"]
	if(islist(mind_data))
		mind_data["antagonists"] = null
	if(!apply_saved_player_body(copy, body))
		return FALSE
	copy.account_id = null
	copy.name = owner.name
	copy.real_name = owner.real_name
	for(var/atom/thing as anything in copy.get_all_contents())
		if(!istype(thing, /obj/item/card/id))
			continue
		var/obj/item/card/id/card = thing
		if(card.registered_account)
			card.registered_account.bank_cards -= card
			card.registered_account = null
	return TRUE

/// Marks the duplicate and everything it carries as a hologram. The flag blocks
/// the game's material, storage, cargo and crafting paths; the visual effect
/// makes the copy recognizable.
/datum/alt_player_event/proc/mark_hologram(atom/target)
	if(QDELETED(target))
		return
	target.flags_1 |= HOLOGRAM_1
	target.makeHologram()
	event_atoms |= target
	for(var/atom/movable/thing as anything in target.contents)
		if(isatom(thing))
			mark_hologram(thing)

/// Finds a visible, breathable floor near the owner in the same area.
/datum/alt_player_event/proc/find_spawn_turf()
	if(spawn_turf_override && !QDELETED(spawn_turf_override))
		return spawn_turf_override
	var/turf/center = get_turf(owner)
	if(!center)
		return null
	var/area/owner_area = get_area(center)
	if(!owner_area || istype(owner_area, /area/space))
		return null
	var/list/visible = list()
	var/list/same_area = list()
	for(var/turf/tile as anything in range(7, center))
		if(tile.z != center.z || !istype(tile, /turf/open/floor))
			continue
		if(tile.is_blocked_turf(TRUE))
			continue
		if(get_dist(center, tile) < 2)
			continue
		if(get_area(tile) != owner_area)
			continue
		var/datum/gas_mixture/air = tile.return_air()
		if(isnull(air) || air.total_moles() <= 0)
			continue
		same_area += tile
		if(can_see(owner, tile, 7))
			visible += tile
	if(length(visible))
		return pick(visible)
	if(length(same_area))
		return pick(same_area)
	return null

/datum/alt_player_event/proc/check_status()
	if(finished)
		return
	if(QDELETED(owner) || QDELETED(alt))
		finish_event("The event ended because one side disappeared.", "cancelled")
		return
	if(requires_client && !owner.client)
		finish_event("The event ended because the target disconnected.", "cancelled")
		return
	var/owner_dead = owner.stat == DEAD
	var/alt_dead = alt.stat == DEAD
	var/owner_defeated = owner_dead || (defeat_on_incapacitation && owner.stat > CONSCIOUS)
	var/alt_defeated = alt_dead || (defeat_on_incapacitation && alt.stat > CONSCIOUS)
	if(owner_defeated && alt_defeated)
		finish_event("Both of you fell. The alternate event is a draw.", "draw")
		return
	if(alt_defeated)
		finish_event("Your holographic duplicate was destroyed. You win.", "owner")
		return
	if(owner_defeated)
		finish_event("Your holographic duplicate killed you. You lose.", "alt")
		return
	if(world.time >= end_time)
		timed_out = TRUE
		if(alt_goal == ALT_PLAYER_GOAL_SURVIVE)
			finish_event("Time ran out and your duplicate survived. You lose.", "alt")
		else
			finish_event("Time ran out and you are still alive. You win.", "owner")
		return

/// Ends the event, notifies the real player and removes the copy and all its gear.
/datum/alt_player_event/proc/finish_event(message, new_outcome = null)
	if(finished)
		return
	finished = TRUE
	if(new_outcome)
		outcome = new_outcome
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	GLOB.alt_player_events -= src
	if(!training_mode && !QDELETED(owner) && message)
		to_chat(owner, span_big(message))
	if(controller && !QDELETED(controller))
		controller.on_alt_player_event_finished(outcome)
	if(owner_controller && !QDELETED(owner_controller))
		owner_controller.on_alt_player_event_finished(outcome)
	cleanup_alt()
	if(!training_mode)
		log_game("ALT PLAYER: [QDELETED(owner) ? "deleted owner" : key_name(owner)] event finished: [message].")
	owner = null

/datum/alt_player_event/proc/cleanup_alt()
	if(controller)
		if(!QDELETED(controller))
			qdel(controller)
		controller = null
	if(owner_controller)
		if(!QDELETED(owner_controller))
			qdel(owner_controller)
		owner_controller = null
	if(QDELETED(alt))
		alt = null
	else
		qdel(alt)
		alt = null
	for(var/atom/copied as anything in event_atoms)
		if(!QDELETED(copied))
			qdel(copied)
	event_atoms.Cut()
	if(alt_mind)
		if(!QDELETED(alt_mind))
			qdel(alt_mind)
		alt_mind = null

/datum/alt_player_event/proc/notify_start()
	if(QDELETED(owner) || !owner.client)
		return
	owner.playsound_local(get_turf(owner), 'sound/music/antag/hypnotized.ogg', 100, FALSE, pressure_affected = FALSE, use_reverb = FALSE)
	to_chat(owner, span_big("You have a holographic duplicate."))
	to_chat(owner, span_hypnophrase("It copied your body, your skills and everything you carry."))
	to_chat(owner, span_boldwarning("Your goal: [player_goal_text()]"))
	to_chat(owner, span_boldwarning("Its goal: [alt_goal_text()]"))
	to_chat(owner, span_notice("The event lasts [ALT_PLAYER_DUEL_MINUTES] minutes."))

/datum/alt_player_event/proc/player_goal_text()
	if(alt_goal == ALT_PLAYER_GOAL_KILL)
		return "Survive until time runs out, or destroy your duplicate."
	return "Destroy your duplicate before time runs out."

/datum/alt_player_event/proc/alt_goal_text()
	if(alt_goal == ALT_PLAYER_GOAL_KILL)
		return "Kill the original before time runs out."
	return "Survive until time runs out, or kill the original."

/datum/alt_player_event/Destroy()
	if(timer_id)
		deltimer(timer_id)
		timer_id = null
	GLOB.alt_player_events -= src
	cleanup_alt()
	owner = null
	return ..()

/datum/round_event_control/alt_player_duel
	name = "Alt-Player Duel"
	typepath = /datum/round_event/alt_player_duel
	weight = 3
	earliest_start = 10 MINUTES
	min_players = 1
	max_occurrences = 1
	category = EVENT_CATEGORY_ENTITIES
	description = "One crewmember's holographic duplicate wakes up, with a mirrored objective."

/datum/round_event_control/alt_player_duel/can_spawn_event(players_amt, allow_magic = FALSE)
	for(var/datum/alt_player_event/running as anything in GLOB.alt_player_events)
		if(!running.training_mode)
			return FALSE
	return ..()

/datum/round_event/alt_player_duel
	start_when = 1
	end_when = 2
	fakeable = FALSE

/datum/round_event/alt_player_duel/start()
	for(var/mob/candidate as anything in shuffle(GLOB.player_list))
		if(!ishuman(candidate))
			continue
		var/mob/living/carbon/human/human = candidate
		if(QDELETED(human) || !human.client || human.stat == DEAD)
			continue
		var/datum/alt_player_event/event = new(human)
		if(event.start())
			return
		qdel(event)

