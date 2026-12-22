extends Node3D
## Reusable cleaning mechanics. Room scenes register their own targets and positions.

const TOOLS = ["Руки", "Тряпка", "Пылесос", "Швабра", "Спрей", "Скребок", "Губка", "Ёршик", "Веник"]
const TYPES = {
	"wash": ["Стирка",0], "line": ["Сушка",0],
	"sofa": ["Диван",2], "fabric": ["Обивка",6],
	"trash": ["Мусор", 0], "laundry": ["Одежда", 0], "tidy": ["Вещи на местах", 0],
	"bag": ["Вынос мусора", 0],
	"coffee": ["Кофе", 1], "dust": ["Пыль", 1], "crumbs": ["Крошки", 2], "stain": ["Пятна на полу", 3],
	"window": ["Стёкла", 5], "mirror": ["Зеркала", 5], "dish": ["Посуда", 6],
	"bath": ["Сантехника", 6], "toilet": ["Туалет", 7], "debris": ["Подметание", 8],
	"bed": ["Постель", 0],
}
const COLORS = {
	"sofa": Color(0.99,0.83,0.50,1), "fabric": Color(0.39,0.12,0.08,0.91),
	"coffee": Color(0.26,0.10,0.035,0.95), "dust": Color(0.52,0.49,0.41,0.48), "crumbs": Color(0.68,0.45,0.23,0.92),
	"debris": Color(0.38,0.32,0.25,0.75), "stain": Color(0.31,0.20,0.13,0.72),
	"window": Color(0.66,0.63,0.53,0.48), "mirror": Color(0.65,0.60,0.51,0.48),
	"dish": Color(0.46,0.29,0.13,0.75), "bath": Color(0.56,0.42,0.25,0.68),
	"toilet": Color(0.50,0.39,0.22,0.68), "bed": Color(0.61,0.50,0.47,0.7),
}
var tool := 0
var tasks := {}
var surfaces: Array[Node3D] = []
var items: Array[Node3D] = []
var destinations := {}
var carried: Node3D
var original_transform: Transform3D
var camera: Camera3D
var view_tools: Node3D
var view_models: Array[Node3D] = []
var feedback := ""
var feedback_time := 0.0
var exit_marker: Node3D
var bag_spawned := false
var bag_position := Vector3.ZERO
var cloth_dirt := 0.0
var masks := {}
var mug: StaticBody3D
var rings: StaticBody3D
var dish: StaticBody3D
var mug_in_basin := false

func initialize(cam: Camera3D) -> void:
	camera = cam
	view_tools = Node3D.new()
	cam.add_child(view_tools)
	view_tools.position = Vector3(0.24,-0.23,-0.76)
	_build_tools()
	set_tool(0)

func register(kind: String) -> void:
	if not tasks.has(kind):
		tasks[kind] = Vector2i.ZERO
	tasks[kind].y += 1

func notify_done(kind: String) -> void:
	tasks[kind].x = mini(tasks[kind].x+1,tasks[kind].y)

func finished() -> bool:
	if tasks.is_empty(): return false
	for amount in tasks.values():
		if amount.x < amount.y: return false
	return true

func task_text() -> String:
	var entries: Array[String] = []
	for kind in tasks:
		var amount: Vector2i = tasks[kind]
		if kind=="wash" and wash_state==Wash.RUNNING:
			entries.append("Стирка %d с" % ceili(remaining))
			continue
		entries.append("%s %d/%d" % [TYPES[kind][0],amount.x,amount.y])
	var lines: Array[String] = []
	for i in range(0,entries.size(),2):
		lines.append(entries[i] + ("   ·   "+entries[i+1] if i+1<entries.size() else ""))
	return "\n".join(lines)

func set_tool(value: int) -> void:
	if is_instance_valid(carried): return
	tool = posmod(value,TOOLS.size())
	for i in view_models.size():
		view_models[i].visible = i == tool

func _material(color: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.92
	if color.a < 1:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _box(parent: Node3D, p: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var b = MeshInstance3D.new()
	b.mesh = BoxMesh.new()
	b.mesh.size = size
	b.material_override = _material(color)
	parent.add_child(b)
	b.position = p
	return b

# Irregular alpha masks keep dirt patches from appearing as opaque checkerboard squares.
func _dirt_mask(kind: String) -> ImageTexture:
	if masks.has(kind): return masks[kind]
	var img=Image.create(48,48,false,Image.FORMAT_RGBA8)
	var noise=FastNoiseLite.new()
	noise.seed=1357+kind.hash()%997
	noise.frequency=0.16
	for y in 48:
		for x in 48:
			var q=Vector2(float(x)/23.5-1.0,float(y)/23.5-1.0)
			var n=noise.get_noise_2d(x,y)
			var alpha=clampf((1.05-q.length()+n*0.52)*2.1,0,1)
			if kind=="coffee":
				var radius=q.length()+n*0.055
				alpha=clampf(1.0-absf(radius-0.77)*9.0,0,1)+0.16*alpha
			elif kind in ["crumbs","debris","sofa"]:
				alpha*=1.0 if n>0.14 else 0.0
			elif kind in ["window","mirror"]:
				alpha*=clampf(0.55+n,0.12,0.8)
			else:
				alpha*=clampf(0.64+n*0.9,0.12,1.0)
			img.set_pixel(x,y,Color(1,1,1,alpha))
	var texture=ImageTexture.create_from_image(img)
	masks[kind]=texture
	return texture

func _body(p: Vector3, size: Vector3, normal := Vector3.BACK) -> StaticBody3D:
	var body = StaticBody3D.new()
	add_child(body)
	body.position = p
	body.basis = Basis(Quaternion(Vector3.BACK,normal.normalized()))
	body.set_meta("job",-1)
	# Layer 2 is ray-query only. The player collides with furniture and walls, not the dirt.
	body.collision_layer = 2
	body.collision_mask = 0
	var shape = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	return body

## Put the surface center just above the existing mesh. Width/height are in its plane.
## Each cell is independently scrubbed; a single stationary stroke cannot clean the whole patch.
func add_surface(kind: String, center: Vector3, size: Vector2, normal := Vector3.UP, grid := Vector2i(3,3), greasy := false) -> Node3D:
	assert(COLORS.has(kind))
	var patch = _body(center,Vector3(size.x,size.y,0.012),normal)
	patch.set_meta("clean_kind",kind)
	patch.set_meta("clean_type","surface")
	patch.set_meta("size",size)
	patch.set_meta("grid",grid)
	patch.set_meta("greasy",greasy)
	patch.set_meta("complete",false)
	var cells: Array[MeshInstance3D] = []
	for y in grid.y:
		for x in grid.x:
			var tile = MeshInstance3D.new()
			var quad = QuadMesh.new()
			quad.size = size/Vector2(grid)*0.89
			tile.mesh = quad
			var mat = _material(COLORS[kind])
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.albedo_texture = _dirt_mask(kind)
			if kind in ["crumbs","debris","sofa"]:
				quad.size *= 0.58
			tile.material_override = mat
			patch.add_child(tile)
			tile.position = Vector3((x+0.5)/grid.x*size.x-size.x/2,(y+0.5)/grid.y*size.y-size.y/2,0.009)
			tile.rotation.z = sin(float(x*7+y*13))*0.2
			tile.set_meta("amount",1.0)
			tile.set_meta("wet",0.0)
			cells.append(tile)
	patch.set_meta("cells",cells)
	surfaces.append(patch)
	register(kind)
	return patch

func add_item(kind: String, p: Vector3, variant := 0) -> Node3D:
	assert(kind in ["trash","laundry","tidy","bag"])
	var item = _body(p,Vector3(0.28,0.22,0.28))
	item.set_meta("clean_kind",kind)
	item.set_meta("clean_type","item")
	item.set_meta("complete",false)
	if kind=="laundry":
		var palette = fabrics
		_box(item,Vector3.ZERO,Vector3(0.25,0.045,0.21),palette[variant%3]).rotation.y=0.25
		_box(item,Vector3(0,0.028,-0.018),Vector3(0.15,0.04,0.2),palette[variant%3]).rotation.y=-0.2
	elif kind=="tidy":
		_box(item,Vector3.ZERO,Vector3(0.17,0.045,0.25),Color("8b6f91"))
		_box(item,Vector3(0,-0.003,0.013),Vector3(0.16,0.02,0.23),Color("e6dfc9"))
	elif kind=="bag":
		_box(item,Vector3.ZERO,Vector3(0.27,0.38,0.27),Color("32383b"))
		_box(item,Vector3(0,0.20,0),Vector3(0.09,0.06,0.09),Color("32383b"))
	else:
		var palette = [Color("b68656"),Color("71979c"),Color("c9c4af")]
		var mesh = _box(item,Vector3.ZERO,Vector3(0.19,0.12,0.24),palette[variant%3])
		mesh.rotation=Vector3(0.2,variant*0.9,0.15)
		_box(item,Vector3(0,0.06,0),Vector3(0.16,0.02,0.08),Color("eee3cf"))
	items.append(item)
	if kind!="bag": register(kind)
	return item

func add_destination(kind: String, p: Vector3) -> Node3D:
	var bin = _body(p,Vector3(0.46,0.44,0.43))
	bin.set_meta("clean_type","destination")
	bin.set_meta("clean_kind",kind)
	var color=Color("658680") if kind=="laundry" else Color("69777a") if kind=="trash" else Color("b18c68")
	_box(bin,Vector3(0,-0.18,0),Vector3(0.46,0.08,0.43),color)
	for x in [-1,1]:
		_box(bin,Vector3(x*0.21,0,0),Vector3(0.045,0.38,0.43),color)
	for z in [-1,1]:
		_box(bin,Vector3(0,0,z*0.19),Vector3(0.42,0.38,0.045),color)
	destinations[kind]=bin
	return bin

func add_rinse_station(p: Vector3) -> Node3D:
	var basin=add_destination("rinse",p)
	return basin

## The exit can be registered anywhere near the actual apartment door.
func add_exit(p: Vector3, bag_start: Vector3) -> void:
	exit_marker = _body(p,Vector3(0.65,0.28,0.55))
	exit_marker.set_meta("clean_kind","bag")
	exit_marker.set_meta("clean_type","destination")
	_box(exit_marker,Vector3(0,-0.11,0),Vector3(0.65,0.04,0.55),Color("546d56"))
	bag_position=bag_start
	register("bag")

func add_coffee_break(top: Vector3) -> void:
	add_surface("dust",top+Vector3(-0.49,0.012,0),Vector2(0.36,0.54))
	add_surface("crumbs",top+Vector3(0,0.012,-0.19),Vector2(0.48,0.24),Vector3.UP,Vector2i(3,2))
	add_surface("dust",top+Vector3(0.49,0.012,0),Vector2(0.36,0.54))
	rings=add_surface("coffee",top+Vector3(0,0.012,0.13),Vector2(0.41,0.21),Vector3.UP,Vector2i(2,1),true)
	mug=_body(top+Vector3(-0.1025,0.095,0.13),Vector3(0.21,0.19,0.19))
	mug.set_meta("clean_kind","dish")
	mug.set_meta("clean_type","item")
	var cup=MeshInstance3D.new()
	cup.mesh=CylinderMesh.new()
	cup.mesh.top_radius=0.088
	cup.mesh.bottom_radius=0.071
	cup.mesh.height=0.19
	cup.material_override=_material(Color("f4e3bf"))
	mug.add_child(cup)
	var handle=MeshInstance3D.new()
	handle.mesh=TorusMesh.new()
	handle.mesh.inner_radius=0.035
	handle.mesh.outer_radius=0.053
	handle.material_override=cup.material_override
	mug.add_child(handle)
	handle.rotation.x=PI/2
	handle.position.x=0.091
	var basin=destinations["rinse"]
	_box(basin,Vector3(0,0.115,0),Vector3(0.38,0.01,0.34),Color("78bdca"))
	dish=add_surface("dish",mug.position+Vector3.UP*0.096,Vector2(0.126,0.126),Vector3.UP,Vector2i(2,2))
	dish.reparent(mug)
	dish.collision_layer=0

func take(item: Node3D) -> bool:
	if is_instance_valid(carried) or tool!=0 or item.get_meta("complete",false): return false
	carried=item
	original_transform=item.global_transform
	item.collision_layer=0
	item.collision_mask=0
	return true

func cancel_carry() -> void:
	if not is_instance_valid(carried): return
	carried.global_transform=original_transform
	carried.collision_layer=2
	carried.collision_mask=0
	carried=null

func deposit(bin: Node3D) -> bool:
	if not is_instance_valid(carried): return false
	var kind: String = carried.get_meta("clean_kind")
	if carried==mug:
		if bin!=destinations["rinse"]: return false
		mug.global_transform=Transform3D(Basis.IDENTITY,bin.global_position+Vector3.UP*0.19)
		mug.set_meta("clean_type","washing")
		mug_in_basin=true
		carried=null
		dish.collision_layer=2
		return true
	if bin.get_meta("clean_kind","")!=kind: return false
	if kind=="laundry" and drum:
		var piece=_box(drum,Vector3.ZERO,Vector3(0.19,0.095,0.02),carried.get_child(1).material_override.albedo_color)
		piece.rotation.z=tasks.laundry.x*TAU/3
		piece.position=Vector3(0,-0.135,0).rotated(Vector3.BACK,piece.rotation.z)
	if kind=="line":
		hang_laundry()
		bundle=null
	carried.set_meta("complete",true)
	carried.hide()
	carried.queue_free()
	carried=null
	notify_done(kind)
	if kind=="trash" and tasks["trash"].x==tasks["trash"].y and is_instance_valid(exit_marker) and not bag_spawned:
		bag_spawned=true
		add_item("bag",bag_position)
	return true

func tick(dt: float, active: bool) -> void:
	advance_wash(dt)
	feedback_time=maxf(0,feedback_time-dt)
	if is_instance_valid(carried):
		carried.global_position=camera.to_global(Vector3(0.25,-0.24,-0.85))
		carried.global_basis=camera.global_basis
	view_tools.position=Vector3(0.24,-0.23,-0.76)+Vector3(sin(Time.get_ticks_msec()*0.02)*0.032 if active else 0,0,0)
	view_tools.visible=not is_instance_valid(carried)

func key_interact(obj: Node3D) -> void:
	if not is_instance_valid(obj) or not obj.has_meta("clean_type"): return
	var role: String = obj.get_meta("clean_type")
	if role=="item":
		if not take(obj): _say("Выбери руки (1), чтобы поднять предмет")
	elif role=="destination":
		if obj==destinations.get("laundry") and drum and not is_instance_valid(carried):
			use_machine()
		elif obj.get_meta("clean_kind")=="rinse" and not is_instance_valid(carried):
			cloth_dirt=0
			_say("Тряпка промыта")
		elif deposit(obj): _say("7 — губка. Вымой кружку внутри" if obj==destinations["rinse"] else "Готово!")
		elif is_instance_valid(carried): _say("Это не то место для предмета")

func _say(message: String) -> void:
	feedback=message
	feedback_time=1.6

func progress_of(obj: Node3D) -> float:
	var cells: Array = obj.get_meta("cells",[])
	if cells.is_empty(): return 0
	var left := 0.0
	for tile in cells: left+=float(tile.get_meta("amount"))
	return 1.0-left/cells.size()

func scrub_at(obj: Node3D, hit: Vector3, dt: float) -> void:
	if not is_instance_valid(obj) or obj.get_meta("clean_type","")!="surface" or obj.get_meta("complete",false) or is_instance_valid(carried): return
	if obj==rings and not mug_in_basin: return
	if obj==dish and not mug_in_basin: return
	var kind: String = obj.get_meta("clean_kind")
	var chosen: int = TYPES[kind][1]
	var needs_spray: bool = kind in ["window","mirror"] or obj.get_meta("greasy",false)
	if tool!=chosen and not (needs_spray and tool==4): return
	if tool==1 and cloth_dirt>=1: return
	var local=obj.to_local(hit)
	var size: Vector2=obj.get_meta("size")
	var grid: Vector2i=obj.get_meta("grid")
	var x=clampi(floori((local.x/size.x+0.5)*grid.x),0,grid.x-1)
	var y=clampi(floori((local.y/size.y+0.5)*grid.y),0,grid.y-1)
	var cell: MeshInstance3D=obj.get_meta("cells")[y*grid.x+x]
	var amount: float=cell.get_meta("amount")
	if amount<=0: return
	var spray: float=cell.get_meta("wet")
	if tool==4:
		cell.set_meta("wet",minf(1,spray+dt*4))
		cell.material_override.albedo_color=Color(0.63,0.84,0.92,0.55)
		return
	if needs_spray and spray<0.7: return
	var rate=4.2 if tool in [2,8,0] else 2.5
	var change=minf(amount,dt*rate)
	amount=maxf(0,amount-change)
	cell.set_meta("amount",amount)
	if tool==1 and destinations.has("rinse"): cloth_dirt=minf(1,cloth_dirt+change*0.07)
	var color: Color=COLORS[kind]
	color.a*=amount
	cell.material_override.albedo_color=color
	cell.visible=amount>0
	if progress_of(obj)>=1.0:
		obj.set_meta("complete",true)
		obj.collision_layer=0
		obj.hide()
		notify_done(kind)
		_say("Чисто!")

func hint_for(obj: Node3D) -> String:
	if feedback_time>0: return feedback
	if is_instance_valid(carried) and carried==bundle:
		return "E — развесить" if obj==rack else "Отнеси бельё на сушилку рядом с дверью   ·   Q — вернуть"
	if is_instance_valid(carried) and carried.get_meta("clean_kind")=="laundry":
		return "E — загрузить" if obj==destinations.laundry else "Отнеси одежду в машинку у стола   ·   Q — вернуть"
	if is_instance_valid(carried) and carried==mug:
		return "E — поставить в воду" if obj==destinations["rinse"] else "Отнеси кружку в таз с водой слева от стола   ·   Q — вернуть"
	if not is_instance_valid(obj) or not obj.has_meta("clean_type"):
		return "Q — вернуть предмет" if is_instance_valid(carried) else ""
	var kind: String=obj.get_meta("clean_kind")
	var role: String=obj.get_meta("clean_type")
	if not is_instance_valid(carried):
		if obj==destinations.get("laundry") and drum: return wash_hint()
		if obj==rack: return "Сушилка для чистого белья" if wash_state!=Wash.HUNG else "Бельё развешено"
		if obj==bundle: return wash_hint()
	if kind=="sofa": return "Крошки на диване   ·   3 — пылесос, удерживай ЛКМ"
	if kind=="fabric": return "Пятно на обивке   ·   5 — спрей, затем 7 — губка"
	if obj==mug or obj==rings and not mug_in_basin:
		return "Кружка   ·   1 — руки, E — взять и отнести в таз"
	if obj==dish: return "7 — губка   ·   Проведи по пятнам внутри кружки с зажатой ЛКМ"
	if obj==rings and cloth_dirt<1: return "Следы кофе   ·   5 — спрей на оба следа, затем 2 — тряпка"
	if role=="item": return "E — поднять" if tool==0 else "1 — руки"
	if role=="destination":
		if kind=="rinse": return "E — промыть тряпку"
		if is_instance_valid(carried):
			return "E — положить" if carried.get_meta("clean_kind")==kind else "Не подходит"
		return ""
	if TYPES[kind][1]==1 and cloth_dirt>=1: return "Промой тряпку в ёмкости с водой (E)"
	var required: int=TYPES[kind][1]
	if kind in ["window","mirror"] or obj.get_meta("greasy",false):
		return "ЛКМ — распылить по грязи" if tool==4 else "5 — спрей, затем %d — %s" % [required+1,TOOLS[required]] if tool!=required else "ЛКМ — очистить обработанные участки"
	return "ЛКМ — провести по загрязнению" if tool==required else "%d — %s" % [required+1,TOOLS[required]]

func _build_tools() -> void:
	for i in TOOLS.size():
		var model=Node3D.new()
		view_tools.add_child(model)
		view_models.append(model)
		var c=Color("6b928b")
		if i==1:
			_box(model,Vector3.ZERO,Vector3(0.25,0.045,0.18),Color("d8b15f"))
		elif i in [2,3,7,8]:
			_box(model,Vector3(0,-0.07,0.12),Vector3(0.035,0.035,0.49),Color("8a8f8c"))
			_box(model,Vector3(0,-0.06,-0.15),Vector3(0.27 if i!=7 else 0.12,0.065,0.14),c)
			_box(model,Vector3(0,-0.104,-0.15),Vector3(0.27 if i!=7 else 0.12,0.04,0.13),Color("c0bd9e"))
		elif i==4:
			_box(model,Vector3.ZERO,Vector3(0.12,0.24,0.10),Color("7caabc"))
			_box(model,Vector3(0,0.145,-0.03),Vector3(0.13,0.06,0.14),Color("e6e3d8"))
		elif i==5:
			_box(model,Vector3(0,0,0.07),Vector3(0.045,0.04,0.22),c)
			_box(model,Vector3(0,0,-0.08),Vector3(0.29,0.035,0.06),Color("323c3e"))
		elif i==6:
			_box(model,Vector3.ZERO,Vector3(0.15,0.055,0.10),Color("e7b658"))
			_box(model,Vector3(0,-0.035,0),Vector3(0.15,0.018,0.1),Color("50734d"))

enum Wash { LOAD, RUNNING, READY, HUNG }
const CYCLE_SECONDS := 20.0
var wash_state := Wash.LOAD
var remaining := 0.0
var drum: Node3D
var light: MeshInstance3D
var bundle: StaticBody3D
var rack: StaticBody3D
var fabrics := [Color("ad697c"),Color("7796a2"),Color("b5a689")]

func add_laundry(machine_pos: Vector3, rack_pos: Vector3) -> void:
	var machine=_body(machine_pos,Vector3(0.7,0.9,0.68))
	machine.rotation.y=PI/2
	machine.collision_layer=1
	machine.set_meta("clean_type","destination")
	machine.set_meta("clean_kind","laundry")
	destinations["laundry"]=machine
	register("wash")
	register("line")
	_box(machine,Vector3.ZERO,Vector3(0.7,0.9,0.68),Color("eee9dc"))
	_box(machine,Vector3(0,0.33,0.35),Vector3(0.61,0.13,0.025),Color("324749"))
	light=_box(machine,Vector3(0.19,0.33,0.37),Vector3(0.14,0.045,0.02),Color("adc1bb"))
	for i in 3:
		_box(machine,Vector3(-0.23+i*0.06,0.33,0.37),Vector3(0.034,0.044,0.02),Color("ebdbbb"))
	for i in 2:
		var disc=MeshInstance3D.new()
		disc.mesh=CylinderMesh.new()
		disc.mesh.top_radius=0.28-i*0.04
		disc.mesh.bottom_radius=disc.mesh.top_radius
		disc.mesh.height=0.036
		disc.material_override=_material(Color("354953") if i else Color("98a5aa"))
		machine.add_child(disc)
		disc.rotation.x=PI/2
		disc.position=Vector3(0,-0.072,0.355+i*0.025)
	drum=Node3D.new()
	machine.add_child(drum)
	drum.position=Vector3(0,-0.072,0.406)
	rack=_body(rack_pos,Vector3(1.16,1.08,0.34))
	rack.collision_layer=1
	rack.set_meta("clean_type","destination")
	rack.set_meta("clean_kind","line")
	for side in [-1,1]:
		_box(rack,Vector3(0.55*side,0,0),Vector3(0.035,1.08,0.035),Color("527579"))
		_box(rack,Vector3(0.55*side,-0.52,0),Vector3(0.055,0.04,0.34),Color("527579"))
	_box(rack,Vector3(0,0.52,0),Vector3(1.16,0.035,0.035),Color("e5cfac"))

func wash_hint() -> String:
	match wash_state:
		Wash.LOAD:
			return "E — начать стирку" if tasks.laundry.x==tasks.laundry.y else "Собери одежду и загрузи её в машинку"
		Wash.RUNNING: return "Стирка   ·   осталось %d с" % ceili(remaining)
		Wash.READY: return "1 — руки   ·   E — забрать чистое бельё"
	return "Бельё развешено"

func use_machine() -> void:
	if wash_state==Wash.LOAD and tasks.laundry.x==tasks.laundry.y:
		wash_state=Wash.RUNNING
		remaining=CYCLE_SECONDS
		light.material_override.albedo_color=Color("f7b347")
		_say("Стирка началась. Пока можно продолжить уборку")
	elif wash_state==Wash.READY and tool==0:
		take(bundle)
	else:
		_say(wash_hint())

func advance_wash(dt: float) -> void:
	if wash_state!=Wash.RUNNING: return
	remaining=maxf(0,remaining-dt)
	drum.rotation.z+=dt*(3.0 if remaining>5 else 7.0)
	if remaining>0: return
	wash_state=Wash.READY
	notify_done("wash")
	light.material_override.albedo_color=Color("6ee4ab")
	bundle=_body(destinations.laundry.position+Vector3.UP*0.53,Vector3(0.34,0.16,0.26))
	bundle.set_meta("clean_kind","line")
	bundle.set_meta("clean_type","item")
	for i in drum.get_child_count():
		var piece=drum.get_child(i)
		piece.hide()
		_box(bundle,Vector3(0,i*0.05-0.05,0),Vector3(0.32,0.05,0.22),piece.material_override.albedo_color)
	_say("Стирка закончена! Забери бельё с машинки")

func hang_laundry() -> void:
	for i in drum.get_child_count():
		var x=(i-1)*0.34
		var tint=drum.get_child(i).material_override.albedo_color
		_box(rack,Vector3(x,0.28,0),Vector3(0.3,0.5,0.055),tint)
		_box(rack,Vector3(x,0.38,-0.035),Vector3(0.30,0.29,0.02),tint.lightened(0.1))
		for side in [-1,1]:
			_box(rack,Vector3(x+side*0.11,0.515,0),Vector3(0.026,0.09,0.09),Color("ebbe6c"))
	wash_state=Wash.HUNG

func add_sofa(seat: Vector3) -> void:
	add_surface("sofa",seat+Vector3(0,0,-0.49),Vector2(0.46,0.70),Vector3.UP,Vector2i(2,3))
	add_surface("fabric",seat+Vector3(0,0,0.49),Vector2(0.43,0.48),Vector3.UP,Vector2i(2,2),true)

## Temporary placement for the existing studio scene. Replace only this list in Alia's apartment.
func populate_studio(table_top: Vector3, seat: Vector3) -> void:
	for i in 5:
		var p=[Vector3(-1.5,0.11,0.7),Vector3(-0.9,0.11,-1.8),Vector3(0.67,0.11,0.2),Vector3(1.5,0.11,1.6),Vector3(2.4,0.11,-2.2)][i]
		add_item("trash",p,i)
	for p in [Vector3(-0.3,0.012,1.15),Vector3(-1.1,0.012,-0.6),Vector3(1.4,0.012,-1.5)]:
		add_surface("stain",p,Vector2(0.72,0.64))
	add_surface("stain",Vector3(0.65,0.012,-0.7),Vector2(0.5,0.45),Vector3.UP,Vector2i(2,2),true)
	add_surface("crumbs",Vector3(1.9,0.014,0.2),Vector2(0.7,0.65))
	add_surface("debris",Vector3(-2.5,0.014,-0.65),Vector2(0.65,0.6))
	for x in [-1.4,-0.55,0.55,1.4]:
		add_surface("window",Vector3(x,1.48,-2.96),Vector2(0.60,0.66),Vector3.BACK,Vector2i(3,3))
	for i in 3:
		add_item("laundry",Vector3(-2.3+i*0.45,0.11,-1.8+i*0.24),i)
	add_item("tidy",Vector3(-0.6,0.11,2.1))
	add_item("tidy",Vector3(0.8,0.11,2.4))
	add_destination("trash",Vector3(3.1,0.22,2.3))
	add_laundry(Vector3(-3.6,0.45,1.78),Vector3(1.78,0.54,2.7))
	add_sofa(seat)
	add_destination("tidy",Vector3(-3.1,0.22,0.7))
	add_rinse_station(Vector3(-3.25,0.22,-0.15))
	add_coffee_break(table_top)
	add_exit(Vector3(0.45,0.15,2.7),Vector3(3.0,0.24,1.85))

