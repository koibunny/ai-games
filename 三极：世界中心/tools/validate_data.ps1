$ErrorActionPreference = "Stop"

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$data = Join-Path $root "data"
$required = @(
  "resources.json",
  "countries.json",
  "tiles.json",
  "map.json",
  "cards.json",
  "tech.json",
  "battle.json",
  "auction.json",
  "ai.json",
  "victory.json"
  "rts_slice.json"
)

$errors = New-Object System.Collections.Generic.List[string]
$configs = @{}

foreach ($name in $required) {
  $path = Join-Path $data $name
  if (-not (Test-Path -LiteralPath $path)) {
    $errors.Add("missing $name")
    continue
  }

  try {
    $configs[$name] = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
  } catch {
    $errors.Add("${name}: $($_.Exception.Message)")
  }
}

$tileIds = @{}
foreach ($tile in $configs["tiles.json"].items) {
  $tileIds[$tile.id] = $true
}

$countryIds = @{}
foreach ($country in $configs["countries.json"].items) {
  $countryIds[$country.id] = $true
}

$cardIds = @{}
foreach ($card in $configs["cards.json"].items) {
  if ($cardIds.ContainsKey($card.id)) {
    $errors.Add("duplicate card id $($card.id)")
  }
  $cardIds[$card.id] = $true
}

$mapTiles = $configs["map.json"].tiles
$mapIds = @{}
for ($i = 0; $i -lt $mapTiles.Count; $i++) {
  $tile = $mapTiles[$i]
  if ($mapIds.ContainsKey($tile.id)) { $errors.Add("duplicate map id $($tile.id)") }
  $mapIds[$tile.id] = $i
  if (-not $tileIds.ContainsKey($tile.type)) {
    $errors.Add("map tile $i has unknown type $($tile.type)")
  }
  if ($null -ne $tile.owner -and -not $countryIds.ContainsKey($tile.owner)) {
    $errors.Add("map tile $i has unknown owner $($tile.owner)")
  }
  foreach ($neighbor in $tile.neighbors) {
    if ($neighbor -isnot [int] -and $neighbor -isnot [long]) {
      $errors.Add("map tile $i has non-integer neighbor $neighbor")
    } elseif ($neighbor -lt 0 -or $neighbor -ge $mapTiles.Count -or $neighbor -eq $i) {
      $errors.Add("map tile $i has invalid neighbor $neighbor")
    } elseif ($mapTiles[$neighbor].neighbors -notcontains $i) {
      $errors.Add("map edge $i -> $neighbor is not bidirectional")
    }
  }
  if (@($tile.neighbors).Count -eq 0) { $errors.Add("map tile $i is isolated") }
  if (@($tile.neighbors | Select-Object -Unique).Count -ne @($tile.neighbors).Count) {
    $errors.Add("map tile $i has duplicate neighbors")
  }
}

foreach ($country in $configs["countries.json"].items) {
  $start = $country.start_tile
  if ($start -lt 0 -or $start -ge $mapTiles.Count) {
    $errors.Add("invalid start tile for $($country.id)")
  } elseif ($mapTiles[$start].owner -ne $country.id) {
    $errors.Add("start tile is not owned by $($country.id)")
  }
}
foreach ($id in @("world_exchange", "world_military")) {
  if (-not $mapIds.ContainsKey($id)) { $errors.Add("missing world center $id") }
}
if ($errors.Count -eq 0 -and $mapTiles.Count -gt 0) {
  $visited = @{}
  $pending = New-Object System.Collections.Generic.Queue[int]
  $pending.Enqueue(0)
  while ($pending.Count -gt 0) {
    $index = $pending.Dequeue()
    if ($visited.ContainsKey($index)) { continue }
    $visited[$index] = $true
    foreach ($neighbor in $mapTiles[$index].neighbors) { $pending.Enqueue([int]$neighbor) }
  }
  if ($visited.Count -ne $mapTiles.Count) { $errors.Add("map is not fully connected") }
}

$territory = $configs["rts_slice.json"].territory
foreach ($entry in @(@("rent_multipliers", 3), @("upgrade_price_rates", 2))) {
  $values = @($territory.($entry[0]))
  if ($values.Count -ne $entry[1]) { $errors.Add("territory $($entry[0]) has invalid length") }
  foreach ($value in $values) {
    if ($null -eq $value -or $value -is [string] -or $value -is [bool] -or $value -le 0) {
      $errors.Add("territory $($entry[0]) must contain positive numbers")
    }
  }
}
$multipliers = @($territory.rent_multipliers)
if ($multipliers.Count -eq 3 -and ($multipliers[0] -ne 1 -or $multipliers[0] -ge $multipliers[1] -or $multipliers[1] -ge $multipliers[2])) {
  $errors.Add("territory rent multipliers must start at 1 and increase")
}
foreach ($key in @("capture_seconds", "ai_interval", "ai_start", "ai_reserve", "ai_base_alert_radius")) {
  $value = $territory.$key
  if ($null -eq $value -or $value -is [string] -or $value -is [bool] -or $value -le 0) {
    $errors.Add("territory $key must be positive")
  }
}

function Test-PositiveNumber($value) {
  return ($null -ne $value -and ($value -is [int] -or $value -is [long] -or $value -is [double] -or $value -is [decimal]) -and $value -gt 0 -and -not [double]::IsInfinity([double]$value) -and -not [double]::IsNaN([double]$value))
}
$rts = $configs["rts_slice.json"]
foreach ($kind in @("worker", "soldier", "archer", "cavalry", "siege", "mercenary", "guard", "raider", "hq", "barracks", "market", "tower")) {
  $vision = $rts.fog.radius.$kind
  if (-not (Test-PositiveNumber $vision)) { $errors.Add("fog radius $kind must be positive") }
  elseif ($null -ne $rts.units.$kind.range -and $vision -lt $rts.units.$kind.range) { $errors.Add("fog radius $kind must cover its attack range") }
  elseif ($null -ne $rts.buildings.$kind.range -and $vision -lt $rts.buildings.$kind.range) { $errors.Add("fog radius $kind must cover its attack range") }
}
foreach ($key in @("duration", "ai_start")) {
  if (-not (Test-PositiveNumber $rts.development.$key)) { $errors.Add("development $key must be positive") }
}
foreach ($key in @("money", "industry", "food")) {
  if (-not (Test-PositiveNumber $rts.development.cost.$key)) { $errors.Add("development cost $key must be positive") }
}
foreach ($kind in @("soldier", "archer", "cavalry", "siege", "mercenary", "guard", "raider")) {
  $unit = $rts.units.$kind
  foreach ($key in @("hp", "speed", "duration", "damage", "range", "cooldown", "sight")) {
    if (-not (Test-PositiveNumber $unit.$key)) { $errors.Add("$kind $key must be positive") }
  }
  if ($null -ne $unit.required_tier -and $unit.required_tier -notin @(1, 2)) { $errors.Add("$kind has invalid required_tier") }
  if ($null -ne $unit.building_bonus -and -not (Test-PositiveNumber $unit.building_bonus)) { $errors.Add("$kind building_bonus must be positive") }
  if ($null -ne $unit.prefer_buildings -and $unit.prefer_buildings -isnot [bool]) { $errors.Add("$kind prefer_buildings must be boolean") }
  foreach ($key in @("money", "industry", "food")) {
    if ($null -ne $unit.cost.$key -and -not (Test-PositiveNumber $unit.cost.$key)) { $errors.Add("$kind cost $key must be positive when present") }
  }
  foreach ($bonus in $unit.bonus.PSObject.Properties) {
    if ($null -eq $rts.units.($bonus.Name) -or -not (Test-PositiveNumber $bonus.Value)) { $errors.Add("$kind bonus references invalid target or multiplier") }
  }
}

foreach ($key in @("hp", "radius", "duration", "damage", "range", "cooldown")) {
  if (-not (Test-PositiveNumber $rts.buildings.tower.$key)) { $errors.Add("tower $key must be positive") }
}
foreach ($key in @("money", "industry")) {
  if (-not (Test-PositiveNumber $rts.buildings.tower.cost.$key)) { $errors.Add("tower cost $key must be positive") }
}
foreach ($key in @("amount", "interval")) {
  if (-not (Test-PositiveNumber $rts.repair.$key)) { $errors.Add("repair $key must be positive") }
}
if (-not (Test-PositiveNumber $rts.repair.cost.industry) -or $rts.repair.cost.industry -ne [math]::Floor([double]$rts.repair.cost.industry)) { $errors.Add("repair industry cost must be a positive integer") }
if (-not (Test-PositiveNumber $rts.defense.ai_start)) { $errors.Add("defense ai_start must be positive") }

foreach ($key in @("practice", "relaxed", "standard")) {
  $mode = $rts.match_modes.$key
  if (-not $mode.name -or $mode.ai_enabled -isnot [bool]) { $errors.Add("match mode $key requires name and boolean ai_enabled") }
}
foreach ($key in @("ai_first_attack", "ai_train_interval", "ai_attack_interval", "army_limit")) {
  if (-not (Test-PositiveNumber $rts.match_modes.relaxed.$key)) { $errors.Add("relaxed $key must be positive") }
}
foreach ($key in @("money", "industry", "food")) {
  if (-not (Test-PositiveNumber $rts.match_modes.practice.starting_resources.$key)) { $errors.Add("practice starting_resources $key must be positive") }
}

if (-not (Test-PositiveNumber $rts.base_income) -or $rts.base_income -ne [math]::Floor([double]$rts.base_income)) { $errors.Add("base_income must be a positive integer") }
foreach ($key in @("novia", "astra", "seren")) {
  $found = @()
  foreach ($unitKind in $rts.units.PSObject.Properties.Name) {
    if ($rts.units.$unitKind.nation -eq $key) { $found += $unitKind }
  }
  if ($found.Count -ne 1) { $errors.Add("nation $key must have exactly one signature unit") }
}
foreach ($unitKind in $rts.units.PSObject.Properties.Name) {
  $owner = $rts.units.$unitKind.nation
  if ($null -ne $owner -and $owner -notin @("novia", "astra", "seren")) { $errors.Add("$unitKind references invalid nation") }
}
foreach ($key in @("novia", "astra", "seren")) {
  $nation = $rts.nations.$key
  if (-not $nation.name -or -not $nation.summary -or -not $nation.description) { $errors.Add("nation $key requires name, summary and description") }
  $opponent = $nation.ai_opponent
  if (-not $opponent -or $opponent -eq $key -or -not $rts.nations.$opponent) { $errors.Add("nation $key requires a different valid ai_opponent") }
  foreach ($trait in $nation.traits.PSObject.Properties) {
    $value = [double]$trait.Value
    if ($value -le 0 -or $value -ge 2) { $errors.Add("nation $key trait $($trait.Name) must be in (0, 2)") }
  }
}

foreach ($id in $rts.techs.PSObject.Properties.Name) {
  $tech = $rts.techs.$id
  if (-not $tech.name -or -not $tech.branch -or -not $tech.description) { $errors.Add("tech $id requires name, branch and description") }
  if (-not (Test-PositiveNumber $tech.duration)) { $errors.Add("tech $id duration must be positive") }
  if ($tech.required_tier -notin @(1, 2, 3)) { $errors.Add("tech $id has invalid required_tier") }
  foreach ($key in @("money", "industry", "food")) {
    if ($null -ne $tech.cost.$key -and -not (Test-PositiveNumber $tech.cost.$key)) { $errors.Add("tech $id cost $key must be positive when present") }
  }
  foreach ($effect in $tech.effects.PSObject.Properties) {
    if ($effect.Name -notin @("carry_multiplier", "rent_multiplier", "damage_multiplier", "train_speed", "build_speed", "tower_range_flat", "sight_multiplier", "harvest_speed", "tower_damage", "victory_gain") -or -not (Test-PositiveNumber $effect.Value)) { $errors.Add("tech $id has invalid effect $($effect.Name)") }
  }
}
foreach ($id in $rts.ai_research_order) {
  if (-not $rts.techs.$id) { $errors.Add("ai_research_order references unknown tech $id") }
}
if (@($rts.ai_research_order).Count -ne @($rts.ai_research_order | Select-Object -Unique).Count) { $errors.Add("ai_research_order has duplicates") }

if ($errors.Count -gt 0) {
  Write-Host "Data validation failed:"
  foreach ($err in $errors) {
    Write-Host "- $err"
  }
  exit 1
}

Write-Host "Data validation passed."
