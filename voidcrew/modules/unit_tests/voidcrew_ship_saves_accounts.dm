// Integration test for bank balances: the ship account, a personal account, the
// account pointers on ID cards and the player's own account link must survive a
// restart.

/datum/unit_test/voidcrew_ship_saves_accounts

/datum/unit_test/voidcrew_ship_saves_accounts/Run()
	var/datum/job/test_job = SSjob.get_job_type(/datum/job/captain) || SSjob.get_job_type(/datum/job/unassigned)
	TEST_ASSERT_NOTNULL(test_job, "The test has no job for a personal bank account")

	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/turfs = checkpoint_test_floor_turfs(source, 3)
	TEST_ASSERT(length(turfs) >= 3, "The source hull does not have three free floor tiles")

	source.ship_account.account_balance = 54321
	source.ship_account.mining_points = 12
	source.ship_account.bitrunning_points = 7
	source.ship_account.account_debt = 9
	source.ship_account.payday_modifier = 1.5

	var/datum/bank_account/personal = new("Account Test Player", test_job, 1.25, TRUE)
	personal.account_balance = 4321
	personal.mining_points = 11
	personal.bitrunning_points = 6
	personal.account_debt = 8
	var/personal_id = personal.account_id

	var/obj/item/card/id/personal_card = new(turfs[2])
	personal_card.name = "account test personal card"
	personal_card.registered_account = personal
	personal.bank_cards |= personal_card

	var/obj/item/card/id/ship_card = new(turfs[3])
	ship_card.name = "account test ship card"
	ship_card.registered_account = source.ship_account
	source.ship_account.bank_cards |= ship_card

	var/mob/living/carbon/human/consistent/player = allocate(/mob/living/carbon/human/consistent, turfs[1])
	player.name = "Account Test Player"
	player.real_name = "Account Test Player"
	player.account_id = personal_id
	player.ckey = "accounttest"
	player.stat = CONSCIOUS
	var/obj/item/clothing/under/color/grey/uniform = new(player)
	TEST_ASSERT(player.equip_to_slot_if_possible(uniform, ITEM_SLOT_ICLOTHING, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the test uniform")
	var/obj/item/card/id/worn_card = new(player)
	worn_card.name = "account test worn card"
	worn_card.registered_account = personal
	personal.bank_cards |= worn_card
	TEST_ASSERT(player.equip_to_slot_if_possible(worn_card, ITEM_SLOT_ID, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the test player's ID")
	GLOB.player_list += player

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "accounttest"), "Could not capture the account hull")
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(GLOB.ship_saves.encode(snapshot))
	TEST_ASSERT_NOTNULL(decoded, "The account save did not decode")
	TEST_ASSERT(length(decoded.accounts) >= 2, "The ship and personal accounts were not captured")
	qdel(snapshot)

	// Simulate a round restart: the source hull, all cards and the personal account are gone.
	GLOB.player_list -= player
	player.ckey = null
	qdel(player)
	qdel(source)
	qdel(personal)
	TEST_ASSERT_NULL(SSeconomy.bank_accounts_by_id["[personal_id]"], "The test personal account was not removed before the restore")

	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	var/obj/structure/overmap/ship/target = SSshuttle.create_ship(template)
	TEST_ASSERT_NOTNULL(target, "Could not load the account hull")
	target.saved_player_bodies = decoded.players.Copy()
	var/list/restored_accounts = checkpoint_restore_accounts(target, decoded.accounts, TRUE)
	TEST_ASSERT(length(restored_accounts) >= 2, "The bank accounts were not restored")
	sleep(2.5 SECONDS)

	TEST_ASSERT_EQUAL(target.ship_account.account_balance, 54321, "The ship account lost its balance")
	TEST_ASSERT_EQUAL(target.ship_account.mining_points, 12, "The ship account lost its mining points")
	TEST_ASSERT_EQUAL(target.ship_account.bitrunning_points, 7, "The ship account lost its bitrunning points")
	TEST_ASSERT_EQUAL(target.ship_account.account_debt, 9, "The ship account lost its debt")

	var/datum/bank_account/restored_personal = SSeconomy.bank_accounts_by_id["[personal_id]"]
	TEST_ASSERT_NOTNULL(restored_personal, "The personal bank account was not restored")
	TEST_ASSERT_EQUAL(restored_personal.account_balance, 4321, "The personal account lost its balance")
	TEST_ASSERT_EQUAL(restored_personal.mining_points, 11, "The personal account lost its mining points")
	TEST_ASSERT_EQUAL(restored_personal.bitrunning_points, 6, "The personal account lost its bitrunning points")
	TEST_ASSERT_EQUAL(restored_personal.account_debt, 8, "The personal account lost its debt")

	var/obj/item/card/id/restored_personal_card = account_test_find_card(target, restored_personal)
	TEST_ASSERT_NOTNULL(restored_personal_card, "The personal ID card was not restored or lost its account link")
	var/obj/item/card/id/restored_ship_card = account_test_find_card(target, target.ship_account)
	TEST_ASSERT_NOTNULL(restored_ship_card, "The ship ID card was not restored or lost its account link")

	// A restored player keeps their saved account and does not leave the fresh role account behind.
	var/mob/living/carbon/human/consistent/fresh = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
	var/datum/bank_account/fresh_account = new("Fresh Account", test_job, 1, TRUE)
	fresh.account_id = fresh_account.account_id
	TEST_ASSERT(checkpoint_apply_saved_player(fresh, target, "accounttest"), "The saved player was not applied")
	TEST_ASSERT_EQUAL(fresh.account_id, personal_id, "The restored player lost their account id")
	TEST_ASSERT(QDELETED(fresh_account), "The fresh role account was left behind")
	var/obj/item/card/id/fresh_card = fresh.get_item_by_slot(ITEM_SLOT_ID)
	TEST_ASSERT_NOTNULL(fresh_card, "The restored player has no ID card")
	TEST_ASSERT_EQUAL(fresh_card.registered_account, restored_personal, "The restored player's ID card lost its account link")
	TEST_ASSERT_EQUAL(fresh_card.registered_account.account_balance, 4321, "The restored player's account lost its balance")

	qdel(fresh)
	qdel(target)
	qdel(restored_personal)
	qdel(decoded)

/proc/account_test_find_card(obj/structure/overmap/ship/ship, datum/bank_account/account)
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		for(var/atom/thing as anything in tile)
			if(istype(thing, /obj/item/card/id))
				var/obj/item/card/id/card = thing
				if(card.registered_account == account)
					return card
			for(var/atom/nested as anything in thing)
				if(istype(nested, /obj/item/card/id))
					var/obj/item/card/id/nested_card = nested
					if(nested_card.registered_account == account)
						return nested_card
	return null
