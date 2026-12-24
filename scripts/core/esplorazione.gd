## Motore dell'esplorazione planetaria di ISS Vanguard (regolamento pagg. 12-27, Ship Book pag. 24).
## Logica pura: lo stato è un dizionario (salvato nella campagna), l'interfaccia chiama i metodi
## e mostra ciò che restituiscono. Le scelte del giocatore (quale dado, quale sentiero…) arrivano
## come parametri; dove una regola dipende da un testo non riconosciuto il motore lo segnala come
## istruzione da eseguire a mano.
class_name Esplorazione
extends RefCounted

signal registro(testo: String)

const LIMITE_MANO := {1: 2, 2: 3, 3: 4}
const MAZZO_FERITE := {"wounded": 12, "panicked": 6, "freezing": 6, "exhausted": 12, "critically_wounded": 6, "burned": 6, "just_a_scratch": 4}
const TIPI_SCOPERTA := ["mineral", "microorganism", "live_specimen", "strange_flora", "alien_tech"]
const MAX_FERITE := 3

var s: Dictionary
var rng := RandomNumberGenerator.new()
var _id_dado := 0

func _init(stato: Dictionary = {}) -> void:
	s = stato
	rng.randomize()
	_id_dado = int(s.get("n_dadi", 0))

func diario(t: String) -> void:
	s.get_or_add("diario", []).append(t)
	registro.emit(t)

# ------------------------------------------------------------------ preparazione

## squadra: [{"carta": nome, "reparto": "scienza", "grado": 1, "dadi": [tipi], "mazzo": [id carte reparto], "conv": {...}, "cariche": n}]
## pianeta: dati della plancia (Carte.pianeta(pagina)); lander: {"nome", "provviste", "settore"(opz.)}
func prepara(pagina: String, pianeta: Dictionary, squadra: Array, lander: Dictionary, mazzi: Dictionary) -> void:
	s.clear()
	s["pagina"] = pagina
	s["round"] = 1
	s["settori"] = {}
	for st in pianeta.get("settori", []):
		var n := str(int(st.get("n", 0)))
		var pdi := []
		if str(st.get("pdi", "")) != "":
			pdi.append(str(st["pdi"]))
		s["settori"][n] = {"pdi": pdi, "tempo": 0, "segnalini": 0, "tracce": {}, "finito": false, "visitato": false,
			"log": int(st["log"]) if st.get("log") != null else 0}
	var sett_lander := int(lander.get("settore", 0))
	if sett_lander == 0:
		for st in pianeta.get("settori", []):
			if "lander" in st.get("icone", []):
				sett_lander = int(st["n"])
				break
	# senza icona Lander (es. il tutorial, dove il Lander è precipitato) non c'è un settore di decollo
	s["lander"] = {"nome": lander.get("nome", "Lander"), "settore": sett_lander, "provviste": int(lander.get("provviste", 6)),
		"max_scoperte": int(lander.get("scoperte_max", 5)),
		# statistiche e contatore dell'Atterraggio (plancia del Lander + modifiche)
		"corazza": int(lander.get("corazza", 0)), "sensori": int(lander.get("sensori", 0)), "agilita": int(lander.get("agilita", 0)),
		"caselle": int(lander.get("caselle", 5)), "partenza": int(lander.get("partenza", 1)), "contatore": 0, "danni": 0,
		"briefing": int(lander.get("briefing", 0)), "mod": (lander.get("mod", []) as Array).duplicate()}
	s["equipaggio"] = []
	for m in squadra:
		var c := {"carta": m.get("carta", ""), "file": m.get("file", ""), "nave": int(m.get("nave", -1)), "reparto": m.get("reparto", ""), "grado": int(m.get("grado", 1)),
			"settore": int(m.get("settore", sett_lander if sett_lander > 0 else 1)), "dadi": [], "dadi_ferita": 0, "ferite": [],
			"mano": [], "mazzo": (m.get("mazzo", []) as Array).duplicate(), "scarti": [], "cariche": int(m.get("cariche", 0)),
			"conv": m.get("conv", {}), "conv_extra": (m.get("conv_extra", []) as Array).duplicate(), "obiettivo": (m.get("obiettivo", {}) as Dictionary).duplicate() if m.get("obiettivo") is Dictionary else {}, "turno_fatto": false, "morto": false, "attrezzatura": (m.get("attrezzatura", []) as Array).duplicate()}
		for t in m.get("dadi", []):
			c["dadi"].append(_nuovo_dado(t))
		_mescola(c["mazzo"])
		s["equipaggio"].append(c)
	for i in s["equipaggio"].size():
		for k in int(squadra[i].get("mano_iniziale", 2)):
			pesca_carta(i)
	s["primo"] = 0
	s["attivo"] = 0
	s["azioni"] = 2
	s["speciale_usata"] = false
	s["eventi"] = (mazzi.get("eventi", []) as Array).duplicate()
	_mescola(s["eventi"])
	s["scarti_eventi"] = []
	s["condizione"] = {"carta": str(mazzi.get("condizione", "")), "tempo": 0}
	s["missioni"] = (mazzi.get("missioni", []) as Array).duplicate()
	s["minacce"] = []
	s["mazzi_scoperte"] = {}
	for t in TIPI_SCOPERTA:
		var m: Array = (mazzi.get("scoperte", {}).get(t, []) as Array).duplicate()
		_mescola(m)
		s["mazzi_scoperte"][t] = m
	s["indizi"] = {}
	for t in TIPI_SCOPERTA:
		s["indizi"][t] = []
	s["sacchetto"] = (mazzi.get("indizi", []) as Array).duplicate()   # [{"v": 1, "carta": false, "carica": false, "riciclo": false}]
	s["fuori_sacchetto"] = []
	s["scoperte"] = []
	s["eccezionali"] = []
	s["successi"] = 0
	s["ferite_mazzo"] = MAZZO_FERITE.duplicate()
	s["grado_superiore"] = str(mazzi.get("grado_superiore", ""))
	s["finita"] = ""
	s["provviste_illimitate"] = bool(mazzi.get("provviste_illimitate", false))
	# Tutorial (Regolamento pagg. 20-22): solo Ferite "Solo un graffio!" (una per Membro)
	# e niente Eventi a fine turno finché non si rivela la Missione M02
	s["tutorial"] = bool(mazzi.get("tutorial", false))
	s["eventi_sospesi"] = s["tutorial"]
	s["morale"] = 0
	s["diario"] = []
	# Scoperte Eccezionali sul lato destro della plancia ("17, 34": la prima in fondo, l'ultima in cima)
	s["eccezionali_pianeta"] = []
	var cd = pianeta.get("colonna_destra", {})
	if cd is Dictionary:
		for x in str(cd.get("scoperta_eccezionale", "")).replace(";", ",").split(","):
			if x.strip_edges().is_valid_int():
				s["eccezionali_pianeta"].append(int(x.strip_edges()))
	diario("Inizio dell'esplorazione: %s" % str(pianeta.get("pianeta", pagina)))
	var reg = mazzi.get("registro", {})
	if reg is Dictionary and not reg.is_empty():
		ripristina(reg)

## Scheda del pianeta registrato (Ship Book pag. 23 e 39): PDI rivelati e settori finiti, Minacce,
## Scoperte Eccezionali non ancora prese. Le carte con l'icona [noSave] non si registrano.
func registra(carte_pdi: Callable, carte_minacce: Callable) -> Dictionary:
	var sett := {}
	for k in s["settori"]:
		var st: Dictionary = s["settori"][k]
		var pila: Array = (st.get("pdi", []) as Array).filter(func(id): return not "noSave" in (carte_pdi.call(str(id)).get("icone", []) as Array))
		sett[k] = {"pdi": pila, "finito": st.get("finito", false), "visitato": st.get("visitato", false)}
	var minacce := []
	for m in s["minacce"]:
		if not "noSave" in (carte_minacce.call(m).get("icone", []) as Array):
			minacce.append({"nome": m.get("nome", ""), "en": m.get("en", ""), "file": m.get("file", ""), "settore": int(m.get("settore", 0))})
	return {"settori": sett, "minacce": minacce, "eccezionali_pianeta": (s.get("eccezionali_pianeta", []) as Array).duplicate()}

func ripristina(reg: Dictionary) -> void:
	for k in reg.get("settori", {}):
		if not s["settori"].has(str(k)):
			continue
		var r: Dictionary = reg["settori"][k]
		var st: Dictionary = s["settori"][str(k)]
		if not (r.get("pdi", []) as Array).is_empty():
			st["pdi"] = (r["pdi"] as Array).duplicate()
		st["finito"] = r.get("finito", false)
		st["visitato"] = r.get("visitato", false)
	for m in reg.get("minacce", []):
		var x: Dictionary = (m as Dictionary).duplicate()
		x["tempo"] = 0
		s["minacce"].append(x)
	if reg.has("eccezionali_pianeta"):
		s["eccezionali_pianeta"] = (reg["eccezionali_pianeta"] as Array).map(func(x): return int(x))
	diario("Pianeta già visitato: PDI, Minacce e Scoperte Eccezionali come l'ultima volta")

func _nuovo_dado(tipo: String) -> Dictionary:
	_id_dado += 1
	s["n_dadi"] = _id_dado
	return {"id": "d%d" % _id_dado, "tipo": tipo, "faccia": 0, "stato": "disponibile"}

func _mescola(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t

# ------------------------------------------------------------------ informazioni

func membro(i: int) -> Dictionary:
	return s["equipaggio"][i]

func vivi() -> Array:
	var out := []
	for i in s["equipaggio"].size():
		if not s["equipaggio"][i]["morto"]:
			out.append(i)
	return out

func nel_settore(n: int) -> Array:
	return vivi().filter(func(i): return int(s["equipaggio"][i]["settore"]) == n)

func dadi_disponibili(i: int) -> Array:
	return membro(i)["dadi"].filter(func(d): return d["stato"] == "disponibile")

func dadi_spesi(i: int) -> Array:
	return membro(i)["dadi"].filter(func(d): return d["stato"] == "speso")

func limite_mano(i: int) -> int:
	return LIMITE_MANO.get(int(membro(i)["grado"]), 2)

## Sentieri che partono dal settore n: [{"a": settore, "icone": [...]}] (rispetta i sensi unici).
## Aggiornamento di un salvataggio vecchio di un'esplorazione in corso: aggiunge i dati che mancano
## (stato generale, settori, Lander, Membri) con il loro valore iniziale. Restituisce i nomi aggiunti.
static func completa(stato: Dictionary) -> Array:
	if stato.is_empty():
		return []
	var aggiunti := []
	var indizi := {}
	var mazzi := {}
	for t in TIPI_SCOPERTA:
		indizi[t] = []
		mazzi[t] = []
	var base := {"round": 1, "settori": {}, "primo": 0, "attivo": 0, "azioni": 2, "speciale_usata": false, "eventi": [], "scarti_eventi": [],
		"condizione": {"carta": "", "tempo": 0}, "missioni": [], "minacce": [], "mazzi_scoperte": mazzi, "indizi": indizi, "sacchetto": [],
		"fuori_sacchetto": [], "scoperte": [], "eccezionali": [], "successi": 0, "ferite_mazzo": MAZZO_FERITE.duplicate(), "grado_superiore": "",
		"finita": "", "provviste_illimitate": false, "tutorial": false, "eventi_sospesi": false, "morale": 0, "diario": [], "eccezionali_pianeta": [],
		"equipaggio": [], "lander": {}}
	for k in base:
		if not stato.has(k):
			stato[k] = base[k].duplicate(true) if base[k] is Dictionary or base[k] is Array else base[k]
			aggiunti.append(k)
	for t in TIPI_SCOPERTA:
		if not (stato["indizi"] as Dictionary).has(t):
			stato["indizi"][t] = []
		if not (stato["mazzi_scoperte"] as Dictionary).has(t):
			stato["mazzi_scoperte"][t] = []
	for k in (stato["settori"] as Dictionary):
		var st: Dictionary = stato["settori"][k]
		var base_s := {"pdi": [], "tempo": 0, "segnalini": 0, "tracce": {}, "finito": false, "visitato": false, "log": 0}
		for kk in base_s:
			if not st.has(kk):
				st[kk] = base_s[kk].duplicate() if base_s[kk] is Dictionary or base_s[kk] is Array else base_s[kk]
	var ld: Dictionary = stato["lander"]
	var base_l := {"nome": "Lander", "settore": 0, "provviste": 6, "max_scoperte": 5, "corazza": 0, "sensori": 0, "agilita": 0, "caselle": 5,
		"partenza": 1, "contatore": 0, "danni": 0, "briefing": 0, "mod": []}
	for k in base_l:
		if not ld.has(k):
			ld[k] = base_l[k].duplicate() if base_l[k] is Array else base_l[k]
	var base_m := {"carta": "", "file": "", "nave": -1, "reparto": "", "grado": 1, "settore": 1, "dadi": [], "dadi_ferita": 0, "ferite": [], "mano": [],
		"mazzo": [], "scarti": [], "cariche": 0, "conv": {}, "conv_extra": [], "obiettivo": {}, "turno_fatto": false, "morto": false, "attrezzatura": []}
	for m in stato["equipaggio"]:
		if m is Dictionary:
			for k in base_m:
				if not m.has(k):
					m[k] = base_m[k].duplicate() if base_m[k] is Dictionary or base_m[k] is Array else base_m[k]
	return aggiunti

## Chiave di un sentiero fra due settori (per i segnalini sui sentieri della Condizione Generale G35).
static func chiave_sentiero(a: int, b: int) -> String:
	return "%d-%d" % [mini(a, b), maxi(a, b)]

## Sentieri percorribili per muoversi: quelli con un segnalino sono chiusi (G35).
func sentieri_movimento(pianeta: Dictionary, n: int) -> Array:
	var chiusi: Array = s.get("sentieri_segnati", [])
	return sentieri(pianeta, n).filter(func(p): return not chiave_sentiero(n, int(p["a"])) in chiusi)

func sentieri(pianeta: Dictionary, n: int) -> Array:
	var out := []
	for p in pianeta.get("sentieri", []):
		var da := int(p.get("da", 0))
		var a := int(p.get("a", 0))
		var senso := str(p.get("senso", "doppio"))
		if da == n:
			out.append({"a": a, "icone": p.get("icone", [])})
		elif a == n and senso == "doppio":
			out.append({"a": da, "icone": p.get("icone", [])})
	return out

## Icone visibili nel settore (della plancia e del PDI in cima).
func icone_settore(pianeta: Dictionary, n: int, carte_pdi: Dictionary) -> Array:
	var out := []
	var pila: Array = s["settori"].get(str(n), {}).get("pdi", [])
	for st in pianeta.get("settori", []):
		if int(st.get("n", 0)) == n:
			# un PDI piazzato copre il PDI stampato sulla plancia (e le sue icone)
			if pila.is_empty() or not st.get("stampato") is Dictionary:
				out.append_array(st.get("icone", []))
	if not pila.is_empty():
		out.append_array(carte_pdi.get(pila[-1], {}).get("icone", []))
	return out

# ------------------------------------------------------------------ turni

func inizio_round() -> void:
	for i in vivi():
		s["equipaggio"][i]["turno_fatto"] = false
	s["attivo"] = int(s.get("primo", 0))
	if s["equipaggio"][s["attivo"]]["morto"]:
		s["attivo"] = vivi()[0]
	s["azioni"] = 2
	s["speciale_usata"] = false

func scegli_attivo(i: int) -> void:
	if membro(i)["turno_fatto"] or membro(i)["morto"]:
		return
	s["attivo"] = i
	s["azioni"] = 2
	s["speciale_usata"] = false

func usa_azione(speciale := false) -> bool:
	if int(s["azioni"]) <= 0:
		return false
	if speciale and s["speciale_usata"]:
		return false
	s["azioni"] = int(s["azioni"]) - 1
	if speciale:
		s["speciale_usata"] = true
	return true

## Fine del turno: gira il segnalino e pesca un Evento (restituisce l'id dell'evento pescato).
func fine_turno() -> String:
	var i := int(s["attivo"])
	membro(i)["turno_fatto"] = true
	var ev := "" if s.get("eventi_sospesi", false) else pesca_evento()
	diario("%s termina il turno" % membro(i)["carta"])
	return ev

func pesca_evento() -> String:
	if s["eventi"].is_empty():
		s["eventi"] = s["scarti_eventi"].duplicate()
		s["scarti_eventi"] = []
		_mescola(s["eventi"])
	if s["eventi"].is_empty():
		return ""
	var e: String = s["eventi"].pop_back()
	s["scarti_eventi"].append(e)
	return e

## L'Evento colpisce con l'effetto principale se un suo bioma è nel settore del Membro, altrimenti il secondario.
func evento_principale(biomi_evento: Array, icone_sett: Array) -> bool:
	for b in biomi_evento:
		if b in icone_sett:
			return true
	return false

func round_finito() -> bool:
	for i in vivi():
		if not membro(i)["turno_fatto"]:
			return false
	return true

func prossimo_round(primo: int) -> void:
	s["round"] = int(s["round"]) + 1
	s["primo"] = primo
	inizio_round()
	diario("— Round %d —" % int(s["round"]))

# ------------------------------------------------------------------ azioni

func viaggia(i: int, a: int) -> void:
	membro(i)["settore"] = a
	diario("%s viaggia nel Settore %d" % [membro(i)["carta"], a])

## Riposo: -1 Provviste, ricarica metà dei dadi (per eccesso), pesca 1 carta. false se senza Provviste.
func riposa(i: int) -> bool:
	if not s.get("provviste_illimitate", false):
		if int(s["lander"]["provviste"]) <= 0:
			return false
		s["lander"]["provviste"] = int(s["lander"]["provviste"]) - 1
	# metà del totale dei dadi (disponibili e spesi), per eccesso
	var tot: int = membro(i)["dadi"].filter(func(d): return d["stato"] != "sacrificato").size()
	ricarica(i, int(ceil(tot / 2.0)), "")
	pesca_carta(i)
	diario("%s riposa (Provviste %d)" % [membro(i)["carta"], int(s["lander"]["provviste"])])
	return true

## Sforzo: sacrifica 1 dado e ricarica 5 dadi; con 3 dadi o meno in gioco si subisce Allo Stremo.
func sforzo(i: int, id_dado := "") -> void:
	var in_gioco: Array = membro(i)["dadi"].filter(func(d): return d["stato"] != "sacrificato")
	s["_in_sforzo"] = true
	if in_gioco.size() <= 3:
		ferita(i, "exhausted")
	else:
		sacrifica_dado(i, id_dado)
	s.erase("_in_sforzo")
	notifica("sforzo", {"chi": i})
	ricarica(i, 5, "")
	diario("%s fa uno Sforzo" % membro(i)["carta"])

## Avvisa l'interfaccia di un evento della partita (per gli Obiettivi individuali dei Fascicoli).
var ascolta: Callable
## Uso di una carta Attrezzatura (Obiettivi individuali: tute, piccola attrezzatura, dadi spesi).
func notifica_attrezzatura(chi: int, id: String, spesi := 0) -> void:
	notifica("attrezzatura", {"chi": chi, "id": id, "spesi": spesi})

## Uso di una Scoperta con effetto "Esplorazione planetaria" (conta le Scoperte diverse del turno).
func notifica_scoperta_usata(chi: int, carta: String) -> void:
	var usate: Array = s.get_or_add("_scoperte_turno", [])
	if not carta in usate:
		usate.append(carta)
	notifica("usa_scoperta", {"chi": chi, "carta": carta, "volte_turno": usate.size()})

func notifica(evento: String, dati := {}) -> void:
	if ascolta.is_valid():
		ascolta.call(evento, dati)

func pesca_carta(i: int) -> String:
	var m := membro(i)
	if m["mazzo"].is_empty():
		m["mazzo"] = m["scarti"].duplicate()
		m["scarti"] = []
		_mescola(m["mazzo"])
		if not m["mazzo"].is_empty():
			notifica("rimescola", {"chi": i})
	if m["mazzo"].is_empty():
		return ""
	var c: String = m["mazzo"].pop_back()
	m["mano"].append(c)
	return c

## Carte in eccesso rispetto al limite (l'interfaccia chiede quali scartare).
func eccesso_mano(i: int) -> int:
	return max(0, membro(i)["mano"].size() - limite_mano(i))

func scarta_carta(i: int, c: String) -> void:
	var m := membro(i)
	var k: int = m["mano"].find(c)
	if k >= 0:
		m["mano"].remove_at(k)
		m["scarti"].append(c)

# ------------------------------------------------------------------ dadi

func ricarica(i: int, n: int, colore: String) -> int:
	var fatti := 0
	for d in membro(i)["dadi"]:
		if fatti >= n:
			break
		if d["stato"] == "speso" and (colore == "" or Prova.colore(d) == colore):
			d["stato"] = "disponibile"
			fatti += 1
	return fatti

## Spendi: un dado disponibile va nei Dadi Spesi; se non ce ne sono, si sacrifica.
func spendi_dado(i: int, colore := "", id_dado := "") -> void:
	var cand := dadi_disponibili(i).filter(func(d): return colore == "" or Prova.colore(d) == colore)
	if id_dado != "":
		cand = cand.filter(func(d): return d["id"] == id_dado)
	if cand.is_empty():
		sacrifica_dado(i, "", colore)
		return
	cand[0]["stato"] = "speso"

func sacrifica_dado(i: int, id_dado := "", colore := "") -> void:
	var lista: Array = membro(i)["dadi"].filter(func(d): return d["stato"] != "sacrificato" and (colore == "" or Prova.colore(d) == colore))
	if id_dado != "":
		lista = lista.filter(func(d): return d["id"] == id_dado)
	if lista.is_empty():
		return
	# non si scende mai sotto 3 dadi Reparto in gioco: al posto del sacrificio si subisce Allo Stremo
	var in_gioco: Array = membro(i)["dadi"].filter(func(d): return d["stato"] != "sacrificato")
	if in_gioco.size() <= 3 and not s.get("_in_sforzo", false):
		diario("%s ha solo %d dadi in gioco: invece di sacrificarne uno subisce Allo Stremo" % [membro(i)["carta"], in_gioco.size()])
		ferita(i, "exhausted")
		return
	# di preferenza un dado già speso, poi il più "povero" (base)
	lista.sort_custom(func(a, b): return _valore_dado(a) < _valore_dado(b))
	lista[0]["stato"] = "sacrificato"
	diario("%s sacrifica un dado" % membro(i)["carta"])
	if not s.get("_in_sforzo", false):
		notifica("sacrifica", {"chi": i, "n": 1})

func _valore_dado(d: Dictionary) -> int:
	var v := 0 if d["stato"] == "speso" else 10
	var t: String = Prova.defs()["reparto"].get(d["tipo"], {}).get("tipo", "basic")
	v += {"basic": 0, "specialized": 2, "universal": 4, "expert": 6, "wild": 3}.get(t, 0)
	return v

# ------------------------------------------------------------------ ferite

## Subisce una Ferita: carta nello spazio libero più a sinistra e un dado Ferita sulla plancia.
## Alla quarta ferita: evacuazione d'emergenza (restituisce "evac").
## Alloggiamenti dei dadi utilizzabili su ogni plancia Reparto, per colonna, ai Gradi 1 / 2 / 3
## (letti dalle plance: gli alloggiamenti con il simbolo del Grado 2 o 3 si aprono solo a quel Grado).
const SLOT_PLANCIA := {
	"ricognizione": {"red": [2, 3, 5], "green": [4, 5, 6], "blue": [2, 3, 4]},
	"sicurezza": {"red": [4, 5, 6], "green": [2, 3, 4], "blue": [2, 3, 5]},
	"scienza": {"red": [2, 3, 4], "green": [3, 4, 6], "blue": [3, 4, 5]},
	"ingegneria": {"red": [2, 3, 5], "green": [2, 3, 4], "blue": [4, 5, 6]}}

## Un dado Ferita occupa l'alloggiamento più in alto di una colonna (uno per colonna) e spinge giù i dadi:
## quelli che finiscono in un alloggiamento non utilizzabile per il Grado vanno fra i Dadi Spesi (Regolamento
## pag. 40). Le colonne si scelgono in modo da perdere meno dadi possibile; restituisce i dadi spostati.
func sistema_dadi_ferita(i: int) -> Array:
	var m := membro(i)
	var slot: Dictionary = SLOT_PLANCIA.get(str(m.get("reparto", "")), {})
	var k: int = mini(int(m.get("dadi_ferita", 0)), 3)
	if slot.is_empty() or k <= 0:
		return []
	var grado := clampi(int(m.get("grado", 1)), 1, 3)
	var eccesso := {}
	for col in ["red", "green", "blue"]:
		var utili: int = int(slot[col][grado - 1])
		var qui := 0
		for d in m["dadi"]:
			if d["stato"] == "disponibile" and Prova.colore(d) == col:
				qui += 1
		eccesso[col] = maxi(0, qui + 1 - utili)
	var colonne := ["red", "green", "blue"]
	colonne.sort_custom(func(a, b): return int(eccesso[a]) < int(eccesso[b]))
	var spostati := []
	for col in colonne.slice(0, k):
		for n in int(eccesso[col]):
			# va fra i Dadi Spesi il dado meno prezioso della colonna (prima quelli base)
			var scelto := {}
			for d in m["dadi"]:
				if d["stato"] == "disponibile" and Prova.colore(d) == col and (scelto.is_empty() or str(d["tipo"]).begins_with("base")):
					scelto = d
					if str(d["tipo"]).begins_with("base"):
						break
			if not scelto.is_empty():
				scelto["stato"] = "speso"
				spostati.append(str(scelto["tipo"]))
	if not spostati.is_empty():
		diario("%s: il dado Ferita spinge %d dado/i fra i Dadi Spesi" % [str(m["carta"]), spostati.size()])
	return spostati

func ferita(i: int, tipo: String) -> String:
	var m := membro(i)
	if s.get("tutorial", false):
		if "just_a_scratch" in m["ferite"]:
			diario("%s ha già una Ferita: si ignora" % m["carta"])
			return ""
		tipo = "just_a_scratch"
	if m["ferite"].size() >= MAX_FERITE:
		s["quarta_ferita"] = true
		s["finita"] = "evac"
		diario("%s subirebbe la quarta Ferita: evacuazione d'emergenza!" % m["carta"])
		return "evac"
	if int(s["ferite_mazzo"].get(tipo, 0)) <= 0:
		tipo = "wounded"
	s["ferite_mazzo"][tipo] = int(s["ferite_mazzo"].get(tipo, 0)) - 1
	m["ferite"].append(tipo)
	m["dadi_ferita"] = int(m["dadi_ferita"]) + 1
	sistema_dadi_ferita(i)
	diario("%s subisce una Ferita (%s)" % [m["carta"], tipo])
	return tipo

func cura(i: int, tipo := "") -> void:
	var m := membro(i)
	if m["ferite"].is_empty():
		return
	var k: int = m["ferite"].find(tipo) if tipo != "" else m["ferite"].size() - 1
	if k < 0:
		k = m["ferite"].size() - 1
	var t: String = m["ferite"][k]
	m["ferite"].remove_at(k)
	s["ferite_mazzo"][t] = int(s["ferite_mazzo"].get(t, 0)) + 1

# ------------------------------------------------------------------ indizi e scoperte

## Pesca n segnalini Indizio dal sacchetto e li mette sul mazzo Scoperte del tipo dato.
## Quando sul mazzo il valore arriva a 3 si ottiene la Scoperta in cima. Restituisce le scoperte ottenute.
## Bonus dei segnalini Indizio pescati dall'ultima chiamata a indizi(): "carica" e/o "carta".
var ultimi_bonus_indizi: Array = []

func indizi(tipo: String, n: int) -> Array:
	var ottenute := []
	ultimi_bonus_indizi = []
	for k in n:
		if s["sacchetto"].is_empty():
			diario("Il sacchetto degli Indizi è vuoto")
			break
		var j := rng.randi_range(0, s["sacchetto"].size() - 1)
		var tok: Dictionary = s["sacchetto"][j]
		s["sacchetto"].remove_at(j)
		s["indizi"][tipo].append(tok)
		# segnalini "+1 Carica" e "+1 Carta": il bonus lo assegna l'interfaccia (vedi ultimi_bonus_indizi)
		if tok.get("carica", false):
			ultimi_bonus_indizi.append("carica")
		if tok.get("carta", false):
			ultimi_bonus_indizi.append("carta")
		var tot := 0
		for t in s["indizi"][tipo]:
			tot += int(t.get("v", 1))
		if tot >= 3:
			for t in s["indizi"][tipo]:
				if t.get("riciclo", false):
					s["sacchetto"].append(t)
				else:
					s["fuori_sacchetto"].append(t)
			s["indizi"][tipo] = []
			var sc := scoperta(tipo)
			if sc != "":
				ottenute.append(sc)
	diario("Indizi %s: %d" % [tipo, n])
	return ottenute

func scoperta(tipo: String) -> String:
	# i segnalini sul mazzo tornano accanto al sacchetto prima di pescare
	for t in s["indizi"].get(tipo, []):
		(s["sacchetto"] if t.get("riciclo", false) else s["fuori_sacchetto"]).append(t)
	s["indizi"][tipo] = []
	var m: Array = s["mazzi_scoperte"].get(tipo, [])
	if m.is_empty():
		return ""
	var c: String = m.pop_back()
	s["scoperte"].append({"tipo": tipo, "carta": c})
	diario("Scoperta ottenuta: %s" % tipo)
	return c

# ------------------------------------------------------------------ settori, tempo, minacce

## Mette una carta PDI sopra quelle del settore (senza scartarle): Tempo e segnalini ripartono da zero.
func pdi_sopra(n: int, carta: String) -> void:
	var st: Dictionary = s["settori"].get_or_add(str(n), {"pdi": [], "tempo": 0, "segnalini": 0, "tracce": {}, "finito": false})
	(st["pdi"] as Array).append(carta)
	st["tempo"] = 0
	st["tracce"] = {}
	st.erase("tempo_scattato")
	diario("Settore %d: %s sopra la carta" % [n, carta])
	notifica("pdi_piazzato", {"settore": n, "carta": carta, "sostituito": true})

func pdi_in_cima(n: int) -> String:
	var p: Array = s["settori"].get(str(n), {}).get("pdi", [])
	return "" if p.is_empty() else str(p[-1])

## Un nuovo PDI in un settore: si tolgono segnalini Tempo e marker del PDI precedente.
func piazza_pdi(n: int, carta: String) -> void:
	var st: Dictionary = s["settori"].get_or_add(str(n), {"pdi": [], "tempo": 0, "segnalini": 0, "tracce": {}, "finito": false})
	var prima: Array = st.get("pdi", [])
	st["pdi"] = [carta]
	st["tempo"] = 0
	st["tracce"] = {}
	diario("Settore %d: %s" % [n, carta if carta != "P000" else "nessun PDI"])
	notifica("pdi_piazzato", {"settore": n, "carta": carta, "sostituito": not prima.is_empty()})

func traccia(chiave: String, n: int) -> int:
	return int(_tracce_di(n).get(chiave, 0))

## Tracce delle azioni: per settore (PDI), oppure globali (n < 0: Condizione Generale, Missioni, Minacce).
func _tracce_di(n: int) -> Dictionary:
	if n < 0:
		return s.get_or_add("tracce_globali", {})
	return s["settori"].get(str(n), {}).get("tracce", {})

## Avanza (o arretra) una traccia di un'azione; restituisce il nuovo valore.
func avanza_traccia(n: int, chiave: String, delta: int, caselle: int) -> int:
	var t := _tracce_di(n)
	var v := clampi(int(t.get(chiave, 0)) + delta, 0, caselle)
	if v == 0:
		t.erase(chiave)
	else:
		t[chiave] = v
	return v

## Fa avanzare tutte le tracce del Tempo (Condizione Generale, Minacce, settori).
func tempo_tutte(delta: int) -> void:
	avanza_tempo_condizione(delta)   # le Minacce le fa avanzare l'interfaccia (i loro effetti vanno risolti)
	for k in s["settori"]:
		if not s["settori"][k]["pdi"].is_empty():
			s["settori"][k]["tempo"] = max(0, int(s["settori"][k]["tempo"]) + delta)
	# gli Eventi rimasti nei settori, i segnalini Attrezzatura e le Missioni con una traccia del Tempo
	for k in s["settori"]:
		for tk in s["settori"][k].get("attrezzature", []):
			# la traccia di P.E.T. avanza solo quando non ha un dado sopra
			if tk.get("dado") is Dictionary and not (tk["dado"] as Dictionary).is_empty():
				continue
			tk["tempo"] = max(0, int(tk.get("tempo", 0)) + delta)
		for ev in s["settori"][k].get("eventi", []):
			ev["tempo"] = max(0, int(ev.get("tempo", 0)) + delta)
	var tm: Dictionary = s.get_or_add("tempo_missioni", {})
	for id in s.get("missioni", []):
		tm[str(id)] = max(0, int(tm.get(str(id), 0)) + delta)

func azzera_tempo() -> void:
	s["condizione"]["tempo"] = 0
	for m in s["minacce"]:
		m["tempo"] = 0
	for k in s["settori"]:
		s["settori"][k]["tempo"] = 0

func avanza_tempo_condizione(delta: int) -> int:
	s["condizione"]["tempo"] = max(0, int(s["condizione"]["tempo"]) + delta)
	return int(s["condizione"]["tempo"])

# ------------------------------------------------------------------ minacce

## Settori collegati a n (i sentieri a senso unico valgono nella loro direzione).
func collegati(pianeta: Dictionary, n: int) -> Array:
	return sentieri(pianeta, n).map(func(p): return int(p["a"]))

## Distanza (in sentieri) da a a b, -1 se irraggiungibile.
func distanza(pianeta: Dictionary, a: int, b: int) -> int:
	var visti := {a: 0}
	var coda := [a]
	while not coda.is_empty():
		var x: int = coda.pop_front()
		if x == b:
			return int(visti[x])
		for y in collegati(pianeta, x):
			if not visti.has(y):
				visti[y] = int(visti[x]) + 1
				coda.append(y)
	return -1

## Muove una Minaccia di n passi verso il Membro più vicino (o verso il settore dato).
func muovi_minaccia_verso(pianeta: Dictionary, m: Dictionary, passi: int, meta := 0) -> void:
	for k in passi:
		var da := int(m["settore"])
		var bersagli: Array = [meta] if meta > 0 else vivi().map(func(i): return int(membro(i)["settore"]))
		if bersagli.is_empty() or da in bersagli:
			return
		var migliore := da
		var dmin := 999
		for y in collegati(pianeta, da):
			for b in bersagli:
				var dd := distanza(pianeta, y, int(b))
				if dd >= 0 and dd < dmin:
					dmin = dd
					migliore = y
		if migliore == da:
			return
		m["settore"] = migliore
	diario("%s si sposta nel Settore %d" % [m.get("nome", "Minaccia"), int(m["settore"])])

func avanza_tempo_minacce(delta: int) -> void:
	for m in s["minacce"]:
		m["tempo"] = max(0, int(m["tempo"]) + delta)

# ------------------------------------------------------------------ fine

func decollo() -> void:
	s["finita"] = "decollo"
	for i in vivi():
		if int(membro(i)["settore"]) != int(s["lander"]["settore"]):
			membro(i)["morto"] = true
			diario("%s resta sul pianeta…" % membro(i)["carta"])
	diario("Decollo")

func fine(motivo: String) -> void:
	s["finita"] = motivo
	diario("Fine dell'esplorazione (%s)" % motivo)
