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
