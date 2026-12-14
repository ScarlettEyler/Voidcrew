// Round-trip test for the autosaved player body: DNA and appearance, damaged limbs and
// organs, quirks, implants and the equipment they carried.

/obj/item/reagent_containers/cup/beaker/player_test
	name = "player test beaker"

/obj/item/wrench/player_test
	name = "player test wrench"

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

	var/obj/item/implant/mindshield/implant = new()
	TEST_ASSERT(implant.implant(human, null, TRUE, TRUE), "Could not implant the mindshield")
	TEST_ASSERT(human.add_quirk(/datum/quirk/freerunning, null, TRUE, FALSE), "Could not add the quirk")

	var/datum/ship_checkpoint/checkpoint = new
	var/list/captured = checkpoint.capture_player_body(human)
	TEST_ASSERT_NOTNULL(captured, "The player body was not captured")
	qdel(checkpoint)
	var/list/wire = json_decode(json_encode(captured))
	TEST_ASSERT(islist(wire), "The player body did not survive JSON")

	var/mob/living/carbon/human/consistent/restored = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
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

	var/obj/item/storage/backpack/restored_backpack = restored.get_item_by_slot(ITEM_SLOT_BACK)
	TEST_ASSERT(istype(restored_backpack), "The backpack was not restored")
	var/obj/item/reagent_containers/cup/beaker/player_test/restored_beaker = locate(/obj/item/reagent_containers/cup/beaker/player_test) in restored_backpack
	TEST_ASSERT_NOTNULL(restored_beaker, "The beaker was not put back into the backpack")
	TEST_ASSERT_EQUAL(restored_beaker.reagents.get_reagent_amount(/datum/reagent/water), 20, "The beaker lost its water")
	TEST_ASSERT_NOTNULL(locate(/obj/item/wrench/player_test) in restored_backpack, "The backpack wrench was not restored")
	TEST_ASSERT(istype(restored.l_store, /obj/item/pen), "The pocket pen was not restored")
	TEST_ASSERT(istype(restored.held_items[1], /obj/item/wrench/player_test), "The held wrench was not restored")

	TEST_ASSERT_NOTNULL(locate(/obj/item/implant/mindshield) in restored.implants, "The implant was not restored")
	TEST_ASSERT(restored.has_quirk(/datum/quirk/freerunning), "The quirk was not restored")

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
