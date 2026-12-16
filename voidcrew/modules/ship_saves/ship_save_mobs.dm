/**
 * Mobs for the ship autosave.
 *
 * Everything living aboard the hull that is not a player in control of themselves: NPCs,
 * animals, and the dead bodies of anyone who died on the ship. Player-controlled living
 * humans are captured as players instead (ship_save_players.dm). Silicons (cyborgs and AIs)
 * are deliberately left out.
 *
 * A human body is stored with the same body node the player capture uses, so a corpse comes
 * back with its damage, organs, DNA and whatever it was carrying. Other mobs keep their type,
 * name, health and stat.
 */

/// Records every non-silicon living mob standing inside the hull's areas.
/datum/ship_checkpoint/proc/capture_hull_mobs(obj/structure/overmap/ship/ship)
	if(!preserve_fixtures)
		return
	var/list/areas = ship?.shuttle?.shuttle_areas
	if(!islist(areas) || !length(areas))
		return
	var/list/coords = ship.shuttle?.return_coords()
	if(!islist(coords) || length(coords) < 4)
		return
	var/min_x = min(coords[1], coords[3])
	var/min_y = min(coords[2], coords[4])
	for(var/mob/living/creature as anything in GLOB.mob_list)
		if(QDELETED(creature))
			continue
		if(istype(creature, /mob/living/silicon))
			continue
		if(creature.flags_1 & HOLOGRAM_1)
			continue
		// A living, player-controlled human is a player body, not a mob to place.
		if(creature.ckey && creature.stat != DEAD)
			continue
		if(!(get_area(creature) in areas))
			continue
		var/list/entry = capture_hull_mob(creature)
		if(!entry)
			continue
		var/turf/spot = get_turf(creature)
		if(spot && spot.z == ship.shuttle.z)
			entry["x"] = spot.x - min_x + 1
			entry["y"] = spot.y - min_y + 1
		mobs += list(entry)

/// One mob node: type, identity, state, and for humans the full body.
/datum/ship_checkpoint/proc/capture_hull_mob(mob/living/creature)
	if(QDELETED(creature))
		return null
	var/list/entry = list(
		"type" = "[creature.type]",
		"name" = creature.name,
		"dir" = creature.dir,
		"stat" = creature.stat,
		"health" = creature.health,
	)
	if(ishuman(creature))
		var/mob/living/carbon/human/human = creature
		var/list/body = capture_player_body(human)
		if(body)
			entry["body"] = body
	return entry

/// Rebuilds the saved mobs on the freshly loaded hull. Returns how many were placed.
/datum/ship_checkpoint/proc/restore_hull_mobs(obj/docking_port/mobile/voidcrew/port, min_x, min_y)
	if(!islist(mobs) || !length(mobs) || !port)
		return 0
	var/restored = 0
	for(var/list/entry as anything in mobs)
		var/mob_type = text2path("[entry["type"]]")
		if(!ispath(mob_type, /mob/living) || ispath(mob_type, /mob/living/silicon))
			continue
		if(!isnum(entry["x"]) || !isnum(entry["y"]))
			continue
		var/turf/spot = locate(min_x + entry["x"] - 1, min_y + entry["y"] - 1, port.z)
		if(!spot)
			continue
		var/mob/living/creature = new mob_type(spot)
		if(QDELETED(creature))
			continue
		if(ishuman(creature) && islist(entry["body"]))
			apply_saved_player_body(creature, entry["body"])
		else
			if(istext(entry["name"]))
				creature.name = entry["name"]
			if(isnum(entry["health"]))
				creature.health = entry["health"]
		if(isnum(entry["dir"]))
			creature.dir = entry["dir"]
		if(isnum(entry["stat"]))
			creature.stat = entry["stat"]
		if(creature.stat == DEAD)
			if(istype(creature, /mob/living/basic))
				var/mob/living/basic/basic_creature = creature
				basic_creature.health = 0
				basic_creature.look_dead()
			else if(istype(creature, /mob/living/simple_animal))
				var/mob/living/simple_animal/simple_creature = creature
				simple_creature.health = 0
				simple_creature.icon_state = simple_creature.icon_dead
				if(simple_creature.flip_on_death)
					simple_creature.transform = simple_creature.transform.Turn(180)
				ADD_TRAIT(simple_creature, TRAIT_UNDENSE, BASIC_MOB_DEATH_TRAIT)
		restored++
	return restored
