// Round-trip test for the autosaved player body: DNA and appearance, damaged limbs and
// organs, quirks, implants and the equipment they carried.

/obj/item/reagent_containers/cup/beaker/player_test
	name = "player test beaker"

/obj/item/wrench/player_test
	name = "player test wrench"

/datum/status_effect/checkpoint_test
	id = "checkpoint_test"
	duration = 60 SECONDS

/datum/antagonist/checkpoint_test
	name = "Checkpoint Test"

/datum/objective/checkpoint_test
	explanation_text = "Checkpoint objective"

/datum/unit_test/voidcrew_ship_saves_players/Run()
	var/mob/living/carbon/human/consistent/human = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
	TEST_ASSERT_NOTNULL(human.dna, "The test human has no DNA")

	human.name = "Saved Player"
	human.real_name = "Saved Player"
	human.hair_color = "#112233"
	human.hairstyle = "Bedhead"
	human.blood_volume = 400
	human.nutrition = 123
	human.account_id = "checkpoint_account"
	var/original_identity = human.dna.unique_identity
	human.dna.features[FEATURE_MUTANT_COLOR] = "#445566"

	var/obj/item/bodypart/chest = human.get_bodypart(BODY_ZONE_CHEST)
	TEST_ASSERT_NOTNULL(chest, "The test human has no chest")
	chest.brute_dam = 7
	apply_saved_player_wounds(chest, list(list("type" = "/datum/wound/blunt/bone/moderate", "severity" = WOUND_SEVERITY_MODERATE)))
	TEST_ASSERT(length(chest.wounds), "The test wound was not applied")
	var/datum/scar/test_scar = new()
	test_scar.limb = chest
	test_scar.victim = human
	test_scar.severity = WOUND_SEVERITY_MODERATE
	test_scar.description = "test scar"
	test_scar.precise_location = "chest"
	LAZYADD(chest.scars, test_scar)
	LAZYADD(human.all_scars, test_scar)
	var/obj/item/organ/heart = human.get_organ_slot(ORGAN_SLOT_HEART)
	TEST_ASSERT_NOTNULL(heart, "The test human has no heart")
	heart.damage = 12

	var/obj/item/card/id/id_card = new()
	id_card.registered_name = "Saved Player"
	id_card.assignment = "Scientist"
	id_card.access = list("Bridge", "Medbay")
	var/obj/item/modular_computer/pda/pda = new(human)
	TEST_ASSERT(pda.InsertID(id_card), "Could not insert the ID into the PDA")
	var/obj/item/clothing/under/color/grey/uniform = new(human)
	TEST_ASSERT(human.equip_to_slot_if_possible(uniform, ITEM_SLOT_ICLOTHING, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the jumpsuit")
	TEST_ASSERT(human.equip_to_slot_if_possible(pda, ITEM_SLOT_ID, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the PDA")
	var/obj/item/clothing/shoes/clown_shoes/banana_shoes/shoes = new(human)
	shoes.bananium.insert_amount_mat(150, /datum/material/bananium)
	TEST_ASSERT(human.equip_to_slot_if_possible(shoes, ITEM_SLOT_FEET, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the material-holding shoes")

	var/obj/item/storage/backpack/backpack = new(human)
	TEST_ASSERT(human.equip_to_slot_if_possible(backpack, ITEM_SLOT_BACK, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the backpack")
	TEST_ASSERT_NOTNULL(backpack.atom_storage, "The test backpack has no storage")
	var/obj/item/reagent_containers/cup/beaker/player_test/beaker = new()
	beaker.reagents.add_reagent(/datum/reagent/water, 20)
	TEST_ASSERT(backpack.atom_storage.attempt_insert(beaker, null, TRUE), "Could not put the beaker into the backpack")
	var/obj/item/wrench/player_test/backpack_wrench = new()
	TEST_ASSERT(backpack.atom_storage.attempt_insert(backpack_wrench, null, TRUE), "Could not put the wrench into the backpack")

	var/obj/item/pen/pocket_pen = new(human)
	TEST_ASSERT(human.equip_to_slot_if_possible(pocket_pen, ITEM_SLOT_LPOCKET, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not put the pen in a pocket")

	var/obj/item/wrench/player_test/held_wrench = new(human)
	TEST_ASSERT(human.put_in_hand(held_wrench, 1, TRUE), "Could not put the wrench in a hand")
	var/obj/item/gun/ballistic/revolver/mateba/carried_revolver = new(human)
	TEST_ASSERT_NOTNULL(carried_revolver.pin, "The test revolver has no firing pin")
	TEST_ASSERT_NOTNULL(carried_revolver.magazine, "The test revolver has no cylinder")
	TEST_ASSERT(human.put_in_hand(carried_revolver, 2, TRUE), "Could not put the revolver in the second hand")

	var/obj/item/implant/mindshield/implant = new()
	TEST_ASSERT(implant.implant(human, null, TRUE, TRUE), "Could not implant the mindshield")
	TEST_ASSERT(human.add_quirk(/datum/quirk/freerunning, null, TRUE, FALSE), "Could not add the quirk")

	// Mind state: job, skills, addictions and an antagonist with an objective.
	if(!human.mind)
		human.mind = new
		human.mind.current = human
	human.mind.set_assigned_role(new /datum/job/assistant())
	var/skill_type = GLOB.skill_types[1]
	human.mind.known_skills[skill_type] = list(2, 50)
	human.mind.addiction_points = list(/datum/addiction/opioids = 12)
	human.mind.active_addictions = list(/datum/addiction/opioids = 3)
	var/datum/antagonist/checkpoint_test/checkpoint_antag = human.mind.add_antag_datum(/datum/antagonist/checkpoint_test)
	TEST_ASSERT_NOTNULL(checkpoint_antag, "Could not give the test human an antagonist datum")
	var/datum/objective/checkpoint_test/checkpoint_objective = new()
	checkpoint_objective.owner = human.mind
	checkpoint_objective.explanation_text = "Checkpoint objective"
	checkpoint_antag.objectives += checkpoint_objective

	// Body state that is not equipment: a status effect, a brain trauma, cuffs, an internals tank.
	human.apply_status_effect(/datum/status_effect/checkpoint_test, 60 SECONDS)
	var/obj/item/organ/brain/test_brain = human.get_organ_slot(ORGAN_SLOT_BRAIN)
	TEST_ASSERT_NOTNULL(test_brain, "The test human has no brain")
	test_brain.gain_trauma(new /datum/brain_trauma/mild/concussion())
	human.handcuffed = new /obj/item/restraints/handcuffs(human)
	human.internal = new /obj/item/tank/internals/oxygen(human)

	var/datum/ship_checkpoint/checkpoint = new
	var/list/captured = checkpoint.capture_player_body(human)
	TEST_ASSERT_NOTNULL(captured, "The player body was not captured")
	var/list/captured_wounds = null
	for(var/list/part_entry as anything in captured["bodyparts"])
		if(part_entry["zone"] == "[BODY_ZONE_CHEST]")
			captured_wounds = part_entry["wounds"]
	TEST_ASSERT(islist(captured_wounds) && length(captured_wounds), "The wound was not captured")
	qdel(checkpoint)
	var/list/wire = json_decode(json_encode(captured))
	TEST_ASSERT(islist(wire), "The player body did not survive JSON")

	var/mob/living/carbon/human/consistent/restored = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
	if(!restored.mind)
		restored.mind = new
		restored.mind.current = restored
	TEST_ASSERT(apply_saved_player_body(restored, wire), "The player body was not applied")

	TEST_ASSERT_EQUAL(restored.name, "Saved Player", "The name was lost")
	TEST_ASSERT_EQUAL(restored.real_name, "Saved Player", "The real name was lost")
	TEST_ASSERT_EQUAL(restored.hair_color, "#112233", "The hair colour was lost")
	TEST_ASSERT_EQUAL(restored.hairstyle, "Bedhead", "The hairstyle was lost")
	TEST_ASSERT_EQUAL(restored.dna.unique_identity, original_identity, "The DNA identity was lost")
	TEST_ASSERT_EQUAL(restored.dna.features[FEATURE_MUTANT_COLOR], "#445566", "A DNA feature was lost")
	TEST_ASSERT_EQUAL(restored.blood_volume, 400, "The blood volume was lost")
	TEST_ASSERT_EQUAL(restored.nutrition, 123, "The nutrition was lost")
	TEST_ASSERT_EQUAL(restored.account_id, "checkpoint_account", "The account id was lost")

	var/obj/item/bodypart/restored_chest = restored.get_bodypart(BODY_ZONE_CHEST)
	TEST_ASSERT_NOTNULL(restored_chest, "The restored human has no chest")
	TEST_ASSERT_EQUAL(restored_chest.brute_dam, 7, "The chest damage was lost")
	TEST_ASSERT(length(restored_chest.wounds), "The wound was not restored")
	TEST_ASSERT(length(restored_chest.scars), "The scar was not restored")
	var/obj/item/organ/restored_heart = restored.get_organ_slot(ORGAN_SLOT_HEART)
	TEST_ASSERT_NOTNULL(restored_heart, "The restored human has no heart")
	TEST_ASSERT_EQUAL(restored_heart.damage, 12, "The heart damage was lost")

	var/obj/item/modular_computer/restored_pda = restored.get_item_by_slot(ITEM_SLOT_ID)
	TEST_ASSERT(istype(restored_pda), "The PDA was not restored")
	TEST_ASSERT(istype(restored_pda.computer_id_slot, /obj/item/card/id), "The ID card was not registered in the PDA")
	var/obj/item/card/id/restored_id = restored_pda.computer_id_slot
	TEST_ASSERT(istype(restored.get_item_by_slot(ITEM_SLOT_ICLOTHING), /obj/item/clothing/under), "The jumpsuit was not restored")
	TEST_ASSERT_EQUAL(restored_id.assignment, "Scientist", "The ID assignment was lost")
	TEST_ASSERT_EQUAL(restored_id.registered_name, "Saved Player", "The ID name was lost")
	TEST_ASSERT(("Bridge" in restored_id.access) && ("Medbay" in restored_id.access), "The ID access was lost")
	var/obj/item/clothing/shoes/clown_shoes/banana_shoes/restored_shoes = restored.get_item_by_slot(ITEM_SLOT_FEET)
	TEST_ASSERT(istype(restored_shoes), "The material-holding shoes were not restored")
	TEST_ASSERT_EQUAL(restored_shoes.bananium.get_material_amount(/datum/material/bananium), 150, "The shoes lost their bananium")

	var/obj/item/storage/backpack/restored_backpack = restored.get_item_by_slot(ITEM_SLOT_BACK)
	TEST_ASSERT(istype(restored_backpack), "The backpack was not restored")
	var/obj/item/reagent_containers/cup/beaker/player_test/restored_beaker = locate(/obj/item/reagent_containers/cup/beaker/player_test) in restored_backpack
	TEST_ASSERT_NOTNULL(restored_beaker, "The beaker was not put back into the backpack")
	TEST_ASSERT_EQUAL(restored_beaker.reagents.get_reagent_amount(/datum/reagent/water), 20, "The beaker lost its water")
	TEST_ASSERT_NOTNULL(locate(/obj/item/wrench/player_test) in restored_backpack, "The backpack wrench was not restored")
	TEST_ASSERT(istype(restored.l_store, /obj/item/pen), "The pocket pen was not restored")
	TEST_ASSERT(istype(restored.held_items[1], /obj/item/wrench/player_test), "The held wrench was not restored")
	var/obj/item/gun/ballistic/revolver/mateba/restored_revolver = restored.held_items[2]
	TEST_ASSERT(istype(restored_revolver), "The held revolver was not restored")
	TEST_ASSERT_NOTNULL(restored_revolver.pin, "The restored revolver lost its firing pin")
	TEST_ASSERT(restored_revolver.pin && restored_revolver.pin.loc == restored_revolver, "The restored revolver's firing pin is not inside the gun")
	TEST_ASSERT_NOTNULL(restored_revolver.magazine, "The restored revolver lost its cylinder")
	TEST_ASSERT(restored_revolver.magazine && restored_revolver.magazine.loc == restored_revolver, "The restored revolver's cylinder is not inside the gun")

	TEST_ASSERT_NOTNULL(locate(/obj/item/implant/mindshield) in restored.implants, "The implant was not restored")
	TEST_ASSERT(restored.has_quirk(/datum/quirk/freerunning), "The quirk was not restored")

	// Mind state came back with the body.
	TEST_ASSERT_NOTNULL(restored.mind, "The restored human has no mind")
	if(restored.mind)
		TEST_ASSERT_EQUAL(restored.mind.assigned_role?.type, /datum/job/assistant, "The job was not restored")
		TEST_ASSERT_EQUAL(restored.mind.known_skills[skill_type]?[SKILL_LVL], 2, "The skill level was not restored")
		TEST_ASSERT_EQUAL(restored.mind.known_skills[skill_type]?[SKILL_EXP], 50, "The skill experience was not restored")
		TEST_ASSERT_EQUAL(restored.mind.addiction_points[/datum/addiction/opioids], 12, "The addiction points were not restored")
		TEST_ASSERT_EQUAL(restored.mind.active_addictions[/datum/addiction/opioids], 3, "The active addiction was not restored")
		TEST_ASSERT_NOTNULL(restored.mind.has_antag_datum(/datum/antagonist/checkpoint_test), "The antagonist datum was not restored")
		var/datum/antagonist/restored_antag = restored.mind.has_antag_datum(/datum/antagonist/checkpoint_test)
		TEST_ASSERT(restored_antag && length(restored_antag.objectives), "The antagonist lost its objective")

	// Body state that is not equipment.
	var/has_test_effect = FALSE
	for(var/datum/status_effect/effect as anything in restored.status_effects)
		if(istype(effect, /datum/status_effect/checkpoint_test))
			has_test_effect = TRUE
	TEST_ASSERT(has_test_effect, "The status effect was not restored")
	var/obj/item/organ/brain/restored_brain = restored.get_organ_slot(ORGAN_SLOT_BRAIN)
	TEST_ASSERT_NOTNULL(restored_brain, "The restored human has no brain")
	TEST_ASSERT(restored_brain && length(restored_brain.traumas), "The brain trauma was not restored")
	TEST_ASSERT(istype(restored.handcuffed, /obj/item/restraints/handcuffs), "The handcuffs were not restored")
	TEST_ASSERT(istype(restored.internal, /obj/item/tank/internals), "The internals tank was not restored")

	// Autosaves written before the PDA slot marker existed still have to register the card.
	var/list/old_wire = json_decode(json_encode(captured))
	for(var/list/equipment_entry as anything in old_wire["equipment"])
		checkpoint_test_clear_item_slots(equipment_entry["item"])
	var/mob/living/carbon/human/consistent/old_restored = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
	TEST_ASSERT(apply_saved_player_body(old_restored, old_wire), "The old-format player body was not applied")
	var/obj/item/modular_computer/old_pda = old_restored.get_item_by_slot(ITEM_SLOT_ID)
	TEST_ASSERT(istype(old_pda), "The old-format PDA was not restored")
	TEST_ASSERT(istype(old_pda.computer_id_slot, /obj/item/card/id), "An older save without the PDA slot marker did not register its card")

	// The same body has to be found from a real hull and handed to the join path once.
	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the hull for player capture")
	var/list/floors = checkpoint_test_floor_turfs(source, 2)
	TEST_ASSERT(length(floors) >= 2, "The hull has less than two floors")
	var/mob/living/carbon/human/consistent/hull_human = allocate(/mob/living/carbon/human/consistent, floors[1])
	TEST_ASSERT_NOTNULL(hull_human.dna, "The captured human has no DNA")
	hull_human.ckey = "playercapture"
	hull_human.name = "Captured Player"
	hull_human.real_name = "Captured Player"
	hull_human.stat = CONSCIOUS
	GLOB.player_list += hull_human

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "captureowner"), "The player hull did not capture")
	TEST_ASSERT_EQUAL(length(snapshot.players), 1, "The player on the hull was not captured")
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(GLOB.ship_saves.encode(snapshot))
	TEST_ASSERT_NOTNULL(decoded, "The player hull did not decode")
	TEST_ASSERT_EQUAL(length(decoded.players), 1, "The player was lost in the payload")
	source.saved_player_bodies = decoded.players.Copy()

	var/mob/living/carbon/human/consistent/joined = allocate(/mob/living/carbon/human/consistent, floors[2])
	joined.ckey = "playercapture"
	var/floor_items_source = checkpoint_test_floor_item_count(floors[1])
	var/floor_items_spawn = checkpoint_test_floor_item_count(floors[2])
	var/obj/item/clothing/under/color/grey/fresh_uniform = new(joined)
	TEST_ASSERT(joined.equip_to_slot_if_possible(fresh_uniform, ITEM_SLOT_ICLOTHING, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "The fresh spawn could not wear its uniform")
	var/obj/item/storage/backpack/fresh_backpack = new(joined)
	TEST_ASSERT(joined.equip_to_slot_if_possible(fresh_backpack, ITEM_SLOT_BACK, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "The fresh spawn could not wear its backpack")
	TEST_ASSERT(fresh_backpack.atom_storage.attempt_insert(new /obj/item/pen(), null, TRUE), "The fresh backpack would not take a pen")
	var/obj/item/pen/fresh_pocket_pen = new(joined)
	TEST_ASSERT(joined.equip_to_slot_if_possible(fresh_pocket_pen, ITEM_SLOT_LPOCKET, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "The fresh spawn could not pocket its pen")
	var/obj/item/wrench/player_test/fresh_wrench = new(joined)
	TEST_ASSERT(joined.put_in_hand(fresh_wrench, 1, TRUE), "The fresh spawn could not hold its wrench")
	TEST_ASSERT(checkpoint_apply_saved_player(joined, source), "The saved player was not handed to the join path")
	TEST_ASSERT_EQUAL(joined.name, "Captured Player", "The joined player did not get the saved name")
	TEST_ASSERT_EQUAL(get_turf(joined), floors[1], "The joined player did not spawn at the saved position")
	TEST_ASSERT_EQUAL(checkpoint_test_floor_item_count(floors[1]), floor_items_source, "Items landed on the deck at the saved position")
	TEST_ASSERT_EQUAL(checkpoint_test_floor_item_count(floors[2]), floor_items_spawn, "Items from the fresh spawn landed on the deck")
	TEST_ASSERT_EQUAL(length(source.saved_player_bodies), 0, "A saved body was handed out twice")

	GLOB.player_list -= hull_human
	hull_human.ckey = null
	joined.ckey = null
	qdel(snapshot)
	qdel(decoded)
	qdel(source)

/proc/checkpoint_test_floor_item_count(turf/tile)
	var/count = 0
	for(var/atom/movable/thing as anything in tile)
		if(istype(thing, /obj/item))
			count++
	return count

/proc/checkpoint_test_clear_item_slots(list/node)
	if(!islist(node))
		return
	if("slot" in node)
		node["slot"] = null
	for(var/list/child as anything in node["items"])
		checkpoint_test_clear_item_slots(child)
// A captain who stepped off the hull (a planet, a ruin, a docked site) must still be captured
// under their own save, without hull coordinates, so the join path can place them on the ship.
/datum/unit_test/voidcrew_ship_saves_away_player

/datum/unit_test/voidcrew_ship_saves_away_player/Run()
	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the hull")
	var/mob/living/carbon/human/consistent/away = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
	TEST_ASSERT_NOTNULL(away, "Could not create the away player")
	away.ckey = "awayplayer"
	away.name = "Away Player"
	away.real_name = "Away Player"
	away.stat = CONSCIOUS
	GLOB.player_list += away

	var/datum/ship_checkpoint/other_snapshot = new
	other_snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(other_snapshot.capture_hull(source, "another_owner"), "Capture failed")
	for(var/list/entry as anything in other_snapshot.players)
		TEST_ASSERT(entry["ckey"] != "awayplayer", "A player outside the hull was captured under somebody else's save")

	var/datum/ship_checkpoint/owned = new
	owned.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(owned.capture_hull(source, "awayplayer"), "Owned capture failed")
	var/list/found = null
	for(var/list/entry as anything in owned.players)
		if(entry["ckey"] == "awayplayer")
			found = entry
	TEST_ASSERT_NOTNULL(found, "The owner standing outside the hull was not captured")
	TEST_ASSERT(found["away"], "The away owner was not marked as away")
	TEST_ASSERT(isnull(found["x"]), "An away owner should not carry hull coordinates")

	GLOB.player_list -= away
	away.ckey = null
	qdel(other_snapshot)
	qdel(owned)
	qdel(source)
