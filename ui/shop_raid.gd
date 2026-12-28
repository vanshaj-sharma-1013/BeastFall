extends Control
## Camp overlay with three tabs: coin shop, kingdom and raid party.

signal closed

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const KingdomBase := preload("res://systems/kingdom_base.gd")
const RaidManager := preload("res://systems/raid_manager.gd")
const Messages := preload("res://ui/messages.gd")

var _raid := RaidManager.new()
var _raid_picks: Array[String] = []


func _ready() -> void:
	SaveManager.ensure_current()
	_raid.join(SaveManager.current)
	%CloseButton.pressed.connect(closed.emit)
	_refresh()


func _now() -> int:
	return int(Time.get_unix_time_from_system())


func _refresh() -> void:
	var profile := SaveManager.current
	%Status.text = "%d coins    %d meat    Level %d   " % [profile.coins, profile.meat, profile.level]
	for list: Node in [%ShopList, %KingdomList, %RaidList]:
		Messages.clear(list)
	_fill_shop(profile)
	_fill_kingdom(profile)
	_fill_raid(profile)


func _finish(result: Dictionary, success := "Done.") -> void:
	%Message.text = success if result.ok else Messages.describe(result)
	if result.ok:
		SaveManager.save_current()
	_refresh()


# --- Shop ---------------------------------------------------------------------

func _fill_shop(profile: Dictionary) -> void:
	var rules := GameData.economy()
	Messages.card(%ShopList, [
		Messages.picture(Messages.icon("eat"), 34.0),
		Messages.label("Meat   heals %d%% health" % roundi(rules.meat.heal_ratio * 100), true),
		Messages.button("Sell 1 (+%d)" % rules.meat.sell_price, func() -> void: _finish(EconomyShop.sell_meat(profile, 1))),
		Messages.button("Buy 1 (%d)" % rules.meat.buy_price, func() -> void: _finish(EconomyShop.buy_meat(profile, 1))),
	])
	for kind: String in rules.potions:
		var text := "Health Potion   full restore" if kind == "health" else "XP Potion   +%d warrior XP" % rules.potions.xp.warrior_xp
		Messages.card(%ShopList, [
			Messages.picture(Messages.icon("potion"), 34.0),
			Messages.label("%s   (have %d)" % [text, profile.potions.get(kind, 0)], true),
			Messages.button("Buy (%d)" % rules.potions[kind].price, func() -> void: _finish(EconomyShop.buy_potion(profile, kind))),
		])
	for entry: Dictionary in GameData.warriors():
		var limits: Dictionary = rules.warrior_shop.get(entry.rarity, {})
		if limits.is_empty() or profile.owned_warriors.has(entry.id):
			continue
		var id: String = entry.id
		var bought := EconomyShop.bought_today(profile, id, _now())
		Messages.card(%ShopList, [
			Messages.portrait(entry.display_name, id, 36.0),
			Messages.label("%s   %s   %d / %d shards today" % [entry.display_name, String(entry.rarity).capitalize(), bought, limits.shard_daily_cap], true),
			Messages.button("1 shard (%d)" % EconomyShop.shard_price(profile, id, 1, _now()), func() -> void: _finish(EconomyShop.buy_shards(profile, id, 1, _now()))),
			Messages.button("Warrior (%d)" % EconomyShop.warrior_price(profile, id), func() -> void: _finish(EconomyShop.buy_warrior(profile, id, _now()))),
		])


# --- Kingdom ------------------------------------------------------------------

func _fill_kingdom(profile: Dictionary) -> void:
	if not KingdomBase.is_unlocked(profile):
		%KingdomList.add_child(Messages.label("Kingdoms open at level %d." % GameData.kingdom().unlock_player_level, true))
		return
	if String(profile.kingdom.plot_id).is_empty():
		%KingdomList.add_child(Messages.label("Claim a plot. This choice is permanent.", true))
		for plot: Dictionary in GameData.kingdom().plots:
			if plot.region in profile.unlocked_regions:
				Messages.card(%KingdomList, [
					Messages.label("%s, plot %s" % [GameData.world().regions[plot.region].display_name, String(plot.id).get_slice("_", String(plot.id).get_slice_count("_") - 1)], true),
					Messages.button("Claim", func() -> void: _finish(KingdomBase.claim_plot(profile, plot.id))),
				])
		return
	Messages.card(%KingdomList, [
		Messages.label("Plot tier %d   %d meat waiting" % [KingdomBase.plot_tier(profile), KingdomBase.pending_total(profile, "meat", _now())], true),
		Messages.button("Collect", func() -> void: _finish(KingdomBase.collect_all(profile, _now()), "Collected.")),
	])
	for type in KingdomBase.available_buildings():
		var def := KingdomBase.definition(type)
		var count := KingdomBase.buildings_of(profile, type).size()
		Messages.card(%KingdomList, [
			Messages.label("%s   %d / %d" % [def.display_name, count, KingdomBase.max_count(profile, type)], true),
			Messages.button("Build (%d)" % def.levels[0].cost_coins, func() -> void: _finish(KingdomBase.place_building(profile, type, _now()))),
		])
	for building: Dictionary in profile.kingdom.buildings:
		var def := KingdomBase.definition(building.type)
		var maxed: bool = building.level >= def.levels.size()
		var text := "Max level" if maxed else "Upgrade (%d)" % def.levels[building.level].cost_coins
		Messages.card(%KingdomList, [
			Messages.label("    %s, level %d" % [def.display_name, building.level], true),
			Messages.button(text, func() -> void: _finish(KingdomBase.upgrade_building(profile, building.id, _now())), not maxed),
		])


# --- Raid ---------------------------------------------------------------------

func _fill_raid(profile: Dictionary) -> void:
	var rules: Dictionary = GameData.kingdom().raid
	%RaidList.add_child(Messages.label("Bring %d to %d warriors across up to %d players, at most %d each. Launching needs online matchmaking, which is not connected yet." % [
		rules.min_raid_warriors, rules.max_raid_warriors, rules.max_players, rules.max_warriors_per_player], true))
	for id: String in profile.owned_warriors:
		var picked := id in _raid_picks
		Messages.card(%RaidList, [
			Messages.portrait(GameData.warrior(id).display_name, id, 36.0),
			Messages.label(GameData.warrior(id).display_name, true),
			Messages.button("Remove" if picked else "Bring", _toggle_raid_pick.bind(id)),
		])
	var check := _raid.validate()
	var lines: Array[String] = ["Party: %d player(s), %d warrior(s)." % [_raid.members.size(), check.total_warriors]]
	for error: Dictionary in check.errors:
		lines.append(Messages.describe(error))
	%RaidList.add_child(Messages.label("\n".join(lines), true))


func _toggle_raid_pick(id: String) -> void:
	if id in _raid_picks:
		_raid_picks.erase(id)
	else:
		_raid_picks.append(id)
	_raid.set_warriors(SaveManager.current.account_id, _raid_picks)
	_refresh()
