// End-to-end autosave test on the real table: capture and write through
// autosave_ship(), read it back through the real launch path, and check the
// restored hull, resources, accounts and player body.
//
// It uses its own ckey and deletes that ckey's rows before and after. The
// database-dependent test skips cleanly when no SQL connection exists.

/datum/unit_test/voidcrew_ship_saves_db_autosave
	var/test_ckey = "shipsavedbtest"
	var/obj/structure/overmap/ship/source
	var/obj/structure/overmap/ship/target
	var/mob/living/carbon/human/consistent/fresh
	var/datum/ship_save_store/old_store
	var/datum/ship_save_store/real_store
	var/old_round_id
	var/old_state
	var/datum/bank_account/restored_personal

/datum/unit_test/voidcrew_ship_saves_db_autosave/Destroy()
	if(!QDELETED(fresh))
		qdel(fresh)
	if(!QDELETED(target))
		qdel(target)
	if(!QDELETED(source))
		qdel(source)
	if(!QDELETED(restored_personal))
		qdel(restored_personal)
	if(real_store)
		GLOB.ship_save_store = old_store
		qdel(real_store)
	real_store = null
	old_store = null
	GLOB.ship_saves.restored_autosaves -= test_ckey
	GLOB.round_id = old_round_id
	SSticker.current_state = old_state
	if(SSdbcore.IsConnected())
		wipe()
	return ..()

/// Deletes every row the test ckey owns.
/datum/unit_test/voidcrew_ship_saves_db_autosave/proc/wipe()
	var/datum/db_query/query = SSdbcore.NewQuery(
		"DELETE FROM [format_table_name("player_ship_saves")] WHERE ckey = :ckey",
		list("ckey" = test_ckey)
	)
	query.Execute()
	qdel(query)

/datum/unit_test/voidcrew_ship_saves_db_autosave/Run()
	if(!SSdbcore.IsConnected())
		log_test("Ship autosave DB test skipped: no database connection.")
		return
	wipe()
	old_round_id = GLOB.round_id
	old_state = SSticker.current_state
	GLOB.round_id = "999777"
	old_store = GLOB.ship_save_store
	real_store = new
	GLOB.ship_save_store = real_store

	var/datum/job/test_job = SSjob.get_job_type(/datum/job/captain) || SSjob.get_job_type(/datum/job/unassigned)
	TEST_ASSERT_NOTNULL(test_job, "The test has no personal-account job")

	source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/turfs = checkpoint_test_floor_turfs(source, 5)
	TEST_ASSERT(length(turfs) >= 5, "The source hull does not have five free floor tiles")

	source.ship_account.account_balance = 54321
	source.ship_account.mining_points = 12
	source.ship_account.bitrunning_points = 7
	source.ship_account.account_debt = 9

	var/obj/machinery/ore_silo/silo = new(turfs[1])
	silo.name = "db test silo"
	silo.materials.insert_amount_mat(3000, /datum/material/iron)
	var/obj/machinery/mineral/ore_redemption/orm = new(turfs[2])
	orm.name = "db test ore redemption"
	orm.points = 4321
	var/datum/component/material_container/orm_container = orm.GetComponent(/datum/component/material_container)
	TEST_ASSERT_NOTNULL(orm_container, "The test ore redemption machine has no local material container")
	orm_container.insert_amount_mat(700, /datum/material/silver)

	var/datum/bank_account/personal = new("DB Test Player", test_job, 1.25, TRUE)
	personal.account_balance = 4321
	personal.mining_points = 11
	personal.bitrunning_points = 6
	personal.account_debt = 8
	var/personal_id = personal.account_id

	var/obj/item/card/id/personal_card = new(turfs[3])
	personal_card.name = "db test personal card"
	personal_card.registered_account = personal
	personal.bank_cards |= personal_card
	var/obj/item/card/id/ship_card = new(turfs[4])
	ship_card.name = "db test ship card"
	ship_card.registered_account = source.ship_account
	source.ship_account.bank_cards |= ship_card

	var/mob/living/carbon/human/consistent/player = allocate(/mob/living/carbon/human/consistent, turfs[5])
	player.name = "DB Test Player"
	player.real_name = "DB Test Player"
	player.account_id = personal_id
	player.ckey = test_ckey
	player.stat = CONSCIOUS
	var/obj/item/clothing/under/color/grey/uniform = new(player)
	TEST_ASSERT(player.equip_to_slot_if_possible(uniform, ITEM_SLOT_ICLOTHING, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the DB test uniform")
	var/obj/item/card/id/worn_card = new(player)
	worn_card.registered_account = personal
	personal.bank_cards |= worn_card
	TEST_ASSERT(player.equip_to_slot_if_possible(worn_card, ITEM_SLOT_ID, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE), "Could not equip the DB test ID")
	GLOB.player_list += player

	TEST_ASSERT(GLOB.ship_saves.autosave_ship(test_ckey, source), "The real autosave write failed")
	var/autosave_slot = 4 // SHIP_SAVE_SLOTS + 1, the hidden autosave slot
	var/list/rows = GLOB.ship_save_store.read_meta(test_ckey)
	var/has_autosave = FALSE
	for(var/list/row as anything in rows)
		if(text2num(row["slot"]) == autosave_slot)
			has_autosave = TRUE
	TEST_ASSERT(has_autosave, "The autosave row was not written to the real table")

	// Simulate a restart: the source hull, cards and the personal account are gone.
	GLOB.player_list -= player
	player.ckey = null
	qdel(player)
	qdel(source)
	source = null
	qdel(personal)
	TEST_ASSERT_NULL(SSeconomy.bank_accounts_by_id["[personal_id]"], "The test personal account survived the simulated restart")

	SSticker.current_state = GAME_STATE_PLAYING
	var/mob/dead/new_player/ship_save_test/lobby = allocate(__IMPLIED_TYPE__)
	lobby.key = test_ckey
	TEST_ASSERT_EQUAL(lobby.ckey, test_ckey, "The fake lobby player did not get the test ckey")
	GLOB.ship_saves.launch(lobby, autosave_slot, TRUE, test_ckey)
	target = lobby.seated_on
	TEST_ASSERT_NOTNULL(target, "The real launch path did not seat the player on the restored ship")

	// Autosave rows survive a successful restore so a second crash still has them.
	rows = GLOB.ship_save_store.read_meta(test_ckey)
	has_autosave = FALSE
	for(var/list/row as anything in rows)
		if(text2num(row["slot"]) == autosave_slot)
			has_autosave = TRUE
	TEST_ASSERT(has_autosave, "The autosave row was spent by the restore")

	TEST_ASSERT_EQUAL(target.ship_account.account_balance, 54321, "The ship account balance did not survive the database round trip")
	TEST_ASSERT_EQUAL(target.ship_account.mining_points, 12, "The ship account mining points did not survive the database round trip")
	var/datum/bank_account/db_personal = SSeconomy.bank_accounts_by_id["[personal_id]"]
	TEST_ASSERT_NOTNULL(db_personal, "The personal bank account did not survive the database round trip")
	TEST_ASSERT_EQUAL(db_personal.account_balance, 4321, "The personal account balance did not survive the database round trip")
	restored_personal = db_personal

	var/obj/machinery/ore_silo/restored_silo = checkpoint_test_find_named(target, /obj/machinery/ore_silo, "db test silo")
	TEST_ASSERT_NOTNULL(restored_silo, "The ore silo did not survive the database round trip")
	TEST_ASSERT_EQUAL(restored_silo.materials.get_material_amount(/datum/material/iron), 3000, "The silo iron did not survive the database round trip")
	var/obj/machinery/mineral/ore_redemption/restored_orm = checkpoint_test_find_named(target, /obj/machinery/mineral/ore_redemption, "db test ore redemption")
	TEST_ASSERT_NOTNULL(restored_orm, "The ore redemption machine did not survive the database round trip")
	TEST_ASSERT_EQUAL(restored_orm.points, 4321, "The ore redemption points did not survive the database round trip")
	var/datum/component/material_container/restored_orm_container = restored_orm.GetComponent(/datum/component/material_container)
	TEST_ASSERT_NOTNULL(restored_orm_container, "The restored ore redemption machine lost its material container")
	TEST_ASSERT_EQUAL(restored_orm_container.get_material_amount(/datum/material/silver), 700, "The ore redemption silver did not survive the database round trip")

	var/obj/item/card/id/restored_personal_card = account_test_find_card(target, db_personal)
	TEST_ASSERT_NOTNULL(restored_personal_card, "The personal ID card did not survive the database round trip")
	var/obj/item/card/id/restored_ship_card = account_test_find_card(target, target.ship_account)
	TEST_ASSERT_NOTNULL(restored_ship_card, "The ship ID card did not survive the database round trip")

	// The saved body is applied to a fresh human by the real join hook path.
	fresh = allocate(/mob/living/carbon/human/consistent, run_loc_floor_bottom_left)
	var/datum/bank_account/fresh_account = new("Fresh DB Account", test_job, 1, TRUE)
	fresh.account_id = fresh_account.account_id
	TEST_ASSERT(checkpoint_apply_saved_player(fresh, target, test_ckey), "The saved player body was not applied after the DB restore")
	TEST_ASSERT_EQUAL(fresh.account_id, personal_id, "The restored player lost the personal account id")
	TEST_ASSERT(QDELETED(fresh_account), "The fresh role account was left behind after the DB restore")
	var/obj/item/card/id/fresh_card = fresh.get_item_by_slot(ITEM_SLOT_ID)
	TEST_ASSERT_NOTNULL(fresh_card, "The restored player lost their ID card")
	TEST_ASSERT_EQUAL(fresh_card.registered_account, db_personal, "The restored player's ID card lost its personal account")
	TEST_ASSERT_EQUAL(fresh_card.registered_account.account_balance, 4321, "The restored player's account lost its balance after the DB restore")
