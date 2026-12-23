import json
import math
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
REQUIRED = [
    "resources.json",
    "countries.json",
    "tiles.json",
    "map.json",
    "cards.json",
    "tech.json",
    "battle.json",
    "auction.json",
    "ai.json",
    "victory.json",
    "rts_slice.json",
]


def load_json(path: Path):
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def main():
    errors = []
    configs = {}
    for name in REQUIRED:
        path = DATA / name
        if not path.exists():
            errors.append(f"missing {name}")
            continue
        try:
            configs[name] = load_json(path)
        except Exception as exc:
            errors.append(f"{name}: {exc}")

    tile_ids = {item["id"] for item in configs.get("tiles.json", {}).get("items", [])}
    country_ids = {item["id"] for item in configs.get("countries.json", {}).get("items", [])}
    card_ids = set()
    for card in configs.get("cards.json", {}).get("items", []):
        if card["id"] in card_ids:
            errors.append(f"duplicate card id {card['id']}")
        card_ids.add(card["id"])

    tiles = configs.get("map.json", {}).get("tiles", [])
    map_ids = set()
    for index, tile in enumerate(tiles):
        if tile.get("id") in map_ids:
            errors.append(f"duplicate map id {tile.get('id')}")
        map_ids.add(tile.get("id"))
        if tile.get("type") not in tile_ids:
            errors.append(f"map tile {index} has unknown type {tile.get('type')}")
        owner = tile.get("owner")
        if owner is not None and owner not in country_ids:
            errors.append(f"map tile {index} has unknown owner {owner}")
        neighbors = tile.get("neighbors", [])
        if not neighbors or len(set(neighbors)) != len(neighbors):
            errors.append(f"map tile {index} has empty or duplicate neighbors")
        for neighbor in neighbors:
            if type(neighbor) is not int or neighbor < 0 or neighbor >= len(tiles) or neighbor == index:
                errors.append(f"map tile {index} has invalid neighbor {neighbor}")
            elif index not in tiles[neighbor].get("neighbors", []):
                errors.append(f"map edge {index} -> {neighbor} is not bidirectional")

    for country in configs.get("countries.json", {}).get("items", []):
        start = country.get("start_tile")
        if type(start) is not int or not 0 <= start < len(tiles):
            errors.append(f"invalid start tile for {country['id']}")
        elif tiles[start].get("owner") != country["id"]:
            errors.append(f"start tile is not owned by {country['id']}")
    for center_id in ["world_exchange", "world_military"]:
        if center_id not in map_ids:
            errors.append(f"missing world center {center_id}")
    if not errors and tiles:
        visited, pending = set(), [0]
        while pending:
            index = pending.pop()
            if index not in visited:
                visited.add(index)
                pending.extend(tiles[index]["neighbors"])
        if len(visited) != len(tiles):
            errors.append("map is not fully connected")

    territory = configs.get("rts_slice.json", {}).get("territory", {})
    if not isinstance(territory, dict):
        territory = {}
    for key, count in [("rent_multipliers", 3), ("upgrade_price_rates", 2)]:
        values = territory.get(key)
        if not isinstance(values, list) or len(values) != count or not all(
            type(value) in (int, float) and math.isfinite(value) and value > 0 for value in values
        ):
            errors.append(f"territory {key} must contain {count} positive numbers")
        elif key == "rent_multipliers" and (values[0] != 1 or not values[0] < values[1] < values[2]):
            errors.append("territory rent multipliers must start at 1 and increase")
    for key in ["capture_seconds", "ai_interval", "ai_start", "ai_reserve", "ai_base_alert_radius"]:
        value = territory.get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"territory {key} must be positive")

    rts = configs.get("rts_slice.json", {})
    development = rts.get("development", {})
    if not isinstance(development, dict):
        development = {}
    for key in ["duration", "ai_start"]:
        value = development.get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"development {key} must be positive")
    cost = development.get("cost", {})
    if not isinstance(cost, dict):
        cost = {}
    for key in ["money", "industry", "food"]:
        value = cost.get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"development cost {key} must be positive")
    units = rts.get("units", {})
    vision = rts.get("fog", {}).get("radius", {})
    for kind in ["worker", "soldier", "archer", "cavalry", "siege", "mercenary", "guard", "raider", "hq", "barracks", "market", "tower"]:
        value = vision.get(kind)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"fog radius {kind} must be positive")
        elif value < units.get(kind, rts.get("buildings", {}).get(kind, {})).get("range", 0):
            errors.append(f"fog radius {kind} must cover its attack range")
    for kind in ["soldier", "archer", "cavalry", "siege", "mercenary", "guard", "raider"]:
        unit = units.get(kind, {})
        for key in ["hp", "speed", "duration", "damage", "range", "cooldown", "sight"]:
            value = unit.get(key)
            if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
                errors.append(f"{kind} {key} must be positive")
        if unit.get("required_tier", 1) not in [1, 2, 3]:
            errors.append(f"{kind} has invalid required_tier")
        multiplier = unit.get("building_bonus", 1)
        if type(multiplier) not in (int, float) or not math.isfinite(multiplier) or multiplier <= 0:
            errors.append(f"{kind} building_bonus must be positive")
        if type(unit.get("prefer_buildings", False)) is not bool:
            errors.append(f"{kind} prefer_buildings must be boolean")
        for key in ["money", "industry", "food"]:
            value = unit.get("cost", {}).get(key)
            if value is not None and (type(value) not in (int, float) or not math.isfinite(value) or value <= 0):
                errors.append(f"{kind} cost {key} must be positive when present")
        bonus = unit.get("bonus", {})
        if not isinstance(bonus, dict):
            errors.append(f"{kind} bonus must be an object")
            continue
        for target, multiplier in bonus.items():
            if target not in units or type(multiplier) not in (int, float) or not math.isfinite(multiplier) or multiplier <= 0:
                errors.append(f"{kind} bonus references invalid target or multiplier")

    warehouse = rts.get("buildings", {}).get("warehouse", {})
    for key in ("hp", "radius", "duration"):
        if not isinstance(warehouse.get(key), (int, float)) or warehouse[key] <= 0:
            errors.append(f"warehouse {key} must be positive")
    for key in ("money", "wood"):
        if warehouse.get("cost", {}).get(key, 0) <= 0:
            errors.append(f"warehouse needs a positive {key} cost")
    if vision.get("warehouse", 0) <= 0:
        errors.append("warehouse must provide vision")
    tower = rts.get("buildings", {}).get("tower", {})
    for key in ["hp", "radius", "duration", "damage", "range", "cooldown"]:
        value = tower.get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"tower {key} must be positive")
    for key in ["money", "industry"]:
        value = tower.get("cost", {}).get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"tower cost {key} must be positive")
    repair = rts.get("repair", {})
    for key in ["amount", "interval"]:
        value = repair.get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"repair {key} must be positive")
    value = repair.get("cost", {}).get("industry")
    if type(value) is not int or value <= 0:
        errors.append("repair industry cost must be a positive integer")
    value = rts.get("defense", {}).get("ai_start")
    if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
        errors.append("defense ai_start must be positive")

    modes = rts.get("match_modes", {})
    for key in ["practice", "relaxed", "standard"]:
        mode = modes.get(key, {})
        if not isinstance(mode, dict) or not mode.get("name") or type(mode.get("ai_enabled")) is not bool:
            errors.append(f"match mode {key} requires name and boolean ai_enabled")
    for key in ["ai_first_attack", "ai_train_interval", "ai_attack_interval", "army_limit"]:
        value = modes.get("relaxed", {}).get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"relaxed {key} must be positive")
    for key in ["money", "industry", "food"]:
        value = modes.get("practice", {}).get("starting_resources", {}).get(key)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"practice starting_resources {key} must be positive")

    base_income = rts.get("base_income")
    if type(base_income) is not int or base_income <= 0:
        errors.append("base_income must be a positive integer")
    for key in ["novia", "astra", "seren"]:
        found = [kind for kind, unit in rts.get("units", {}).items() if unit.get("nation") == key]
        if len(found) != 1:
            errors.append(f"nation {key} must have exactly one signature unit")
    for kind, unit in rts.get("units", {}).items():
        owner = unit.get("nation")
        if owner is not None and owner not in ["novia", "astra", "seren"]:
            errors.append(f"{kind} references invalid nation")
    nations = rts.get("nations", {})
    for key in ["novia", "astra", "seren"]:
        nation = nations.get(key, {})
        if not isinstance(nation, dict) or not nation.get("name") or not nation.get("summary") or not nation.get("description"):
            errors.append(f"nation {key} requires name, summary and description")
        opponent = nation.get("ai_opponent")
        if not opponent or opponent == key or opponent not in nations:
            errors.append(f"nation {key} requires a different valid ai_opponent")
        for tkey, tvalue in nation.get("traits", {}).items():
            if type(tvalue) not in (int, float) or not math.isfinite(tvalue) or tvalue <= 0 or tvalue >= 2:
                errors.append(f"nation {key} trait {tkey} must be in (0, 2)")

    allowed_effects = ["carry_multiplier", "rent_multiplier", "damage_multiplier", "train_speed", "build_speed", "tower_range_flat", "sight_multiplier", "harvest_speed", "tower_damage", "victory_gain"]
    for tid, tech in rts.get("techs", {}).items():
        if not tech.get("name") or not tech.get("branch") or not tech.get("description"):
            errors.append(f"tech {tid} requires name, branch and description")
        if type(tech.get("duration")) not in (int, float) or tech.get("duration", 0) <= 0:
            errors.append(f"tech {tid} duration must be positive")
        if tech.get("required_tier", 1) not in [1, 2, 3]:
            errors.append(f"tech {tid} has invalid required_tier")
        for key in ["money", "industry", "food"]:
            value = tech.get("cost", {}).get(key)
            if value is not None and (type(value) not in (int, float) or not math.isfinite(value) or value <= 0):
                errors.append(f"tech {tid} cost {key} must be positive when present")
        for ekey, evalue in tech.get("effects", {}).items():
            if ekey not in allowed_effects or type(evalue) not in (int, float) or not math.isfinite(evalue) or evalue <= 0:
                errors.append(f"tech {tid} has invalid effect {ekey}")
    order = rts.get("ai_research_order", [])
    for tid in order:
        if tid not in rts.get("techs", {}):
            errors.append(f"ai_research_order references unknown tech {tid}")
    if len(order) != len(set(order)):
        errors.append("ai_research_order has duplicates")

    width, height = rts.get("map_size", [0, 0])
    if width < 2000 or height < 1200:
        errors.append("RTS frontier map must support the expanded play area")
    for key in ["clear_seconds", "sow_seconds", "grow_seconds", "harvest_yield", "ai_start"]:
        value = rts.get("agriculture", {}).get(key, 0)
        if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
            errors.append(f"agriculture {key} must be positive")
    plots = rts.get("frontier_plots", [])
    if len({p["id"] for p in plots}) != len(plots):
        errors.append("frontier plot ids must be unique")
    for p in plots:
        x, y, w, h = p["rect"]
        if min(x, y) < 0 or min(w, h) <= 0 or x + w > width or y + h > height:
            errors.append(f"frontier plot {p['id']} lies outside the map")
    for resource in ["food", "industry", "wood"]:
        buy = rts.get("trade", {}).get("buy_" + resource, {})
        sell = rts.get("trade", {}).get("sell_" + resource, {})
        if not buy or not sell:
            errors.append(f"{resource} needs both buy and sell offers")
        elif buy["give"]["money"] / buy["get"][resource] <= sell["get"]["money"] / sell["give"][resource]:
            errors.append(f"{resource} offers allow instant arbitrage")

    if errors:
        print("Data validation failed:")
        for error in errors:
            print(f"- {error}")
        raise SystemExit(1)

    print("Data validation passed.")


if __name__ == "__main__":
    main()
