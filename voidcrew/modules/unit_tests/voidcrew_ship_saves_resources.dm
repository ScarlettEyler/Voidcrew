// Integration test for material storage inside machines and items: every material
// container in the tree, the ore silo, ore redemption points and local storage.

/datum/unit_test/voidcrew_ship_saves_resources

/datum/unit_test/voidcrew_ship_saves_resources/Run()
	var/list/machine_types = list(
		/obj/machinery/ore_silo,
		/obj/machinery/autolathe,
		/obj/machinery/mineral/processing_unit,
		/obj/machinery/sheetifier,
		/obj/machinery/recycler,
		/obj/machinery/flatpacker,
		/obj/machinery/drone_dispenser,
		/obj/machinery/power/manufacturing/lathe,
		/obj/machinery/mineral/ore_redemption,
		/obj/machinery/mineral/ore_redemption/offstation,
		/obj/machinery/rnd/production/protolathe,
		/obj/machinery/rnd/production/circuit_imprinter,
		/obj/machinery/rnd/production/techfab,
		/obj/machinery/mecha_part_fabricator,
		/obj/machinery/component_printer,
		/obj/machinery/module_duplicator,
		/obj/machinery/recharge_station,
		/obj/machinery/bouldertech,
	)
	var/list/item_types = list(
		/obj/item/clothing/shoes/clown_shoes/banana_shoes,
		/obj/item/mod/module/recycler,
	)

	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/turfs = checkpoint_test_floor_turfs(source, length(machine_types) + length(item_types))
	TEST_ASSERT(length(turfs) >= length(machine_types) + length(item_types), "The source hull does not have enough free floor tiles")

	var/list/expected = list()
	var/index = 0
	var/obj/machinery/ore_silo/source_silo
	var/silo_name
	for(var/machine_type in machine_types)
		index++
		var/turf/tile = turfs[index]
		var/obj/machinery/machine = new machine_type(tile)
		if(QDELETED(machine))
			TEST_FAIL("Could not create [machine_type]")
			continue
		var/machine_name = "resource test machine [index]"
		machine.name = machine_name
		if(istype(machine, /obj/machinery/ore_silo))
			source_silo = machine
			silo_name = machine_name
		// A normal redemption machine uses the hull silo when one is present. The
		// offstation variant keeps its own container and is checked below.
		var/linked_orm = istype(machine, /obj/machinery/mineral/ore_redemption) && !istype(machine, /obj/machinery/mineral/ore_redemption/offstation)
		if(linked_orm)
			TEST_ASSERT_NOTNULL(source_silo, "The redemption machine was created without a silo")
			var/datum/component/remote_materials/remote = machine.GetComponent(/datum/component/remote_materials)
			TEST_ASSERT_NOTNULL(remote, "The ore redemption machine has no remote material component")
			source_silo.connect_receptacle(remote, machine)
		var/list/record = list(
			"name" = machine_name,
			"type" = "[machine.checkpoint_type()]",
		)
		if(linked_orm)
			record["linked"] = TRUE
			record["silo_name"] = silo_name
			record["silo_type"] = "[source_silo.checkpoint_type()]"
		else
			var/datum/component/material_container/container = machine.GetComponent(/datum/component/material_container)
			if(!container)
				TEST_FAIL("[machine_type] has no material container")
				continue
			var/amount = 1000 + index * 137
			container.insert_amount_mat(amount, /datum/material/iron)
			TEST_ASSERT_EQUAL(container.get_material_amount(/datum/material/iron), amount, "[machine_type] did not accept its test iron")
			record["material"] = "iron"
			record["amount"] = amount
			if(istype(machine, /obj/machinery/ore_silo))
				container.insert_amount_mat(1500, /datum/material/glass)
				record["glass"] = 1500
		if(istype(machine, /obj/machinery/mineral/ore_redemption))
			var/obj/machinery/mineral/ore_redemption/redemption = machine
			redemption.points = 4321
			record["points"] = 4321
		expected += list(record)

	for(var/item_type in item_types)
		index++
		var/turf/tile = turfs[index]
		var/obj/item/item = new item_type(tile)
		TEST_ASSERT(!QDELETED(item), "Could not create [item_type]")
		var/item_name = "resource test item [index]"
		item.name = item_name
		var/datum/component/material_container/container = item.GetComponent(/datum/component/material_container)
		TEST_ASSERT_NOTNULL(container, "[item_type] has no material container")
		var/material = istype(item, /obj/item/clothing/shoes/clown_shoes/banana_shoes) ? /datum/material/bananium : /datum/material/iron
		var/amount = 300 + index * 37
		container.insert_amount_mat(amount, material)
		TEST_ASSERT_EQUAL(container.get_material_amount(material), amount, "[item_type] did not accept its test material")
		expected += list(list(
			"name" = item_name,
			"type" = "[item.type]",
			"material" = istype(item, /obj/item/clothing/shoes/clown_shoes/banana_shoes) ? "bananium" : "iron",
			"amount" = amount,
		))

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "resource_test"), "Could not capture the resource hull")

	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(GLOB.ship_saves.encode(snapshot))
	TEST_ASSERT_NOTNULL(decoded, "The resource save did not decode")
	qdel(snapshot)
	qdel(source)

	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	var/obj/structure/overmap/ship/copy = SSshuttle.create_ship(template)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved resource hull")
	sleep(2.5 SECONDS)

	for(var/list/record as anything in expected)
		var/type_path = text2path(record["type"])
		TEST_ASSERT(istext(record["name"]) && ispath(type_path), "The resource record is malformed")
		var/obj/thing = checkpoint_test_find_named(copy, type_path, record["name"])
		TEST_ASSERT_NOTNULL(thing, "The resource holder [record["name"]] was not restored")
		if(record["linked"])
			var/silo_path = text2path(record["silo_type"])
			var/obj/machinery/ore_silo/restored_silo = checkpoint_test_find_named(copy, silo_path, record["silo_name"])
			TEST_ASSERT_NOTNULL(restored_silo, "The linked ore silo was not restored")
			var/datum/component/remote_materials/remote = thing.GetComponent(/datum/component/remote_materials)
			TEST_ASSERT_NOTNULL(remote, "[record["name"]] lost its remote material component")
			TEST_ASSERT(remote.silo == restored_silo, "[record["name"]] lost its silo link")
			TEST_ASSERT(remote.mat_container == restored_silo.materials, "[record["name"]] is not reading the restored silo")
		else
			var/datum/component/material_container/container = thing.GetComponent(/datum/component/material_container)
			TEST_ASSERT_NOTNULL(container, "[record["name"]] lost its material container")
			var/material_name = record["material"]
			var/material
			if(material_name == "iron")
				material = /datum/material/iron
			else if(material_name == "bananium")
				material = /datum/material/bananium
			TEST_ASSERT_NOTNULL(material, "The expected material is invalid")
			TEST_ASSERT_EQUAL(container.get_material_amount(material), record["amount"], "[record["name"]] lost its [material_name]")
			if(isnum(record["glass"]))
				TEST_ASSERT_EQUAL(container.get_material_amount(/datum/material/glass), record["glass"], "[record["name"]] lost its glass")
		if(isnum(record["points"]))
			var/obj/machinery/mineral/ore_redemption/redemption = thing
			TEST_ASSERT_EQUAL(redemption.points, record["points"], "[record["name"]] lost its redemption points")
