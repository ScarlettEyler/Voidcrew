/**
 * Autosave for player ships.
 *
 * Every SHIP_AUTOSAVE_MINUTES (config: SHIP_AUTOSAVE_MINUTES, 0 disables) each crewed
 * ship in the sector is captured into a hidden save slot that the save UI never shows.
 * The slot is reserved next to the player's own slots and is overwritten every time, so
 * an autosave never costs parts or credits and never eats a manual save.
 *
 * There is no timer here: SSovermap.fire() calls autosave_tick() once a second, and the
 * proc returns immediately unless the configured interval has passed. A repeating timer
 * would have to be armed during subsystem init, and this module's datum is created before
 * the ticker and the timer subsystem exist.
 *
 * Loading an autosave goes through launch() in ship_save_lobby.dm, the same path the dock
 * terminal uses, so a crash-restarted round can hand the ship straight back.
 */

/// The hidden autosave slot. Slots 1..SHIP_SAVE_SLOTS belong to the player.
#define SHIP_AUTOSAVE_SLOT (SHIP_SAVE_SLOTS + 1)

/datum/ship_saves
	/// world.time when the last autosave pass started.
	var/last_autosave = 0
	/// Autosave passes that ran this round, for the log.
	var/autosave_passes = 0
	/// True while a pass is capturing ships, so a scheduled or forced pass cannot overlap it.
	var/autosave_running = FALSE

/// Runs every second from SSovermap.fire() and does the work only when the interval has passed.
/datum/ship_saves/proc/autosave_tick()
	var/static/tick_probe_logged = FALSE
	if(!tick_probe_logged)
		tick_probe_logged = TRUE
		log_game("SHIP AUTOSAVE: tick running, interval=[CONFIG_GET(number/ship_autosave_minutes)] min, round in progress=[SSticker?.IsRoundInProgress()].")
	autorestore_process()
	if(!SSticker?.IsRoundInProgress())
		return
	if(autosave_running)
		return
	var/interval = CONFIG_GET(number/ship_autosave_minutes)
	if(!interval)
		return
	if(world.time - last_autosave < interval MINUTES)
		return
	autosave_all()

/**
 * Captures every crewed ship in the sector into SHIP_AUTOSAVE_SLOT.
 *
 * The save is filed under the crew leader's ckey, so the same player picks it back up
 * after a restart. A ship that cannot be captured is logged and skipped, not aborted:
 * one bad hull must not stop the rest of the fleet from being saved.
 *
 * Returns list("saved", "skipped", "offline"), or null if another pass is already running.
 */
/datum/ship_saves/proc/autosave_all()
	if(autosave_running)
		return null
	autosave_running = TRUE
	// The interval runs from the start of every pass, whether the clock or an admin started it.
	last_autosave = world.time
	autosave_passes++
	if(!GLOB.ship_save_store.online())
		log_game("SHIP AUTOSAVE: skipped, the database is offline.")
		autosave_running = FALSE
		return list("saved" = 0, "skipped" = 0, "offline" = TRUE)
	var/saved = 0
	var/skipped = 0
	for(var/obj/structure/overmap/ship/ship as anything in SSovermap.simulated_ships)
		if(QDELETED(ship) || ship.abandoned || ship.checkpoint_rebuilding || ship.retired_by_checkpoint)
			skipped++
			continue
		var/owner_ckey = autosave_owner_ckey(ship.get_crew_record(), ship)
		if(!owner_ckey)
			skipped++
			continue
		if(!autosave_ship(owner_ckey, ship))
			skipped++
			continue
		saved++
	log_game("SHIP AUTOSAVE: pass #[autosave_passes] saved [saved] ship(s), skipped [skipped].")
	autosave_running = FALSE
	return list("saved" = saved, "skipped" = skipped, "offline" = FALSE)

/// The ckey the save is filed under: the crew's leader, or any rostered member.
/datum/ship_saves/proc/autosave_owner_ckey(datum/voidcrew_crew_record/crew, obj/structure/overmap/ship/ship)
	if(!QDELETED(crew))
		var/datum/mind/leader = crew.leader
		if(leader?.key)
			return ckey(leader.key)
		for(var/rostered as anything in crew.ckeys)
			if(istext(rostered) && length(rostered))
				return rostered
	// The crew record can be missing or still empty right after a spawn (or after a load that
	// rebuilt the hull): fall back to whoever is actually in charge or standing aboard.
	if(ship)
		var/datum/mind/claimed = ship.claimed_captain
		if(claimed?.key)
			return ckey(claimed.key)
		var/list/areas = ship.shuttle?.shuttle_areas
		if(islist(areas) && length(areas))
			for(var/mob/living/player_mob as anything in GLOB.player_list)
				if(!player_mob.ckey || QDELETED(player_mob))
					continue
				if(get_area(player_mob) in areas)
					return ckey(player_mob.ckey)
	return null

/// Captures one ship and writes it over that crew's autosave row. TRUE on success.
/datum/ship_saves/proc/autosave_ship(owner_ckey, obj/structure/overmap/ship/ship)
	var/datum/ship_checkpoint/snapshot = new
	// Autosaves restore a running round: closets and vendors keep the state the crew left
	// them in, so none of them may restock themselves when the hull is loaded.
	snapshot.preserve_fixtures = TRUE
	snapshot.log_skipped_items = TRUE
	var/failure = snapshot.capture_hull(ship, owner_ckey)
	if(failure)
		qdel(snapshot)
		log_game("SHIP AUTOSAVE: [owner_ckey]'s ship was not saved: [failure]")
		return FALSE
	var/payload = encode(snapshot)
	var/tiles = snapshot.owned_tile_count()
	var/ship_name = snapshot.ship_name || ship.name
	var/ship_class = snapshot.class_name
	var/raw_bytes = length(payload)
	// How many loose items went in, so a capture can be checked from the log alone. Only lines
	// that START with /obj/item count: "sheet_type = /obj/item/..." on a wall is not an item.
	var/items_saved = 0
	var/regex/item_line = new(@"\\n/obj/item", "g")
	while(item_line.Find(payload))
		items_saved++
	qdel(snapshot)
	var/list/row = list(
		"ship_name" = ship_name,
		"ship_class" = ship_class,
		"tile_count" = tiles,
		"format_version" = SHIP_SAVE_FORMAT,
		"saved_round" = text2num(GLOB.round_id),
		"raw_bytes" = raw_bytes,
		"summary" = null,
	)
	if(!GLOB.ship_save_store.write(owner_ckey, SHIP_AUTOSAVE_SLOT, row, payload, TRUE))
		log_game("SHIP AUTOSAVE: writing [owner_ckey]'s autosave failed.")
		return FALSE
	log_game("SHIP AUTOSAVE: [owner_ckey] captured [ship_name] - [tiles] tiles, [items_saved] item(s), [raw_bytes] bytes.")
	return TRUE

/// Whether this player has an autosave waiting to be restored. Sleeps on the read.
/datum/ship_saves/proc/autosave_exists(ckey)
	if(!ckey || !GLOB.ship_save_store.online())
		return FALSE
	var/list/rows = GLOB.ship_save_store.read_meta(ckey(ckey))
	if(!rows)
		return FALSE
	for(var/list/row as anything in rows)
		if(text2num(row["slot"]) == SHIP_AUTOSAVE_SLOT)
			return TRUE
	return FALSE
/*
 * Automatic restore.
 *
 * A player who was flying a ship when the server died comes back into the lobby and is
 * put straight back on that ship: no menu, no loading, nothing to click. The autosave is
 * not spent, so a second crash recovers from the same checkpoint instead of losing it.
 * Only one attempt is made per lobby visit, so a failed load falls back to the normal
 * ship selection rather than looping.
 */

/// Players in the lobby whose autosave still has to be handed back to them.
GLOBAL_LIST_EMPTY(autorestore_waiting)

/mob/dead/new_player
	/// TRUE once this lobby visit has been queued for an autosave restore.
	var/autorestore_state = FALSE
	/// The ckey the autosave row is filed under, when it is not this player's own.
	var/autorestore_owner = null

/// Checks the table for this player's autosave and queues the restore. Sleeps on the read.
/mob/dead/new_player/proc/autorestore_queue()
	set waitfor = FALSE
	if(QDELETED(src) || !ckey || autorestore_state)
		return
	autorestore_state = TRUE
	if(GLOB.ship_saves.restored_autosaves[ckey])
		return
	if(!GLOB.ship_save_store.online())
		return
	var/list/rows = GLOB.ship_save_store.read_meta(ckey)
	if(QDELETED(src))
		return
	var/owner_ckey = null
	if(islist(rows))
		for(var/list/row as anything in rows)
			if(text2num(row["slot"]) == SHIP_AUTOSAVE_SLOT)
				owner_ckey = ckey
				break
	// The row is filed under whoever captured the hull. A crew mate joining on another key,
	// or the same player on a fresh guest key, must still find it: first by a saved body with
	// their ckey, then the newest waiting autosave of the round.
	if(!owner_ckey)
		var/list/others = GLOB.ship_save_store.read_autosave_rows()
		if(QDELETED(src) || !islist(others))
			return
		for(var/list/other_row as anything in others)
			if(QDELETED(src))
				return
			var/other_ckey = other_row["ckey"]
			if(!other_ckey || other_ckey == ckey)
				continue
			var/datum/ship_checkpoint/other_snapshot = GLOB.ship_saves.read_save(other_ckey, SHIP_AUTOSAVE_SLOT)
			if(QDELETED(src))
				if(other_snapshot && !istext(other_snapshot))
					qdel(other_snapshot)
				return
			if(!islist(other_snapshot))
				if(other_snapshot && !istext(other_snapshot))
					qdel(other_snapshot)
				continue
			for(var/list/body as anything in other_snapshot.players)
				if(body["ckey"] == ckey)
					owner_ckey = other_ckey
					break
			qdel(other_snapshot)
			if(owner_ckey)
				break
		if(!owner_ckey && length(others))
			owner_ckey = others[1]["ckey"]
	if(owner_ckey)
		autorestore_owner = owner_ckey
		GLOB.autorestore_waiting |= src
		log_game("SHIP AUTOSAVE: [ckey] has a ship waiting ([owner_ckey]'s), restore queued.")

/// Called every second from SSovermap.fire(): launches a queued restore once the round runs.
/datum/ship_saves/proc/autorestore_process()
	if(!length(GLOB.autorestore_waiting) || !SSticker?.IsRoundInProgress())
		return
	for(var/mob/dead/new_player/player as anything in GLOB.autorestore_waiting.Copy())
		GLOB.autorestore_waiting -= player
		if(QDELETED(player) || !player.client || player.client.mob != player)
			continue
		// launch() sleeps on the save read, so it cannot run inside this fire().
		INVOKE_ASYNC(src, PROC_REF(launch), player, SHIP_AUTOSAVE_SLOT, FALSE, player.autorestore_owner)




