/**
 * Bank account state for the ship autosave.
 *
 * A round restart destroys every bank_account datum, so merely keeping
 * human.account_id or an ID card's pointer is not enough. The snapshot keeps
 * the ship's account and every personal account its crew or cards point at,
 * and puts the amounts back before the hull and crew are restored.
 *
 * Department budgets are station-wide, not ship property. A card pointing
 * at one keeps its link, but its shared balance is not copied into a save.
 */

/// Account key -> weakref(bank_account), for the duration of restored ships.
GLOBAL_LIST_EMPTY(checkpoint_restored_accounts)

/obj/structure/overmap/ship
	/// Account keys captured in this hull's save, resolved on load.
	var/list/saved_bank_accounts = list()

/// Captures one account and returns its key in this snapshot. Null when the
/// account is not part of a ship save. Called for the ship account, personal
/// accounts and ID-card references while the hull is captured.
/datum/ship_checkpoint/proc/capture_checkpoint_account(datum/bank_account/account, is_ship_account = FALSE)
	if(QDELETED(account) || !preserve_fixtures)
		return null
	if(!account_key_prefix)
		account_key_prefix = "ship_save_account_[GUID()]"
	var/kind
	var/key
	if(is_ship_account || account == ship_account_ref)
		kind = "ship"
		key = "[account_key_prefix]:ship"
	else if(istype(account, /datum/bank_account/department))
		var/datum/bank_account/department/department_account = account
		kind = "department"
		key = "[account_key_prefix]:department:[department_account.department_id]"
	else if(account.account_id)
		kind = "personal"
		key = "[account_key_prefix]:account:[account.account_id]"
	else
		return null
	for(var/list/existing as anything in accounts)
		if(existing["key"] == key)
			return key
	var/list/record = list(
		"key" = key,
		"kind" = kind,
	)
	if(kind == "department")
		var/datum/bank_account/department/department_account = account
		record["department_id"] = department_account.department_id
		record["holder"] = account.account_holder
	else
		record["account_id"] = account.account_id
		record["holder"] = account.account_holder
		record["balance"] = account.account_balance
		record["mining_points"] = account.mining_points
		record["bitrunning_points"] = account.bitrunning_points
		record["account_debt"] = account.account_debt
		record["payday_modifier"] = account.payday_modifier
		record["replaceable"] = account.replaceable
		if(account.account_job)
			record["job"] = "[account.account_job.type]"
	accounts += list(record)
	return key

/// Captures the bank account linked to an ID card, if the card has one.
/datum/ship_checkpoint/proc/capture_checkpoint_card_account(obj/item/card/id/card)
	if(!istype(card) || !card.registered_account)
		return null
	return capture_checkpoint_account(card.registered_account)

/// Rebuilds the saved accounts and links the restored hull's ship account.
/// Personal accounts that already exist live are reused, not rolled back;
/// only accounts recreated after a restart get the saved balances.
/// Returns the key -> account map for the ship.
/proc/checkpoint_restore_accounts(obj/structure/overmap/ship/ship, list/records, apply_ship_balance = TRUE)
	if(QDELETED(ship) || !islist(records))
		return list()
	var/list/by_key = list()
	for(var/list/record as anything in records)
		if(!islist(record) || !istext(record["key"]))
			continue
		var/key = record["key"]
		var/kind = record["kind"]
		var/datum/bank_account/account
		switch(kind)
			if("ship")
				account = ship.ship_account
				if(QDELETED(account))
					continue
				if(apply_ship_balance && isnum(record["balance"]))
					account.account_balance = record["balance"]
				if(isnum(record["mining_points"]))
					account.mining_points = record["mining_points"]
				if(isnum(record["bitrunning_points"]))
					account.bitrunning_points = record["bitrunning_points"]
				if(isnum(record["account_debt"]))
					account.account_debt = record["account_debt"]
				if(isnum(record["payday_modifier"]))
					account.payday_modifier = record["payday_modifier"]
			if("personal")
				var/account_id = record["account_id"]
				if(isnull(account_id))
					continue
				account = SSeconomy.bank_accounts_by_id["[account_id]"]
				if(QDELETED(account))
					var/job_type = text2path("[record["job"]]")
					var/datum/job/job = ispath(job_type, /datum/job) ? SSjob.get_job_type(job_type) : null
					if(!job)
						job = SSjob.get_job_type(/datum/job/unassigned)
					account = new /datum/bank_account(record["holder"], job, isnum(record["payday_modifier"]) ? record["payday_modifier"] : 1, TRUE)
					if(!isnull(account.account_id))
						SSeconomy.bank_accounts_by_id -= "[account.account_id]"
					account.account_id = account_id
					SSeconomy.bank_accounts_by_id["[account_id]"] = account
					if(isnum(record["balance"]))
						account.account_balance = record["balance"]
					if(isnum(record["mining_points"]))
						account.mining_points = record["mining_points"]
					if(isnum(record["bitrunning_points"]))
						account.bitrunning_points = record["bitrunning_points"]
					if(isnum(record["account_debt"]))
						account.account_debt = record["account_debt"]
					if(isnum(record["payday_modifier"]))
						account.payday_modifier = record["payday_modifier"]
					account.replaceable = !!record["replaceable"]
			if("department")
				account = SSeconomy.get_dep_account(record["department_id"])
		if(QDELETED(account))
			continue
		by_key[key] = account
		GLOB.checkpoint_restored_accounts[key] = WEAKREF(account)
	ship.saved_bank_accounts = by_key
	return by_key

/// Restores an ID card's account pointer from a captured key.
/proc/checkpoint_restore_card_account(atom/holder, list/node)
	if(!istype(holder, /obj/item/card/id) || !islist(node))
		return
	var/account_key = node["account"]
	if(!istext(account_key))
		return
	var/datum/weakref/account_ref = GLOB.checkpoint_restored_accounts[account_key]
	var/datum/bank_account/account = account_ref?.resolve()
	if(QDELETED(account))
		return
	var/obj/item/card/id/card = holder
	if(card.registered_account == account)
		return
	if(card.registered_account)
		card.registered_account.bank_cards -= card
	card.registered_account = account
	account.bank_cards |= card
