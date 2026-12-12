extends SceneTree
## Prova dei gesti con le dita sulle mappe 2D e 3D:
## la rotazione segue le dita, due dita inclinano la vista 3D, la mappa non salta quando si staccano le dita.
## godot --headless --path . -s tests/prova_tocco.gd

var errori := 0
var passate := 0

func controlla(ok: bool, cosa: String) -> void:
	print(("OK    " if ok else "ERRORE ") + cosa)
	if ok:
		passate += 1
	else:
		errori += 1

func tocca(n: Control, i: int, p: Vector2, giu: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = p
	e.pressed = giu
	n._gui_input(e)

func trascina(n: Control, i: int, da: Vector2, a: Vector2) -> void:
	# a piccoli passi, come le dita vere
	var passi := 10
	for k in passi:
		var e := InputEventScreenDrag.new()
		e.index = i
		var p0 := da.lerp(a, float(k) / passi)
		var p1 := da.lerp(a, float(k + 1) / passi)
		e.position = p1
		e.relative = p1 - p0
		n._gui_input(e)

## due dita che girano insieme attorno al loro centro (il punto medio resta fermo: niente spostamento)
func gira_due(n: Control, c: Vector2, a: Vector2, b: Vector2, gradi: float) -> void:
	var passi := 10
	for k in passi:
		for coppia in [[0, a], [1, b]]:
			var e := InputEventScreenDrag.new()
			e.index = coppia[0]
			var p0 := ruota_intorno(c, coppia[1], gradi * k / passi)
			var p1 := ruota_intorno(c, coppia[1], gradi * (k + 1) / passi)
			e.position = p1
			e.relative = p1 - p0
			n._gui_input(e)

func ruota_intorno(c: Vector2, p: Vector2, gradi: float) -> Vector2:
	return c + (p - c).rotated(deg_to_rad(gradi))

func aspetta(k := 5) -> void:
	for i in k:
		await process_frame

func fine() -> void:
	print("PROVA TOCCO: %d verifiche passate, " % passate, "tutto a posto" if errori == 0 else "%d errori" % errori)
	quit(1 if errori > 0 else 0)

## Prova di una vista 2D. da_schermo/a_schermo: conversioni schermo <-> mappa; stato: valori della vista
## (per controllare che non cambi nulla); ruota: se la vista ha la rotazione con due dita.
func prova_2d(m: Control, c: Vector2, da_schermo: Callable, a_schermo: Callable, stato: Callable, ruota: bool, nome := "2D") -> void:
	var a := c + Vector2(-150, 0)
	var b := c + Vector2(150, 0)
	if ruota:
		var punto: Vector2 = da_schermo.call(a)
		tocca(m, 0, a, true)
		tocca(m, 1, b, true)
		var a2 := ruota_intorno(c, a, 20)
		trascina(m, 0, a, a2)
		var dove: Vector2 = a_schermo.call(punto)
		controlla(dove.distance_to(a2) < 25.0, nome + ": il punto sotto il dito segue la rotazione delle dita (scarto %.1f px)" % dove.distance_to(a2))
		tocca(m, 0, a2, false)
	else:
		tocca(m, 0, a, true)
		tocca(m, 1, b, true)
		trascina(m, 0, a, a + Vector2(-40, 0))
		tocca(m, 0, a + Vector2(-40, 0), false)
	# stacco un dito e trascino l'altro: non deve muoversi nulla
	var prima = stato.call()
	trascina(m, 1, b, b + Vector2(100, 60))
	controlla(str(stato.call()) == str(prima), nome + ": staccando un dito la mappa non salta")
	tocca(m, 1, b + Vector2(100, 60), false)
	# un dito solo sposta, e il punto sotto il dito resta sotto il dito
	var p0 := c + Vector2(40, 30)
	var w0: Vector2 = da_schermo.call(p0)
	tocca(m, 0, p0, true)
	trascina(m, 0, p0, p0 + Vector2(60, -40))
	tocca(m, 0, p0 + Vector2(60, -40), false)
	var sc: float = (a_schermo.call(w0) as Vector2).distance_to(p0 + Vector2(60, -40))
	controlla(sc < 3.0, nome + ": un dito trascina la mappa (scarto %.1f px)" % sc)
	# pizzico: le dita si allontanano, lo zoom cresce (la distanza fra due punti della mappa sullo schermo aumenta)
	var q1: Vector2 = da_schermo.call(c + Vector2(-50, 0))
	var q2: Vector2 = da_schermo.call(c + Vector2(50, 0))
	tocca(m, 0, c + Vector2(-100, 0), true)
	tocca(m, 1, c + Vector2(100, 0), true)
	trascina(m, 0, c + Vector2(-100, 0), c + Vector2(-160, 0))
	tocca(m, 0, c + Vector2(-160, 0), false)
	tocca(m, 1, c + Vector2(100, 0), false)
	var d1: float = (a_schermo.call(q1) as Vector2).distance_to(a_schermo.call(q2))
	controlla(d1 > 100.0 * 1.15, nome + ": il pizzico ingrandisce (%.0f -> %.0f px)" % [100.0, d1])

## Prova di una vista 3D. proietta: punto 3D -> schermo (coordinate del Control); pitch: valore
## dell'inclinazione; posa: posizione della camera (per controllare che non salti).
func prova_3d(m: Control, c: Vector2, terra: Vector3, proietta: Callable, pitch: Callable, posa: Callable, nome := "3D") -> void:
	var s0: Vector2 = proietta.call(terra)
	var a := c + Vector2(-150, 0)
	var b := c + Vector2(150, 0)
	tocca(m, 0, a, true)
	tocca(m, 1, b, true)
	gira_due(m, c, a, b, 20)
	await aspetta(2)
	var s1: Vector2 = proietta.call(terra)
	var giro := (s0 - c).angle_to(s1 - c)
	controlla(giro > 0.05, nome + ": la mappa gira nello stesso verso delle dita (%.1f gradi)" % rad_to_deg(giro))
	# si stacca il secondo dito e si trascina il primo (che sul web genera anche il mouse simulato)
	tocca(m, 1, ruota_intorno(c, b, 20), false)
	await aspetta(2)
	var cam_prima: Vector3 = posa.call()
	var a2 := ruota_intorno(c, a, 20)
	trascina(m, 0, a2, a2 + Vector2(-90, 120))
	await aspetta(2)
	controlla((posa.call() as Vector3).distance_to(cam_prima) < 0.001, nome + ": staccando un dito la mappa non salta")
	tocca(m, 0, a2 + Vector2(-90, 120), false)
	# un dito solo sposta la camera
	await aspetta(2)
	var cp: Vector3 = posa.call()
	tocca(m, 0, c, true)
	trascina(m, 0, c, c + Vector2(80, 60))
	tocca(m, 0, c + Vector2(80, 60), false)
	await aspetta(2)
	controlla((posa.call() as Vector3).distance_to(cp) > 0.001, nome + ": un dito sposta la vista")
	# pizzico: la camera si avvicina
	var cz: Vector3 = posa.call()
	tocca(m, 0, c + Vector2(-100, 0), true)
	tocca(m, 1, c + Vector2(100, 0), true)
	trascina(m, 0, c + Vector2(-100, 0), c + Vector2(-160, 0))
	tocca(m, 0, c + Vector2(-160, 0), false)
	tocca(m, 1, c + Vector2(100, 0), false)
	await aspetta(2)
	var dz0: float = cz.distance_to(terra)
	var dz1: float = (posa.call() as Vector3).distance_to(terra)
	controlla(dz1 < dz0 * 0.95, nome + ": il pizzico avvicina la camera (%.2f -> %.2f)" % [dz0, dz1])
	# due dita che salgono insieme: cambia l'inclinazione
	var p_prima: float = pitch.call()
	tocca(m, 0, c + Vector2(-120, 100), true)
	tocca(m, 1, c + Vector2(120, 100), true)
	trascina(m, 0, c + Vector2(-120, 100), c + Vector2(-120, 0))
	trascina(m, 1, c + Vector2(120, 100), c + Vector2(120, 0))
	tocca(m, 0, c + Vector2(-120, 0), false)
	tocca(m, 1, c + Vector2(120, 0), false)
	await aspetta(2)
	var p_dopo: float = pitch.call()
	controlla(absf(p_dopo - p_prima) > 0.01, nome + ": due dita che salgono insieme inclinano la vista (pitch %.2f -> %.2f)" % [p_prima, p_dopo])

## la mappa 3D riceve gli eventi da _input_vista, il tavolo da _unhandled_input: un Control finto li inoltra
class Inoltra extends Control:
	var f: Callable
	var emula := false   # come Godot: il primo dito genera anche il mouse simulato
	var primo := -1
	func _gui_input(e: InputEvent) -> void:
		f.call(e)
		if not emula:
			return
		if e is InputEventScreenTouch:
			if e.pressed and primo < 0:
				primo = e.index
			if e.index == primo:
				var m := InputEventMouseButton.new()
				m.device = InputEvent.DEVICE_ID_EMULATION
				m.button_index = MOUSE_BUTTON_LEFT
				m.pressed = e.pressed
				m.position = e.position
				m.button_mask = MOUSE_BUTTON_MASK_LEFT if e.pressed else 0
				if not e.pressed:
					primo = -1
				f.call(m)
		elif e is InputEventScreenDrag and e.index == primo:
			var mm := InputEventMouseMotion.new()
			mm.device = InputEvent.DEVICE_ID_EMULATION
			mm.position = e.position
			mm.relative = e.relative
			mm.button_mask = MOUSE_BUTTON_MASK_LEFT
			f.call(mm)

func _initialize() -> void:
	root.size = Vector2i(1366, 1024)
	var main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await aspetta(5)
	var campagna = root.get_node("Campagna")
	campagna.nuova(8, "Prova", "campagna")
	campagna.dati["prossimo_pianeta"] = "p.4-5"
	main.mostra_gioco()
	await aspetta(30)
	var g = main.get_child(main.get_child_count() - 1)
	# ---------------------------------------------------------------- tavolo 3D (un dito resta al mouse simulato)
	var t = g.tavolo
	t.input_attivo = true
	var ft := Inoltra.new()
	ft.f = t._unhandled_input
	ft.emula = true
	var cam_t: Camera3D = t.camera
	var c := cam_t.get_viewport().get_visible_rect().size / 2.0
	t._cam_y = 20.0
	t._cam_p = 55.0
	t._aggiorna_camera()
	await prova_3d(ft, c, t._cam_t + Vector3(2.0, 0, 1.0),
		func(p: Vector3) -> Vector2: return cam_t.unproject_position(p),
		func() -> float: return deg_to_rad(t._cam_p),
		func() -> Vector3: return cam_t.global_position, "Tavolo")
	# ---------------------------------------------------------------- mappa 3D dell'esplorazione
	g.logbook.visible = false
	g.apri_esplorazione()
	await aspetta(10)
	for n in g.ui.get_children():
		if n.get_script() and str(n.get_script().resource_path).ends_with("preparazione_missione.gd"):
			n._tutorial.button_pressed = false
			n._conferma()
	await aspetta(30)
	var p3 = null
	for n in g._missione.find_children("*", "", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with("plancia_3d.gd"):
			p3 = n
	controlla(p3 != null, "c'è la mappa 3D dell'esplorazione")
	if p3 != null:
		var f3 := Inoltra.new()
		f3.f = p3._input_vista
		var vpc: Control = p3._vpc
		p3._cam_y = 20.0
		p3._cam_p = 55.0
		p3._aggiorna_camera()
		var scala: Vector2 = vpc.size / Vector2(p3._vp.size)
		await prova_3d(f3, vpc.size / 2.0, p3._cam_t + Vector3(2.0, 0, 1.0),
			func(p: Vector3) -> Vector2: return p3.camera.unproject_position(p) * scala,
			func() -> float: return deg_to_rad(p3._cam_p),
			func() -> Vector3: return p3.camera.global_position, "Mappa 3D")
	fine()
