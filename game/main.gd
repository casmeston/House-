extends Node3D
var room
const CleaningLevel = preload("res://cleaning.gd")
var cleaning
var controls
var swatches: Array[ColorRect] = []
var player
var cam
var hud
var tasks
var task_panel
var task_accent
var hint
var pause
var bar
var dot
var sound
var level=0
var count=[0,0,0]
var target
var progress=0.0
var shade=0
var finished=false
var paint=["78988c","b67558","657f97","dfc694"]
var shades=["Шалфей","Терракота","Шторм","Песок"]
var furniture=[]
var held
var turn=0
var valid=false
var saved
var pickup
var moved=false
var materials={}
var size_x=4.0
const WOOD="ac7954"
const TRIM="efe4ce"
const IRON="393c39"
const HAND_BASE=Vector3(0.205,-0.04,-0.49)

func mat(c,tex=""):
	var key=c+tex
	if materials.has(key): return materials[key]
	var m=StandardMaterial3D.new()
	m.albedo_color=Color(c)
	m.roughness=0.94
	if tex!="":
		var texture_path="res://"+tex+".png"
		if ResourceLoader.exists(texture_path):
			m.albedo_texture=load(texture_path)
		else:
			if ResourceLoader.exists("res://"+tex+".svg"):
				m.albedo_texture=load("res://"+tex+".svg")
			elif tex=="stain":
				m.albedo_color=Color("51463d",0.72)
		if tex=="stain":
			m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		else:
			m.uv1_triplanar=true
			m.uv1_scale=Vector3.ONE*(0.46 if tex=="oak" else 0.85)
			m.uv1_world_triplanar=true
	materials[key]=m
	return m

func box(parent,p,s,c,t=""):
	var b=MeshInstance3D.new()
	b.mesh=BoxMesh.new()
	b.mesh.size=s
	b.material_override=mat(c,t)
	parent.add_child(b)
	b.position=p
	return b

func solid(p,s,k=-1):
	var obj=StaticBody3D.new()
	room.add_child(obj)
	obj.position=p
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=s
	obj.add_child(shape)
	obj.set_meta("job",k)
	if k>=0 and k<3: count[k]+=1
	return obj

func wall(p,s,c,t=""):
	var w=solid(p,s)
	box(w,Vector3.ZERO,s,c,t)

func label(x,y,w,h,sz,center=false):
	var l=Label.new()
	hud.add_child(l)
	l.position=Vector2(x,y)
	l.size=Vector2(w,h)
	l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	if center: l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size",sz)
	l.add_theme_color_override("font_color",Color("fff5df"))
	l.add_theme_color_override("font_shadow_color",Color("162320"))
	return l

func panel(x,y,w,h):
	var p=ColorRect.new()
	hud.add_child(p)
	p.color=Color("13292be8")
	p.position=Vector2(x,y)
	p.size=Vector2(w,h)
	return p

func _ready():
	hud=CanvasLayer.new()
	add_child(hud)
	task_panel=panel(23,24,312,226)
	task_accent=panel(23,24,5,226)
	task_accent.color=Color("efae66")
	tasks=label(45,28,285,182,19)
	panel(0,668,1280,52)
	controls=label(0,668,1280,52,16,true)
	controls.text="WASD   Ходьба    Shift   Бег       ЛКМ   Действие       1–4   Краска       ПКМ   Перенос мебели       Z   Отменить перенос    F   Тени       Esc   Меню"
	hint=label(0,555,1280,65,23,true)
	dot=label(625,342,30,36,26,true)
	dot.text="•"
	bar=panel(540,405,0,6)
	bar.color=Color("f9bb70")
	selected=panel(42,210,47,24)
	selected.color=Color("fff1cf")
	for i in 4:
		var swatch=panel(45+i*54,213,41,18)
		swatch.color=Color(paint[i])
		swatches.append(swatch)
	pause=panel(0,0,1280,720)
	var msg=label(0,0,1280,720,26,true)
	msg.reparent(pause)
	msg.text="С В Е Т   В   О К Н А Х\n\nПауза  /  Заказы\n\nEnter    Продолжить\nF1    Уборка (тестовая студия)\nF2    Мансарда\n\nВыбор заказа начнёт его заново.\n\nQ    Выйти"
	sound=AudioStreamPlayer.new()
	add_child(sound)
	build(0)
	menu(false)
	if "--test" in OS.get_cmdline_user_args(): check()

func menu(on):
	pause.visible=on
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED

func build(n):
	cleaning=null
	if room: room.free()
	room=Node3D.new()
	add_child(room)
	level=n
	selected.visible=n!=0
	task_panel.size=Vector2(312,226) if n else Vector2(394,290)
	task_accent.size.y=task_panel.size.y
	tasks.size=Vector2(285,182) if n else Vector2(361,278)
	tasks.add_theme_font_size_override("font_size",19 if n else 16)
	for swatch in swatches: swatch.visible=n!=0
	controls.text="WASD — ходьба    Shift — бег    E — взять / положить    ЛКМ — чистить    Q — вернуть    Esc — меню\n1 Руки    2 Тряпка    3 Пылесос    4 Швабра    5 Спрей    6 Скребок    7 Губка    8 Ёршик    9 Веник" if n==0 else "WASD — ходьба    Shift — бег    ЛКМ — действие    1–4 — краска    ПКМ — перенос мебели    Z — отмена    F — тени    Esc — меню"
	count=[0,0,0]
	furniture=[]
	held=null
	target=null
	moved=false
	progress=0.0
	finished=false
	size_x=4.0 if n==0 else 3.25
	var a=size_x
	player=CharacterBody3D.new()
	room.add_child(player)
	player.position=Vector3(0,0.04,2.38)
	var body=CollisionShape3D.new()
	body.shape=CapsuleShape3D.new()
	body.shape.radius=0.245
	body.shape.height=1.65
	body.position.y=0.825
	player.add_child(body)
	cam=Camera3D.new()
	player.add_child(cam)
	cam.position.y=1.50
	cam.rotation.x=-0.2
	cam.fov=71
	cam.current=true
	history.clear()
	blocked_until=0
	setup_tools()
	var env=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("bbd9e3" if !n else "ffddba")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("fff6ed")
	env.environment.ambient_light_energy=0.68
	room.add_child(env)
	var sun=DirectionalLight3D.new()
	sun.name="Sun"
	room.add_child(sun)
	sun.rotation_degrees=Vector3(-29,156,0)
	sun.light_color=Color("ffe6bf" if !n else "ffca95")
	sun.light_energy=1.25
	sun.shadow_enabled=true
	sun.directional_shadow_max_distance=19
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	var plaster="e7dcc6" if !n else "c3ccca"
	wall(Vector3(0,-0.1,0),Vector3(a*2,0.2,6),"d5ad85" if !n else "a98169","oak")
	wall(Vector3(0,3.1,0),Vector3(a*2,0.2,6),TRIM)
	wall(Vector3(0,1.5,3.1),Vector3(a*2,3,0.2),plaster,"lime")
	wall(Vector3(a+0.1,1.5,0),Vector3(0.2,3,6),plaster,"lime")
	for i in 6:
		var s=Vector3(0.2,3,1)
		var tile=solid(Vector3(-a-0.1,1.5,i-2.5),s,2 if n else -1)
		box(tile,Vector3.ZERO,s,"a59881" if i%2 else "b1a68d","lime")
		if n: box(tile,Vector3(0.102,1.48,0),Vector3(0.01,0.04,1),"e8af63")
	for side in [-1,1]:
		wall(Vector3(side*(a+1.85)/2,1.5,-3.1),Vector3(a-1.85,3,0.2),plaster,"lime")
		box(room,Vector3(side*(a-0.025),0.065,0),Vector3(0.05,0.13,6),TRIM)
		box(room,Vector3(0,0.065,side*2.975),Vector3(a*2,0.13,0.05),TRIM)
	wall(Vector3(0,0.39,-3.1),Vector3(3.7,0.78,0.2),plaster)
	wall(Vector3(0,2.86,-3.1),Vector3(3.7,0.28,0.2),plaster)
	solid(Vector3(0,1.75,-3.12),Vector3(3.7,1.94,0.05))
	for i in 5: box(room,Vector3(-1.85+i*0.925,1.75,-3),Vector3(0.07,2,0.125),WOOD)
	for h in [0.78,2.22,2.72]: box(room,Vector3(0,h,-3),Vector3(3.84,0.075,0.15),WOOD)
	box(room,Vector3(0,0.77,-2.91),Vector3(4,0.09,0.35),TRIM)
	for i in 20:
		var h=sin(i*4.5)*1.6
		var p=Vector3(i*1.1-10, h-3,-10-i%3)
		box(room,p,Vector3(1.09,6,2),["7f938a","91a09c","adb6ac"][i%3])
		if !n:
			var tree=MeshInstance3D.new()
			tree.mesh=SphereMesh.new()
			tree.mesh.radial_segments=9
			tree.mesh.rings=5
			tree.material_override=mat(["648166","819965","536f5b"][i%3])
			room.add_child(tree)
			tree.position=p+Vector3(0,3,2)
			tree.scale=Vector3(2,1.6,2)
	if n:
		for z in [-2,0,2]: box(room,Vector3(0,2.87,z),Vector3(2*a,0.26,0.2),WOOD,"oak")
	else:
		for i in 10: box(room,Vector3(a-0.04,1.5,-2.92+i*0.14),Vector3(0.07,3,0.09),WOOD,"oak")
	box(room,Vector3(0,2.78,0),Vector3(0.035,0.44,0.035),IRON)
	box(room,Vector3(0,2.5,0),Vector3(0.72,0.2,0.72),IRON)
	box(room,Vector3(0,2.39,0),Vector3(0.68,0.025,0.68),"fff4c2").material_override.emission_enabled=true
	box(room,Vector3(0,1.1,2.96),Vector3(1.1,2.2,0.08),WOOD,"oak")
	box(room,Vector3(0.4,1,2.89),Vector3(0.17,0.04,0.08),IRON)
	for i in 3:
		box(room,Vector3(a-0.06,1.7,-0.45+i*0.84),Vector3(0.08,1.08,0.7),IRON)
		box(room,Vector3(a-0.11,1.7,-0.45+i*0.84),Vector3(0.025,0.98,0.6),TRIM)
		box(room,Vector3(a-0.13,1.7,-0.45+i*0.84),Vector3(0.02,0.76,0.45),paint[(i+n)%4])
		if !n: continue
		var pos=Vector3(-1.4+i*1.3,0.01,[-0.8,0.86,-1.7][i])
		var dirt=solid(pos,Vector3(0.88,0.018,0.88),1)
		var stain=MeshInstance3D.new()
		stain.mesh=PlaneMesh.new()
		stain.mesh.size=Vector2(1.18,1.18)
		stain.material_override=mat("ffffff","stain")
		dirt.add_child(stain)
	for i in (5 if n else 0):
		var p=[Vector2(-1.8,0.8),Vector2(-0.9,-1.8),Vector2(0.67,0.2),Vector2(1.5,1.6),Vector2(2.4,-2.2)][i]
		if n: p=[Vector2(-1,1.4),Vector2(-1.85,-1.7),Vector2(-0.74,0.12),Vector2(1.5,1.6),Vector2(2.4,-2.2)][i]
		var trash=solid(Vector3(p.x,0.18,p.y),Vector3(0.52,0.36,0.42),0)
		trash.rotation.y=i*1.7
		box(trash,Vector3.ZERO,Vector3(0.52,0.36,0.42),"ba8958","lime")
		box(trash,Vector3.ZERO,Vector3(0.09,0.363,0.424),"e1b779")
		box(trash,Vector3(-0.13,0.04,0.212),Vector3(0.14,0.1,0.01),TRIM)
	desk(Vector3(-1.95,0,1.97))
	if n:
		var bed=item(Vector3(1.88,0,-0.32),Vector3(1.64,0.62,2.22))
		box(bed,Vector3(0,0.2,0),Vector3(1.64,0.4,2.22),WOOD,"oak")
		box(bed,Vector3(0,0.49,0),Vector3(1.61,0.18,2.19),TRIM)
		box(bed,Vector3(0,0.58,0.31),Vector3(1.63,0.11,1.56),"537171","lime")
		for i in [-1,1]: box(bed,Vector3(0.39*i,0.65,-0.74),Vector3(0.68,0.14,0.4),TRIM)
	else:
		var sofa=item(Vector3(2.98,0,0.13),Vector3(1,0.54,2.35))
		box(sofa,Vector3(0,0.23,0),Vector3(0.98,0.34,2.35),"435a56")
		box(sofa,Vector3(0.39,0.6,0),Vector3(0.22,0.63,2.35),"536c69","lime")
		for i in [-1,1]:
			box(sofa,Vector3(0,0.52,i*1.08),Vector3(1,0.37,0.19),"536c69")
			box(sofa,Vector3(-0.1,0.46,i*0.49),Vector3(0.78,0.16,0.95),"69837d","lime")
			box(sofa,Vector3(0.15,0.73,i*0.68),Vector3(0.16,0.43,0.46),"cf8757","lime").rotation.z=-0.23
	var shelf=item(Vector3(-2.41,0,-2.57),Vector3(1.03,1.86,0.51))
	for i in [-1,1]: box(shelf,Vector3(i*0.49,0.93,0),Vector3(0.05,1.86,0.51),WOOD,"oak")
	for i in 5:
		box(shelf,Vector3(0,0.04+i*0.45,0),Vector3(1,0.06,0.5),WOOD,"oak")
		if i<4:
			for j in 6:
				var h=0.29+0.05*sin(j*4+i)
				box(shelf,Vector3(-0.4+j*0.09+0.3*(i%2),0.07+i*0.45+h/2,0),Vector3(0.082,h,0.28),paint[(i+j)%4])

	if n==0:
		cleaning=CleaningLevel.new()
		room.add_child(cleaning)
		cleaning.initialize(cam)
		cleaning.populate_studio(furniture[0].position+Vector3.UP*0.8,furniture[1].position+Vector3(-0.19,0.55,0))

func item(p,s):
	var obj=solid(p,s,3)
	obj.get_child(0).position.y=s.y/2
	obj.set_meta("bounds",Vector2(s.x,s.z))
	furniture.append(obj)
	return obj

func desk(p):
	var obj=item(p,Vector3(1.44,0.8,0.73))
	box(obj,Vector3(0,0.75,0),Vector3(1.44,0.1,0.73),WOOD,"oak")
	for i in [-1,1]:
		for j in [-1,1]: box(obj,Vector3(i*0.64,0.35,j*0.3),Vector3(0.07,0.7,0.07),IRON)

func beep(i):
	var audio_path="res://"+str(i)+".wav"
	if ResourceLoader.exists(audio_path):
		sound.stream=load(audio_path)
		sound.play()

func _notification(what):
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and pause: menu(true)

func _input(e):
	if e is InputEventKey and e.pressed and !e.echo:
		var key=e.physical_keycode
		if key==KEY_ESCAPE:
			if cleaning and is_instance_valid(cleaning.carried): cleaning.cancel_carry()
			elif held: drop(false)
			else: menu(!pause.visible)
			return
		if pause.visible:
			if key==KEY_Q: get_tree().quit()
			if key==KEY_F1 or key==KEY_F2:
				build(int(key==KEY_F2))
				menu(false)
			if key==KEY_ENTER: menu(false)
			return
		if cleaning:
			if key>=KEY_1 and key<=KEY_9: cleaning.set_tool(key-KEY_1)
			if key==KEY_E: cleaning.key_interact(target)
			if key==KEY_Q: cleaning.cancel_carry()
			if key==KEY_ENTER and finished: build(1)
			return
		if key>=KEY_1 and key<=KEY_4: shade=key-KEY_1
		if key==KEY_F:
			var sun=room.get_node("Sun")
			sun.shadow_enabled=!sun.shadow_enabled
		if held and key==KEY_R:
			turn=(turn+1)%4
			valid=false
		if !held and key==KEY_Z: undo_move()
		if finished and key==KEY_ENTER:
			if level==0: build(1)
			else: menu(true)
	if pause.visible: return
	if e is InputEventMouseMotion:
		player.rotate_y(-e.relative.x*0.0025)
		cam.rotation.x=clamp(cam.rotation.x-e.relative.y*0.0025,-1.45,1.4)
	if e is InputEventMouseButton and e.pressed:
		if cleaning:
			if e.button_index in [4,5]: cleaning.set_tool(cleaning.tool+(1 if e.button_index==4 else -1))
			return
		if e.button_index in [4,5]:
			var step=1 if e.button_index==4 else -1
			if held:
				turn=posmod(turn+step,4)
				valid=false
			else: shade=posmod(shade+step,4)
			return
		if held:
			if e.button_index==2: drop(false)
			elif e.button_index==1 and valid: drop(true)
		elif e.button_index==2 and is_instance_valid(target) and target.get_meta("job")==3:
			held=target
			saved=held.transform
			pickup=player.position
			turn=roundi(held.rotation.y/(PI/2))
			held.collision_layer=0
			valid=false
			target=null

func drop(ok):
	hide_tools()
	if !ok:
		held.transform=saved
		if footprint(held).grow(0.3).has_point(Vector2(player.position.x,player.position.z)):
			player.position=pickup
	else:
		history.append([held,saved])
		moved=true
		beep(1)
	held.collision_layer=1
	held=null

func footprint(o):
	var s=o.get_meta("bounds")
	if abs(sin(o.rotation.y))>0.5: s=Vector2(s.y,s.x)
	return Rect2(Vector2(o.position.x,o.position.z)-s*0.5,s)

func carry():
	var dir=-cam.global_basis.z
	var p=cam.global_position+dir*clampf(cam.position.y/maxf(0.1,-dir.y),1.0,3.2)
	held.position=Vector3(snappedf(p.x,0.1),0,snappedf(p.z,0.1))
	held.rotation.y=turn*PI/2
	var r=footprint(held)
	valid=Rect2(-size_x+0.06,-2.92,2*size_x-0.12,5.8).encloses(r)
	if r.grow(0.32).has_point(Vector2(player.position.x,player.position.z)): valid=false
	for obj in furniture:
		if obj!=held and r.intersects(footprint(obj)): valid=false
	for obj in room.get_children():
		if obj.get_meta("job",-1) in [0,1] and r.grow(0.35).has_point(Vector2(obj.position.x,obj.position.z)): valid=false
	outline(r)
	hint.text=("ЛКМ   Поставить" if valid else "Здесь нет места")+"      R   Повернуть      ПКМ   Отмена"
	dot.modulate=Color.GREEN if valid else Color.TOMATO

var roller
var brush
var pole
var hand_root
var wrist_joint
var finger_pivots: Array[Node3D] = []
var thumb_pivot: Node3D
var hand_grip := 0.08
var hand_clock := 0.0
var rim=[]
var history=[]

var selected
var stride=0.0

func rod(parent,a,b,r,c):
	var part=MeshInstance3D.new()
	var cylinder=CylinderMesh.new()
	cylinder.top_radius=r
	cylinder.bottom_radius=r
	cylinder.height=1
	cylinder.radial_segments=24
	part.mesh=cylinder
	part.material_override=mat(c)
	parent.add_child(part)
	align_rod(part,a,b)
	return part

func align_rod(part,a,b):
	var d=b-a
	part.transform=Transform3D(Basis(Quaternion(Vector3.UP,d.normalized())).scaled(Vector3(1,d.length(),1)),(a+b)*0.5)

func hand_ellipsoid(parent,p,s,material):
	var part=MeshInstance3D.new()
	var sphere=SphereMesh.new()
	sphere.radial_segments=18
	sphere.rings=10
	part.mesh=sphere
	part.material_override=material
	parent.add_child(part)
	part.position=p
	part.scale=s
	return part

func hand_segment(parent,a,b,r,material):
	var part=MeshInstance3D.new()
	var sphere=SphereMesh.new()
	sphere.radial_segments=16
	sphere.rings=9
	part.mesh=sphere
	part.material_override=material
	parent.add_child(part)
	var d=b-a
	part.position=(a+b)*0.5
	part.basis=Basis(Quaternion(Vector3.UP,d.normalized())).scaled(Vector3(r,d.length()*0.5+r,r))
	return part

func build_hand():
	# Forearm and elbow enter the frame from the lower-right corner.
	# Proportions are deliberately slim and natural, not toy-like.
	var skin=mat("e3b29f")
	var nail=mat("f5f0ec")
	nail.roughness=0.28
	nail.metallic=0.04
	var gold=mat("c9a35f")
	hand_segment(hand_root,Vector3(0.13,-0.29,0.10),Vector3(0.02,-0.11,-0.34),0.074,skin)
	hand_ellipsoid(hand_root,Vector3(0.13,-0.29,0.10),Vector3(0.083,0.092,0.085),skin)
	hand_ellipsoid(hand_root,Vector3(0.02,-0.11,-0.34),Vector3(0.066,0.062,0.075),skin)

	wrist_joint=Node3D.new()
	wrist_joint.name="Wrist"
	hand_root.add_child(wrist_joint)
	wrist_joint.position=Vector3(0.02,-0.11,-0.34)
	hand_ellipsoid(wrist_joint,Vector3(0.0,-0.005,-0.105),Vector3(0.108,0.061,0.145),skin)
	hand_ellipsoid(wrist_joint,Vector3(0.0,0.024,-0.12),Vector3(0.082,0.022,0.115),skin)

	finger_pivots.clear()
	var xs=[-0.076,-0.026,0.027,0.077]
	var lengths=[0.185,0.222,0.213,0.178]
	var widths=[0.018,0.021,0.020,0.017]
	for i in 4:
		var pivot=Node3D.new()
		pivot.name="Finger_%d"%i
		wrist_joint.add_child(pivot)
		pivot.position=Vector3(xs[i],0.006,-0.218)
		var length=lengths[i]
		var width=widths[i]
		var joint=Vector3(0.0,-0.002,-length*0.52)
		var tip=Vector3(0.0,-0.006,-length)
		hand_segment(pivot,Vector3.ZERO,joint,width,skin)
		hand_ellipsoid(pivot,joint,Vector3(width*0.93,width*0.92,width*1.12),skin)
		hand_segment(pivot,joint,tip,width*0.83,skin)
		hand_ellipsoid(pivot,tip+Vector3(0,0.003,-0.008),Vector3(width*0.92,0.007,0.026),nail)
		hand_ellipsoid(pivot,tip+Vector3(-0.003,0.011,-0.012),Vector3(0.003,0.002,0.004),gold)
		hand_ellipsoid(pivot,tip+Vector3(0.004,0.011,-0.020),Vector3(0.0025,0.002,0.003),gold)
		finger_pivots.append(pivot)

	thumb_pivot=Node3D.new()
	thumb_pivot.name="Thumb"
	wrist_joint.add_child(thumb_pivot)
	thumb_pivot.position=Vector3(0.092,-0.012,-0.105)
	hand_segment(thumb_pivot,Vector3.ZERO,Vector3(0.064,-0.008,-0.075),0.027,skin)
	hand_ellipsoid(thumb_pivot,Vector3(0.064,-0.008,-0.075),Vector3(0.028,0.026,0.034),skin)
	hand_segment(thumb_pivot,Vector3(0.064,-0.008,-0.075),Vector3(0.105,-0.012,-0.145),0.023,skin)
	hand_ellipsoid(thumb_pivot,Vector3(0.105,-0.006,-0.148),Vector3(0.022,0.007,0.027),nail)
	hand_ellipsoid(thumb_pivot,Vector3(0.105,0.004,-0.156),Vector3(0.003,0.002,0.004),gold)

func animate_hand(dt,working=false):
	if !is_instance_valid(hand_root):
		return
	hand_clock+=dt
	var target_grip=0.68 if working else 0.08
	hand_grip=move_toward(hand_grip,target_grip,dt*4.2)
	var bob=sin(hand_clock*3.0)*0.0035
	hand_root.show()
	hand_root.position=HAND_BASE+Vector3(bob,0.002*cos(hand_clock*2.0),-0.004*sin(hand_clock*2.4))
	hand_root.rotation=Vector3(-0.10+0.018*sin(hand_clock*2.2),0.10+0.012*sin(hand_clock*1.7),0.06+0.025*sin(hand_clock*2.8))
	for i in finger_pivots.size():
		var curl=0.10+hand_grip*(0.62 if i<2 else 0.55)
		finger_pivots[i].rotation=Vector3(-curl,0.0,(i-1.5)*0.018)
	if is_instance_valid(thumb_pivot):
		thumb_pivot.rotation=Vector3(-0.10-hand_grip*0.24,-0.48-hand_grip*0.34,-0.20)
func setup_tools():
	roller=Node3D.new()
	room.add_child(roller)
	rod(roller,Vector3(0,0,-0.245),Vector3(0,0,0.245),0.065,TRIM)
	rod(roller,Vector3.ZERO,Vector3(0,0,0.29),0.014,IRON)
	rod(roller,Vector3(0,0,0.29),Vector3(0.13,-0.12,0.29),0.014,IRON)
	rod(roller,Vector3(0.13,-0.12,0.29),Vector3(0.13,-0.12,0),0.014,IRON)
	brush=Node3D.new()
	room.add_child(brush)
	box(brush,Vector3(0,0.048,0),Vector3(0.38,0.055,0.17),"e6a14e")
	box(brush,Vector3(0,0.081,0),Vector3(0.35,0.016,0.15),"235958")
	for i in 12:
		box(brush,Vector3((i-5.5)*0.03,0,0),Vector3(0.026,0.052,0.15),TRIM)
	pole=rod(room,Vector3.ZERO,Vector3.UP,0.021,"d88a39")
	hand_root=Node3D.new()
	cam.add_child(hand_root)
	hand_root.position=HAND_BASE
	hand_root.rotation=Vector3(-0.12,0.12,0.04)
	build_hand()
	rim=[]
	for i in 4:
		rim.append(box(room,Vector3.ZERO,Vector3.ONE,TRIM))
	hide_tools()

func hide_tools():
	roller.hide()
	brush.hide()
	pole.hide()
	for edge in rim: edge.hide()

func outline(rect):
	var c=rect.get_center()
	for i in 4:
		var axis=Vector2.RIGHT if i<2 else Vector2.DOWN
		var p=c+axis*(rect.size*0.5+Vector2.ONE*0.022)*(1 if i%2 else -1)
		var edge=rim[i]
		edge.position=Vector3(p.x,0.012,p.y)
		edge.mesh.size=Vector3(0.032,0.012,rect.size.y+0.07) if i<2 else Vector3(rect.size.x+0.07,0.012,0.032)
		edge.material_override=mat("56ecac" if valid else "ff614b")
		edge.show()

func undo_move():
	if history.is_empty(): return
	var last=history.back()
	var obj=last[0]
	var current=obj.transform
	obj.transform=last[1]
	if footprint(obj).grow(0.32).has_point(Vector2(player.position.x,player.position.z)):
		obj.transform=current
		hint.text="Отойди от прежнего места мебели"
		blocked_until=Time.get_ticks_msec()+1200
		return
	history.pop_back()
	moved=!history.is_empty()
	finished=false
	beep(1)

var blocked_until=0
func stroke(obj,k,dt):
	var painting=k==2 or k==4
	if painting:
		if obj.get_meta("tone",-1)!=shade:
			obj.set_meta("tone",shade)
			obj.set_meta("done",0.0)
			while obj.get_child_count()>3: obj.get_child(3).free()
		if k==4 and obj.get_meta("base",-1)==shade: return
	progress=minf(1.0,obj.get_meta("done",0.0)+dt/[0.29,1.05,1.24,1,1.24][k])
	obj.set_meta("done",progress)
	bar.size.x=200*progress
	hand_grip=0.72
	if is_instance_valid(wrist_joint):
		wrist_joint.rotation=Vector3(-0.10+0.035*sin(progress*TAU*2.0),0.08,0.06*sin(progress*TAU*2.0))
	var grip=cam.to_global(hand_root.position)
	if painting:
		var t=progress*2
		for i in 2:
			var f=clampf(t-i,0,1)
			if f==0: continue
			if obj.get_child_count()==3+i:
				box(obj,Vector3.ZERO,Vector3.ONE,paint[shade],"lime")
			var strip=obj.get_child(3+i)
			strip.mesh.size=Vector3(0.003,3*f,0.5)
			strip.position=Vector3(0.102,(1-f)*1.5*(-1 if i==0 else 1),i*0.5-0.25)
		roller.position=obj.position+Vector3(0.17,clampf(1.5-3*absf(t-1),-1.34,1.42),0.5*smoothstep(0.91,1.09,t)-0.25)
		roller.get_child(0).material_override=mat(paint[shade])
		roller.show()
		align_rod(pole,roller.position+Vector3(0.13,-0.12,0),grip)
		pole.show()
	elif k==1:
		var stain=obj.get_child(1)
		if !stain.has_meta("fading"):
			stain.material_override=stain.material_override.duplicate()
			stain.set_meta("fading",true)
		stain.material_override.albedo_color.a=1-progress
		stain.scale=Vector3.ONE*(1-0.42*progress)
		brush.position=obj.position+Vector3(0.26*sin(progress*TAU*3),0.026,0.5*progress-0.25)
		brush.rotation.y=0.22*cos(progress*TAU*3)
		brush.show()
		align_rod(pole,brush.position+Vector3.UP*0.08,grip)
		pole.show()
	else:
		for i in range(1,4):
			var part=obj.get_child(i)
			if !part.has_meta("start"): part.set_meta("start",part.position)
			var squash=Vector3(1+0.1*progress,1-0.93*progress,1)
			part.scale=squash
			part.position=part.get_meta("start")*squash-Vector3.UP*0.1674*progress
	if progress>=1: work(obj)

func work(obj):
	var k=obj.get_meta("job")
	if k<3: count[k]-=1
	if k in [2,4]:
		while obj.get_child_count()>3: obj.get_child(3).free()
		obj.get_child(1).material_override=mat(paint[shade],"lime")
		obj.get_child(2).hide()
		obj.set_meta("job",4)
		obj.set_meta("base",shade)
		obj.set_meta("done",0.0)
	else:
		obj.set_meta("job",-1)
		obj.queue_free()
	beep(mini(k,2))
	progress=0.0

func _physics_process(dt):
	if pause.visible: return
	var v=Vector3(int(Input.is_physical_key_pressed(KEY_D))-int(Input.is_physical_key_pressed(KEY_A)),0,int(Input.is_physical_key_pressed(KEY_S))-int(Input.is_physical_key_pressed(KEY_W)))
	hide_tools()
	animate_hand(dt,Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	selected.position.x=42+54*shade
	var speed=4.65 if !held and Input.is_physical_key_pressed(KEY_SHIFT) else 3.05
	var vel=(player.velocity*Vector3(1,0,1)).move_toward(player.basis*v.normalized()*speed,dt*24)
	player.velocity=Vector3(vel.x,-2,vel.z)
	player.move_and_slide()
	var pace=player.get_real_velocity().length()
	stride+=dt*pace*3.5
	cam.position.y=lerpf(cam.position.y,1.50+sin(stride)*0.005*minf(4,pace),minf(1,dt*14))
	if cleaning:
		update_cleaning(dt)
		return
	tasks.text=("01   /   Студия у парка" if !level else "02   /   Мансарда")+"\nКоробки   %d/5     Пятна   %d/3\nЛевая стена   %d/6\nПереставить мебель   %d/1\nКраска   ·   %s"%[5-count[0],3-count[1],6-count[2],int(moved),shades[shade]]
	bar.size.x=0
	dot.modulate=Color.WHITE
	if held:
		carry()
		return
	hint.text=""
	var origin=cam.global_position
	var ray=PhysicsRayQueryParameters3D.create(origin,origin-cam.global_basis.z*3.35,1,[player.get_rid()])
	var hit=room.get_world_3d().direct_space_state.intersect_ray(ray)
	var obj=hit.get("collider")
	if obj!=target or !Input.is_mouse_button_pressed(1): progress=0.0
	target=obj
	if obj:
		var k=obj.get_meta("job")
		if k>=0:
			dot.modulate=Color("ffcc78")
			hint.text=["ЛКМ   Разобрать коробку","Удерживай ЛКМ   Отмыть пол","Удерживай ЛКМ   Покрасить  /  "+shades[shade],"ПКМ   Переставить мебель","ЛКМ   Сменить цвет  /  "+shades[shade]][k]
			if k!=3:
				if Input.is_mouse_button_pressed(1): stroke(obj,k,dt)
				elif ! (k in [2,4]) or obj.get_meta("tone",-1)==shade:
					bar.size.x=200*obj.get_meta("done",0.0)
				if k==4 and obj.get_meta("base",-1)==shade:
					hint.text="Уже окрашено   ·   Колесо мыши   Сменить цвет"
	if Time.get_ticks_msec()<blocked_until:
		hint.text="Отойди от прежнего места мебели"
	if count==[0,0,0] and moved:
		finished=true
		hint.text="Заказ готов!    Enter   Следующий заказ" if !level else "Мансарда готова!    Enter   Меню заказов"

func update_cleaning(dt):
	bar.size.x=0
	dot.modulate=Color.WHITE
	var origin=cam.global_position
	var ray=PhysicsRayQueryParameters3D.create(origin,origin-cam.global_basis.z*3.35,3,[player.get_rid()])
	var hit=room.get_world_3d().direct_space_state.intersect_ray(ray)
	target=hit.get("collider")
	var working=Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and is_instance_valid(target) and target.has_meta("clean_type")
	cleaning.tick(dt,working)
	if is_instance_valid(target) and target.has_meta("clean_type"):
		dot.modulate=Color("ffcc78")
		if working: cleaning.scrub_at(target,hit["position"],dt)
		if target.get_meta("clean_type")=="surface":
			bar.size.x=200*cleaning.progress_of(target)
	hint.text=cleaning.hint_for(target)
	tasks.text="01   /   Уборка\n"+cleaning.task_text()+"\n%d — %s%s"%[cleaning.tool+1,cleaning.TOOLS[cleaning.tool],("   ·   Тряпка %d%%"%int(cleaning.cloth_dirt*100)) if cleaning.tool==1 else ""]
	finished=cleaning.finished()
	if finished: hint.text="Квартира чистая!    Enter — следующий заказ"

func check_aim(eye: Vector3, point: Vector3, expected: Node3D):
	var ray=PhysicsRayQueryParameters3D.create(eye,eye+eye.direction_to(point)*3.35,3,[player.get_rid()])
	var hit=room.get_world_3d().direct_space_state.intersect_ray(ray)
	assert(hit.get("collider")==expected,"Blocked cleaning target at "+str(point))
	return hit.position

func check_cleaning():
	build(0)
	assert(is_instance_valid(cam) and cam.current)
	await get_tree().create_timer(0.5).timeout
	assert(player.is_on_floor())
	set_physics_process(false)
	var cup=cleaning.mug
	var basin=cleaning.destinations["rinse"]
	var cup_start=cup.global_transform
	var table_eye=Vector3(-1.95,1.5,1.0)
	var basin_eye=Vector3(-2.5,1.5,-0.15)
	check_aim(table_eye,cup.global_position,cup)
	check_aim(basin_eye,basin.global_position,basin)
	cleaning.set_tool(4)
	cleaning.scrub_at(cleaning.rings,cleaning.rings.global_position,1)
	assert(cleaning.rings.get_meta("cells")[1].get_meta("wet")==0.0)
	cleaning.set_tool(0)
	assert(cleaning.take(cup))
	cleaning.tick(0.1,false)
	assert(not cleaning.deposit(cleaning.destinations["trash"]))
	cleaning.cancel_carry()
	assert(cup.global_transform.is_equal_approx(cup_start))
	cleaning.key_interact(cup)
	cleaning.key_interact(basin)
	assert(cleaning.mug_in_basin and not cleaning.carried)
	assert(cleaning.tasks["dish"].x==0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("MUG_TRANSFER_OK")
	var test_window=null
	for surface in cleaning.surfaces:
		var kind=surface.get_meta("clean_kind")
		var normal=surface.global_basis.z
		var surface_ray=PhysicsRayQueryParameters3D.create(surface.global_position+normal*0.12,surface.global_position-normal*0.025,3)
		var surface_hit=room.get_world_3d().direct_space_state.intersect_ray(surface_ray)
		assert(surface_hit.get("collider")==surface, "Surface must be reachable by a real ray: "+kind)
		if kind=="window": test_window=surface
		cleaning.set_tool(0)
		cleaning.scrub_at(surface,surface.global_position,1)
		assert(cleaning.progress_of(surface)==0.0)
		var correct=cleaning.TYPES[kind][1]
		for cell in surface.get_meta("cells"):
			var aim=cell.global_position
			if kind in ["sofa","fabric"]:
				aim=check_aim(Vector3(1.7,1.5,aim.z),aim,surface)
			elif kind=="dish":
				aim=check_aim(basin_eye,aim,surface)
			elif kind in ["coffee","dust","crumbs"] and surface.position.y>0.8:
				aim=check_aim(table_eye,aim,surface)
			if kind in ["window","mirror"] or surface.get_meta("greasy"):
				cleaning.set_tool(correct)
				var before=cell.get_meta("amount")
				cleaning.scrub_at(surface,aim,1)
				assert(cell.get_meta("amount")==before)
				cleaning.set_tool(4)
				cleaning.scrub_at(surface,aim,1)
			cleaning.set_tool(correct)
			cleaning.scrub_at(surface,aim,1)
			if cell==surface.get_meta("cells")[0]: assert(not surface.get_meta("complete"), "One tile cannot complete entire patch")
			if cleaning.cloth_dirt>=1: cleaning.key_interact(cleaning.destinations["rinse"])
		assert(surface.get_meta("complete"))
	assert(is_instance_valid(test_window))
	cleaning.set_tool(0)
	var machine=cleaning.destinations.laundry
	check_aim(Vector3(-3.1,1.5,1.0),machine.global_position,machine)
	cleaning.key_interact(machine)
	assert(cleaning.wash_state==cleaning.Wash.LOAD)
	var original_items=cleaning.items.duplicate()
	for obj in original_items:
		assert(cleaning.take(obj))
		var initial=cleaning.original_transform
		cleaning.tick(0.01,false)
		cleaning.cancel_carry()
		assert(obj.global_transform.is_equal_approx(initial))
		assert(cleaning.take(obj))
		var kind=obj.get_meta("clean_kind")
		var wrong=cleaning.destinations["laundry" if kind=="trash" else "trash"]
		assert(not cleaning.deposit(wrong))
		assert(cleaning.deposit(cleaning.destinations[kind]))
	assert(not cleaning.finished())
	assert(cleaning.bag_spawned)
	assert(cleaning.take(cleaning.items.back()))
	assert(cleaning.deposit(cleaning.exit_marker))
	assert(not cleaning.finished())
	cleaning.key_interact(machine)
	cleaning.tick(5,false)
	cleaning.key_interact(machine)
	assert(cleaning.remaining==15 and not cleaning.bundle)
	cleaning.tick(16,false)
	assert(cleaning.tasks.wash.x==1 and not cleaning.finished())
	await get_tree().physics_frame
	await get_tree().physics_frame
	check_aim(Vector3(-3.1,1.5,1.0),cleaning.bundle.global_position,cleaning.bundle)
	check_aim(Vector3(1.7,1.5,1.1),cleaning.rack.global_position,cleaning.rack)
	cleaning.key_interact(machine)
	assert(cleaning.carried==cleaning.bundle)
	assert(not cleaning.deposit(machine))
	cleaning.cancel_carry()
	cleaning.key_interact(cleaning.bundle)
	cleaning.key_interact(cleaning.rack)
	assert(cleaning.wash_state==cleaning.Wash.HUNG)
	assert(cleaning.finished())
	build(0)
	assert(cleaning.tasks.laundry.x==0 and cleaning.tasks.line.x==0)
	assert(cleaning.remaining==0 and not cleaning.bundle and cleaning.wash_state==cleaning.Wash.LOAD)
	update_cleaning(0)
	await get_tree().process_frame
	assert(tasks.get_minimum_size().x<=361 and tasks.get_minimum_size().y<=278)
	print("SOFA_AND_LAUNDRY_OK")
	print("CLEANING_OK: all cells, spray, carrying, sorting, bag, completion")
	set_physics_process(true)

func check():
	await check_cleaning()
	for n in [1]:
		build(n)
		assert(is_instance_valid(cam) and cam.current, "Gameplay camera must be active")
		print("GAME_CAMERA_OK level=", n)
		await get_tree().create_timer(0.6).timeout
		assert(count==[5,3,6])
		assert(player.is_on_floor())
		set_physics_process(false)
		for obj in room.get_children():
			var job=obj.get_meta("job",-1)
			if job in [0,1,2]:
				hide_tools()
				stroke(obj,job,0.12)
				var first=obj.get_meta("done")
				hide_tools()
				stroke(obj,job,0.12)
				assert(obj.get_meta("done")>first)
				if job==2:
					shade=1
					stroke(obj,job,0.8)
					assert(obj.get_child_count()==5)
				stroke(obj,job,2)
				if job==2:
					shade=2
					stroke(obj,4,2)
					assert(obj.get_meta("base")==2)
					shade=0
		player.position=Vector3(0,0.04,2.38)
		cam.rotation=Vector3(-0.2,0,0)
		set_physics_process(true)
		held=furniture[0]
		saved=held.transform
		turn=1
		carry()
		assert(valid)
		drop(true)
		undo_move()
		assert(!moved and furniture[0].transform==saved)
		held=furniture[0]
		turn=1
		carry()
		assert(valid)
		drop(true)
		await get_tree().physics_frame
		await get_tree().physics_frame
		assert(finished)
		print("Completed ",n)
	sound.stop()
	sound.stream=null
	await get_tree().create_timer(0.35).timeout
	get_tree().quit()

