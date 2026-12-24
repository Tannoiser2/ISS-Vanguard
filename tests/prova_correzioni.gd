extends SceneTree
## Prove delle correzioni di regole: Uragano con Indizi uguali, bonus dei segnalini Indizio, esito
## dell'esplorazione letto dal Logbook, annotazioni senza opzioni disponibili.
##   ISS_PROVA=1 ISS_DB_URL=off godot --headless --path . -s res://tests/prova_correzioni.gd

var main
var mis
var errori := 0

func ok(c: bool, cosa: String) -> void:
	if not c:
		errori += 1
	print("%s %s" % ["ok    " if c else "ERRORE", cosa])

func _initialize() -> void:
	root.size = Vector2i(1920, 1080)
	main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func aspetta(f := 2) -> void:
	for i in f:
		await process_frame

func _run() -> void:
	var campagna = root.get_node("Campagna")
	campagna.nuova(8, "Prova correzioni", "campagna")
	var prep = load("res://scripts/ui/preparazione_missione.gd").new()
	prep.pagina_iniziale = "p.18-19"
	var cfg := {}
	prep.pronta.connect(func(c): cfg.merge(c))
	main.add_child(prep)
	await aspetta()
	prep._tutorial.button_pressed = false
	prep._conferma()
	await aspetta()
	var e = load("res://scripts/core/esplorazione.gd").new()
	var Carte = root.get_node("Carte")
	e.prepara(cfg["pagina"], Carte.pianeta(cfg["pagina"]), cfg["squadra"], cfg["lander"], cfg["mazzi"])
	campagna.dati["esplorazione"] = e.s
	mis = load("res://scripts/ui/missione.gd").new(e.s)
	var cl := CanvasLayer.new()
	main.add_child(cl)
	cl.add_child(mis)
	await aspetta(5)
	mis.auto_audit = true
	var esp = mis.esp
	var tipo: String = load("res://scripts/core/esplorazione.gd").TIPI_SCOPERTA[0]

	# 1. bonus dei segnalini Indizio
	var prima := int(esp.membro(0)["cariche"]) + int(esp.membro(1)["cariche"])
	esp.s["sacchetto"] = [{"v": 0, "carica": true}]
	var fatti := []
	await mis._op({"op": "indizi", "tipo": tipo, "n": 1}, 0, 1, fatti, [], [], "prova")
	ok(int(esp.membro(0)["cariche"]) + int(esp.membro(1)["cariche"]) == prima + 1, "Indizio +1 Carica: un Membro ottiene 1 Carica")
	var mano := int(esp.membro(0)["mano"].size()) + int(esp.membro(1)["mano"].size())
	esp.s["sacchetto"] = [{"v": 0, "carta": true}]
	await mis._op({"op": "indizi", "tipo": tipo, "n": 1}, 0, 1, fatti, [], [], "prova")
	ok(int(esp.membro(0)["mano"].size()) + int(esp.membro(1)["mano"].size()) == mano + 1, "Indizio +1 Carta: un Membro pesca 1 carta")

	# 2. Uragano con due Indizi identici sullo stesso mazzo (prima andava in errore)
	for t in esp.s["indizi"]:
		esp.s["indizi"][t] = []
	esp.s["indizi"][tipo] = [{"v": 1}, {"v": 1}]
	fatti = []
	await mis._op({"op": "indizi_salva", "lettera": "A"}, 0, 1, fatti, [], [], "prova")
	ok(fatti.any(func(x): return str(x).begins_with("Indizi scartati")), "Uragano con Indizi uguali: nessun errore (%s)" % str(fatti.back()))
	ok(esp.s["indizi"][tipo].size() <= 2, "Uragano: gli Indizi salvati restano sul mazzo (%d)" % esp.s["indizi"][tipo].size())

	# 3. nessun limite alle Scoperte durante l'esplorazione
	var man := []
	mis._controlla_scoperte(man)
	ok(man.is_empty(), "nessuna richiesta di scartare Scoperte durante l'esplorazione")

	# 4. esito letto dal Logbook
	var f2: Array = await mis.istruzione_logbook("•Posiziona il gettone Missione Fallita sulla plancia Lander, scarta tutte le Scoperte Non Eccezionali dalla plancia Lander.\n•Apri il Manuale della Nave a pagina 18 (raccoglitore per le carte Hangar) e gira la carta Lander che rappresenta il tuo Lander attuale sul lato Danneggiato (a meno che non si tratti di un Lander Base).")
	var es: Dictionary = mis.esito()
	ok(es["missione_fallita"] and es["scoperte_perse"] and es["lander_danneggiato"], "il Logbook segna Missione fallita, Scoperte perse e Lander danneggiato")
	ok(mis._resto_istruzione.is_empty(), "nessuna di quelle frasi resta da fare a mano: %s" % str(mis._resto_istruzione))
	print("   fatti: ", f2)

	# 4b. Prova descritta in un'annotazione: si tirano i dadi nel programma
	var spesi_prima: int = esp.membro(0)["dadi"].filter(func(d): return d["stato"] == "speso").size() + esp.membro(1)["dadi"].filter(func(d): return d["stato"] == "speso").size()
	mis.prova_da_logbook("[b]CONTROLLO DEI DADI[/b] {i:dangerDieA} {i:defence}/{i:scouting} = Non succede nulla.")
	await aspetta(6)
	var fp: Array = mis.get_children().filter(func(c): return c.has_method("_abilita_assist"))
	ok(fp.size() == 1 and fp[0].azione.get("pericolo", []) == ["dangerDieA"], "Prova dell'annotazione: si apre la finestra con il dado Pericolo A")
	for giro in 40:
		fp = mis.get_children().filter(func(c): return c.has_method("_abilita_assist") and not c.is_queued_for_deletion())
		if fp.is_empty():
			break
		var bb: Array = fp[0].find_children("*", "Button", true, false).filter(func(b): return not b.disabled and not b.is_queued_for_deletion() and b.text in ["RISOLVI LA PROVA", "TUTTI", "TIRA I DADI", "APPLICA", "AVANTI", "CONTINUA", "OK", "FATTO"])
		if giro < 5:
			print("   giro ", giro, ": ", fp[0].find_children("*", "Button", true, false).filter(func(b): return not b.is_queued_for_deletion() and b.text != "").map(func(b): return [b.text.left(22), b.disabled]))
		var premuto := false
		for nome in ["APPLICA", "RISOLVI LA PROVA", "TIRA I DADI", "AVANTI", "CONTINUA", "OK", "FATTO", "TUTTI"]:
			for b in bb:
				if b.text == nome and not premuto and not (nome == "TUTTI" and giro > 0):
					b.pressed.emit()
					premuto = true
		await aspetta(30)
	fp = mis.get_children().filter(func(c): return c.has_method("_abilita_assist") and not c.is_queued_for_deletion())
	var spesi_dopo: int = esp.membro(0)["dadi"].filter(func(d): return d["stato"] == "speso").size() + esp.membro(1)["dadi"].filter(func(d): return d["stato"] == "speso").size()
	ok(fp.is_empty() and not mis._occupato, "Prova dell'annotazione: la finestra si chiude e il gioco riprende")
	ok(spesi_dopo > spesi_prima, "Prova dell'annotazione: i dadi tirati vanno fra i Dadi Spesi (%d -> %d)" % [spesi_prima, spesi_dopo])

	# 4c. dadi Ferita: spingono i dadi fuori dagli alloggiamenti utilizzabili (Scienza Grado 1: rosso 2, verde 3, blu 3)
	var ma: Dictionary = esp.membro(0)
	esp.s["tutorial"] = false
	ma["reparto"] = "scienza"
	ma["grado"] = 1
	ma["ferite"] = []
	ma["dadi_ferita"] = 0
	ma["dadi"] = [{"id": 901, "tipo": "base_rosso", "stato": "disponibile"}, {"id": 902, "tipo": "physical", "stato": "disponibile"},
		{"id": 903, "tipo": "base_verde", "stato": "disponibile"}, {"id": 904, "tipo": "base_blu", "stato": "disponibile"}]
	esp.ferita(0, "wounded")
	esp.ferita(0, "wounded")
	ok(ma["dadi"].all(func(d): return d["stato"] == "disponibile"), "due dadi Ferita vanno nelle colonne con posto: nessun dado perso")
	esp.ferita(0, "wounded")
	var sp: Array = ma["dadi"].filter(func(d): return d["stato"] == "speso")
	ok(sp.size() == 1 and sp[0]["tipo"] == "base_rosso", "il terzo dado Ferita va nella colonna rossa piena: il dado base rosso va fra gli Spesi")
	ma["ferite"] = []
	ma["dadi_ferita"] = 0

	# 5. evacuazione: l'esito si imposta da solo
	es["missione_fallita"] = false
	es["scoperte_perse"] = false
	esp.s["finita"] = "evac"
	mis._cassetto_tipo = ""
	mis.aggiorna()
	await aspetta(4)
	mis._pannello_fine()
	await aspetta(2)
	ok(mis.esito()["missione_fallita"] and mis.esito()["scoperte_perse"], "evacuazione: Missione fallita e Scoperte perse impostate da sole")

	# 6. annotazioni senza opzioni: c'è sempre un'uscita
	var log = mis._logbook
	for caso in [[537, [225, 226, 228]]]:
		for fl in caso[1]:
			log.motore.imposta_flag(fl, 1)
		log.apri_numero(caso[0])
		await aspetta(6)
		# il primo verso è una scelta "Procede": si avanza finché si arriva alle opzioni spente
		for giro in 4:
			var pulsanti: Array = log.find_children("*", "Button", true, false).filter(func(b): return not b.is_queued_for_deletion() and not b.disabled and ("Procede" in b.text or "Prosegui" in b.text))
			if pulsanti.is_empty():
				break
			pulsanti[0].pressed.emit()
			await aspetta(6)
		var fine: Array = log.find_children("*", "Button", true, false).filter(func(b): return not b.is_queued_for_deletion() and b.text.begins_with("FINE DELL'ANNOTAZIONE"))
		if fine.is_empty():
			print("   pulsanti: ", log.find_children("*", "Button", true, false).filter(func(b): return not b.is_queued_for_deletion()).map(func(b): return [b.text.left(30), b.disabled]), " posizione ", log.motore.posizione())
		ok(not fine.is_empty(), "annotazione %d con tutte le opzioni usate: c'è il pulsante di uscita" % caso[0])

	print("ERRORI: %d" % errori)
	quit(1 if errori > 0 else 0)
