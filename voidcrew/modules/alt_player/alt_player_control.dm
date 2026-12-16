/**
 * Alt-player control panel data and actions.
 *
 * One admin verb opens this TGUI panel. It owns the live-duel and training
 * modes, the training settings, the active arena list and the policy weights
 * controls.
 */

GLOBAL_DATUM_INIT(alt_player_control, /datum/alt_player_control, new)

/datum/alt_player_control
	/// "random" or a /datum/lazy_template/deathmatch type path.
	var/map_choice = "random"
	var/arena_count = 1
	var/episodes = 20
	/// Episode length in seconds.
	var/episode_duration = 30
	var/target_ckey = ""
	/// "random", "kill" or "survive".
	var/goal_choice = "random"
	var/notice = ""
	/// The arena controller currently possessed by an admin, if any.
	var/datum/ai_controller/alt_player_spatial/controlled_controller

/datum/alt_player_control/ui_state(mob/user)
	return ADMIN_STATE(R_ADMIN)

/datum/alt_player_control/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new /datum/tgui(user, src, "AltPlayerControl")
		ui.open()

/datum/alt_player_control/proc/get_live_event()
	for(var/datum/alt_player_event/event as anything in GLOB.alt_player_events)
		if(!event.training_mode)
			return event
	return null

/datum/alt_player_control/proc/get_arena_by_index(index)
	if(!isnum(index))
		return null
	var/current = 0
	for(var/datum/alt_player_arena/arena as anything in GLOB.alt_player_arenas)
		current++
		if(current == index)
			return arena
	return null

/datum/alt_player_control/proc/release_control()
	if(controlled_controller && !QDELETED(controlled_controller))
		controlled_controller.end_human_control()
	controlled_controller = null

/datum/alt_player_control/proc/get_map_options()
	var/list/maps = list(list("value" = "random", "name" = "Random training map"))
	for(var/map_type in GLOB.alt_player_training_maps)
		maps += list(list("value" = "[map_type]", "name" = GLOB.alt_player_training_map_names[map_type] || "[map_type]"))
	return maps

/datum/alt_player_control/proc/get_player_options()
	var/list/players = list()
	for(var/mob/living/carbon/human/human as anything in GLOB.player_list)
		if(QDELETED(human) || !human.client || human.stat == DEAD)
			continue
		if(istype(human, /mob/living/carbon/human/npc))
			continue
		players += list(list("value" = human.ckey, "name" = "[human.name] ([human.ckey])"))
	return players

/datum/alt_player_control/proc/start_training_arenas(mob/user)
	var/max_arenas = max(1, CONFIG_GET(number/alt_player_arena_max))
	var/room = max_arenas - length(GLOB.alt_player_arenas)
	if(room <= 0)
		notice = "Arena limit reached ([length(GLOB.alt_player_arenas)] active, max [max_arenas])."
		return FALSE
	var/count = clamp(arena_count, 1, room)
	var/started = 0
	var/first_error
	for(var/index in 1 to count)
		var/datum/alt_player_arena/deathmatch/arena = new(episodes, user?.client)
		arena.episode_duration = clamp(episode_duration, 5, 300) SECONDS
		if(map_choice != "random")
			var/map_type = text2path(map_choice)
			if(map_type in GLOB.alt_player_training_maps)
				arena.map_type_override = map_type
		if(!arena.start())
			if(!first_error)
				first_error = arena.failure_reason
			qdel(arena)
			continue
		started++
	if(!started)
		notice = first_error || "Could not start a training arena."
		return FALSE
	notice = "Started [started]/[count] training arena(s). [length(GLOB.alt_player_arenas)] active, max [max_arenas]."
	if(first_error)
		notice += " Last error: [first_error]"
	log_game("ALT PLAYER CONTROL: [key_name(user)] started [started] training arena(s); [length(GLOB.alt_player_arenas)] active.")
	BLACKBOX_LOG_ADMIN_VERB("Alt-Player Training")
	return TRUE

/datum/alt_player_control/proc/stop_all_arenas()
	var/stopped = 0
	for(var/datum/alt_player_arena/arena as anything in GLOB.alt_player_arenas.Copy())
		arena.abort()
		stopped++
	notice = "Stopped [stopped] training arena(s)."
	BLACKBOX_LOG_ADMIN_VERB("Stop Alt-Player Training")
	return stopped > 0

/datum/alt_player_control/proc/start_live_duel(mob/user)
	if(get_live_event())
		notice = "A live alt-player duel is already running."
		return FALSE
	var/mob/living/carbon/human/target
	for(var/mob/living/carbon/human/human as anything in GLOB.player_list)
		if(human.ckey != target_ckey)
			continue
		if(QDELETED(human) || !human.client || human.stat == DEAD)
			continue
		if(istype(human, /mob/living/carbon/human/npc))
			continue
		target = human
		break
	if(!target)
		notice = "Select a living player target."
		return FALSE
	var/new_goal = null
	if(goal_choice == "kill" || goal_choice == "survive")
		new_goal = goal_choice
	var/datum/alt_player_event/event = new(target, new_goal)
	if(!event.start())
		notice = event.failure_reason || "Could not start the live duel."
		qdel(event)
		return FALSE
	notice = "Started a live [event.alt_goal] duel for [target.name]."
	log_game("ALT PLAYER CONTROL: [key_name(user)] started a live [event.alt_goal] duel for [key_name(target)].")
	BLACKBOX_LOG_ADMIN_VERB("Alt-Player Live Duel")
	return TRUE

/datum/alt_player_control/proc/stop_live_duel()
	var/datum/alt_player_event/live = get_live_event()
	if(!live)
		notice = "No live alt-player duel is running."
		return FALSE
	live.finish_event("Stopped by an admin.", "cancelled")
	notice = "Stopped the live alt-player duel."
	BLACKBOX_LOG_ADMIN_VERB("Stop Alt-Player Live Duel")
	return TRUE

/datum/alt_player_control/ui_data(mob/user)
	var/list/data = list()
	var/datum/alt_player_spatial_policy/spatial = GLOB.alt_player_spatial_policy
	spatial.load_policy()
	var/list/role_episodes = list()
	for(var/role in list(ALT_PLAYER_GOAL_KILL, ALT_PLAYER_GOAL_SURVIVE))
		var/list/model = spatial.get_model(role)
		role_episodes[role] = text2num("[model["episodes"]]") || 0
	data["policy"] = list(
		"episodes" = spatial.training_episodes,
		"kill_episodes" = role_episodes[ALT_PLAYER_GOAL_KILL],
		"survive_episodes" = role_episodes[ALT_PLAYER_GOAL_SURVIVE],
		"kill_teacher" = spatial.uses_teacher(ALT_PLAYER_GOAL_KILL),
		"survive_teacher" = spatial.uses_teacher(ALT_PLAYER_GOAL_SURVIVE),
		"teacher_episodes" = ALT_PLAYER_TEACHER_EPISODES,
	)
	data["settings"] = list(
		"map_choice" = map_choice,
		"arena_count" = arena_count,
		"episodes" = episodes,
		"episode_duration" = episode_duration,
		"target_ckey" = target_ckey,
		"goal_choice" = goal_choice,
	)
	data["maps"] = get_map_options()
	data["players"] = get_player_options()
	data["max_arenas"] = max(1, CONFIG_GET(number/alt_player_arena_max))
	data["active_arenas"] = length(GLOB.alt_player_arenas)
	data["notice"] = notice
	data["controlled"] = null

	data["arenas"] = list()
	var/index = 0
	for(var/datum/alt_player_arena/arena as anything in GLOB.alt_player_arenas)
		index++
		var/map_name = "Training room"
		if(istype(arena, /datum/alt_player_arena/deathmatch))
			var/datum/alt_player_arena/deathmatch/map_arena = arena
			if(map_arena.loaded_map)
				map_name = map_arena.loaded_map.name || "[map_arena.loaded_map.type]"
		var/owner_wins = 0
		var/alt_wins = 0
		var/draws = 0
		for(var/result in arena.results)
			switch(result)
				if("owner")
					owner_wins++
				if("alt")
					alt_wins++
				else
					draws++
		data["arenas"] += list(list(
			"index" = index,
			"map" = map_name,
			"episodes_done" = arena.episodes_done,
			"episodes_total" = arena.episodes_total,
			"active" = arena.active,
			"goal" = arena.alt_goal,
			"owner_wins" = owner_wins,
			"alt_wins" = alt_wins,
			"draws" = draws,
		))

	if(controlled_controller && !QDELETED(controlled_controller) && controlled_controller.human_controlled)
		var/controlled_index = 0
		var/current_index = 0
		for(var/datum/alt_player_arena/arena as anything in GLOB.alt_player_arenas)
			current_index++
			if(arena.current_event && (arena.current_event.controller == controlled_controller || arena.current_event.owner_controller == controlled_controller))
				controlled_index = current_index
				break
		if(controlled_index)
			data["controlled"] = list(
				"arena" = controlled_index,
				"side" = controlled_controller.side,
				"role" = controlled_controller.role,
				"steps" = length(controlled_controller.demonstration_history),
			)
		else
			controlled_controller = null
	else if(controlled_controller)
		controlled_controller = null

	var/datum/alt_player_event/live = get_live_event()
	if(live)
		data["live"] = list(
			"owner" = live.owner ? live.owner.name : "Unknown",
			"goal" = live.alt_goal,
			"finished" = live.finished,
		)
	else
		data["live"] = null
	return data

/datum/alt_player_control/ui_act(action, params, datum/tgui/ui)
	var/client/actor = ui?.user?.client
	if(!actor?.holder?.check_for_rights(R_ADMIN))
		return
	var/mob/user = ui?.user || usr
	switch(action)
		if("set_map")
			var/value = "[params["value"]]"
			map_choice = "random"
			if(value != "random")
				var/map_type = text2path(value)
				if(map_type in GLOB.alt_player_training_maps)
					map_choice = value
			return TRUE
		if("set_arena_count")
			arena_count = clamp(round(text2num("[params["value"]]") || 1), 1, max(1, CONFIG_GET(number/alt_player_arena_max)))
			return TRUE
		if("set_episodes")
			episodes = clamp(round(text2num("[params["value"]]") || 20), 1, 999)
			return TRUE
		if("set_duration")
			episode_duration = clamp(round(text2num("[params["value"]]") || 30), 5, 300)
			return TRUE
		if("set_target")
			target_ckey = "[params["value"]]"
			return TRUE
		if("set_goal")
			var/value = "[params["value"]]"
			goal_choice = (value == "kill" || value == "survive") ? value : "random"
			return TRUE
		if("start_training")
			start_training_arenas(user)
			return TRUE
		if("stop_all")
			stop_all_arenas()
			return TRUE
		if("stop_arena")
			var/datum/alt_player_arena/arena = get_arena_by_index(text2num("[params["index"]]"))
			if(arena)
				arena.abort()
				notice = "Stopped the selected training arena."
			return TRUE
		if("jump_arena")
			var/datum/alt_player_arena/arena = get_arena_by_index(text2num("[params["index"]]"))
			if(arena?.center && !QDELETED(arena.center) && user)
				user.forceMove(arena.center)
				notice = "Moved to the selected arena."
			return TRUE
		if("take_control")
			var/arena_index = text2num("[params["index"]]")
			var/datum/alt_player_arena/arena = get_arena_by_index(arena_index)
			var/side = "[params["side"]]"
			if(!arena?.current_event)
				notice = "That arena has no active duel to take control of."
				return TRUE
			var/datum/ai_controller/alt_player_spatial/target_controller = side == "owner" ? arena.current_event.owner_controller : arena.current_event.controller
			if(!istype(target_controller))
				notice = "That arena side has no spatial controller."
				return TRUE
			var/mob/controller_user = user
			if(controlled_controller && !QDELETED(controlled_controller) && controlled_controller.human_controlled)
				if(controlled_controller.human_original_mob)
					controller_user = controlled_controller.human_original_mob
				release_control()
			else
				release_control()
			if(target_controller.begin_human_control(controller_user))
				controlled_controller = target_controller
				notice = "You control arena #[arena_index] ([side], [target_controller.role]). Move with normal keys and click the opponent to attack; the AI records your actions."
				BLACKBOX_LOG_ADMIN_VERB("Alt-Player Demonstration")
			else
				notice = "Could not take control of that arena combatant."
			return TRUE
		if("release_control")
			if(controlled_controller && !QDELETED(controlled_controller) && controlled_controller.human_controlled)
				release_control()
				notice = "Released the arena combatant; the AI continues the episode."
			else
				controlled_controller = null
				notice = "No arena combatant is under human control."
			return TRUE
		if("start_live")
			start_live_duel(user)
			return TRUE
		if("stop_live")
			stop_live_duel()
			return TRUE
		if("reload_weights")
			var/datum/alt_player_spatial_policy/spatial = GLOB.alt_player_spatial_policy
			spatial.loaded = FALSE
			spatial.models = list()
			spatial.training_episodes = 0
			spatial.load_policy()
			notice = "Reloaded training_policy.json."
			return TRUE
		if("reset_weights")
			var/datum/alt_player_spatial_policy/spatial = GLOB.alt_player_spatial_policy
			spatial.load_policy()
			spatial.reset_models()
			notice = "Reset both role policies to random weights."
			BLACKBOX_LOG_ADMIN_VERB("Reset Alt-Player Policy")
			return TRUE
		if("save_weights")
			var/datum/alt_player_spatial_policy/spatial = GLOB.alt_player_spatial_policy
			spatial.load_policy()
			spatial.save_policy()
			notice = "Saved training_policy.json."
			return TRUE

ADMIN_VERB(alt_player_control, R_ADMIN, "Alt-Player Control", "Open the alt-player duel and training control panel.", ADMIN_CATEGORY_EVENTS)
	GLOB.alt_player_control.ui_interact(user.mob)
	BLACKBOX_LOG_ADMIN_VERB("Alt-Player Control")
