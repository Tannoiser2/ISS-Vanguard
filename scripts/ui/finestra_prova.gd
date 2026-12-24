## Finestra della Prova di dadi: scelta dei dadi (anche di chi assiste), tiro, modifiche,
## combinazioni delle carte Reparto e della Condizione Generale, effetti speciali ed esito.
## Alla fine emette 'conclusa' con gli effetti da applicare.
class_name FinestraProva
extends Control

signal conclusa(risultato: Dictionary)   # {"testi": [{"en","it"}], "tracce": {...}, "annullata": bool}

var esp: Esplorazione
var chi := 0
var azione: Dictionary
var fonte := ""            # descrizione della fonte (titolo della carta)
var chiave_tracce := ""    # chiave per le tracce di questa azione nel settore
var settore := 0
var speciali_globali: Array = []   # effetti speciali della Condizione Generale (si applicano a tutte le prove)

var _scelti := {}          # id dado -> true
var _assist := {}          # indice membro -> [id dadi]
var _assist_abilita := {}  # indice membro -> "2" / "tutti" / "lontano": abilità "When Assisting" usata
var _assist_restituiti := {}   # indice membro -> true: i dadi di assistenza tornano disponibili
var _pool: Array = []      # dadi tirati (copie con "chi")
var _pet := false          # P.E.T. (E23) assiste con il suo dado
var _accidenti_iniziali := 0   # [accident] nel tiro prima di ogni modifica (Obiettivi individuali)
var _abilita_qui := 0          # abilità del Membro usate in questa Prova
var tutti_i_dadi := false     # costo della carta: si tirano tutti i dadi della plancia
var _carte_abilita := {}       # indice membro -> carta presa con l'abilità durante questa Prova
var _abilita_accident := false # un'abilità ha tolto un dado [accident] dalla Riserva (Obiettivo di Keith)
var _sel_mod := {}         # carta/abilità in uso che chiede di scegliere dei dadi: {"modo", "n", "colore", "testo", "poi"}
var _fase := 0             # 0 scelta, 1 dopo il tiro
var _corpo: VBoxContainer
var _titolo: Label
var _dadi3d: Dadi3D = null   # vassoio 3D: i dadi si lanciano con la fisica (non nelle prove automatiche)

static func _3d_attivo() -> bool:
	return (OS.get_environment("ISS_PROVA") == "" or OS.get_environment("ISS_DADI_3D") != "") and DisplayServer.get_name() != "headless"

## Larghezza della colonna della Prova, a destra: la mappa resta scoperta e ci rotolano sopra i dadi.
const LARGO := 540
var _piede: VBoxContainer    # pulsanti di conferma, sempre visibili sotto la parte che scorre

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # la mappa sotto resta manovrabile (sposta, zoom, ruota)
	theme = Tema.tema
	var mis0 = get_parent()
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	p.offset_left = -LARGO - 6
	p.offset_right = -6
	p.offset_top = 52
	p.offset_bottom = -80
	p.add_theme_stylebox_override("panel", Tema.box(Color(0.02, 0.045, 0.09, 1.0), Tema.CIANO, 2, 6, 10))
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	_titolo = Tema.etichetta("PROVA", 17, Tema.TESTO, true)
	_titolo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_titolo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_titolo.custom_minimum_size = Vector2(300, 0)
	h.add_child(_titolo)
	var ba := Tema.pulsante("ANNULLA", func():
		_via_i_dadi()
		conclusa.emit({"annullata": true})
		queue_free(), 13)
	ba.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(ba)
	if _3d_attivo():
		if mis0 and mis0.has_method("dadi_mappa"):
			_dadi3d = mis0.dadi_mappa(LARGO + 12)
		else:
			_dadi3d = Dadi3D.new()
			_dadi3d.custom_minimum_size = Vector2(0, 200)
			_dadi3d.visible = false
			v.add_child(_dadi3d)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_corpo = VBoxContainer.new()
	_corpo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_corpo.add_theme_constant_override("separation", 8)
	# nessuna etichetta può allargare la colonna: i titoli lunghi vanno a capo
	_corpo.child_entered_tree.connect(func(n):
		if n is Label:
			n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			n.custom_minimum_size.x = 200)
	sc.add_child(_corpo)
	_piede = VBoxContainer.new()
	_piede.add_theme_constant_override("separation", 6)
	v.add_child(_piede)
	_titolo.text = ("%s — %s" % [Carte.t(azione.get("nome", "")), fonte]).to_upper()
	_mostra_scelta()

## Fine della Prova: i dadi lasciano la mappa prima che partano gli effetti (che possono lanciarne altri).
func _via_i_dadi() -> void:
	if _dadi3d and is_instance_valid(_dadi3d) and _dadi3d.sulla_mappa:
		_dadi3d.svuota()

func _svuota() -> void:
	for c in _corpo.get_children():
		c.queue_free()
	for c in _piede.get_children():
		c.queue_free()

func _conv(i: int) -> Array:
	var out := []
	var c: Dictionary = esp.membro(i).get("conv", {})
	if not c.is_empty():
		out.append({"colore": str(c.get("colore", "")).replace("Die", ""), "a": str(c.get("a", ""))})
	# seconda abilità di conversione dei Veterani (Fascicoli del personale)
	for x in esp.membro(i).get("conv_extra", []):
		out.append({"colore": str(x.get("colore", "")).replace("Die", ""), "a": str(x.get("a", ""))})
	# attrezzatura con un'abilità di conversione ("[blueDie basic] = [construction]")
	var rx := RegEx.create_from_string("\\[(red|blue|green)Die basic\\]\\s*=\\s*\\[(\\w+)\\]")
	for e in esp.membro(i).get("attrezzatura", []):
		var m := rx.search(Carte.en(Carte.per_id(str(e)).get("effetto", "")))
		if m:
			out.append({"colore": m.get_string(1), "a": m.get_string(2)})
	# Laser Minerario Pesante (E35) nel settore: ogni icona tranne [accident] e [basic] vale [gathering]
	if _token(settore, "E35") != {}:
		out.append({"da": "qualsiasi", "a": "gathering"})
	return out

## Segnalino di attrezzatura di missione con quell'id nel settore n ({} se non c'è).
func _token(n: int, id: String) -> Dictionary:
	for t in esp.s["settori"].get(str(n), {}).get("attrezzature", []):
		if str(t["id"]) == id:
			return t
	return {}

## Torretta Modulare (E62) nel settore o in uno collegato.
func _torretta() -> Dictionary:
	var pl := Carte.pianeta(str(esp.s.get("pagina", "")))
	for n in [settore] + esp.collegati(pl, settore):
		var t := _token(n, "E62")
		if t != {}:
			t["_settore"] = n
			return t
	return {}

## Carte Reparto, attrezzatura e abilità utilizzabili "durante una Prova" (passo 4).
var _usati: Array = []
func _modificatori() -> Array:
	var out := []
	var m := esp.membro(chi)
	var presenti := esp.nel_settore(int(m["settore"]))
	for j in presenti:
		var mj := esp.membro(j)
		for c in mj["mano"]:
			var carta := Carte.per_file(str(c))
			var pericolo_ok: bool = Carte.en(carta.get("effetto", "")).to_lower().contains("reroll 1 danger die") and _pool.any(func(d): return d["tipo"] == "pericolo")
			if pericolo_ok or (str(carta.get("quando", "")) in ["during_check", "when_assisting"] and (j == chi or str(carta.get("quando", "")) == "during_check")):
				out.append({"tipo": "carta", "chi": j, "id": str(c), "titolo": Carte.titolo(carta), "testo": Carte.t(carta.get("effetto", ""))})
	# Nato Fortunato e simili: "In qualsiasi momento: dopo aver tirato un dado Pericolo, giralo sul risultato a scelta"
	if _pool.any(func(d): return d["tipo"] == "pericolo" and Prova.effetto_pericolo(str(d["lettera"]), d) != ""):
		for c in m["mano"]:
			var cf := Carte.per_file(str(c))
			if Carte.en(cf.get("effetto", "")).to_lower().contains("after rolling a danger die, turn it to the chosen result"):
				out.append({"tipo": "carta", "chi": chi, "id": str(c), "titolo": Carte.titolo(cf), "testo": Carte.t(cf.get("effetto", ""))})
	var mis0 = get_parent()
	for e in m.get("attrezzatura", []):
		var ce := Carte.per_id(str(e))
		if mis0 and mis0.has_method("attrezzatura_bloccata") and mis0.attrezzatura_bloccata(str(e)):
			continue
		if str(ce.get("quando", "")) == "during_check":
			out.append({"tipo": "attrezzatura", "chi": chi, "id": str(e), "titolo": Carte.titolo(ce), "testo": Carte.t(ce.get("effetto", ""))})
	for k in esp.s["scoperte"].size():
		var sc := Carte.per_file(str(esp.s["scoperte"][k]["carta"]))
		var pe = sc.get("campi", {}).get("esplorazione")
		if pe is Dictionary and Carte.en(pe).to_lower().begins_with("during dice check, you may place this card"):
			out.append({"tipo": "scoperta", "chi": chi, "id": str(esp.s["scoperte"][k]["carta"]), "titolo": "Scoperta " + Carte.titolo(sc), "testo": Carte.t(pe)})
	var cm := Carte.per_file(str(m.get("file", "")))
	var ab = cm.get("abilita", {})
	if ab is Dictionary and (Carte.en(ab).to_lower().begins_with("during a dice check") or str(ab.get("quando", "")).to_lower().contains("dice check")):
		out.append({"tipo": "abilita", "chi": chi, "id": "abilita", "titolo": "Abilità " + str(ab.get("nome", "")), "testo": Carte.t(ab)})
	# abilità "In qualsiasi momento" che prendono una carta (Carles, Riku): usabili anche durante la Prova
	for j in presenti:
		var abj = Carte.per_file(str(esp.membro(j).get("file", ""))).get("abilita", {})
		var enj := Carte.en(abj).to_lower() if abj is Dictionary else ""
		if enj.begins_with("anytime") and (enj.contains("section compartment") or enj.contains("from your discard pile")) and int(esp.membro(j)["cariche"]) > 0:
			out.append({"tipo": "abilita_carta", "chi": j, "id": "abilita", "titolo": "Abilità " + str(abj.get("nome", "")), "testo": Carte.t(abj),
				"da": "scomparto" if enj.contains("section compartment") else "scarti"})
	for sp in azione.get("speciali", []):
		if str(sp.get("req", "")) != "" or not sp.get("effetto") is Dictionary:
			continue
		var ms := RegEx.create_from_string("(?i)you may \\[sacrifaceDie(Red|Green|Blue)?\\] to reroll (1|one) \\[die\\]").search(Carte.en(sp["effetto"]))
		if ms and not "sacrifica_ritira" + str(chi) + "sp" in _usati:
			out.append({"tipo": "sacrifica_ritira", "chi": chi, "id": "sp", "titolo": "Effetto della carta", "testo": Carte.t(sp["effetto"]), "colore": ms.get_string(1).to_lower()})
	var tor := _torretta()
	if tor != {} and int(tor.get("marcatori", 0)) > 0:
		if chiave_tracce.begins_with("M:"):
			out.append({"tipo": "torretta", "chi": chi, "id": "E62", "titolo": "Torretta Modulare", "testo": "Scarta 1 segnalino dalla Torretta (ne ha %d) per aggiungere [vanguard] alla Riserva del Tiro." % int(tor["marcatori"])})
		if _token(int(tor["_settore"]), "E63") != {} and _pool.any(func(d): return d["tipo"] == "pericolo"):
			out.append({"tipo": "scudo", "chi": chi, "id": "E63", "titolo": "Unità Scudo", "testo": "Scarta 1 segnalino dalla Torretta (ne ha %d) per togliere tutti i dadi Pericolo da questa Prova." % int(tor["marcatori"])})
	return out.filter(func(x): return not (str(x["tipo"]) + str(x["chi"]) + str(x["id"])) in _usati)

func _mostra_modificatori() -> void:
	var mods := _modificatori()
	if mods.is_empty():
		return
	_corpo.add_child(Tema.etichetta("4. MODIFICA I RISULTATI (carte, attrezzatura, abilità)", 15, Tema.CIANO))
	for x in mods:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var r := Tema.testo_ricco(15)
		r.fit_content = true
		r.scroll_active = false
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.custom_minimum_size = Vector2(260, 0)
		r.text = "[b]%s[/b]%s: %s" % [x["titolo"], (" (" + str(esp.membro(int(x["chi"]))["carta"]) + ")") if int(x["chi"]) != chi else "", Dati.testo_carta(str(x["testo"]), 18)]
		h.add_child(r)
		var xx: Dictionary = x
		var b := Tema.pulsante("USA", func(): _usa_modificatore(xx), 13)
		b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		if x["tipo"] == "abilita" and int(esp.membro(chi)["cariche"]) <= 0 and str(x["testo"]).to_lower().contains("caric"):
			b.disabled = true
			b.tooltip_text = "Nessuna Carica"
		h.add_child(b)
		_corpo.add_child(h)

func _usa_modificatore(x: Dictionary) -> void:
	var j := int(x["chi"])
	match str(x["tipo"]):
		"torretta", "scudo":
			var tor := _torretta()
			tor["marcatori"] = int(tor["marcatori"]) - 1
			if x["tipo"] == "torretta":
				_pool.append({"id": "v%d" % _pool.size(), "tipo": "virtuale", "icone": ["vanguard"], "faccia": 0, "chi": chi})
				_resoconto_mod.append("Torretta Modulare: +[vanguard] nella Riserva del Tiro")
			else:
				_pool = _pool.filter(func(d): return d["tipo"] != "pericolo")
				_resoconto_mod.append("Unità Scudo: tolti i dadi Pericolo")
		"carta":
			if j != chi and str(_carte_abilita.get(j, "")) == str(x["id"]):
				esp.notifica("assisti_carta_abilita", {"chi": j, "verso": chi})
			esp.scarta_carta(j, str(x["id"]))
		"attrezzatura":
			esp.notifica_attrezzatura(j, str(x["id"]), str(Carte.per_id(str(x["id"])).get("costo", "")).count("spendDie"))
			if Carte.en(Carte.per_id(str(x["id"])).get("effetto", "")).to_lower().contains("return this card to the armory"):
				(esp.membro(j)["attrezzatura"] as Array).erase(str(x["id"]))
		"sacrifica_ritira":
			var col_s := str(x.get("colore", ""))
			var prima: int = esp.membro(chi)["dadi"].filter(func(d): return d["stato"] == "sacrificato").size()
			# si sacrifica un dado che non è nella Riserva del Tiro (di preferenza già speso)
			var nel_tiro: Array = _pool.map(func(d): return str(d["id"]))
			var fuori: Array = esp.membro(chi)["dadi"].filter(func(d): return d["stato"] != "sacrificato" and not str(d["id"]) in nel_tiro and (col_s == "" or Prova.colore(d) == col_s))
			if fuori.is_empty():
				_resoconto_mod.append("Nessun dado %s fuori dal tiro da sacrificare" % col_s)
				_mostra_tiro()
				return
			esp.sacrifica_dado(chi, str(fuori[0]["id"]))
			if esp.membro(chi)["dadi"].filter(func(d): return d["stato"] == "sacrificato").size() == prima:
				return
			_sel_mod = {"modo": "ritira", "n": 1, "colore": "", "testo": "%s: clicca il dado da ritirare" % x["titolo"]}
		"abilita_carta":
			var mis = get_parent()
			if not mis or not mis.has_method("carta_da_abilita"):
				return
			var c: String = await mis.carta_da_abilita(j, str(x["da"]))
			if c == "":
				return
			esp.membro(j)["cariche"] = max(0, int(esp.membro(j)["cariche"]) - 1)
			_carte_abilita[j] = c
			_abilita_qui += 1
			esp.notifica("abilita", {"chi": j, "in_prova": true, "volte_prova": _abilita_qui, "volte_turno": _abilita_turno_piu(j)})
			_resoconto_mod.append("%s prende in mano %s" % [esp.membro(j)["carta"], Carte.titolo(Carte.per_file(c))])
			_mostra_tiro()
			return
		"abilita":
			if str(x["testo"]).to_lower().contains("caric"):
				esp.membro(j)["cariche"] = max(0, int(esp.membro(j)["cariche"]) - 1)
			_abilita_qui += 1
			esp.notifica("abilita", {"chi": j, "in_prova": true, "volte_prova": _abilita_qui, "volte_turno": _abilita_turno_piu(j)})
		"scoperta":
			# la Scoperta torna in fondo al suo mazzo e le sue icone si aggiungono alla Riserva del Tiro
			for k in esp.s["scoperte"].size():
				if str(esp.s["scoperte"][k]["carta"]) == str(x["id"]):
					var sc: Dictionary = esp.s["scoperte"][k]
					esp.notifica_scoperta_usata(chi, str(sc["carta"]))
					esp.s["scoperte"].remove_at(k)
					esp.s["mazzi_scoperte"].get_or_add(str(sc["tipo"]), []).insert(0, sc["carta"])
					break
			var pe = Carte.per_file(str(x["id"])).get("campi", {}).get("esplorazione", {})
			var ma := RegEx.create_from_string("(?i)add ((?:\\[\\w+\\]\\s*\\+?\\s*)+) to this roll pool").search(Carte.en(pe))
			if ma:
				var icone := RegEx.create_from_string("\\[(\\w+)\\]").search_all(ma.get_string(1)).map(func(y): return y.get_string(1))
				_pool.append({"id": "v%d" % _pool.size(), "tipo": "virtuale", "icone": icone, "faccia": 0, "chi": chi})
				_resoconto_mod.append("%s: +%s nella Riserva del Tiro" % [x["titolo"], "+".join(icone)])
	_usati.append(str(x["tipo"]) + str(x["chi"]) + str(x["id"]))
	_resoconto_mod.append("%s: %s" % [x["titolo"], "usata"])
	esp.diario("%s usa %s" % [esp.membro(j)["carta"], x["titolo"]])
	# alcuni effetti si applicano da soli
	var en := ""
	match str(x["tipo"]):
		"carta": en = Carte.en(Carte.per_file(str(x["id"])).get("effetto", ""))
		"attrezzatura": en = Carte.en(Carte.per_id(str(x["id"])).get("effetto", ""))
		"sacrifica_ritira": en = ""
		_: en = Carte.en(Carte.per_file(str(esp.membro(j).get("file", ""))).get("abilita", {}))
	if en.to_lower().contains("after rolling a danger die, turn it to the chosen result"):
		for d in _pool:
			if d["tipo"] == "pericolo" and Prova.effetto_pericolo(str(d["lettera"]), d) != "":
				gira_pericolo_innocuo(d)
				_resoconto_mod.append("%s: il dado Pericolo %s è girato su un risultato senza effetto" % [x["titolo"], d["lettera"]])
				break
	if en.to_lower().contains("reroll 1 danger die"):
		for d in _pool:
			if d["tipo"] == "pericolo":
				var prima := "+".join(Prova.icone(d))
				Prova.tira(d, esp.rng)
				if _dadi3d:
					await _dadi3d.rilancia([d])
				_resoconto_mod.append("Dado Pericolo ritirato: %s → %s" % [prima if prima != "" else "vuoto", "+".join(Prova.icone(d)) if not Prova.icone(d).is_empty() else "vuoto"])
				break
	# effetti guidati: si cliccano i dadi giusti, il programma controlla colore e numero
	var lo := en.to_lower()
	var r1 := RegEx.create_from_string("(?i)reroll (1|2|3|one|two) \\[(die|redDie|blueDie|greenDie)\\]").search(en)
	if r1:
		_sel_mod = {"modo": "ritira", "n": Effetti._n(r1.get_string(1)), "colore": _col_dado(r1.get_string(2)), "testo": "%s: clicca %s da ritirare" % [x["titolo"], _quanti(Effetti._n(r1.get_string(1)), r1.get_string(2))]}
	elif lo.contains("move 2 [die] from the roll pool to their owner's spent pool to turn 1 other [die] to the [vanguard] result"):
		_sel_mod = {"modo": "spendi", "n": 2, "colore": "", "testo": "%s: clicca 2 dadi da spostare nei Dadi Spesi" % x["titolo"], "poi": {"modo": "vanguard", "n": 1, "colore": "", "testo": "%s: clicca il dado da girare su [vanguard]" % x["titolo"]}}
	elif lo.contains("move 2 [die] from the roll pool to their owner's spent pool to turn 1 other [die] to the result"):
		_sel_mod = {"modo": "spendi", "n": 2, "colore": "", "testo": "%s: clicca 2 dadi da spostare nei Dadi Spesi" % x["titolo"], "poi": {"modo": "gira", "n": 1, "colore": "", "testo": "%s: clicca il dado da girare sul risultato che vuoi" % x["titolo"]}}
	elif RegEx.create_from_string("(?i)turn 1 \\[die\\] in their roll pool to any result").search(en):
		_sel_mod = {"modo": "gira", "n": 1, "colore": "", "testo": "%s: clicca il dado (di chi ti assiste) da girare sul risultato che vuoi" % x["titolo"], "abilita_di": j if str(x["tipo"]) == "abilita" else -1}
	elif lo.contains("ignore the result of 1 injury die"):
		var fer := _pool.filter(func(d): return d["tipo"] == "ferita")
		if not fer.is_empty():
			# si ignora il dado Ferita peggiore (prima il danno grave)
			fer.sort_custom(func(a, b): return "heavyDamage" in Prova.icone(a) and not "heavyDamage" in Prova.icone(b))
			var df: Dictionary = fer[0]
			var ic_f := Prova.icone(df)
			_togli_dal_tiro(df)
			_resoconto_mod.append("%s: ignorato il dado Ferita (%s)" % [x["titolo"], "+".join(ic_f)])
			if str(x["tipo"]) == "abilita":
				esp.notifica("abilita", {"chi": j, "in_prova": true, "volte_prova": 0, "volte_turno": 0, "ferita_ignorata": str(ic_f[0]) if not ic_f.is_empty() else ""})
	elif RegEx.create_from_string("(?i)turn 1 \\[(die|redDie|blueDie|greenDie)\\] to the chosen result").search(en):
		var g := RegEx.create_from_string("(?i)turn 1 \\[(die|redDie|blueDie|greenDie)\\]").search(en)
		_sel_mod = {"modo": "gira", "n": 1, "colore": _col_dado(g.get_string(1)), "testo": "%s: clicca %s da girare sul risultato che vuoi" % [x["titolo"], _quanti(1, g.get_string(1))]}
	elif lo.contains("move 1 [die] with a [accident] result from the roll pool"):
		for d in _pool:
			if not d["tipo"] in ["ferita", "pericolo", "virtuale"] and "accident" in Prova.icone(d):
				_togli_dal_tiro(d)
				if str(x["tipo"]) == "abilita":
					_abilita_accident = true
				_resoconto_mod.append("%s: tolto un dado con [accident]" % x["titolo"])
				break
	elif RegEx.create_from_string("(?i)treat any \\[(\\w+)\\] result as a \\[vanguard\\] result").search(en):
		var tr := RegEx.create_from_string("(?i)treat any \\[(\\w+)\\] result as a \\[vanguard\\] result").search(en)
		for d in _pool:
			var ic := Prova.icone(d)
			if tr.get_string(1) in ic:
				d["forzato"] = ic.map(func(y): return "vanguard" if y == tr.get_string(1) else y)
		_resoconto_mod.append("%s: ogni [%s] vale [vanguard]" % [x["titolo"], tr.get_string(1)])
	var rr := RegEx.create_from_string("(?i)reroll (?:any number of|all|up to \\d+) \\[(die|redDie|blueDie|greenDie)\\]").search(en)
	if rr:
		var rilanciati := []
		var col: String = {"die": "", "redDie": "red", "blueDie": "blue", "greenDie": "green"}[rr.get_string(1)]
		for d in _pool:
			if d["tipo"] in ["ferita", "pericolo", "virtuale"]:
				continue
			if (col == "" or Prova.colore(d) == col) and not _utile(d):
				Prova.tira(d, esp.rng)
				rilanciati.append(d)
		if _dadi3d and not rilanciati.is_empty():
			await _dadi3d.rilancia(rilanciati)
		for d in rilanciati:
			esp.notifica("ritiro", {"chi": chi, "icone": Prova.icone(d)})
		_resoconto_mod.append("Ritirati i dadi %s che non servivano" % ({"": "", "red": "rossi", "blue": "blu", "green": "verdi"}[col]))
	_mostra_tiro()

## Un dado è "utile" se una sua icona compare in un requisito dell'azione.
func _utile(d: Dictionary) -> bool:
	var req := ""
	for e in azione.get("esiti", []):
		req += " " + str(e.get("req", ""))
	for sp in azione.get("speciali", []):
		req += " " + str(sp.get("req", ""))
	for ic in Prova.icone(d):
		if ic == "vanguard" or req.contains(str(ic)):
			return true
	return false

var _resoconto_mod: Array = []

# ------------------------------------------------------------------ 1. scelta dei dadi

var _scelta_iniziata := false

func _mostra_scelta() -> void:
	# all'inizio sono scelti tutti i dadi del Membro (quello che si fa quasi sempre); si tolgono cliccandoli
	if not _scelta_iniziata:
		_scelta_iniziata = true
		for d in esp.dadi_disponibili(chi):
			_scelti[d["id"]] = true
	if tutti_i_dadi:
		for d in esp.dadi_disponibili(chi):
			_scelti[d["id"]] = true
	_svuota()
	_corpo.add_child(_riquadro_azione())
	var m := esp.membro(chi)
	_corpo.add_child(Tema.etichetta("1. SCEGLI I DADI DI %s" % str(m["carta"]).to_upper(), 15, Tema.CIANO))
	var riga := HFlowContainer.new()
	riga.add_theme_constant_override("h_separation", 8)
	for d in esp.dadi_disponibili(chi):
		riga.add_child(_chip_dado(d, _scelti.has(d["id"]), func(on): if on: _scelti[d["id"]] = true else: _scelti.erase(d["id"])))
	if riga.get_child_count() == 0:
		riga.add_child(Tema.etichetta("Nessun dado disponibile", 14, Tema.AMBRA))
	_corpo.add_child(riga)
	var tutti := Tema.pulsante("TUTTI", func():
		for d in esp.dadi_disponibili(chi):
			_scelti[d["id"]] = true
		_mostra_scelta(), 12)
	_corpo.add_child(tutti)
	# chi è nello stesso settore può assistere con un dado (le abilità "When Assisting" cambiano le regole)
	var da_lontano: Variant = m.get("attrezzatura", []).any(func(e): return Carte.en(Carte.per_id(str(e)).get("effetto", "")).contains("may Assist you from other Sectors"))
	var altri := esp.vivi().filter(func(j): return j != chi and (int(esp.membro(j)["settore"]) == int(m["settore"]) or da_lontano or (_abilita_assist(j) == "lontano" and int(esp.membro(j)["cariche"]) > 0)))
	if not altri.is_empty():
		_corpo.add_child(Tema.etichetta("ASSISTENZA (UN DADO CIASCUNO)", 15, Tema.CIANO))
		for j in altri:
			var jj: int = j
			var r := HFlowContainer.new()
			r.add_theme_constant_override("h_separation", 8)
			var l := Label.new()
			l.text = str(esp.membro(j)["carta"]) + ":"
			l.custom_minimum_size = Vector2(130, 0)
			r.add_child(l)
			var ab := _abilita_assist(j)
			var lontano: bool = int(esp.membro(j)["settore"]) != int(m["settore"]) and not da_lontano
			var limite := 1
			if _assist_abilita.has(jj):
				limite = 2 if ab == "2" else (99 if ab == "tutti" else 1)
			var scelti: Array = _assist.get_or_add(jj, [])
			for d in esp.dadi_disponibili(j):
				var idd: String = d["id"]
				r.add_child(_chip_dado(d, idd in scelti, func(on):
					if on and not idd in scelti:
						if scelti.size() >= limite:
							scelti.pop_front()
						scelti.append(idd)
					elif not on:
						scelti.erase(idd)
					_mostra_scelta()))
			if ab != "" and (ab != "lontano" or lontano) and int(esp.membro(j)["cariche"]) > 0:
				var cb := CheckBox.new()
				cb.text = {"2": "Abilità: assiste con 2 dadi (1 Carica)", "tutti": "Abilità: assiste con quanti dadi vuole (1 Carica)", "lontano": "Abilità: assiste da un altro settore (1 Carica)"}[ab]
				cb.button_pressed = _assist_abilita.has(jj) or lontano
				cb.disabled = lontano
				cb.toggled.connect(func(on):
					if on: _assist_abilita[jj] = ab
					else: _assist_abilita.erase(jj)
					_mostra_scelta())
				if lontano:
					_assist_abilita[jj] = ab
				r.add_child(cb)
			_corpo.add_child(r)
	var pet := _token(int(m["settore"]), "E23")
	if pet == {}:
		pet = _token(int(m["settore"]), "E102")
	if pet != {} and pet.get("dado") is Dictionary and not (pet["dado"] as Dictionary).is_empty():
		var cbp := CheckBox.new()
		cbp.text = "P.E.T. assiste con il suo dado (%s)" % str(pet["dado"].get("tipo", ""))
		cbp.button_pressed = _pet
		cbp.toggled.connect(func(on): _pet = on)
		_corpo.add_child(cbp)
	var info := Tema.testo_ricco(17)
	var extra := []
	if int(m["dadi_ferita"]) > 0:
		extra.append("%d dado/i Ferita" % int(m["dadi_ferita"]))
	for p in azione.get("pericolo", []):
		extra.append("dado Pericolo " + str(p).trim_prefix("dangerDie"))
	if not extra.is_empty():
		info.text = "[color=#ffb347]Si aggiungono: %s.[/color]" % ", ".join(extra)
		_corpo.add_child(info)
	_piede.add_child(Tema.pulsante_primario("TIRA I DADI", _tira, 18))

## Abilità "When Assisting" del Membro j: "2", "tutti", "lontano" o "".
func _abilita_assist(j: int) -> String:
	var en := Carte.en(Carte.per_file(str(esp.membro(j).get("file", ""))).get("abilita", {}))
	if not en.begins_with("When Assisting"):
		return ""
	if en.contains("with 2 [die]"):
		return "2"
	if en.contains("any number of [die]"):
		return "tutti"
	if en.contains("in any Sector"):
		return "lontano"
	return ""

func _chip_dado(d: Dictionary, premuto: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = premuto
	b.custom_minimum_size = Vector2(58, 58)
	b.focus_mode = Control.FOCUS_NONE
	var col: Color = {"red": Color("b0263a"), "blue": Color("1683c8"), "green": Color("3f9a36")}.get(Prova.colore(d), Color(0.5, 0.5, 0.5))
	b.add_theme_stylebox_override("normal", Tema.box(col.darkened(0.45), col, 2, 6, 4))
	b.add_theme_stylebox_override("pressed", Tema.box(col, Color.WHITE, 3, 6, 4))
	b.add_theme_stylebox_override("hover", Tema.box(col.darkened(0.2), Color.WHITE, 2, 6, 4))
	b.tooltip_text = "%s (%s)" % [d["tipo"], ", ".join(Prova.defs()["reparto"].get(d["tipo"], {}).get("facce", []).map(func(f): return "+".join(f)))]
	# sul gettone le icone delle facce del dado (non una sigla): si riconosce a colpo d'occhio
	var def: Dictionary = Prova.defs()["reparto"].get(d["tipo"], {})
	var icone := []
	for f in def.get("facce", []):
		for ic in f:
			if not ic in icone and not ic in ["accident", "vanguard", "basic"]:
				icone.append(ic)
	var classe := str(def.get("tipo", ""))
	if icone.is_empty():
		icone = ["vanguard"] if classe == "wild" else ["basic"]
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 1)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)
	var lato := 34.0 if icone.size() == 1 else (22.0 if icone.size() == 2 else 16.0)
	for ic in icone:
		var pi := Dati.icona(str(ic))
		if pi == "":
			continue
		var t := TextureRect.new()
		t.texture = load(pi)
		t.custom_minimum_size = Vector2(lato, lato)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(t)
	var nota: String = {"universal": "UNIV.", "expert": "ESPERTO", "wild": "JOLLY"}.get(classe, "")
	if nota != "":
		var l := Label.new()
		l.text = nota
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 9)
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	b.toggled.connect(cb)
	return b

static func _sigla(t: String) -> String:
	return {"base_rosso": "BASE", "base_blu": "BASE", "base_verde": "BASE"}.get(t, t.substr(0, 5).to_upper())

# ------------------------------------------------------------------ 2-3. tiro

func _tira() -> void:
	var propri := esp.dadi_disponibili(chi).filter(func(d): return _scelti.has(d["id"]))
	var assistenza := _assist.values().any(func(a): return not (a as Array).is_empty())
	if propri.is_empty() and not assistenza and not esp.dadi_disponibili(chi).is_empty():
		# niente da tirare: non si consuma l'azione
		_avviso("Scegli almeno un dado (cliccalo) prima di tirare.")
		return
	_pool = []
	var m := esp.membro(chi)
	for d in esp.dadi_disponibili(chi):
		if _scelti.has(d["id"]):
			var c: Dictionary = d.duplicate()
			c["chi"] = chi
			Prova.tira(c, esp.rng)
			_pool.append(c)
	for j in _assist:
		if (_assist[j] as Array).is_empty():
			continue
		if _assist_abilita.has(j):
			esp.membro(j)["cariche"] = max(0, int(esp.membro(j)["cariche"]) - 1)
			_resoconto_mod.append("%s usa la sua abilità per assistere" % esp.membro(j)["carta"])
			if Carte.en(Carte.per_file(str(esp.membro(j).get("file", ""))).get("abilita", {})).contains("return those [die] to your Available dice"):
				_assist_restituiti[j] = true
		for d in esp.dadi_disponibili(j):
			if d["id"] in _assist[j]:
				var c: Dictionary = d.duplicate()
				c["chi"] = j
				Prova.tira(c, esp.rng)
				_pool.append(c)
	var pet := _token(int(m["settore"]), "E23")
	if pet == {}:
		pet = _token(int(m["settore"]), "E102")
	if _pet and pet != {} and pet.get("dado") is Dictionary and not (pet["dado"] as Dictionary).is_empty():
		var cp: Dictionary = (pet["dado"] as Dictionary).duplicate()
		if str(pet.get("id", "")) == "E102":
			pet["dado"] = {}   # P.E.T. Wilson: dopo il tiro il dado torna nella scatola
		cp["id"] = "pet"
		cp["chi"] = chi
		Prova.tira(cp, esp.rng)
		_pool.append(cp)
		_resoconto_mod.append("P.E.T. assiste con un dado")
	var n_ferita := int(m["dadi_ferita"])
	var icone_sett := esp.icone_settore(Carte.pianeta(str(esp.s.get("pagina", ""))), int(m["settore"]), {}) if n_ferita > 0 else []
	for e in m.get("attrezzatura", []):
		var en := Carte.en(Carte.per_id(str(e)).get("effetto", ""))
		var mr := RegEx.create_from_string("(?i)roll (\\d+) injury dic?e less in sectors with (.*)").search(en)
		if mr:
			var biomi := RegEx.create_from_string("\\[(\\w+)\\]").search_all(mr.get_string(2)).map(func(x): return x.get_string(1))
			if biomi.any(func(b): return b in icone_sett):
				n_ferita -= int(mr.get_string(1))
				esp.notifica_attrezzatura(chi, str(e))
				_resoconto_mod.append("%s: %s dado Ferita in meno" % [Carte.titolo(Carte.per_id(str(e))), mr.get_string(1)])
		if en.to_lower().contains("ignore 1 injury die per roll") and n_ferita > 0:
			n_ferita -= 1
			esp.notifica_attrezzatura(chi, str(e))
			_resoconto_mod.append("%s: un dado Ferita ignorato" % Carte.titolo(Carte.per_id(str(e))))
	for k in max(0, n_ferita):
		var f := {"id": "f%d" % k, "tipo": "ferita", "faccia": 0, "chi": chi}
		Prova.tira(f, esp.rng)
		_pool.append(f)
	var n := 0
	for p in azione.get("pericolo", []):
		n += 1
		var d := {"id": "p%d" % n, "tipo": "pericolo", "faccia": 0, "chi": chi, "lettera": str(p).trim_prefix("dangerDie")}
		Prova.tira(d, esp.rng)
		_pool.append(d)
	if _dadi3d:
		# il risultato è quello che esce davvero dal lancio
		_svuota()
		_corpo.add_child(Tema.etichetta("I dadi rotolano sulla mappa…" if _dadi3d.sulla_mappa else "I dadi rotolano…", 16, Tema.CIANO))
		_dadi3d.visible = true
		await _dadi3d.lancia(_pool.filter(func(d): return d["tipo"] != "virtuale"))
	_fase = 1
	var sezione := _pool.filter(func(d): return not d["tipo"] in ["ferita", "pericolo", "virtuale"])
	_accidenti_iniziali = sezione.filter(func(d): return "accident" in Prova.icone(d)).size()
	for d in _pool:
		if d["tipo"] == "pericolo":
			esp.notifica("pericolo", {"chi": chi, "vuoto": Prova.icone(d).is_empty()})
	var col := esp.collegati(Carte.pianeta(str(esp.s.get("pagina", ""))), settore)
	for j in _assist:
		if (_assist[j] as Array).is_empty():
			continue
		var sj := int(esp.membro(j)["settore"])
		var in_gioco := (esp.membro(j)["dadi"] as Array).filter(func(x): return str(x.get("stato", "")) in ["disponibile", "speso"]).size()
		var rimasti := esp.dadi_disponibili(j).filter(func(x): return not x["id"] in _assist[j]).size()
		if _assist_abilita.has(j):
			esp.notifica("abilita", {"chi": j, "in_prova": true, "volte_prova": 1, "volte_turno": _abilita_turno_piu(j)})
		esp.notifica("assisti", {"chi": j, "verso": chi, "abilita": _assist_abilita.has(j), "lontano": sj != settore and not sj in col,
			"dadi": sezione.size(), "ultimo": rimasti == 0, "in_gioco": in_gioco,
			"segnalini": (esp.s["settori"].get(str(settore), {}).get("attrezzature", []) as Array).size()})
	_mostra_tiro()

## Conta le abilità usate dal Membro in questo turno (per gli Obiettivi individuali).
func _abilita_turno_piu(j: int) -> int:
	var at: Dictionary = esp.s.get_or_add("_abilita_usate", {})
	at[str(j)] = int(at.get(str(j), 0)) + 1
	return int(at[str(j)])

func _mostra_tiro() -> void:
	_svuota()
	_corpo.add_child(_riquadro_azione())
	_corpo.add_child(Tema.etichetta("RISULTATO DEL TIRO", 15, Tema.CIANO))
	var r := HFlowContainer.new()
	r.add_theme_constant_override("h_separation", 10)
	for d in _pool:
		r.add_child(_faccia(d))
	_corpo.add_child(r)
	var nota := Label.new()
	nota.text = "I dadi si cambiano solo con carte, attrezzatura e abilità qui sotto." if _sel_mod.is_empty() and not _modificatori().is_empty() else ""
	nota.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nota.custom_minimum_size = Vector2(300, 0)
	nota.visible = nota.text != ""
	if not _sel_mod.is_empty():
		var bs := HBoxContainer.new()
		var ls := Tema.testo_ricco(16)
		ls.fit_content = true
		ls.scroll_active = false
		ls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ls.text = "[color=#ffb347][b]▶ %s[/b] (%d)[/color]" % [Dati.testo_carta(str(_sel_mod["testo"]), 18), int(_sel_mod["n"])]
		bs.add_child(ls)
		bs.add_child(Tema.pulsante("FATTO", func():
			_sel_mod = {}
			_mostra_tiro(), 13))
		_corpo.add_child(bs)
	nota.add_theme_color_override("font_color", Tema.TESTO_2)
	nota.add_theme_font_size_override("font_size", 14)
	_corpo.add_child(nota)
	if not _resoconto_mod.is_empty():
		var rm := Tema.testo_ricco(14)
		rm.fit_content = true
		rm.scroll_active = false
		rm.text = "[color=#5be39b]" + " · ".join(_resoconto_mod) + "[/color]"
		_corpo.add_child(rm)
	_mostra_modificatori()
	_mostra_combinazioni()
	_piede.add_child(Tema.pulsante_primario("RISOLVI LA PROVA", _risolvi, 18))

func _faccia(d: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var b := Button.new()
	b.custom_minimum_size = Vector2(60, 60)
	b.focus_mode = Control.FOCUS_NONE
	var col: Color = {"red": Color("b0263a"), "blue": Color("1683c8"), "green": Color("3f9a36")}.get(Prova.colore(d), Color("e8c21a") if d["tipo"] == "ferita" else Color("f0901a"))
	b.add_theme_stylebox_override("normal", Tema.box(col, Color.WHITE, 2, 8, 2))
	b.add_theme_stylebox_override("hover", Tema.box(col.lightened(0.2), Color.WHITE, 3, 8, 2))
	var ic := Prova.icone(d)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for x in ic:
		var p := Dati.icona(x)
		if p != "":
			var t := TextureRect.new()
			t.texture = load(p)
			t.custom_minimum_size = Vector2(25, 25) if ic.size() > 1 else Vector2(40, 40)
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(t)
		else:
			var l := Label.new()
			l.text = x
			h.add_child(l)
	if ic.is_empty():
		var l2 := Label.new()
		l2.text = "—"
		h.add_child(l2)
	b.add_child(h)
	b.pressed.connect(_clic_dado.bind(d))
	# tasto destro: correzione libera (per un errore o una regola che il programma non conosce)
	b.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			_menu_dado(d))
	if not _sel_mod.is_empty() and _dado_valido(d):
		b.add_theme_stylebox_override("normal", Tema.box(col, Tema.AMBRA, 4, 8, 2))
	v.add_child(b)
	var l3 := Label.new()
	l3.text = ("dado " + d.get("lettera", "")) if d["tipo"] == "pericolo" else ("Ferita" if d["tipo"] == "ferita" else str(esp.membro(int(d["chi"]))["carta"]).get_slice(" ", 0))
	l3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l3.add_theme_font_size_override("font_size", 12)
	v.add_child(l3)
	return v

static func _col_dado(icona: String) -> String:
	return {"die": "", "redDie": "red", "blueDie": "blue", "greenDie": "green"}.get(icona, "")

static func _quanti(n: int, icona: String) -> String:
	var c: String = {"die": "dado", "redDie": "dado rosso", "blueDie": "dado blu", "greenDie": "dado verde"}.get(icona, "dado")
	return ("1 " + c) if n == 1 else ("%d %s" % [n, c.replace("dado", "dadi").replace("rosso", "rossi").replace("verde", "verdi")])

func _dado_valido(d: Dictionary) -> bool:
	if d["tipo"] in ["ferita", "pericolo", "virtuale"]:
		return false
	var c := str(_sel_mod.get("colore", ""))
	return c == "" or Prova.colore(d) == c

## Un dado tolto dalla Riserva del Tiro va nei Dadi Spesi del suo proprietario.
func _togli_dal_tiro(d: Dictionary) -> void:
	_pool.erase(d)
	if _dadi3d:
		_dadi3d.togli(d)
	for dd in esp.membro(int(d["chi"]))["dadi"]:
		if dd["id"] == d["id"]:
			dd["stato"] = "speso"

func _clic_dado(d: Dictionary) -> void:
	if _sel_mod.is_empty():
		var ic := Prova.icone(d)
		_resoconto_mod.append("Per cambiare un dado usa una carta o un'abilità qui sotto (tasto destro: correzione libera)")
		_mostra_tiro()
		_resoconto_mod.pop_back()
		return
	if not _dado_valido(d):
		return
	match str(_sel_mod["modo"]):
		"ritira":
			Prova.tira(d, esp.rng)
			if _dadi3d:
				await _dadi3d.rilancia([d])
			esp.notifica("ritiro", {"chi": chi, "icone": Prova.icone(d)})
			_resoconto_mod.append("Ritirato: ora %s" % ("+".join(Prova.icone(d)) if not Prova.icone(d).is_empty() else "vuoto"))
		"spendi":
			_togli_dal_tiro(d)
			_resoconto_mod.append("Un dado va nei Dadi Spesi")
		"vanguard":
			d["forzato"] = ["vanguard"]
			_resoconto_mod.append("Un dado girato su [vanguard]")
		"gira":
			var facce := []
			for f in Prova.numero_facce(d):
				var ic2 := Prova.icone({"tipo": d["tipo"], "faccia": f})
				if not ic2.is_empty() and not ic2 in facce:
					facce.append(ic2)
			var pm := PopupMenu.new()
			for k in facce.size():
				pm.add_item("+".join(facce[k]), k)
			pm.id_pressed.connect(func(id):
				d.erase("forzato")
				for f in Prova.numero_facce(d):
					if Prova.icone({"tipo": d["tipo"], "faccia": f}) == facce[id]:
						d["faccia"] = f
						break
				if _dadi3d:
					_dadi3d.allinea(d)
				_resoconto_mod.append("Un dado girato su %s" % "+".join(facce[id]))
				if int(_sel_mod.get("abilita_di", -1)) >= 0:
					esp.notifica("abilita", {"chi": int(_sel_mod["abilita_di"]), "in_prova": true, "volte_prova": 0, "volte_turno": 0, "girato_su": str(facce[id][0])})
				_avanza_sel()
				_mostra_tiro())
			add_child(pm)
			pm.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))
			return
	_avanza_sel()
	_mostra_tiro()

func _avanza_sel() -> void:
	_sel_mod["n"] = int(_sel_mod["n"]) - 1
	if int(_sel_mod["n"]) <= 0:
		_sel_mod = _sel_mod.get("poi", {})

func _menu_dado(d: Dictionary) -> void:
	var pm := PopupMenu.new()
	pm.add_item("Ritira", 0)
	var facce := Prova.numero_facce(d)
	for f in facce:
		var ic := Prova.icone({"tipo": d["tipo"], "faccia": f})
		pm.add_item("Gira su: " + ("+".join(ic) if not ic.is_empty() else "vuota"), 10 + f)
	pm.id_pressed.connect(func(id):
		if id == 0:
			Prova.tira(d, esp.rng)
			if _dadi3d:
				await _dadi3d.rilancia([d])
		else:
			d["faccia"] = id - 10
			if _dadi3d:
				_dadi3d.allinea(d)
		_mostra_tiro())
	add_child(pm)
	pm.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))

# ------------------------------------------------------------------ combinazioni (passo 5)

var _combo_scelte := {}   # id carta -> true

func _mostra_combinazioni() -> void:
	var m := esp.membro(chi)
	var conv := _conv(chi)
	var righe := []
	for c in m["mano"]:
		var carta := Carte.per_file(str(c))
		var combo: Dictionary = carta.get("combo", {})
		if combo.is_empty() or str(combo.get("req", "")) == "":
			continue
		var ok: bool = Prova.soddisfa_req(str(combo["req"]), _pool, conv)["ok"]
		righe.append([c, carta, combo, ok])
	if righe.is_empty():
		return
	_corpo.add_child(Tema.etichetta("COMBINAZIONI DELLE CARTE REPARTO IN MANO", 15, Tema.CIANO))
	for r in righe:
		# casella + testo che va a capo (con le icone): mai più largo della colonna
		var hr := HBoxContainer.new()
		hr.add_theme_constant_override("separation", 6)
		var cb := CheckBox.new()
		cb.disabled = not r[3]
		cb.button_pressed = _combo_scelte.has(r[0])
		cb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		cb.toggled.connect(func(on): if on: _combo_scelte[r[0]] = true else: _combo_scelte.erase(r[0]))
		hr.add_child(cb)
		var rt := Tema.testo_ricco(15)
		rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rt.custom_minimum_size = Vector2(260, 0)
		rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rt.text = "%s[b]%s[/b] — %s: %s%s" % ["" if r[3] else "[color=#7f93a8]", Carte.titolo(r[1]), _req(str(r[2].get("req", ""))), Dati.testo_carta(Carte.t(r[2]), 18), "" if r[3] else "[/color]"]
		hr.add_child(rt)
		_corpo.add_child(hr)

# ------------------------------------------------------------------ risoluzione (passi 5-10)

func _risolvi() -> void:
	var conv := _conv(chi)
	var vietati := {}
	var testi := []   # effetti da applicare in ordine
	var resoconto := []
	var m := esp.membro(chi)
	# 5. combinazioni scelte
	for c in _combo_scelte:
		var carta := Carte.per_file(str(c))
		var combo: Dictionary = carta.get("combo", {})
		var r := Prova.soddisfa_req(str(combo.get("req", "")), _pool, conv, vietati)
		if r["ok"]:
			for id in r["dadi"]:
				vietati[id] = true
			testi.append({"en": Carte.en(combo), "it": Carte.t(combo), "fonte": Carte.titolo(carta)})
			if str(_carte_abilita.get(chi, "")) == str(c):
				esp.notifica("combo_carta_abilita", {"chi": chi})
			esp.scarta_carta(chi, str(c))
			resoconto.append("Combinazione: " + Carte.titolo(carta))
	# 6. dadi Ferita: ognuno va sulla prima carta Ferita (da sinistra) libera con la sua icona
	var ignora := []
	for e in m.get("attrezzatura", []):
		if Carte.en(Carte.per_id(str(e)).get("effetto", "")).contains("Ignore all Wounded and Critically Wounded Injury effects"):
			ignora = ["wounded", "critically_wounded"]
	var carte_ferita := (m["ferite"] as Array).map(func(t): return {} if str(t) in ignora else _carta_ferita(str(t)))
	var occupate := {}
	var ferita_tracce := {}
	var ferita_esito := ""
	for d in _pool:
		if d["tipo"] != "ferita":
			continue
		var ic := Prova.icone(d)
		var applicato := false
		for k in carte_ferita.size():
			if occupate.has(k):
				continue
			for ef in carte_ferita[k].get("effetti", []):
				if str(ef.get("icona", "")) in ic:
					occupate[k] = true
					applicato = true
					var en := str(ef.get("en", ""))
					resoconto.append("Dado Ferita %s su %s: %s" % ["+".join(ic), Carte.titolo(carte_ferita[k]), Carte.t(ef)])
					if en.contains("outcomeRedProgress"):
						if (azione.get("tracce", []) as Array).is_empty():
							ferita_esito = "red"
						else:
							ferita_tracce["red"] = int(ferita_tracce.get("red", 0)) + 1
					elif en.to_lower().begins_with("reroll 1 [vanguard]"):
						for dd in _pool:
							if dd["tipo"] not in ["ferita", "pericolo"] and "vanguard" in Prova.icone(dd):
								Prova.tira(dd, esp.rng)
								esp.notifica("ritiro", {"chi": chi, "icone": Prova.icone(dd)})
								resoconto.append("ritirato un Vanguard: ora %s" % "+".join(Prova.icone(dd)))
								break
					elif en.to_lower().contains("count as [accident]"):
						for dd in _pool:
							if dd["tipo"] not in ["ferita", "pericolo", "virtuale"]:
								dd["bruciato"] = true
						resoconto.append("%s: i risultati [basic] contano come [accident]" % Carte.titolo(carte_ferita[k]))
					else:
						testi.append({"en": en, "it": Carte.t(ef), "fonte": "Ferita " + Carte.titolo(carte_ferita[k])})
					break
			if applicato:
				break
		if not applicato:
			resoconto.append("Dado Ferita: %s (nessuna carta corrisponde)" % ("+".join(ic) if not ic.is_empty() else "vuoto"))
	for d in _pool:
		if d["tipo"] == "ferita":
			pass
		elif d["tipo"] == "pericolo":
			var e := Prova.effetto_pericolo(str(d["lettera"]), d)
			var ic2 := Prova.icone(d)
			if Prova.tabella_nota(str(d["lettera"]), d):
				resoconto.append("Dado Pericolo %s: %s → %s" % [d["lettera"], "+".join(ic2) if not ic2.is_empty() else "vuoto", e if e != "" else "nessun effetto"])
				if e != "":
					testi.append({"en": e, "it": _it_pericolo(e), "fonte": "dado Pericolo"})
			else:
				resoconto.append("Dado Pericolo %s: %s (tabella sulla carta o nell'annotazione)" % [d["lettera"], "+".join(ic2)])
				testi.append({"en": "", "it": "Dado Pericolo %s: risultato %s" % [d["lettera"], "+".join(ic2)], "pericolo_ignoto": str(d["lettera"]), "icona": str(ic2[0]), "fonte": "dado Pericolo"})
	# 7. effetti speciali (prima quelli della Condizione Generale)
	var tutte := speciali_globali + (azione.get("speciali", []) as Array)
	var esito_immediato := ferita_esito
	var ris := Prova.risolvi_speciali(tutte, _pool, conv, vietati)
	var tracce := ferita_tracce.duplicate()
	var n_assist := {}
	for d in _pool:
		if not d["tipo"] in ["ferita", "pericolo", "virtuale"] and int(d["chi"]) != chi:
			n_assist[int(d["chi"])] = true
	for riga0 in tutte:
		if str(riga0.get("req", "")) != "" or not riga0.get("effetto") is Dictionary:
			continue
		var mn0 := RegEx.create_from_string("(?i)^if you have no \\[(\\w+)\\] in your roll pool, \\[outcome(red|green|yellow)\\]").search(Carte.en(riga0["effetto"]))
		if mn0:
			var ic0 := mn0.get_string(1)
			if not _pool.any(func(d): return not d["tipo"] in ["ferita", "pericolo"] and ic0 in Prova.icone(d)):
				esito_immediato = mn0.get_string(2).to_lower()
				resoconto.append("Nessun %s nella Riserva del Tiro: esito %s" % [ic0, _nome_colore(esito_immediato)])
			continue
		var m0 := RegEx.create_from_string("(?i)^\\[outcome(green|yellow|red)(progress|reduction)\\] for every assisting crewmember").search(Carte.en(riga0["effetto"]))
		if m0:
			var col0 := m0.get_string(1).to_lower()
			var n0 := n_assist.size() * (1 if m0.get_string(2).to_lower() == "progress" else -1)
			tracce[col0] = int(tracce.get(col0, 0)) + n0
			resoconto.append("%s per ogni Membro che assiste: %+d sulla traccia %s" % [_nome_colore(col0), n0, _nome_colore(col0)])
	for x in ris:
		var riga: Dictionary = tutte[x["riga"]]
		var eff = riga.get("effetto", "")
		var volte: int = x["volte"]
		if eff is String:
			var e := str(eff)
			for parte in e.split("+"):
				parte = parte.strip_edges()
				if parte.begins_with("outcome") and parte.ends_with("Progress"):
					var col := parte.trim_prefix("outcome").trim_suffix("Progress").to_lower()
					tracce[col] = int(tracce.get(col, 0)) + volte
				elif parte.begins_with("outcome") and parte.ends_with("Reduction"):
					var col2 := parte.trim_prefix("outcome").trim_suffix("Reduction").to_lower()
					tracce[col2] = int(tracce.get(col2, 0)) - volte
				elif parte in ["outcomeGreen", "outcomeYellow", "outcomeRed"]:
					esito_immediato = parte.trim_prefix("outcome").to_lower()
				elif parte != "":
					for k in volte:
						testi.append({"en": parte, "it": parte, "fonte": "effetto speciale"})
		else:
			for k in volte:
				var en_s := _effetto_in_prova(Carte.en(eff), tracce, resoconto, testi)
				if en_s != "":
					testi.append({"en": en_s, "it": Carte.t(eff) if en_s == Carte.en(eff) else en_s, "fonte": "effetto speciale"})
		resoconto.append("Effetto speciale \"%s\" ×%d" % [riga.get("req", ""), volte])
		if esito_immediato != "":
			break
	# 8-10. esito o tracce
	var esiti: Array = azione.get("esiti", [])
	var colore_esito := ""
	var req_esito := ""
	var viet0 := vietati.duplicate()
	if esito_immediato != "":
		colore_esito = esito_immediato
	elif not (azione.get("tracce", []) as Array).is_empty():
		pass
	elif not esiti.is_empty():
		var e2 := Prova.scegli_esito(esiti, _pool, conv, vietati)
		if e2["riga"] >= 0:
			req_esito = str(esiti[e2["riga"]].get("req", ""))
			colore_esito = str(esiti[e2["riga"]].get("colore", ""))
			var r0: Dictionary = esiti[e2["riga"]]
			testi.append({"en": r0.get("en", ""), "it": r0.get("it", ""), "fonte": "Esito " + str({"green": "verde", "red": "rosso", "yellow": "giallo", "blue": "blu"}.get(colore_esito, colore_esito))})
			_segui(esiti, r0, testi)
			resoconto.append("Esito: %s" % _nome_colore(colore_esito))
		else:
			resoconto.append("Nessun esito (manca la riga rossa)")
	if colore_esito != "" and esito_immediato != "":
		for r1 in esiti:
			if str(r1.get("colore", "")) == colore_esito:
				testi.append({"en": r1.get("en", ""), "it": r1.get("it", ""), "fonte": "Esito " + str({"green": "verde", "red": "rosso", "yellow": "giallo", "blue": "blu"}.get(colore_esito, colore_esito))})
				_segui(esiti, r1, testi)
				break
		for t1 in azione.get("tracce", []):
			if str(t1.get("colore", "")) == colore_esito:
				testi.append({"en": t1.get("en", ""), "it": t1.get("it", ""), "fonte": "traccia " + colore_esito})
		resoconto.append("Esito immediato: %s" % _nome_colore(colore_esito))
	# tracce: avanzano e si risolvono quelle complete
	var tr_finite := []
	for t2 in azione.get("tracce", []):
		var col3 := str(t2.get("colore", ""))
		var k := "%s#%s" % [chiave_tracce, col3]
		var v := esp.traccia(k, settore) if false else esp.traccia(k, settore)
		if tracce.has(col3):
			v = esp.avanza_traccia(settore, k, int(tracce[col3]), int(t2.get("caselle", 1)))
			resoconto.append("Traccia %s: %d/%d" % [_nome_colore(col3), v, int(t2.get("caselle", 1))])
		if v >= int(t2.get("caselle", 1)) and esito_immediato == "":
			tr_finite.append(t2)
			esp.avanza_traccia(settore, k, -99, int(t2.get("caselle", 1)))
	var k_tr := 0
	while k_tr < tr_finite.size():
		var t3: Dictionary = tr_finite[k_tr]
		k_tr += 1
		var altre := {}
		var en3 := _effetto_in_prova(str(t3.get("en", "")), altre, resoconto, testi)
		for col4 in altre:
			for t5 in azione.get("tracce", []):
				if str(t5.get("colore", "")) == col4:
					var k5 := "%s#%s" % [chiave_tracce, col4]
					var v5 := esp.avanza_traccia(settore, k5, int(altre[col4]), int(t5.get("caselle", 1)))
					resoconto.append("Traccia %s: %d/%d" % [_nome_colore(col4), v5, int(t5.get("caselle", 1))])
					if v5 >= int(t5.get("caselle", 1)) and not t5 in tr_finite:
						esp.avanza_traccia(settore, k5, -99, int(t5.get("caselle", 1)))
						tr_finite.append(t5)
		if en3 != "":
			testi.append({"en": en3, "it": str(t3.get("it", "")) if en3 == str(t3.get("en", "")) else en3, "fonte": "traccia " + str(t3.get("colore", ""))})
		# freccia verso un'altra traccia: si risolve anche quella
		var sg := str(t3.get("segue", ""))
		for t4 in azione.get("tracce", []):
			if sg != "" and str(t4.get("colore", "")) == sg and not t4 in tr_finite:
				testi.append({"en": t4.get("en", ""), "it": t4.get("it", ""), "fonte": "traccia " + sg})
	# 9. tutti i dadi di Reparto tirati vanno nei Dadi Spesi
	var spesi := {}
	for d in _pool:
		if d["tipo"] in ["ferita", "pericolo", "virtuale"]:
			continue
		var j := int(d["chi"])
		if not _assist_restituiti.has(j) and d["id"] != "pet":
			spesi.get_or_add(j, []).append(Prova.icone(d))
		for dd in esp.membro(j)["dadi"]:
			if dd["id"] == d["id"]:
				dd["stato"] = "disponibile" if _assist_restituiti.has(j) else "speso"
				dd["faccia"] = d["faccia"]
	_notifica_prova(colore_esito, req_esito, tracce, conv, viet0, spesi)
	if _token(settore, "E35") != {}:
		var r_n := 0
		for dd in m["dadi"]:
			if dd["stato"] == "speso" and Prova.colore(dd) == "red":
				dd["stato"] = "disponibile"
				r_n += 1
		if r_n > 0:
			resoconto.append("Laser Minerario Pesante: %d dadi rossi ricaricati" % r_n)
	# Pellegrino Idemiano: tanti segnalini quanti i dadi Reparto tirati nel suo settore; a 5 la carta si gira
	for mn in esp.s["minacce"]:
		if str(mn.get("en", "")).to_lower() == "idemian pilgrim" and int(mn.get("settore", 0)) == settore and str(mn.get("file", "")).get_file().begins_with("idemian"):
			var nd := _pool.filter(func(d): return not d["tipo"] in ["ferita", "pericolo", "virtuale"]).size()
			mn["marcatori"] = int(mn.get("marcatori", 0)) + nd
			resoconto.append("Pellegrino Idemiano: +%d segnalini (%d)" % [nd, int(mn["marcatori"])])
			if int(mn["marcatori"]) >= 5:
				mn["marcatori"] = 0
				for x in Carte.categoria("minacce"):
					if x.get("nomi", []) == ["Idemian Pilgrim"] and str(x.get("file", "")) != str(mn["file"]):
						mn["file"] = str(x["file"])
						mn["tempo"] = 0
						resoconto.append("[b]Il Pellegrino Idemiano si infuria: la carta si gira![/b]")
						break
	resoconto = _resoconto_mod + resoconto
	esp.diario("%s: %s" % [m["carta"], "; ".join(resoconto)])
	_mostra_riepilogo(resoconto, testi)

## Parti di un effetto che si risolvono dentro la Prova: i segnalini delle tracce ([outcomeGreenProgress],
## [outcomeRedReduction]…) vanno in tracce; "roll [dangerDieC] and add it to your Roll Pool" tira il dado
## Pericolo e ne applica l'effetto. Restituisce il resto del testo (inglese) da applicare dopo la Prova.
func _effetto_in_prova(en: String, tracce: Dictionary, resoconto: Array, testi: Array) -> String:
	var resto := en
	for m in RegEx.create_from_string("(?i)\\[outcome(green|yellow|red)(progress|reduction)\\]").search_all(en):
		var col := m.get_string(1).to_lower()
		tracce[col] = int(tracce.get(col, 0)) + (1 if m.get_string(2).to_lower() == "progress" else -1)
		resto = resto.replace(m.get_string(0), "")
	var mp := RegEx.create_from_string("(?i),?\\s*(?:and )?roll \\[dangerDie(\\w)\\],? and add it to your roll pool").search(resto)
	if mp:
		resto = resto.replace(mp.get_string(0), "")
		var d := {"id": "p%d" % (_pool.size() + 10), "tipo": "pericolo", "faccia": 0, "chi": chi, "lettera": mp.get_string(1)}
		Prova.tira(d, esp.rng)
		_pool.append(d)
		var e := Prova.effetto_pericolo(str(d["lettera"]), d)
		var ic := Prova.icone(d)
		resoconto.append("Dado Pericolo %s aggiunto alla Riserva: %s → %s" % [d["lettera"], "+".join(ic) if not ic.is_empty() else "vuoto", e if e != "" else "nessun effetto"])
		if e != "":
			testi.append({"en": e, "it": _it_pericolo(e), "fonte": "dado Pericolo"})
	resto = RegEx.create_from_string("^[\\s,.;]+|[\\s,;]+$").sub(resto.strip_edges(), "", true)
	resto = resto.replace(" ,", ",").replace(",.", ".")
	return "" if resto.strip_edges() in ["", "."] else resto.strip_edges()

## Gira un dado Pericolo su una faccia senza effetto (o la meno dannosa: vuota, poi comune).
static func gira_pericolo_innocuo(d: Dictionary) -> void:
	for f in 8:
		var d2 := d.duplicate()
		d2["faccia"] = f
		if Prova.effetto_pericolo(str(d["lettera"]), d2) == "" or Prova.icone(d2).is_empty():
			d["faccia"] = f
			return
	for f in 8:
		var d3 := d.duplicate()
		d3["faccia"] = f
		if "common" in Prova.icone(d3):
			d["faccia"] = f
			return

## Riepilogo della Prova per gli Obiettivi individuali.
func _notifica_prova(colore: String, req: String, tracce: Dictionary, conv: Array, viet0: Dictionary, spesi: Dictionary) -> void:
	var sezione := _pool.filter(func(d): return not d["tipo"] in ["ferita", "pericolo", "virtuale"])
	var distinte := {}
	var n_acc := 0
	var n_van := 0
	for d in _pool:
		if d["tipo"] in ["ferita", "pericolo"]:
			continue
		for ic in Prova.icone(d):
			distinte[ic] = true
			if ic == "accident":
				n_acc += 1
			elif ic == "vanguard":
				n_van += 1
	var assistenti := []
	for d in sezione:
		if int(d["chi"]) != chi and d["id"] != "pet" and not int(d["chi"]) in assistenti:
			assistenti.append(int(d["chi"]))
	var n_conv := 0
	if req != "":
		var ru := Prova.soddisfa_req(req, _pool, conv, viet0)
		for u in ru.get("uso", []):
			if str(u[3]) == "convertito":
				for d in _pool:
					if d["id"] == u[0] and int(d["chi"]) == chi:
						n_conv += 1
	if colore == "":
		for c in ["yellow", "green"]:
			if int(tracce.get(c, 0)) > 0:
				colore = c
				break
	esp.s["_ultima_prova"] = {"assistenti": assistenti, "dadi": sezione.filter(func(d): return d["id"] != "pet").map(func(d): return [int(d["chi"]), str(d["id"])])}
	esp.notifica("prova", {"chi": chi, "settore": settore, "colore": colore, "req": req,
		"propri": sezione.filter(func(d): return int(d["chi"]) == chi and d["id"] != "pet").size(), "totale": sezione.size(),
		"icone_distinte": distinte.size(), "accidenti": n_acc, "accidenti_tiro": _accidenti_iniziali, "vanguard": n_van,
		"assistenti": assistenti, "conversioni": n_conv, "pet": _pet, "spesi": spesi,
		"carte_usate": _usati.filter(func(x): return str(x).begins_with("carta")).size() + _combo_scelte.size(),
		"traccia_gv": int(tracce.get("green", 0)) > 0 or int(tracce.get("yellow", 0)) > 0,
		"abilita_accident": _abilita_accident, "assist_abilita": _assist_abilita.keys()})

const CARTE_FERITA := {"wounded": "Wounded", "panicked": "Panicked", "freezing": "Freezing", "exhausted": "Exhausted",
	"critically_wounded": "Critically Wounded", "burned": "Burned", "just_a_scratch": "Just a Scratch!"}

static func _carta_ferita(tipo: String) -> Dictionary:
	var nome: String = CARTE_FERITA.get(tipo, "Wounded")
	for c in Carte.categoria("ferite_gradi"):
		if nome in c.get("nomi", []):
			return c
	return {}

func _segui(esiti: Array, r: Dictionary, testi: Array) -> void:
	var s := str(r.get("segue", ""))
	if s == "":
		return
	for r2 in esiti:
		if str(r2.get("colore", "")) == s and r2 != r:
			testi.append({"en": r2.get("en", ""), "it": r2.get("it", ""), "fonte": "Esito " + str({"green": "verde", "red": "rosso", "yellow": "giallo", "blue": "blu"}.get(str(s), str(s)))})
			return

static func _nome_colore(c: String) -> String:
	return {"green": "verde", "yellow": "giallo", "red": "rosso"}.get(c, c)

static func _it_pericolo(e: String) -> String:
	return e.replace("[spendDie]", "Spendi un dado").replace("Gain a Wounded Injury", "Ottieni una Ferita Lesione") \
		.replace("Gain a Burned Injury", "Ottieni una Ferita Ustione").replace("Gain an Exhausted Injury", "Ottieni una Ferita Allo Stremo") \
		.replace("Gain a Panicked Injury AND lose 1 [crewHead]", "Ottieni una Ferita Panico e perdi 1 [crewHead]").replace("Gain a Panicked Injury", "Ottieni una Ferita Panico") \
		.replace("Gain a Critically Wounded Injury", "Ottieni una Ferita Lesione Grave").replace("Gain a Freezing Injury", "Ottieni una Ferita Congelamento") \
		.replace("Gain a Just a Scratch! Injury", "Ottieni una Ferita Niente di Grave").replace("Lose 1 [crewHead]", "Perdi 1 [crewHead]") \
		.replace("Lose 1 Supplies", "Perdi 1 Provviste").replace("[sacrifaceDie]", "Sacrifica un dado")

func _mostra_riepilogo(resoconto: Array, testi: Array) -> void:
	_svuota()
	_corpo.add_child(Tema.etichetta("ESITO DELLA PROVA", 15, Tema.CIANO))
	var r := Tema.testo_ricco(18)
	r.text = "\n".join(resoconto.map(func(x): return "• " + str(x)))
	_corpo.add_child(r)
	if not testi.is_empty():
		_corpo.add_child(Tema.etichetta("EFFETTI DA APPLICARE", 15, Tema.VERDE))
		for t in testi:
			var rt := Tema.testo_ricco(18)
			rt.text = "[b]%s[/b]: %s" % [str(t.get("fonte", "")), Dati.testo_carta(str(t.get("it", ""))) if str(t.get("it", "")) != "" else "(nessun testo)"]
			_corpo.add_child(rt)
	_piede.add_child(Tema.pulsante_primario("APPLICA", func():
		_via_i_dadi()
		conclusa.emit({"testi": testi, "annullata": false})
		queue_free(), 18))

func _riquadro_azione() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Tema.box(Color(0.03, 0.08, 0.15), Tema.CIANO_SCURO, 1, 4, 12))
	var r := Tema.testo_ricco(17)
	var righe := []
	for s in speciali_globali:
		righe.append("[color=#ffb347]Condizione:[/color] %s = %s" % [_req(str(s.get("req", ""))), _eff(s.get("effetto", ""))])
	for s in azione.get("speciali", []):
		righe.append("[b]Speciale:[/b] %s = %s" % [_req(str(s.get("req", ""))), _eff(s.get("effetto", ""))])
	for e in azione.get("esiti", []):
		righe.append("[color=%s]■[/color] %s → %s" % [_col(str(e.get("colore", ""))), _req(str(e.get("req", ""))) if str(e.get("req", "")) != "" else "(se nessun altro esito)", Dati.testo_carta(str(e.get("it", ""))) ])
	for t in azione.get("tracce", []):
		var k := "%s#%s" % [chiave_tracce, str(t.get("colore", ""))]
		righe.append("[color=%s]▶[/color] Traccia %d/%d → %s" % [_col(str(t.get("colore", ""))), esp.traccia(k, settore), int(t.get("caselle", 1)), Dati.testo_carta(str(t.get("it", "")))])
	r.text = "\n".join(righe)
	p.add_child(r)
	return p

func _req(s: String) -> String:
	var parti := []
	for alt in s.split("/"):
		var x := []
		for tok in alt.split("+"):
			tok = tok.strip_edges()
			var n := 1
			if tok.contains("*"):
				n = int(tok.get_slice("*", 0))
				tok = tok.get_slice("*", 1)
			for k in n:
				x.append("[%s]" % tok)
		parti.append(Dati.testo_carta("+".join(x), 20))
	return " / ".join(parti)

func _eff(e) -> String:
	if e is String:
		return _req(e) if not str(e).contains(" ") else Dati.testo_carta(str(e))
	return Dati.testo_carta(Carte.t(e))

static func _col(c: String) -> String:
	return {"green": "#5be39b", "yellow": "#ffd23f", "red": "#ff5a6e"}.get(c, "#9fbbd6")

## Messaggio breve in fondo alla colonna, sopra i pulsanti.
func _avviso(t: String) -> void:
	var l := Tema.etichetta(t, 15, Tema.AMBRA)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	_corpo.add_child(l)
