/datum/map_template/shuttle/voidcrew
	/// The ship's account starts empty rather than with the usual commissioning funds.
	var/no_starting_funds = FALSE
	/// Keep the items the loaded map carried instead of stripping them. Set for autosaves,
	/// which are a restore of a round in progress rather than a fresh purchase.
	var/keep_loaded_items = FALSE

/// Runs in create_ship() on the loaded ship, with atmos still paused. Must not sleep.
/datum/map_template/shuttle/voidcrew/proc/finish_loaded_copy(obj/docking_port/mobile/voidcrew/loaded)
	return

/datum/map_template/shuttle/voidcrew/commissioned/checkpoint
	no_starting_funds = TRUE

/// What a console rebuild does to its hidden copy, for a saved ship loaded whole from the lobby. It
/// stays in one tick, for the reason given at /datum/checkpoint_construction/proc/prepare_copy().
/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/finish_loaded_copy(obj/docking_port/mobile/voidcrew/loaded)
	if(!blueprint)
		return
	// Whether this load is an autosave restore rather than a paid hull. The snapshot carries the
	// flag too (preserve_fixtures is set only by autosave capture), so a template copy made on
	// the way through setup_from_template cannot lose it.
	var/restoring_autosave = keep_loaded_items || blueprint.preserve_fixtures
	log_game("SHIP LOAD: keep_loaded_items=[keep_loaded_items], snapshot_autosave=[blueprint.preserve_fixtures], restoring_autosave=[restoring_autosave].")
	// A saved port stores no name, and create_ship() names the ship after its port.
	loaded.name = name
	// A saved hull is a running round's continuation, always: its loose items, closets,
	// machines and their parts come back exactly as captured. The old paid-hull handling
	// (scrub loose items, reset stock, rebuild component parts) is gone on purpose - it
	// deleted precisely what the save had preserved.
	for(var/turf/tile as anything in loaded.return_turfs())
		if(!(get_area(tile) in loaded.shuttle_areas))
			continue
		for(var/obj/machinery/machine in tile)
			// Player ships carry no door access.
			if(istype(machine, /obj/machinery/door))
				var/obj/machinery/door/door = machine
				door.req_access = null
				door.req_one_access = null
	// Air and gas networks are restored now, while SSair is still paused. Waiting for the
	// contents timer would let machines process for two seconds on the map's default gas.
	blueprint.restore_gas_environment(loaded)
	// An autosave puts what was inside closets, machines and pots back a moment later, once
	// every machine and component has finished initializing. Applied here instead, closets
	// ran their stock logic on top of the restored items and the range replaced its pot.
	// The timer must NOT hold the save datum: launch() deletes it right after loading, and a
	// callback on a deleted datum is silently skipped. A detached copy carries the tree.
	if(blueprint)
		loaded.contents_restore_pending = TRUE
		var/datum/ship_checkpoint/deferred_restore = new
		deferred_restore.container_contents = blueprint.container_contents?.Copy()
		deferred_restore.decals = blueprint.decals?.Copy()
		deferred_restore.mobs = blueprint.mobs?.Copy()
		addtimer(CALLBACK(deferred_restore, TYPE_PROC_REF(/datum/ship_checkpoint, finish_deferred_restore), loaded), 2 SECONDS)
	blueprint.restore_progress(loaded)
	blueprint = null

/**
 * Loads a saved ship and seats the player on it, the way buying a hull does. The save is spent once the
 * ship has loaded, which also retires the hull it was saved from, if that is still about, and moves its
 * balance across. Sleeps at the read and in the shipyard's queue, and the player can leave during either:
 * this runs here rather than on their mob, which a logout deletes, so nothing stops it before the spend.
 * preset_form_new: the crew-leave answer already given (the dock terminal asks before it calls this); null asks here.
 */
/datum/ship_saves/proc/launch(mob/dead/new_player/player, slot, preset_form_new = null, restore_owner = null)
	if(QDELETED(player) || !player.ckey)
		return
	if(!SSticker?.IsRoundInProgress())
		to_chat(player, span_danger("The round is either not ready, or has already finished..."))
		return
	if(SSlag_switch.measures[DISABLE_NON_OBSJOBS])
		alert(player, "An administrator has disabled late join spawning.")
		if(!QDELETED(player))
			player.select_ship()
		return
	// Prevent double-click spawning
	if(player.spawning_ship)
		to_chat(player, span_warning("Your ship is already being prepared. Please wait..."))
		return
	var/player_ckey = player.ckey
	var/save_ckey = restore_owner || player_ckey
	// The autosave slot is internal: it is not in the player's cache, is not spent on use
	// and is not denied by the "no such record" checks that read that cache.
	// Only autosaves exist now: every restore is a running round continuation.
	var/autosave = TRUE
	var/denial = autosave ? null : retrieve_denial(save_ckey, slot)
	if(denial)
		to_chat(player, span_warning(denial))
		return player.select_ship()
	if(!begin_retrieval(save_ckey, slot))
		to_chat(player, span_warning("Already under way."))
		return player.select_ship()
	player.spawning_ship = TRUE

	var/datum/ship_checkpoint/snapshot = read_save(save_ckey, slot)
	if(istext(snapshot) || QDELETED(player))
		cancel_retrieval(save_ckey, slot)
		if(QDELETED(player))
			if(!istext(snapshot))
				qdel(snapshot)
			return
		player.spawning_ship = FALSE
		to_chat(player, span_warning(snapshot))
		return player.select_ship()

	// A save made this round goes back to its own crew. Any other load registers like a new hull.
	var/datum/mind/commander = player.mind
	var/datum/voidcrew_crew_record/saved_crew = snapshot.crew_record_ref?.resolve()
	var/restoring_crew = saved_crew && (commander?.recover_reputation_crew() || GLOB.voidcrew_crew_roster[player_ckey]) == saved_crew
	var/form_new = FALSE
	if(!restoring_crew)
		form_new = isnull(preset_form_new) ? choose_new_reputation_crew(player) : preset_form_new
		if(isnull(form_new) || QDELETED(player))
			qdel(snapshot)
			cancel_retrieval(save_ckey, slot)
			if(!QDELETED(player))
				player.spawning_ship = FALSE
				player.select_ship()
			return
	var/datum/voidcrew_crew_record/registration_crew = commander?.recover_reputation_crew()

	// The read slept, so the hull this was saved from may be back in service or replaced by now.
	var/datum/weakref/source = snapshot.source_ship
	var/obj/structure/overmap/ship/original = source?.resolve()
	denial = autosave ? (original?.checkpoint_rebuilding ? "Already under way." : null) : (retrieve_denial(save_ckey, slot, allow_busy = TRUE) || (original?.checkpoint_rebuilding ? "Already under way." : null))
	if(denial)
		qdel(snapshot)
		cancel_retrieval(save_ckey, slot)
		player.spawning_ship = FALSE
		to_chat(player, span_warning(denial))
		return player.select_ship()
	// Nobody claims the old hull while its replacement loads.
	if(original)
		original.checkpoint_rebuilding = TRUE

	to_chat(player, span_notice("[snapshot.ship_name] is being prepared. Please be patient!"))
	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(snapshot)
	template.keep_loaded_items = autosave
	// Not holding the old hull while this waits: it can be deleted in the meantime.
	original = null
	var/carried_funds = snapshot.carried_funds
	var/list/saved_accounts = snapshot.accounts?.Copy()
	var/obj/structure/overmap/ship/target = SSshuttle.create_ship(template)
	if(istype(target) && length(snapshot.players))
		target.saved_player_bodies = snapshot.players.Copy()
	qdel(snapshot)
	original = source?.resolve()
	if(!istype(target))
		if(original)
			original.checkpoint_rebuilding = FALSE
		qdel(template)
		cancel_retrieval(save_ckey, slot)
		if(QDELETED(player))
			return
		player.spawning_ship = FALSE
		// A refusal at the map-volume ceiling is transient, as in spawn_ship_with_upgrades().
		if(SSmapping.at_z_level_ceiling())
			to_chat(player, span_warning("The shipyard is congested right now - hull assembly space frees up as ships move. Try again in a minute."))
		else
			to_chat(player, span_danger("There was an error loading the ship. Please contact admins!"))
		return player.select_ship()

	var/registered = FALSE
	if(restoring_crew)
		registered = target.ship_team.set_crew_record(saved_crew)
		if(registered)
			commander?.join_reputation_crew(saved_crew)
	else if(commander?.recover_reputation_crew() == registration_crew)
		registered = target.bind_reputation_crew(commander, form_new)
	if(!registered)
		qdel(target)
		if(original)
			original.checkpoint_rebuilding = FALSE
		cancel_retrieval(save_ckey, slot)
		if(QDELETED(player))
			return
		player.spawning_ship = FALSE
		return player.select_ship()

	// The ship exists now, whether or not its captain stayed to board it. Left, they can join it from the menu.
	// An autosave is not spent: the row stays behind so another crash can recover the same
	// checkpoint. finish_autosave_restore() marks it as used for this server only.
	if(autosave)
		finish_autosave_restore(save_ckey, slot)
	else
		spend(save_ckey, slot)
	if(autosave)
		log_game("[player_ckey] was restored onto [target.name] from the autosave.")
	else
		log_game("[player_ckey] launched [target.name] from ship save slot [slot].")
	// The old hull is replaced now, and its money comes across.
	if(original)
		var/balance = original.retire_replaced_hull()
		if(balance > 0)
			target.ship_account.adjust_money(balance, "Recovered ship account")
	if(autosave && length(saved_accounts))
		// With a live source hull its current balance is authoritative; without one the saved
		// ship balance is the only record left. Personal accounts are restored either way.
		checkpoint_restore_accounts(target, saved_accounts, !original)
	if(carried_funds > 0)
		target.ship_account.adjust_money(carried_funds, "Saved funds")
	target.settle_saved_research()
	target.password_cleared_ckeys[player_ckey] = TRUE
	if(QDELETED(player))
		return
	// The hull refills closets, machines and pots two seconds after load, once machine init
	// has settled. Do not hand the player a ship whose kitchen is still stripped.
	if(target.shuttle?.contents_restore_pending)
		var/deadline = world.time + 15 SECONDS
		while(!QDELETED(target) && target.shuttle?.contents_restore_pending && !QDELETED(player) && world.time < deadline)
			sleep(2)
		if(QDELETED(player) || QDELETED(target))
			return
		if(target.shuttle?.contents_restore_pending)
			log_game("SHIP RESTORE: contents still pending for [target.name]; spawning the player anyway.")
	ship_metric_purchased(target, player)
	if(!player.AttemptSpawnOnShip(target.job_slots[1], target))
		if(QDELETED(player))
			return
		to_chat(player, span_danger("Ship spawned, but you were unable to be spawned. You can likely try to spawn in the ship through joining normally, but if not, please contact an admin."))
		player.spawning_ship = FALSE
		player.select_ship()

