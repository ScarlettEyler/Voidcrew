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
	"_datum_components", "_listen_lookup", "_signal_procs", "_status_traits",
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

/// Captures every living crew member standing inside the hull into this snapshot, and the
/// save owner wherever they are: a captain who stepped onto a planet must not lose their body
/// just because the planet is regenerated with the next round.
/datum/ship_checkpoint/proc/capture_players(obj/structure/overmap/ship/ship, owner_ckey)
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
		var/in_hull = (get_area(human) in areas)
		if(!in_hull && !(owner_ckey && ckey(human.ckey) == ckey(owner_ckey)))
			continue
		var/list/entry = capture_player_body(human)
		if(!entry)
			continue
		if(!in_hull)
			entry["away"] = TRUE
		var/turf/spot = get_turf(human)
		if(in_hull && spot && spot.z == ship.shuttle.z)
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
		"mind" = capture_player_mind(human.mind),
		"status_effects" = capture_player_status_effects(human),
		"brain_traumas" = capture_player_brain_traumas(human),
		"restraints" = capture_player_restraints(human),
		"internals" = capture_player_internals(human),
	)
	var/list/reagents_data = capture_reagents(human)
	if(reagents_data)
		data["reagents"] = reagents_data
	if(human.mind?.assigned_role)
		data["job"] = "[human.mind.assigned_role.type]"
	if(human.account_id)
		var/datum/bank_account/personal = SSeconomy.bank_accounts_by_id["[human.account_id]"]
		if(personal)
			capture_checkpoint_account(personal)
	var/datum/bank_account/active_account = human.get_bank_account()
	if(active_account)
		var/account_key = capture_checkpoint_account(active_account)
		if(account_key)
			data["bank_key"] = account_key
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
			"wounds" = capture_player_wounds(part),
			"scars" = capture_player_scars(part),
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
	if(QDELETED(item) || (item.flags_1 & HOLOGRAM_1))
		return null
	var/list/node = list(
		"type" = "[item.type]",
		"vars" = capture_player_item_vars(item),
	)
	var/list/reagents_data = capture_reagents(item)
	if(reagents_data)
		node["reagents"] = reagents_data
	var/list/resources = checkpoint_capture_material_resources(item)
	if(!isnull(resources))
		node["resources"] = resources
	if(preserve_fixtures)
		var/list/energy = capture_atom_energy(item)
		if(!isnull(energy))
			node["energy"] = energy
		var/list/gas = capture_atom_gas(item)
		if(!isnull(gas))
			node["gas"] = gas
	if(istype(item, /obj/item/card/id))
		var/obj/item/card/id/card = item
		var/account_key = capture_checkpoint_card_account(card)
		if(account_key)
			node["account"] = account_key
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
			for(var/ref_var in item.vars)
				if(ref_var in GLOB.checkpoint_player_item_skip_vars)
					continue
				var/ref_value = item.vars[ref_var]
				if(isobj(ref_value))
					if(ref_value == child)
						remember_holder_ref(child_node, ref_var, FALSE)
				else if(islist(ref_value))
					if(child in ref_value)
						remember_holder_ref(child_node, ref_var, TRUE)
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
			var/list/path_positions = list()
			var/plain_ok = TRUE
			for(var/index in 1 to length(value))
				var/entry = value[index]
				if(isnull(entry) || !(isnum(entry) || istext(entry) || ispath(entry)))
					plain_ok = FALSE
					break
				if(ispath(entry))
					plain += "[entry]"
					path_positions += index
				else
					plain += entry
			if(plain_ok && length(plain) == length(value))
				var/list/variable_entry = list("key" = "[key]", "value" = plain)
				// Lists of type paths (for example a magazine's stored_ammo while it holds
				// starting rounds) must come back as paths, not text. Without this marker
				// the restored magazine kept strings and its Destroy tried to qdel them.
				if(length(path_positions))
					variable_entry["path_positions"] = path_positions
				entries += list(variable_entry)
	return entries

/// Rebuilds one item tree. Reagents, variables and children are applied in that order.
/proc/restore_player_item(list/node, atom/location)
	if(!islist(node))
		return null
	var/item_type = text2path("[node["type"]]")
	if(!ispath(item_type, /obj/item))
		return null
	var/obj/item/item = new item_type(location)
	restore_player_item_into(item, node)
	return item

/// Applies a saved item node to an item that already exists. A fresh item may have stocked
/// itself on creation (a boxed kit, a gun's firing pin, magazine and chambered round); those
/// children are reused when the saved tree names the same type, so their parent pointers stay
/// intact. Anything the saved tree does not mention is deleted afterwards.
/proc/restore_player_item_into(obj/item/item, list/node)
	var/list/entries = node["vars"]
	if(islist(entries))
		for(var/list/entry as anything in entries)
			var/key = entry["key"]
			if(!istext(key) || !(key in item.vars))
				continue
			var/value = entry["value"]
			if(entry["path"] && istext(value))
				value = text2path(value)
			if(islist(value))
				var/list/path_positions = entry["path_positions"]
				if(islist(path_positions))
					for(var/position in path_positions)
						if(!isnum(position) || position < 1 || position > length(value))
							continue
						var/list_value = value[position]
						if(!istext(list_value))
							continue
						var/list_path = text2path(list_value)
						if(ispath(list_path))
							value[position] = list_path
			item.vars[key] = value
	var/list/reagent_data = node["reagents"]
	if(islist(reagent_data) && item.reagents)
		item.reagents.clear_reagents()
		for(var/list/reagent_entry as anything in reagent_data)
			var/reagent_type = text2path("[reagent_entry["type"]]")
			var/volume = reagent_entry["volume"]
			if(ispath(reagent_type, /datum/reagent) && isnum(volume) && volume > 0)
				item.reagents.add_reagent(reagent_type, volume)
	checkpoint_restore_material_resources(item, node["resources"])
	checkpoint_restore_card_account(item, node)
	if(islist(node["energy"]))
		restore_atom_energy(item, node["energy"])
	if(islist(node["gas"]))
		restore_atom_gas(item, node["gas"])
	var/list/original_items = list()
	var/list/original_removals = list()
	for(var/atom/movable/original_thing as anything in item.contents.Copy())
		if(QDELETED(original_thing) || ismob(original_thing))
			continue
		if(istype(original_thing, /obj/item/bodypart) || istype(original_thing, /obj/item/organ))
			continue
		if(istype(original_thing, /obj/item))
			original_items += original_thing
		else
			original_removals += original_thing
	for(var/atom/movable/removed_thing as anything in original_removals)
		qdel(removed_thing)
	var/list/children = node["items"]
	if(islist(children))
		for(var/list/child_node as anything in children)
			var/child_type = text2path("[child_node["type"]]")
			if(!ispath(child_type, /obj/item))
				continue
			var/obj/item/child
			for(var/obj/item/candidate as anything in original_items)
				if(candidate.type == child_type)
					child = candidate
					original_items -= candidate
					break
			if(!child)
				child = new child_type(item)
			restore_player_item_into(child, child_node)
			var/slot_name = child_node["slot"]
			if(istext(slot_name) && slot_name == "computer_id_slot" && istype(item, /obj/item/modular_computer) && istype(child, /obj/item/card/id))
				var/obj/item/modular_computer/computer = item
				var/obj/item/card/id/card = child
				computer.InsertID(card)
				continue
			var/placed = FALSE
			if(item.atom_storage)
				placed = item.atom_storage.attempt_insert(child, null, TRUE)
			if(!placed && child.loc != item)
				child.forceMove(item)
			if(istext(slot_name) && (slot_name in item.vars))
				item.vars[slot_name] = child
			var/list/single_refs = child_node["slots"]
			if(islist(single_refs))
				for(var/ref_name in single_refs)
					if(!istext(ref_name) || (ref_name in GLOB.checkpoint_player_item_skip_vars) || !(ref_name in item.vars))
						continue
					item.vars[ref_name] = child
			var/list/list_refs = child_node["list_slots"]
			if(islist(list_refs))
				for(var/list_ref_name in list_refs)
					if(!istext(list_ref_name) || (list_ref_name in GLOB.checkpoint_player_item_skip_vars) || !(list_ref_name in item.vars))
						continue
					var/list/current_list = item.vars[list_ref_name]
					if(!islist(current_list))
						current_list = list()
						item.vars[list_ref_name] = current_list
					if(!(child in current_list))
						current_list += child
	for(var/obj/item/leftover as anything in original_items)
		if(!QDELETED(leftover) && leftover.loc == item)
			checkpoint_delete_item_tree(leftover)
	// Older saves have the card in the PDA's contents but no slot marker (and no pointer).
	// Register the card so the PDA actually shows and uses it.
	if(istype(item, /obj/item/modular_computer))
		var/obj/item/modular_computer/pda = item
		if(!pda.computer_id_slot)
			for(var/atom/movable/thing as anything in item.contents)
				if(!istype(thing, /obj/item/card/id))
					continue
				var/obj/item/card/id/stored_card = thing
				pda.InsertID(stored_card)
				break
	restore_missing_holder_links(item)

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
		var/datum/bank_account/fresh_account
		if(human.account_id)
			fresh_account = SSeconomy.bank_accounts_by_id["[human.account_id]"]
		if(!apply_saved_player_body(human, entry))
			return FALSE
		// The role outfit created a new personal account for the fresh body. The restored
		// identity keeps its saved account instead; an orphan starting balance must not linger.
		if(fresh_account && !QDELETED(fresh_account) && fresh_account != ship.ship_account && fresh_account.account_id != entry["account_id"])
			qdel(fresh_account)
		var/account_key = entry["bank_key"]
		if(istext(account_key))
			var/datum/weakref/account_ref = GLOB.checkpoint_restored_accounts[account_key]
			var/datum/bank_account/active_account = account_ref?.resolve()
			if(!QDELETED(active_account) && active_account.account_id)
				human.account_id = active_account.account_id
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
	apply_saved_player_mind(human, data["mind"])
	apply_saved_player_status_effects(human, data["status_effects"])
	apply_saved_player_brain_traumas(human, data["brain_traumas"])
	apply_saved_player_restraints(human, data["restraints"])
	apply_saved_player_internals(human, data["internals"])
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
	// Removing the monkification mutation would humanize a monkey while it is still alive.
	var/old_stat = human.stat
	human.stat = DEAD
	dna.remove_all_mutations()
	human.stat = old_stat
	if(islist(data["mutations"]))
		for(var/list/entry as anything in data["mutations"])
			var/mutation_type = text2path("[entry["type"]]")
			var/mutation_sources = entry["sources"]
			if(ispath(mutation_type, /datum/mutation) && mutation_sources && (isnum(mutation_sources) || islist(mutation_sources)))
				dna.add_mutation(mutation_type, mutation_sources)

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
		apply_saved_player_wounds(part, entry["wounds"])
		apply_saved_player_scars(part, entry["scars"])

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
/// Active status effects: type and how long they have left.
/datum/ship_checkpoint/proc/capture_player_status_effects(mob/living/carbon/human/human)
	var/list/effects = list()
	for(var/datum/status_effect/effect as anything in human.status_effects)
		if(QDELETED(effect))
			continue
		// A wound carries its own status effect, rebuilt together with the wound from its own
		// node. Re-applying it as a plain effect would hand it a duration where it expects the
		// wound, and it would not match the restored wound anyway.
		if(istype(effect, /datum/status_effect/wound))
			continue
		effects += list(list("type" = "[effect.type]", "duration" = effect.duration))
	return effects

/// Brain traumas sitting on the brain organ, with their resilience.
/datum/ship_checkpoint/proc/capture_player_brain_traumas(mob/living/carbon/human/human)
	var/list/traumas = list()
	var/obj/item/organ/brain/brain = human.get_organ_slot(ORGAN_SLOT_BRAIN)
	if(!brain)
		return traumas
	for(var/datum/brain_trauma/trauma as anything in brain.traumas)
		if(QDELETED(trauma))
			continue
		traumas += list(list("type" = "[trauma.type]", "resilience" = trauma.resilience))
	return traumas

/// Cuffs on hands and feet.
/datum/ship_checkpoint/proc/capture_player_restraints(mob/living/carbon/human/human)
	var/list/data = list()
	if(istype(human.handcuffed))
		data["handcuffed"] = capture_player_item(human.handcuffed)
	if(istype(human.legcuffed))
		data["legcuffed"] = capture_player_item(human.legcuffed)
	return data

/// The internals tank strapped on by a mask; the mask itself is an ordinary equipment slot.
/datum/ship_checkpoint/proc/capture_player_internals(mob/living/carbon/human/human)
	var/list/data = list()
	if(istype(human.internal))
		data["internal"] = capture_player_item(human.internal)
	return data

/// Mind-scoped state: skills, addictions, antagonist datums and their objectives.
/datum/ship_checkpoint/proc/capture_player_mind(datum/mind/mind)
	if(QDELETED(mind))
		return null
	var/list/data = list()
	if(mind.assigned_role)
		data["job"] = "[mind.assigned_role.type]"
	var/list/skills = list()
	for(var/skill_type in mind.known_skills)
		var/list/values = mind.known_skills[skill_type]
		if(islist(values) && length(values) >= 2)
			skills += list(list("type" = "[skill_type]", "level" = values[SKILL_LVL], "exp" = values[SKILL_EXP]))
	data["skills"] = skills
	var/list/addiction_points = list()
	for(var/withdrawal_type in mind.addiction_points)
		addiction_points += list(list("type" = "[withdrawal_type]", "points" = mind.addiction_points[withdrawal_type]))
	data["addiction_points"] = addiction_points
	var/list/active_addictions = list()
	for(var/addiction_type in mind.active_addictions)
		active_addictions += list(list("type" = "[addiction_type]", "cycles" = mind.active_addictions[addiction_type]))
	data["active_addictions"] = active_addictions
	var/list/antagonists = list()
	for(var/datum/antagonist/antag as anything in mind.antag_datums)
		var/list/entry = list("type" = "[antag.type]")
		var/list/objectives = list()
		for(var/datum/objective/objective as anything in antag.objectives)
			objectives += list(list(
				"type" = "[objective.type]",
				"explanation" = objective.explanation_text,
				"completed" = objective.completed,
			))
		if(length(objectives))
			entry["objectives"] = objectives
		antagonists += list(entry)
	data["antagonists"] = antagonists
	return data

/// Rebuilds the saved mind state onto the fresh mind: job, skills, addictions, antagonists and
/// their objectives. The mind and its client are the ones the join path just made.
/proc/apply_saved_player_mind(mob/living/carbon/human/human, list/data)
	if(QDELETED(human) || !human.mind || !islist(data))
		return
	var/datum/mind/mind = human.mind
	if(istext(data["job"]))
		var/job_type = text2path(data["job"])
		if(ispath(job_type, /datum/job))
			// A test world or a disabled job has no registered instance; a fresh one still keeps
			// the assignment readable, which is what doors and manifests consult.
			var/datum/job/job_datum = SSjob.get_job_type(job_type)
			if(!istype(job_datum, /datum/job))
				job_datum = new job_type()
			mind.set_assigned_role(job_datum)
	if(islist(data["skills"]))
		for(var/list/entry as anything in data["skills"])
			var/skill_type = text2path("[entry["type"]]")
			if(!ispath(skill_type, /datum/skill))
				continue
			mind.known_skills[skill_type] = list(entry["level"], entry["exp"])
	if(islist(data["addiction_points"]))
		mind.addiction_points = list()
		for(var/list/entry as anything in data["addiction_points"])
			var/withdrawal_type = text2path("[entry["type"]]")
			if(ispath(withdrawal_type, /datum/addiction))
				mind.addiction_points[withdrawal_type] = entry["points"]
	if(islist(data["active_addictions"]))
		mind.active_addictions = list()
		for(var/list/entry as anything in data["active_addictions"])
			var/addiction_type = text2path("[entry["type"]]")
			if(ispath(addiction_type, /datum/addiction))
				mind.active_addictions[addiction_type] = entry["cycles"]
	if(islist(data["antagonists"]))
		for(var/list/entry as anything in data["antagonists"])
			var/antag_type = text2path("[entry["type"]]")
			if(!ispath(antag_type, /datum/antagonist))
				continue
			var/datum/antagonist/antag = mind.add_antag_datum(antag_type)
			if(!antag || !islist(entry["objectives"]))
				continue
			for(var/list/objective_data as anything in entry["objectives"])
				var/objective_type = text2path("[objective_data["type"]]")
				if(!ispath(objective_type, /datum/objective))
					continue
				var/datum/objective/objective = new objective_type()
				objective.owner = mind
				if(istext(objective_data["explanation"]))
					objective.explanation_text = objective_data["explanation"]
				objective.completed = !!objective_data["completed"]
				antag.objectives += objective

/proc/apply_saved_player_status_effects(mob/living/carbon/human/human, list/effects)
	if(QDELETED(human) || !islist(effects))
		return
	for(var/list/entry as anything in effects)
		var/effect_type = text2path("[entry["type"]]")
		if(!ispath(effect_type, /datum/status_effect))
			continue
		var/duration = entry["duration"]
		if(!isnum(duration))
			duration = STATUS_EFFECT_PERMANENT
		human.apply_status_effect(effect_type, duration)

/proc/apply_saved_player_brain_traumas(mob/living/carbon/human/human, list/traumas)
	var/obj/item/organ/brain/brain = human.get_organ_slot(ORGAN_SLOT_BRAIN)
	if(QDELETED(human) || !brain || !islist(traumas))
		return
	for(var/list/entry as anything in traumas)
		var/trauma_type = text2path("[entry["type"]]")
		if(!ispath(trauma_type, /datum/brain_trauma))
			continue
		var/datum/brain_trauma/trauma = new trauma_type()
		var/resilience = entry["resilience"]
		if(!isnum(resilience))
			resilience = null
		brain.gain_trauma(trauma, resilience)

/proc/apply_saved_player_restraints(mob/living/carbon/human/human, list/data)
	if(QDELETED(human) || !islist(data))
		return
	if(islist(data["handcuffed"]))
		var/obj/item/handcuffs = restore_player_item(data["handcuffed"], human)
		if(istype(handcuffs))
			human.handcuffed = handcuffs
	if(islist(data["legcuffed"]))
		var/obj/item/legcuffs = restore_player_item(data["legcuffed"], human)
		if(istype(legcuffs))
			human.legcuffed = legcuffs

/proc/apply_saved_player_internals(mob/living/carbon/human/human, list/data)
	if(QDELETED(human) || !islist(data))
		return
	if(islist(data["internal"]))
		var/obj/item/tank = restore_player_item(data["internal"], human)
		if(istype(tank, /obj/item/tank))
			human.internal = tank
/// Wounds currently on a limb: type and severity.
/datum/ship_checkpoint/proc/capture_player_wounds(obj/item/bodypart/part)
	var/list/wounds_data = list()
	for(var/datum/wound/wound as anything in part.wounds)
		if(QDELETED(wound))
			continue
		wounds_data += list(list("type" = "[wound.type]", "severity" = wound.severity))
	return wounds_data

/// Scars on a limb; they have no subtype, so the description and visibility travel explicitly.
/datum/ship_checkpoint/proc/capture_player_scars(obj/item/bodypart/part)
	var/list/scars_data = list()
	for(var/datum/scar/scar as anything in part.scars)
		if(QDELETED(scar))
			continue
		scars_data += list(list(
			"severity" = scar.severity,
			"description" = scar.description,
			"precise_location" = scar.precise_location,
			"visibility" = scar.visibility,
			"fake" = scar.fake,
		))
	return scars_data

/proc/apply_saved_player_wounds(obj/item/bodypart/part, list/wounds_data)
	if(!islist(wounds_data))
		return
	for(var/list/entry as anything in wounds_data)
		var/wound_type = text2path("[entry["type"]]")
		if(!ispath(wound_type, /datum/wound))
			continue
		var/datum/wound/wound = new wound_type()
		if(isnum(entry["severity"]))
			wound.severity = entry["severity"]
		// The save is authoritative: register the wound directly. apply_wound() runs an
		// eligibility roll for whether such an injury could happen at all right now, which a
		// freshly rebuilt limb or a test dummy fails, and it would silently drop the wound.
		if(part.owner)
			wound.set_victim(part.owner)
		wound.set_limb(part)
		LAZYADD(part.wounds, wound)
		if(wound.victim)
			LAZYADD(wound.victim.all_wounds, wound)
		wound.update_descriptions()
		part.update_wounds()
		if(wound.status_effect_type && wound.victim)
			wound.victim.apply_status_effect(wound.status_effect_type, wound)
		if(wound.victim)
			SEND_SIGNAL(wound.victim, COMSIG_CARBON_GAIN_WOUND, wound, part)
			wound.victim.update_health_hud()

/proc/apply_saved_player_scars(obj/item/bodypart/part, list/scars_data)
	if(!islist(scars_data))
		return
	for(var/list/entry as anything in scars_data)
		var/datum/scar/scar = new /datum/scar()
		scar.limb = part
		scar.victim = part.owner
		if(isnum(entry["severity"]))
			scar.severity = entry["severity"]
		if(istext(entry["description"]))
			scar.description = entry["description"]
		if(istext(entry["precise_location"]))
			scar.precise_location = entry["precise_location"]
		if(isnum(entry["visibility"]))
			scar.visibility = entry["visibility"]
		scar.fake = !!entry["fake"]
		LAZYADD(part.scars, scar)
		if(part.owner)
			LAZYADD(part.owner.all_scars, scar)
