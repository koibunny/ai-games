extends SceneTree

const Catalog = preload("res://scripts/catalog.gd")
const Battle = preload("res://scripts/battle.gd")
const Game = preload("res://scripts/game_service.gd")

func _initialize():
	var c = Catalog.new()
	print("Catalog: ",c.species.size()," species, ",c.skills.size()-1," skills; errors: ",c.validate())
	var b = Battle.new()
	var p = c.create_mon("sp_002",3,1)
	var e = c.create_mon("sp_001",2,2)
	var r = {"seed":12345}
	var capture = {"seed":98765}
	var state = b.start(e,0,r)
	b.resolve(state,[p],{"kind":"skill","index":0},r,capture)
	print("Battle log: ",state.log)
	quit(0)
