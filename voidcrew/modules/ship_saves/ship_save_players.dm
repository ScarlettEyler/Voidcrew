/**
 * Player bodies for the ship autosave.
 *
 * An autosave keeps the crew as they stood on the hull: DNA and appearance, limbs and organs
 * (cyberware included), implants, quirks and everything they carry. The saved body is applied
 * to the fresh human the normal join path creates, so the mind, client and crew registration
 * stay the ones the game just made.
 *
 * Only humans with a client, alive and standing inside the hull's areas are kept. Offline crew
 * have no body to read. A saved body is handed out once, to the ckey that owned it.
 */

/// Equipment variable -> slot bit. The same map is used to read and to put the gear back.
GLOBAL_LIST_INIT(checkpoint_player_slots, list(
	"back" = ITEM_SLOT_BACK,
	"wear_mask" = ITEM_SLOT_MASK,
	"wear_neck" = ITEM_SLOT_NECK,
	"head" = ITEM_SLOT_HEAD,
	"wear_suit" = ITEM_SLOT_OCLOTHING,
	"w_uniform" = ITEM_SLOT_ICLOTHING,
	"gloves" = ITEM_SLOT_GLOVES,
	"shoes" = ITEM_SLOT_FEET,
	"glasses" = ITEM_SLOT_EYES,
	"ears" = ITEM_SLOT_EARS,
	"wear_id" = ITEM_SLOT_ID,
	"belt" = ITEM_SLOT_BELT,
	"l_store" = ITEM_SLOT_LPOCKET,
	"r_store" = ITEM_SLOT_RPOCKET,
	"s_store" = ITEM_SLOT_SUITSTORE,
))

/// Item variables that are bookkeeping, references or rebuilt by Initialize(). Everything else
/// that is a plain value and differs from the type's default is kept, so a carried tool keeps
/// its charge, an ID its access and a weapon its attachments.
GLOBAL_LIST_INIT(checkpoint_player_item_skip_vars, list(
	"loc", "x", "y", "z", "type", "parent_type", "contents", "vars", "tag",
	"overlays", "underlays", "vis_contents", "vis_locs", "screen_loc", "screen_x", "screen_y",
	"transform", "filters", "particles", "image", "verbs", "cursor", "client", "ckey", "key",
	"mind", "orbiters", "spawned_in", "data", "atom_storage", "reagents",
	"flags", "flags_1", "datum_flags", "item_flags", "layer", "plane",
	"pixel_step_size", "animate_movement", "override", "base_pixel_x", "base_pixel_y",
	"spatial_grid_key", "appearance_power_state",
))

/// Item variables that point at a direct child and must be restored with it. The PDA card
/// slot is the common one: without this pointer the card is inside the PDA but unusable.
GLOBAL_LIST_INIT(checkpoint_player_item_slot_vars, list(
	"computer_id_slot",
	"inserted_disk",
))

/// Ship data for bodies waiting on a restore. Written by launch(), read by the join path.
/obj/structure/overmap/ship
	var/list/saved_player_bodies = list()

/// Captures every living crew member standing inside the hull into this snapshot.
/datum/ship_checkpoint/proc/capture_players(obj/structure/overmap/ship/ship)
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
	for(var/mob/player as anything in GLOB.player_list)
		if(!ishuman(player))
			continue
		var/mob/living/carbon/human/human = player
		if(QDELETED(human) || !human.ckey || human.stat == DEAD || !human.dna)
			continue
		if(!(get_area(human) in areas))
			continue
		var/list/entry = capture_player_body(human)
		if(!entry)
			continue
		var/turf/spot = get_turf(human)
		if(spot && spot.z == ship.shuttle.z)
			entry["x"] = spot.x - min_x + 1
			entry["y"] = spot.y - min_y + 1
			entry["dir"] = human.dir
		players += list(entry)

/datum/ship_checkpoint/proc/capture_player_body(mob/living/carbon/human/human)
	if(QDELETED(human) || !human.dna)
		return null
	var/list/data = list(
		"ckey" = ckey(human.ckey),
		"name" = human.name,
		"real_name" = human.real_name,
		"gender" = human.gender,
		"age" = human.age,
		"physique" = human.physique,
		"hair_color" = human.hair_color,
		"hairstyle" = human.hairstyle,
		"facial_hair_color" = human.facial_hair_color,
		"facial_hairstyle" = human.facial_hairstyle,
		"eye_color_left" = human.eye_color_left,
		"eye_color_right" = human.eye_color_right,
		"eye_color_heterochromatic" = human.eye_color_heterochromatic,
		"skin_tone" = human.skin_tone,
		"lip_style" = human.lip_style,
		"lip_color" = human.lip_color,
		"underwear" = human.underwear,
		"undershirt" = human.undershirt,
		"socks" = human.socks,
		"backpack" = human.backpack,
		"jumpsuit_style" = human.jumpsuit_style,
		"blood_volume" = human.blood_volume,
		"nutrition" = human.nutrition,
		"account_id" = human.account_id,
		"dna" = capture_player_dna(human),
		"bodyparts" = capture_player_bodyparts(human),
		"organs" = capture_player_organs(human),
		"quirks" = capture_player_quirks(human),
		"implants" = capture_player_implants(human),
		"equipment" = capture_player_equipment(human),
		"held" = capture_player_held(human),
	)
	var/list/reagents_data = capture_reagents(human)
	if(reagents_data)
		data["reagents"] = reagents_data
	if(human.mind?.assigned_role)
		data["job"] = "[human.mind.assigned_role.type]"
	return data

/datum/ship_checkpoint/proc/capture_player_dna(mob/living/carbon/human/human)
	var/datum/dna/dna = human.dna
	if(!dna)
		return null
	var/list/features = list()
	for(var/key in dna.features)
		var/value = dna.features[key]
		if(isnum(value) || istext(value))
			features += list(list("key" = "[key]", "value" = value))
	var/list/mutations = list()
	for(var/datum/mutation/mutation as anything in dna.mutations)
		mutations += list(list("type" = "[mutation.type]", "sources" = mutation.sources))
	return list(
		"unique_enzymes" = dna.unique_enzymes,
		"unique_identity" = dna.unique_identity,
		"unique_features" = dna.unique_features,
		"blood_type" = dna.blood_type?.id,
		"species" = "[dna.species?.type]",
		"features" = features,
		"real_name" = dna.real_name,
		"mutation_index" = dna.mutation_index?.Copy(),
		"default_mutation_genes" = dna.default_mutation_genes?.Copy(),
		"stability" = dna.stability,
		"scrambled" = dna.scrambled,
		"mutations" = mutations,
	)

/datum/ship_checkpoint/proc/capture_player_bodyparts(mob/living/carbon/human/human)
	var/list/parts = list()
	for(var/obj/item/bodypart/part as anything in human.bodyparts)
		parts += list(list(
			"zone" = "[part.body_zone]",
			"type" = "[part.type]",
			"brute" = part.brute_dam,
			"burn" = part.burn_dam,
			"disabled" = part.bodypart_disabled,
			"flags" = part.bodypart_flags,
			"limb_id" = "[part.limb_id]",
			"is_husked" = part.is_husked,
		))
	return parts

/datum/ship_checkpoint/proc/capture_player_organs(mob/living/carbon/human/human)
	var/list/organs_data = list()
	for(var/obj/item/organ/organ as anything in human.organs)
		var/list/entry = list(
			"type" = "[organ.type]",
			"slot" = "[organ.slot]",
			"damage" = organ.damage,
			"flags" = organ.organ_flags,
		)
		var/datum/component/cyberware/cyberware = organ.GetComponent(/datum/component/cyberware)
		if(cyberware)
			entry["cyberware"] = list(
				"load" = cyberware.chrome_load,
				"tier" = cyberware.tier,
				"capacity" = cyberware.capacity_bonus,
			)
		organs_data += list(entry)
	return organs_data

/datum/ship_checkpoint/proc/capture_player_quirks(mob/living/carbon/human/human)
	var/list/quirks_data = list()
	if(length(human.quirks))
		for(var/datum/quirk/quirk as anything in human.quirks)
			quirks_data += "[quirk.type]"
	return quirks_data

/datum/ship_checkpoint/proc/capture_player_implants(mob/living/carbon/human/human)
	var/list/implants_data = list()
	if(length(human.implants))
		for(var/obj/item/implant/implant as anything in human.implants)
			var/list/node = capture_player_item(implant)
			if(node)
				implants_data += list(node)
	return implants_data

/datum/ship_checkpoint/proc/capture_player_equipment(mob/living/carbon/human/human)
	var/list/equipment = list()
	for(var/slot_var in GLOB.checkpoint_player_slots)
		var/obj/item/item = human.vars[slot_var]
		if(!istype(item))
			continue
		var/list/node = capture_player_item(item)
		if(node)
			equipment += list(list("slot" = slot_var, "item" = node))
	return equipment

/datum/ship_checkpoint/proc/capture_player_held(mob/living/carbon/human/human)
	var/list/held = list()
	for(var/index in 1 to length(human.held_items))
		var/obj/item/item = human.held_items[index]
		if(!istype(item))
			continue
		var/list/node = capture_player_item(item)
		if(node)
			held += list(list("index" = index, "item" = node))
	return held

/// One item and everything inside it. Reagents travel beside the variables.
/datum/ship_checkpoint/proc/capture_player_item(obj/item/item)
	if(QDELETED(item))
		return null
	var/list/node = list(
		"type" = "[item.type]",
		"vars" = capture_player_item_vars(item),
	)
	var/list/reagents_data = capture_reagents(item)
	if(reagents_data)
		node["reagents"] = reagents_data
	var/list/children = list()
	for(var/atom/movable/thing as anything in item.contents)
		if(!istype(thing, /obj/item))
			continue
		var/obj/item/child = thing
		var/list/child_node = capture_player_item(child)
		if(child_node)
			for(var/slot_var in GLOB.checkpoint_player_item_slot_vars)
				if((slot_var in item.vars) && item.vars[slot_var] == child)
					child_node["slot"] = slot_var
			children += list(child_node)
	if(length(children))
		node["items"] = children
	return node

/datum/ship_checkpoint/proc/capture_player_item_vars(obj/item/item)
	var/list/entries = list()
	var/list/item_vars = item.vars
	for(var/key in item_vars)
		if(key in GLOB.checkpoint_player_item_skip_vars)
			continue
		var/value = item_vars[key]
		if(isnum(value) || istext(value))
			if(value == initial(item_vars[key]))
				continue
			entries += list(list("key" = "[key]", "value" = value))
		else if(ispath(value))
			if(value == initial(item_vars[key]))
				continue
			entries += list(list("key" = "[key]", "value" = "[value]", "path" = TRUE))
		else if(islist(value) && length(value))
			// Only indexed lists of plain values: an access list, a filter setting. Assoc lists
			// (armor, component data) are rebuilt by their item's own Initialize if needed.
			var/list/plain = list()
			var/plain_ok = TRUE
			for(var/index in 1 to length(value))
				var/entry = value[index]
				if(isnull(entry) || !(isnum(entry) || istext(entry) || ispath(entry)))
					plain_ok = FALSE
					break
				if(ispath(entry))
					plain += "[entry]"
				else
					plain += entry
			if(plain_ok && length(plain) == length(value))
				entries += list(list("key" = "[key]", "value" = plain))
	return entries

/// Rebuilds one item tree. Reagents, variables and children are applied in that order.
/proc/restore_player_item(list/node, atom/location)
	if(!islist(node))
		return null
	var/item_type = text2path("[node["type"]]")
	if(!ispath(item_type, /obj/item))
		return null
	var/obj/item/item = new item_type(location)
	var/list/entries = node["vars"]
	if(islist(entries))
		for(var/list/entry as anything in entries)
			var/key = entry["key"]
			if(!istext(key) || !(key in item.vars))
				continue
			var/value = entry["value"]
			if(entry["path"] && istext(value))
				value = text2path(value)
			item.vars[key] = value
	var/list/reagent_data = node["reagents"]
	if(islist(reagent_data) && item.reagents)
		item.reagents.clear_reagents()
		for(var/list/reagent_entry as anything in reagent_data)
			var/reagent_type = text2path("[reagent_entry["type"]]")
			var/volume = reagent_entry["volume"]
			if(ispath(reagent_type, /datum/reagent) && isnum(volume) && volume > 0)
				item.reagents.add_reagent(reagent_type, volume)
	var/list/children = node["items"]
	if(islist(children))
		for(var/list/child_node as anything in children)
			var/obj/item/child = restore_player_item(child_node, item)
			if(!child)
				continue
			var/slot_name = child_node["slot"]
			if(istext(slot_name) && slot_name == "computer_id_slot" && istype(item, /obj/item/modular_computer) && istype(child, /obj/item/card/id))
				item.InsertID(child)
				continue
			var/placed = FALSE
			if(item.atom_storage)
				placed = item.atom_storage.attempt_insert(child, null, TRUE)
			if(!placed)
				child.forceMove(item)
			if(istext(slot_name) && (slot_name in item.vars))
				item.vars[slot_name] = child
	// Older saves have the card in the PDA's contents but no slot marker (and no pointer).
	// Register the card so the PDA actually shows and uses it.
	if(istype(item, /obj/item/modular_computer))
		var/obj/item/modular_computer/computer = item
		if(!computer.computer_id_slot)
			for(var/atom/movable/thing as anything in item.contents)
				if(!istype(thing, /obj/item/card/id))
					continue
				var/obj/item/card/id/card = thing
				computer.InsertID(card)
				break
	return item

/// Hands one saved body to the fresh human that just joined. The entry is used once.
/proc/checkpoint_apply_saved_player(mob/living/carbon/human/human, obj/structure/overmap/ship/ship, ckey_override = null)
	if(QDELETED(human) || !ship)
		return FALSE
	var/list/bodies = ship.saved_player_bodies
	if(!islist(bodies) || !length(bodies))
		return FALSE
	// AttemptSpawnOnShip calls this before the client owns the new mob, so ckey may still be null.
	var/player_ckey = ckey(human.ckey || ckey_override || human.mind?.key)
	if(!player_ckey)
		return FALSE
	for(var/list/entry as anything in bodies)
		if(!islist(entry) || entry["ckey"] != player_ckey)
			continue
		bodies -= list(entry)
		if(!apply_saved_player_body(human, entry))
			return FALSE
		checkpoint_place_saved_player(human, ship, entry)
		return TRUE
	return FALSE

/// Puts the joined player back where they stood on the source hull. Coordinates are stored
/// relative to the docking port, like the contents tree, so they survive the hull moving.
/proc/checkpoint_place_saved_player(mob/living/carbon/human/human, obj/structure/overmap/ship/ship, list/entry)
	if(QDELETED(human) || !ship?.shuttle || !isnum(entry["x"]) || !isnum(entry["y"]))
		return
	var/list/coords = ship.shuttle.return_coords()
	if(!islist(coords) || length(coords) < 4)
		return
	var/turf/destination = locate(
		min(coords[1], coords[3]) + entry["x"] - 1,
		min(coords[2], coords[4]) + entry["y"] - 1,
		ship.shuttle.z,
	)
	if(!destination || istype(destination, /turf/closed))
		return
	if(!(get_area(destination) in ship.shuttle.shuttle_areas))
		return
	if(human.loc != destination)
		human.forceMove(destination)
	if(isnum(entry["dir"]))
		human.dir = entry["dir"]

/proc/apply_saved_player_body(mob/living/carbon/human/human, list/data)
	if(QDELETED(human) || !islist(data) || !human.dna)
		return FALSE
	apply_saved_player_dna(human, data["dna"])
	apply_saved_player_appearance(human, data)
	apply_saved_player_bodyparts(human, data["bodyparts"])
	apply_saved_player_organs(human, data["organs"])
	apply_saved_player_quirks(human, data["quirks"])
	apply_saved_player_equipment(human, data["equipment"], data["held"])
	apply_saved_player_implants(human, data["implants"])
	if(isnum(data["blood_volume"]))
		human.blood_volume = data["blood_volume"]
	if(isnum(data["nutrition"]))
		human.nutrition = data["nutrition"]
	if(istext(data["account_id"]))
		human.account_id = data["account_id"]
	var/list/reagents_data = data["reagents"]
	if(islist(reagents_data) && human.reagents)
		human.reagents.clear_reagents()
		for(var/list/entry as anything in reagents_data)
			var/reagent_type = text2path("[entry["type"]]")
			var/volume = entry["volume"]
			if(ispath(reagent_type, /datum/reagent) && isnum(volume) && volume > 0)
				human.reagents.add_reagent(reagent_type, volume)
	human.updatehealth()
	human.update_body()
	human.update_hair()
	human.update_ID_card()
	return TRUE

/proc/apply_saved_player_dna(mob/living/carbon/human/human, list/data)
	if(!islist(data) || !human.dna)
		return
	var/datum/dna/dna = human.dna
	if(istext(data["species"]))
		var/species_type = text2path(data["species"])
		if(ispath(species_type, /datum/species) && dna.species?.type != species_type)
			human.set_species(species_type, FALSE)
	if(istext(data["blood_type"]))
		var/datum/blood_type/blood = get_blood_type(data["blood_type"])
		if(blood)
			human.set_blood_type(blood)
	dna.unique_enzymes = data["unique_enzymes"]
	dna.unique_identity = data["unique_identity"]
	dna.unique_features = data["unique_features"]
	dna.real_name = data["real_name"]
	dna.stability = data["stability"]
	dna.scrambled = data["scrambled"]
	if(islist(data["features"]))
		dna.features = list()
		for(var/list/entry as anything in data["features"])
			if(istext(entry["key"]))
				dna.features[entry["key"]] = entry["value"]
	if(islist(data["mutation_index"]))
		dna.mutation_index = data["mutation_index"].Copy()
	if(islist(data["default_mutation_genes"]))
		dna.default_mutation_genes = data["default_mutation_genes"].Copy()
	dna.remove_all_mutations()
	if(islist(data["mutations"]))
		for(var/list/entry as anything in data["mutations"])
			var/mutation_type = text2path("[entry["type"]]")
			if(ispath(mutation_type, /datum/mutation) && isnum(entry["sources"]) && entry["sources"])
				dna.add_mutation(mutation_type, entry["sources"])

/proc/apply_saved_player_appearance(mob/living/carbon/human/human, list/data)
	if(istext(data["name"]))
		human.name = data["name"]
	if(istext(data["real_name"]))
		human.real_name = data["real_name"]
	if(human.mind && istext(human.real_name))
		human.mind.name = human.real_name
	if(!isnull(data["gender"]))
		human.gender = data["gender"]
	if(isnum(data["age"]))
		human.age = data["age"]
	human.physique = data["physique"] || human.physique
	human.hair_color = data["hair_color"] || human.hair_color
	human.hairstyle = data["hairstyle"] || human.hairstyle
	human.facial_hair_color = data["facial_hair_color"] || human.facial_hair_color
	human.facial_hairstyle = data["facial_hairstyle"] || human.facial_hairstyle
	human.eye_color_left = data["eye_color_left"] || human.eye_color_left
	human.eye_color_right = data["eye_color_right"] || human.eye_color_right
	human.eye_color_heterochromatic = !!data["eye_color_heterochromatic"]
	human.skin_tone = data["skin_tone"] || human.skin_tone
	human.lip_style = data["lip_style"]
	human.lip_color = data["lip_color"] || human.lip_color
	human.underwear = data["underwear"] || human.underwear
	human.undershirt = data["undershirt"] || human.undershirt
	human.socks = data["socks"] || human.socks
	human.backpack = data["backpack"] || human.backpack
	human.jumpsuit_style = data["jumpsuit_style"] || human.jumpsuit_style

/proc/apply_saved_player_bodyparts(mob/living/carbon/human/human, list/parts)
	if(!islist(parts))
		return
	var/list/saved_by_zone = list()
	for(var/list/entry as anything in parts)
		if(istext(entry["zone"]))
			saved_by_zone[entry["zone"]] = entry
	// Limbs the crew lost stay lost. Chest and head are never dropped: a human without them
	// would not survive the rest of the restore.
	for(var/obj/item/bodypart/part as anything in human.bodyparts.Copy())
		if(saved_by_zone[part.body_zone])
			continue
		if(part.body_zone == BODY_ZONE_CHEST || part.body_zone == BODY_ZONE_HEAD)
			continue
		part.drop_limb(TRUE, FALSE, FALSE)
		qdel(part)
	for(var/zone in saved_by_zone)
		var/list/entry = saved_by_zone[zone]
		var/part_type = text2path("[entry["type"]]")
		if(!ispath(part_type, /obj/item/bodypart))
			continue
		var/obj/item/bodypart/part = human.get_bodypart(zone)
		if(part && part.type != part_type && zone != BODY_ZONE_CHEST && zone != BODY_ZONE_HEAD)
			part.drop_limb(TRUE, FALSE, FALSE)
			qdel(part)
			part = null
		if(!part)
			part = new part_type()
			if(!part.try_attach_limb(human, TRUE, TRUE))
				qdel(part)
				continue
		if(isnum(entry["brute"]))
			part.brute_dam = entry["brute"]
		if(isnum(entry["burn"]))
			part.burn_dam = entry["burn"]
		part.bodypart_disabled = !!entry["disabled"]
		if(isnum(entry["flags"]))
			part.bodypart_flags = entry["flags"]
		if(istext(entry["limb_id"]))
			part.limb_id = entry["limb_id"]
		part.is_husked = !!entry["is_husked"]

/proc/apply_saved_player_organs(mob/living/carbon/human/human, list/organs_data)
	if(!islist(organs_data))
		return
	var/list/saved = list()
	for(var/list/entry as anything in organs_data)
		var/key = istext(entry["slot"]) ? entry["slot"] : "[entry["type"]]"
		saved[key] = entry
	var/list/seen = list()
	for(var/obj/item/organ/organ as anything in human.organs.Copy())
		var/key = istext(organ.slot) ? organ.slot : "[organ.type]"
		var/list/entry = saved[key]
		if(!entry || entry["type"] != "[organ.type]")
			if(organ.owner == human)
				organ.Remove(human, TRUE)
			qdel(organ)
			continue
		apply_saved_organ_state(organ, entry)
		seen[key] = TRUE
	for(var/key in saved)
		if(seen[key])
			continue
		var/list/entry = saved[key]
		var/organ_type = text2path("[entry["type"]]")
		if(!ispath(organ_type, /obj/item/organ))
			continue
		var/obj/item/organ/organ = new organ_type()
		apply_saved_organ_cyberware(organ, entry)
		if(!organ.Insert(human, TRUE))
			qdel(organ)
			continue
		apply_saved_organ_state(organ, entry)

/proc/apply_saved_organ_state(obj/item/organ/organ, list/entry)
	if(isnum(entry["damage"]))
		organ.damage = entry["damage"]
	if(isnum(entry["flags"]))
		organ.organ_flags = entry["flags"]
	apply_saved_organ_cyberware(organ, entry)

/proc/apply_saved_organ_cyberware(obj/item/organ/organ, list/entry)
	var/list/cyberware_data = entry["cyberware"]
	if(!islist(cyberware_data))
		return
	var/datum/component/cyberware/cyberware = organ.GetComponent(/datum/component/cyberware)
	if(!cyberware)
		return
	if(isnum(cyberware_data["load"]))
		cyberware.chrome_load = cyberware_data["load"]
	if(isnum(cyberware_data["tier"]))
		cyberware.tier = cyberware_data["tier"]
	if(isnum(cyberware_data["capacity"]))
		cyberware.capacity_bonus = cyberware_data["capacity"]

/proc/apply_saved_player_quirks(mob/living/carbon/human/human, list/quirks_data)
	if(length(human.quirks))
		for(var/datum/quirk/quirk as anything in human.quirks.Copy())
			human.remove_quirk(quirk.type)
	if(!islist(quirks_data))
		return
	for(var/quirk_text in quirks_data)
		var/quirk_type = text2path("[quirk_text]")
		if(ispath(quirk_type, /datum/quirk))
			human.add_quirk(quirk_type, human.client, TRUE, FALSE)

/proc/apply_saved_player_implants(mob/living/carbon/human/human, list/implants_data)
	if(length(human.implants))
		for(var/obj/item/implant/implant as anything in human.implants.Copy())
			if(QDELETED(implant))
				continue
			implant.removed(human, TRUE, TRUE)
			qdel(implant)
	human.implants = list()
	if(!islist(implants_data))
		return
	for(var/list/node as anything in implants_data)
		var/obj/item/implant/implant = restore_player_item(node, human)
		if(!istype(implant))
			if(implant)
				qdel(implant)
			continue
		if(!implant.implant(human, null, TRUE, TRUE))
			qdel(implant)

/proc/apply_saved_player_equipment(mob/living/carbon/human/human, list/equipment, list/held)
	// Remove what the fresh spawn put on; the saved loadout replaces it whole. Empty pocket and
	// suit-storage slots first: unequipping the uniform or suit while they are still set drops
	// their contents on the floor. Containers are emptied before they are deleted too.
	for(var/pocket_var in list("l_store", "r_store", "s_store"))
		var/obj/item/pocket_item = human.vars[pocket_var]
		if(istype(pocket_item))
			checkpoint_delete_item_tree(pocket_item)
		human.vars[pocket_var] = null
	for(var/slot_var in GLOB.checkpoint_player_slots)
		var/obj/item/existing = human.vars[slot_var]
		if(istype(existing))
			checkpoint_delete_item_tree(existing)
		human.vars[slot_var] = null
	for(var/index in 1 to length(human.held_items))
		var/obj/item/existing = human.held_items[index]
		if(istype(existing))
			checkpoint_delete_item_tree(existing)
		human.held_items[index] = null
	for(var/atom/movable/thing as anything in human.contents.Copy())
		if(QDELETED(thing))
			continue
		if(istype(thing, /obj/item/bodypart) || istype(thing, /obj/item/organ))
			continue
		if(istype(thing, /obj/item))
			checkpoint_delete_item_tree(thing)
		else
			qdel(thing)
	human.implants = list()
	human.internal = null
	human.external = null
	human.handcuffed = null
	human.legcuffed = null
	if(islist(equipment))
		// Uniform first: an ID, belt or pocket item cannot be equipped on a bare human, and a
		// suit is needed before suit storage. The rest follow in slot order.
		var/list/by_slot = list()
		for(var/list/entry as anything in equipment)
			if(istext(entry["slot"]))
				by_slot[entry["slot"]] = entry
		for(var/slot_var in list("w_uniform", "wear_suit", "back", "wear_mask", "head", "wear_neck", "gloves", "shoes", "glasses", "ears", "wear_id", "belt", "l_store", "r_store", "s_store"))
			var/list/entry = by_slot[slot_var]
			if(!islist(entry))
				continue
			by_slot -= slot_var
			restore_saved_equipment_entry(human, entry)
		for(var/slot_var in by_slot)
			restore_saved_equipment_entry(human, by_slot[slot_var])
	if(islist(held))
		for(var/list/entry as anything in held)
			var/index = entry["index"]
			if(!isnum(index) || index < 1 || index > length(human.held_items))
				continue
			var/obj/item/item = restore_player_item(entry["item"], human)
			if(item)
				human.put_in_hand(item, index, TRUE)

/// Deletes an item and its contents without giving a container a chance to dump them on the
/// floor first. Used for the fresh spawn's loadout, which must vanish completely.
/proc/checkpoint_delete_item_tree(obj/item/item)
	if(QDELETED(item))
		return
	for(var/atom/movable/thing as anything in item.contents.Copy())
		if(QDELETED(thing) || ismob(thing))
			continue
		if(istype(thing, /obj/item/bodypart) || istype(thing, /obj/item/organ))
			continue
		if(istype(thing, /obj/item))
			checkpoint_delete_item_tree(thing)
		else
			qdel(thing)
	qdel(item)

/proc/restore_saved_equipment_entry(mob/living/carbon/human/human, list/entry)
	var/slot_var = entry["slot"]
	var/slot_id = GLOB.checkpoint_player_slots[slot_var]
	if(!slot_id)
		return
	var/obj/item/item = restore_player_item(entry["item"], human)
	if(!item)
		return
	if(!human.equip_to_slot_if_possible(item, slot_id, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE))
		var/turf/fallback = get_turf(human)
		if(fallback)
			item.forceMove(fallback)
