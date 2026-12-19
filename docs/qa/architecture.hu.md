# Tesztrendszer: architektúra és protokoll

Fejlesztéshez és önkéntes tesztelőknek. A kód nyilvános a tárolóban, de a rendes telepítőbe nem kerül bele (scripts/dev_only.txt a bekötést tartja ki, a package.ps1 pedig csak a fő mappa .lua fájljait másolja). Tesztelői csomag: scripts/package_tester.ps1; útmutató: TESTER_GUIDE.hu.md.

## Részek

A játékon belül (Lua, src/lua/re4access/qa/):
- protocol.lua: a kérés ellenőrzése és a parancsok engedélyezőlistája. Nincs benne játékhívás.
- bridge.lua: az egyetlen belépési pont. Olvassa a kérést, írja a választ és az állapotfájlt.
- observer.lua: egyetlen állapotkép a játékról. Csak olvas.
- controller.lua: a vezérelt műveletek, a feltételeikkel.
- events.lua: a mod beszédének, hangjelzéseinek, figyelmeztetéseinek és hibáinak sorszámozott naplója.

A játékon kívül (Python és C++, tools/qa/):
- client.py: a kliens és a parancssor (status, ping, state, events, act, guard-start, arm, stop).
- guard/: a vészleállító őrprogram (build/Release/re4access_guard.exe), tesztjeivel.
- session.py: a közös rész: a futó játék Python oldali képe és a biztonságos munkamenet (őr indítása, szívverés, várakozás a játékra).
- scenarios.py: funkcionális forgatókönyvek és JSON jelentés.
- explorer.py: önálló felfedezés a meglévő navigációval.
- exploratory.py: magból ismételhető, véletlen sorrendű biztonságos bevitelek ellenőrzésekkel.
- tracker.py: a futások, hibajegyek és ismétlések nyilvántartása (build/qa-reports/history.json).
- reports.py: hibajegyekből jelentés a kért formában.
- qa.py: a Claude oldali munkafolyamat belépési pontja.
- selftest/: a Python részek tesztjei kitalált játékkal.

Tesztek: tests/test_qa_bridge.lua és tests/test_qa_integration.lua (Lua, mockkal), a fenti selftest és a guard tesztjei. Mind a scripts/check.ps1 része.

A rendes telepítőbe a tesztrendszer nem kerül: a qa almappa nem másolódik, a local_features.lua pedig a dev_only.txt-ben van. A publish.ps1 a tárolóra mindent feltesz, de megáll, ha az exportban személyes adat (név, e-mail, felhasználói útvonal) van. Példajelentések: docs/qa/reports.

## Aktiválás

- Alapból kikapcsolt. Bekapcsolás a játékban: Backspace beállítások menü, Other kategória, Test bridge.
- Kikapcsolt állapotban a modul nem olvas kérést és nem ír választ.
- A kliens nem tudja bekapcsolni.
- Bevitelt csak az act parancs küldhet, és csak a lenti feltételekkel.

## Fájlok

Hely: a játék mappájában reframework/data/re4access_qa/.

- request.json: a kliens írja. Ideiglenes fájlba ír, majd átnevezi.
- response.json: a játék írja. A kliens addig olvassa, amíg érvényes JSON, és a session és az id egyezik.
- status.json: a játék írja bekapcsolva másodpercenként, kikapcsoláskor egyszer.

## Kérés

```json
{"protocol": 1, "session": "a1b2c3", "id": 1, "created": 1797600000, "command": "ping"}
```

- protocol: 1.
- session: 1-64 karakter, betű, szám, kötőjel, aláhúzás.
- id: pozitív egész, egy munkameneten belül növekvő.
- created: Unix idő másodpercben. 10 másodpercnél nagyobb eltérésnél a kérés elavult.
- command: az engedélyezőlista egyik eleme.
- params: elhagyható. Az events és az act fogad paramétert.
- Más mező nem lehet.

## Parancsok

- ping: él-e a csatorna. Eredmény: pong, frame.
- capabilities: a mod verziója, a parancsok és műveletek listája, a blocked mező megmondja, miért nem küldhető most bevitel.
- state: állapotkép. Részei: game, player, weapon, enemies, targets, navigation, interaction, ashley, mod.
- events: a since sorszám utáni események, legfeljebb 100. A válasz last_seq, lost (elveszett régi események) és more (van még) mezőt is ad. A napló 500 eseményt tart meg, és csak bekapcsolt csatornánál gyűjt.

## Műveletek (act)

Feltételek, képkockánként ellenőrizve: a Test input beállítás be van kapcsolva (csak a játékos tudja, játékindításkor mindig kikapcsolt), az őr él és élesített, a játék van előtérben, a játékos nem nyom W, A, S, D, Space, Escape vagy nyíl billentyűt, 20 méteren belül nincs élő ellenfél, és nem zajlik elkapás vagy gyors reakciós esemény (QTE). Ha bármelyik megszűnik, minden azonnal felenged. Az ellenfél- és elkapás-tiltás a modban van, nem a kliensben, ezért kézzel összeállított kérés sem kerüli meg.

- move: direction (forward, back, left, right), ms 50-3000, run elhagyható.
- press: button (cancel, up, down, left, right, inventory, map, reload, crouch, quickturn, face). A face a mod saját navigációs billentyűje (target_face_key, alapból N, ugyanaz, amit a felhasználó is használ): a mod a kijelölt célpont felé fordít, hangjelzést ad és bemondja a távolságot. A billentyűt a te beállításod szerint nyomja, tehát a kötést is teszteli; ha nincs kötve, megtagadja.
- open_door (2026-12-18, a felhasználó jóváhagyásával): az egyetlen hely, ahol az F-et küldi a rendszer. A press továbbra sem tud F-et, Entert vagy döntő gombot küldeni (interact, confirm, f, decide: bad_params), mert menüben ugyanezek jóváhagynak. Az open_door csak akkor indul, ha mind igaz: a Test input be van kapcsolva, az őr él, a játék elöl van, nincs menü, nincs elkapás és (harc nélkül) nincs ellenfél a közelben, a kijelölt célpont ajtó és legfeljebb 3 méterre van, és a mod az elmúlt 8 másodpercben kimondta a játék ajánlatát ("F or Enter"). Egy rövid F-lenyomás, naplózva (melyik ajtó, milyen távolságból), és a tesztelő a Noémi hangon hallja: "Action: opening the door". A play.py ajtónál, amikor a játék felajánlja, megnyitja, és legfeljebb kétszer próbálkozik ugyanazzal az ajtóval. Zárt ajtót is megpróbál (2026-12-18, a felhasználó kérésére): ha megvan a kulcs, az F kinyitja az ajtót. Az open_door eredménye elmondja, mit tudott a mod a zárról (lock_data: a játék zár-adata, said_locked: a mod kimondta, hogy zárt). Ha nincs kulcs, az F csak a kulcstárgyak lapját nyitja meg (a kulcslap bezárása lent). Az ajtót ilyenkor a play.py elhagyja, bemondja, mi hiányzik, és csak akkor próbálja újra, ha a mod beszédében kulcs megszerzésére utaló szöveg jelenik meg (play.key_news: a "key" szó, kivéve az útvonal-sorokat, a kulcstárgy-fület és a zárt-ajtó figyelmeztetést). Ez a szóhasználatból tippelés, nem leltárolvasás: a mod nem tud leltárat olvasni. Ha a teszt egy zárt ajtót kinyit, azt a Noémi hang bemondja ("was locked and opened with the key"). Valódi játékban a kulcsos nyitás még nem futott, és a teszt maga nem vesz fel tárgyat (az F más célra nem küldhető).
- Kulcslap bezárása: ha egy kulcsot kérő tárgyra vagy ajtóra az F megnyitja a kulcstárgyak lapját, a play.py az open_door után ellenőrzi, nyitva van-e menü, és Escape-pel (press cancel) bezárja, legfeljebb háromszor. Közben bemondja a Noémi hangon: "the key item list opened, closing it with Escape". Ha a menü nem zárul be, a futás megáll ("a menu is still open after Escape"), mert a teszt nem találgat menüben. Valódi játékban még nem futott.
- follow: seconds 1-8. A mod "tartsd a követő gombot" navigációja, ahogy egy játékos használja: a követő billentyű (target_face_key, alapból N) és az előre (W) együtt lenyomva, a kamera követi az utat. Nem az automata járás. Az Enter és az F szándékosan nincs a listán: menüben választanak (a játék Decide gombjai a Szóköz, az F és az Enter), ezzel eladhatnának, tárgyat használhatnának vagy mentést írhatnának felül, és a mod nem mindig tudja megkülönböztetni a menüt a felszólítástól. A korábbi confirm és interact gomb, valamint az authorized paraméter megszűnt: a kliens saját állítása nem bizonyítja a felhasználó jóváhagyását. Ismeretlen gomb, szám, nem szöveges érték vagy ismeretlen paraméter bad_params hibát ad.
- look: degrees -180 és 180 között, a mod kamerafordításával.
- select: kind és index; célpontot jelöl ki a járáshoz, billentyűt nem küld.
- walk: seconds 1-8; a mod automata járása a kijelölt célpontig.
- shoot: seconds 1-6, offset (0,02-0,5 méter, alapérték 0,10), settle (0,1-1,0 másodperc, alapérték 0,25). Csak bekapcsolt Test combat mellett, kézben lévő, töltött fegyverrel (nem késsel) és látótávolságon belüli ellenféllel. Felemeli a fegyvert (jobb Ctrl), a fejcélzással a legközelebbi ellenfél fejére fordul, megvárja, hogy a célzás a megadott távolságon belül maradjon a settle ideig (és legalább 0,6 másodperc teljen el), egyszer lő (jobb Shift), 0,7 másodperc múlva megméri az eredményt, és mindent felenged. A robotpilóta ebben nem vesz részt. Az eredmény eseménye a mért adatokat tartalmazza: távolság, a lövéskori eltérés a fejtől, az ellenfél életereje és a töltények száma előtte és utána, és az ítélet: hit (sebzés és eltűnt töltény), "missed, no damage seen", vagy "uncertain" (a bizonyíték nem elég); ha a célzás nem lett elég stabil, fired=false és a legjobb elért eltérés. Ha a felhasználónak van kijelölt céllistája, a művelet megtagadja, hogy ne írja felül.
- stop: azonnal leállít.

Egyszerre egy művelet fut. A válasz action_id-t ad; az eredmény az events között jelenik meg (type action, result done vagy aborted, reason, moved méterben, menu_open). A done azt jelenti, hogy a bevitel lefutott, nem azt, hogy a teszt sikeres.

```json
{"protocol": 1, "session": "a1", "id": 3, "created": 1797600000, "command": "act", "params": {"action": "move", "direction": "forward", "ms": 500}}
```

Nincs egérművelet (célzás, lövés) ebben a szakaszban.

## Harc (Test combat)

Egy harci helyzetben a kliens állítása nem bizonyítja a felhasználó beleegyezését, ezért külön kapcsoló kell a játékban: Backspace, Other, Test combat. Minden játékmenet elején kikapcsolt, és csak bekapcsolt Test input mellett működik. Bekapcsolva az ellenfél miatti tiltás nem érvényes (a harc lehetséges), az elkapás miatti tiltás viszont igen: elkapásnál a játékos veszi át. A robotpilóta nem kapcsol be, a beállításaid nem változnak. A felfedező és a forgatókönyv-futtató ettől függetlenül megáll ellenfélnél; a harcot a play.py viszi.

```
python tools/qa/play.py --allow-play [--budget 300] [--offset 0.10] [--settle 0.25] [--min-health 0.4]
```

A play.py a mod saját navigációjával megy (célpont kijelölése, face, follow; automata járás nélkül), és ha ellenfél van látótávolságon belül, lő (előbb újratölt, ha üres; késsel nem harcol; túl közel lévő ellenfelnél hátralép). Megáll, ha az életerő a maximum --min-health aránya alá esik, elkapás van, menü nyílik, eltűnik a játékos, elfogy az idő, vagy az őr leáll (numerikus Delete). Jelentése (build/qa-reports/play-*.json) lépésenként a célpontot, a távolságot előtte és utána, és azt, amit a mod közben bemondott (például hogy "Blocked"); lövésenként tartalmazza a mért adatokat, és a kalibrációs összesítés a találatokat, mellélövéseket és bizonytalanokat távolság és lövéskori eltérés szerint csoportosítja. Az offset és a settle paraméterrel különböző értékek próbálhatók, és a jelentések összevethetők.

A játék a játék közben maga ment: tarts másolatot a mentéseidről.

## Automatikus funkciók szüneteltetése

A mod saját, bevitelt küldő vagy kamerát mozgató funkciói összekeveredhetnének a teszt billentyűivel. Amíg élő teszt-munkamenet van (a Test input be, az őr élesített), három beállítás ideiglenesen kikapcsolt: auto_pickup (automata felvétel), aim_assist_head (fejcélzás) és combat_autopilot (harci robotpilóta). Ez csak memóriában történik (config.hold), a beállításfájlod nem módosul, tehát összeomlás után sem marad kikapcsolva semmi. A bekapcsolásnál a mod egyszer bemondja, mit szüneteltet, a visszaadásnál is ("Test input off. Automatic features are back."), és a napló és az események is rögzítik (qa_paused, qa_restored). Csak az szünetel, ami nálad be volt kapcsolva.

Visszaadja őket: a munkamenet vége, az őr leállása, a szkriptek újratöltése, a mod beállítás menüjének megnyitása (ott a valódi értékeid látszanak), és ha ellenfél kerül 20 méteren belülre vagy elkapás van (3 nyugodt másodperc után szünetelnek újra). A gyors reakciós események (qte_auto) automatikus válaszát soha nem szünetelteti, mert egy elkapásban a játékos meghalhatna: ilyenkor inkább a teszt áll le.

Az állapotkép mod.features mezője a te tárolt beállításaidat mutatja, a mod.paused_by_test azt, mi szünetel éppen.

## Forgatókönyvek

```
python tools/qa/scenarios.py --list
python tools/qa/scenarios.py
python tools/qa/scenarios.py NAV-001 NAV-002
python tools/qa/scenarios.py --allow-walk
python tools/qa/scenarios.py COMBAT-002 --allow-enemies
```

Forgatókönyvek: DETECT-001 (célpontok), NAV-001 (lépés), NAV-002 (fordulás), SPEECH-001 (pauzemenü), NAV-003 (séta célpontig, --allow-walk), NAV-004 (kijelölt célpont egyezik), COMBAT-001 (a kézben lévő fegyver olvasása), COMBAT-002 (ellenfelek távolsága és életereje), SAFETY-001 (az automatikus funkciók szünetelnek, a beállításod változatlan), QTE-001 (elkapáskor a bevitel megtagadva és a QTE-válasz nem szünetel), ASHLEY-001. A megfigyelő forgatókönyvek (COMBAT, SAFETY, QTE, ASHLEY, NAV-004) nem küldenek billentyűt, ezért a --allow-enemies mellett ellenfél vagy elkapás közben is futnak, a bevitelt küldők ilyenkor not_run ítéletet kapnak.

Mi ad not_run ítéletet, és miért nem sikeres: nincs kézben fegyver (COMBAT-001), nincs ellenfél (COMBAT-002), nincs bekapcsolt automatikus funkció (SAFETY-001), nincs elkapás (QTE-001, ilyet biztonságosan nem lehet kiváltani), nincs kijelölt célpont (NAV-004). Az ASHLEY-001 jelenleg mindig not_run, mert a megfigyelő nem lát semmit Ashley-ről; ha lesz adat, az ítélet not_verified, amíg nem készül hozzá ellenőrzés.

A futtató elindítja az őrt, élesít, megvárja, hogy a játék legyen elöl zárt menüvel, lefuttatja a forgatókönyveket, majd leállítja az őrt. A jelentés a build/qa-reports mappába kerül: forgatókönyvenként azonosító, előfeltétel, műveletek, elvárt és tényleges eredmény, ítélet, időtartam, események.

Ítéletek: pass (mért játékérték igazolja), fail, not_verified (a bizonyíték nem elég, például a beszédet csak a mod kérte), not_run (az előfeltétel nem teljesült), error. Leállítás után a többi forgatókönyv nem fut.

Új forgatókönyv: egy függvény, amely (ítélet, tényleges eredmény) párt ad vissza, és egy bejegyzés a SCENARIOS listában. A tesztje a tools/qa/selftest/test_scenarios.py fájlban, utánzott játékkal.

## Önálló felfedezés

```
python tools/qa/explorer.py --allow-walk [--mode nearby|objective] [--budget 120] [--max-steps 12]
```

Kapcsoló nélkül nem indul. A --allow-walk azt jelenti, hogy elfogadod: az úton ajtók nyílhatnak, az automata felvétel tárgyakat vehet fel, és történeti események indulhatnak el. Előtte legyen mentésmásolat.

A felfedező a meglévő navigációt használja: közeli pontot választ (nearby), vagy a küldetés célját követi (objective), oda sétál legfeljebb 8 másodpercenként, és újra méri a távolságot. Megáll, és ezt írja a jelentésbe, ha: ellenfél van 25 méteren belül (nem harcol), csökken az életerő, menü nyílik vagy eltűnik a játékos (betöltés, átvezető, halál), elfogy az idő vagy a lépésszám. Elakadásnál egyszer újrapróbál (fordul, hátralép), másodszor feladja a célpontot.

A jelentés (build/qa-reports/explore-*.json) lépésenként a célpontot, a helyzetet és a távolságokat tartalmazza, az útközben keletkezett mod-figyelmeztetéseket (az ismert, minden játékmenetben látott figyelmeztetések külön jelölve), a mod beszédét, és hibajelöltek listáját. A hibajelölt csak a mért tényt állítja (például: két sétában sem került közelebb), az okot nem; a reprodukálás addig nincs igazolva, amíg meg nem ismétlődik.

## Munkafolyamat és követés (qa.py)

```
python tools/qa/qa.py plan
python tools/qa/qa.py run [ID ...] [--allow-walk] [--repro 1]
python tools/qa/qa.py explore --allow-walk
python tools/qa/qa.py report
python tools/qa/qa.py resolve ISSUE-NAV-001 "javítva"
```

Lépések: cél, felmérés (plan: állapot és előfeltételek, bevitel nélkül), végrehajtás, megfigyelés, összevetés az előzményekkel, döntés, reprodukálás, jelentés.

A döntés forgatókönyvenként: new_failure (új hiba), regression (korábban sikeres volt), known (már nyitott hiba), recovered (hiba után sikeres: a hiba fixed_candidate lesz, nem zárul le magától), steady. A nem igazolt (not_verified) és a nem futtatott eredmény nem csinál hibajegyet.

A hibás forgatókönyvet a --repro szám szerint még egyszer lefuttatja, és a megbízhatóságot ("failed 2 of 3 repeats") a hibajegyhez írja. A felfedezés hibajelöltjei ugyanebbe a nyilvántartásba kerülnek.

Minden futás és hibajegy a build/qa-reports/history.json fájlban van; a futásonkénti jelentés a *-run.json fájlban. A kilépési kód 1, ha új hiba, regresszió vagy teszthiba volt.

## Hibajegyek és regresszió (12. szakasz)

```
python tools/qa/qa.py defects
python tools/qa/qa.py regress [--allow-walk]
```

A defects a nyitott hibajegyekből jelentést ír a kért formában: azonosító, súlyosság, kategória, összetevő, forrásfájl és sor, terület (küldetés, térképek), előfeltétel, reprodukálás (csak amit a teszt rögzített), elvárt és tényleges, naplórészlet, megbízhatóság, javaslat, regressziós teszt. A besorolás a bizonyítékból jön: ismétléskor is bukó teszt Megerősített, egyszer látott Valószínű, ismétléskor sikeres Megerősítetlen megfigyelés; a felfedezés elakadása Valószínű. Javítási javaslatot nem találok ki: ha nincs, azt írja. Ismert hiányok és kockázatok (fejezetszám, Ashley, beszédbizonyíték, önműködő részek bevitele) külön, statikus tételek.

A regress az összes forgatókönyvet lefuttatja, a bukókat kétszer ismétli, és a REGRESSION: sorral jelzi, ami korábban sikeres volt.

## Integráció a rendes játékkal (13. szakasz)

A tests/test_qa_integration.lua ellenőrzi: kikapcsolt Test bridge mellett semmit nem rögzít és nem küld; bekapcsolva a naplózás és a hangok viselkedése nem változik; a dupla telepítés nem duplázza az eseményeket; minden játékmenet kikapcsolt Test inputtal indul, de a szkript újratöltése a játékmenet közben nem kapcsolja ki; kikapcsolt állapotban nem megy ki billentyű. A nyilvános kiadásban a tesztrendszer nincs benne (publish.ps1 tiltja).

## Hallható állapot és napló

Cél: a tesztelő a játék ablakában maradva hallja, mit csinál a tesztkliens. A modul a qa/status.lua, a meglévő beszéd- (speech.say, azaz Tolk és az NVDA, a plugin tartaléka a SAPI) és naplórészeket használja újra.

- Parancsok: announce (kind: started, scenario, action, result, error, recovery, completed; text legfeljebb 140 karakter; result a result fajtához: pass, fail, not_run, not_verified, error, skipped) és status_report (csak olvas). Az announce csak beszél és naplóz: nem küld billentyűt, nem változtat játékállapotot. A szöveg tisztítva és rövidítve kerül a beszédbe, soha nem fut le. Ismeretlen fajta vagy eredmény bad_params.
- Tömör: a started, scenario, result, error, recovery és completed mindig elhangzik; az action sor legfeljebb 4 másodpercenként (a naplóba mind bekerül). A beszéd sorba áll, nem szakít félbe másik beszédet. A játék hangját nem érinti: a beszéd az NVDA-n át megy, nem a játék hangcsatornáján.
- Napló: reframework/data/re4access_qa/status_log.txt, soronként "2026-12-18 04:58:12 [kind] szöveg", legfeljebb 1000 sor, NVDA-val olvasható sima szöveg. Újratöltéskor is megmarad.
- Lekérdezés: F10 (qa_status_key, csak ha a Test bridge be van kapcsolva) vagy a menü Other / Test status pontja felolvassa, fut-e teszt, melyik forgatókönyv, mi az utolsó művelet, az eredmények összesítését és az utolsó hibát. Kérésre félbeszakíthat. Kliensről: client.py status_report.
- Hang: a bejelentések külön SAPI-hangon szólnak (qa_voice, alapból üres: a képernyőolvasó; "Noemi"-ra állítva külön hang; a plugin speak_voice függvénye a telepített hangok azonosítójában és nevében keres), nem az NVDA hangján, így nem téveszthetők össze a mod saját beszédével. Ha a hang nincs meg, vagy a plugin régi, a szöveg az NVDA-n át hangzik el, nem vész el. A naplóba "voice:" sorként kerül, nem "say:" sorként, így a beszédbizonyítékot (SPEECH-001) nem szennyezi. Az F10 felolvasása is ezen a hangon megy. Az új plugin csak zárt játéknál telepíthető; lefordítva és a Lua-tesztekkel (modellezett hang) ellenőrizve van. Valódi játékban 2026-12-18-án a felhasználó meghallgatta: a Noémi hang szólalt meg, a hangerő megfelelő volt.
- Kikapcsolás: Other / Test announcements (alapból be). Kikapcsolva nincs beszéd, a napló marad.
- Automatikus hibahang: ha egy művelet nem "done"-nal végződik (megszakadt, őr leállt, fókusz elveszett), a mod maga is bemondja "Error: ..." szöveggel, a kliens működésétől függetlenül.
- A kliens (scenarios, play, explorer, exploratory) elindulásnál, forgatókönyvenként, eredménynél, hibánál, helyreállításnál (újratöltés, hátralépés, feladott cél) és végén jelent. Várakozás közben is mondja, miért nem indul (például hogy a játék nincs elöl). Az announce hibája soha nem zavar tesztet.
- Nem függ a játék ablakának fókuszától: a beszéd és a fájl háttérben is működik. Valódi játékban igazolva 2026-12-18: a játék háttérben volt, a hat bejelentés megérkezett és a napló kitöltődött. Hogy a beszédet hallani lehetett, azt a felhasználó mondhatja meg.

## Háttérbeli bemenet: vizsgálat (2026-12-18)

A kérdés: küldhet-e a híd műveletet az előtérben nem lévő játéknak, a játék saját bemenet-kezelésén át?

- A rendszerszintű SendInput az előtérben lévő ablaknak megy, ezért a plugin nem küld, ha a játék nincs elöl (ez a biztonsági szabály, nem változott).
- PostMessage próba (valódi játék, háttérben): egy tartott W billentyű-üzenet a játékablaknak 1,5 másodpercig. A játékos nem mozdult (0,0 méter). A játék tehát nem a Windows-üzenetekből olvassa a gombokat. Ez az út nem működik.
- Játékbeli eszköz: a via.hid.KeyboardDevice isDown, isTrigger, isRelease, isRepeat, isChange függvényei és az AsyncBufferedState megvan (típuskivonat: re4access_types.txt). Elvileg egy hook ezek visszatérési értékét felülírhatná.
- Passzív próba (qa/input_probe.lua, csak számol, semmit nem ír felül): háttérben a játék képkockái futnak (kb. 60 per másodperc), de az isDown, isTrigger és isRelease hívások száma 0 volt. Ez kétféleképpen magyarázható: a játék háttérben nem olvassa a billentyűzetet, vagy ezeket a függvényeket sosem hívja (más úton olvas). Az előtéri összehasonlító mérés nélkül ez nem dönthető el.
- Következtetés: háttérbeli bemenet nem igazolt, és nem épült be. Nem adtam hozzá álbemenetet. A meglévő billentyű- és egérvezérlés (előtérben, őrprogrammal) változatlanul a tartalék és az egyetlen valódi út.

## Az állapotkép mezői

Minden mező status értéke:

- confirmed: közvetlenül a játék egy olyan értékéből, amelyre a mod már támaszkodik.
- estimated: következtetés; a note mező megmondja, miből.
- unavailable: most nem olvasható; a reason mező megmondja, miért.

```json
{"health": {"status": "confirmed", "value": 800}}
```

```json
{"chapter": {"status": "unavailable", "reason": "no known way to read it"}}
```

A listák (enemies, targets) count mezője a hosszuk. Üres listánál a value mező null lehet, ilyenkor a count 0.

## Beszédbizonyíték

A speech esemény evidence mezője requested: a mod kérte a beszédet. Ez nem bizonyítja, hogy az NVDA kimondta, vagy hogy hallottad. A magasabb szintek (Tolk, NVDA napló) még nincsenek megvalósítva.

## Válasz

```json
{"protocol": 1, "session": "a1b2c3", "id": 1, "ok": true, "result": {"pong": true, "frame": 1234}}
```

```json
{"protocol": 1, "session": "a1b2c3", "id": 2, "ok": false, "error": {"code": "unknown_command", "message": "walk"}}
```

Hibakódok: bad_request, bad_protocol, stale, unknown_command, bad_params, internal.

Azonos munkamenetben a már látott vagy kisebb id-jű kérés válasz nélkül marad. Ez a szkriptek újratöltése után is érvényes.

## Kliens

```
python tools/qa/client.py status
python tools/qa/client.py ping
python tools/qa/client.py capabilities
python tools/qa/client.py state
python tools/qa/client.py events --since 0
```

Kilépési kód: 0 siker, 1 a játék hibát válaszolt, 2 nincs válasz vagy nincs kapcsolat.

## Biztonság

- Nincs hálózat.
- Nincs Lua futtatás és nincs fájlútvonal a protokollban.
- A kérés legfeljebb 4096 bájt.
- A bevitel allowlistes: csak a fenti gombok és értékek mennek át, minden paramétert a protokoll ellenőriz. A megerősítés és a használat gombja nem küldhető.
- A felengedés minden hibaesetben megtörténik: hibás művelet, időtúllépés, a kliens eltűnése, az őr leállása, a játék fókuszvesztése, szkript-újratöltés; az eredményt rögzítő rész hibája sem hagyja az akciót "foglaltnak". A játék lefagyását és összeomlását az őrprogram kezeli, a Lua nem tud felengedni, ha nem fut.

## Vészleállító őrprogram

Külön folyamat, a játéktól és a Luától független. Indítás: client.py guard-start. Állapota: client.py guard-status (waiting, armed vagy stopped, az okkal), naplója a guard.log.

Élesítés: client.py arm. A parancs futva marad, ez a kliens életjele. Csak akkor élesedik, ha a játék fut, a Test bridge be van kapcsolva, a mod és a kliens életjele friss.

Éles állapotban azonnal leállít, ha:

- megnyomod a numerikus Delete-et (bármilyen állapotban);
- a játék kilép;
- a mod életjele (status.json) 1 másodpercnél régebbi;
- a Test bridge kikapcsol;
- a kliens életjele 2 másodpercnél régebbi;
- egy küldött (nem fizikai) billentyű éles állapotban 10 másodpercnél tovább van lenyomva;
- a kliens leállítást kér (client.py stop).

Leállításkor felengedi az engedélyezett billentyűket és a lenyomott egérgombokat, két lefelé lépő hangot ad, és a mod bemondja: Test input stopped (ha a játék fut).

Hiba miatti leállás után a kliens újra élesíthet. A numerikus Delete utáni tiltást csak te oldhatod fel: a beállítások menüben kapcsold ki, majd be a Test bridge-et. A tiltás az őr újraindítása után is megmarad.

NumLock nélkül az NVDA is használja a numerikus Delete-et. Az őr 3 másodpercenként újra elsőnek jelentkezik be a billentyűfigyelők sorába, de a legbiztosabb bekapcsolt NumLockkal használni.

A controller csak élő (frissülő beat) és éles őr mellett küld, és képkockánként ellenőrzi.

## Hibaelhárítás

- A kliens szerint nincs kapcsolat: fut a játék, be van kapcsolva a Test bridge, és a helyi modulok telepítve vannak (scripts/deploy.ps1)?
- Időtúllépés futó játéknál: a naplóban (re4access_log.txt) a "qa:" kezdetű sorok mutatják a visszautasítás okát.

## Futás közben igazolva (2026-12-18, teljes játék, 0.1.7)

- A beállítás a menüben megjelenik, bekapcsolható. A status, ping, capabilities, state és events parancs válaszol, a játék a háttérben is futtatja a képkockákat.
- Őr és műveletek: a numerikus Delete leállít, a Test bridge ki-be feloldja; a kliens leállásakor felenged; 500 ms lépés előre kb. 0,5 m, hátra kb. 0,4 m; a 45 fokos fordítás mindkét irányba 42-44 fok; nyitott menünél a mozgás és a fordítás visszautasítva.
- Forgatókönyvek: DETECT-001, NAV-001, NAV-002 sikeres. SPEECH-001: a mod kérte a pauzemenü mondatait, az automatikus ítélet "nem igazolt"; a felhasználó megerősítette, hogy az NVDA kimondta. A press (cancel, down) működött.
- Felfedezés: egy lépés, 13,66 m-ről 1,8 m-re egy személyhez, 9 s alatt; a select és a walk működött; nincs hibajelölt. Csak egy célpont volt 40 méteren belül.
- Felfedező tesztelés (mag 1, 16 lépés): lefutott, a fordulások 1-2 fokon belül egyeztek, nincs mod-figyelmeztetés. A térkép gombja után a mod nem látott menüt; a felhasználó megerősítette, hogy a térkép nem nyílt meg, tehát nem mod-hiba. A valószínű ok (a térkép itt még nem érhető el) nincs igazolva. A megfigyelés lezárva.
- Előzmények: a qa.py run egyszer lefutott a játékban, 3 sikeres, 1 nem igazolt.

## Még nem igazolt a játékban

- NAV-003 (sétálás célpontig) külön futtatva; elakadás-kezelés valódi elakadásnál; leállás ellenfél láttán; felengedés tényleges játékfagyásnál.
- A press parancs inventory és map gombja; a select valódi többcélpontos helyzetben.
- A Lua-oldali tesztek (tests/test_combat_safety.lua) mind utánzott játékkal futnak: a fegyvertípusok, az újratöltés, a kés, a találatszámlálás és a megszakítások döntési szabályait ellenőrzik, nem a valódi játékbeli viselkedést. Valódi játékban egyik sem igazolt.
- Valódi játékban igazolva (2026-12-18, 0.1.7 + a mostani szkriptek): az automata felvétel szünetelt a teszt alatt, a mod bemondta ("Test input on. Paused during the test: auto pick up"), a futás végén visszaadta ("Test input off. Automatic features are back."), a beállításfájlban az auto_pickup végig igaz maradt (SAFETY-001 sikeres). COMBAT-001 sikeres (SG-09 R, 10 töltény). A confirm gomb a játékban bad_params hibát ad. Not_run: COMBAT-002 (nincs ellenfél), QTE-001 (nincs elkapás), ASHLEY-001 (nincs adat), NAV-004 (nincs kijelölt célpont).
- Önálló játék (play.py, 2026-12-18, 94 másodperc): a játékos a bejárat környékén 54 métert sétált egy tárgy felé (9 lépés, a távolság 54-ről 2,6 méterre csökkent), majd egy ajtó felé indult (47-ről 13 méterre), és ott állt le, mert a játék elvesztette az előteret (a felhasználó átváltott). A leállás és a felengedés a tervezett módon történt, az automata funkciók visszakerültek. Ellenfelet nem talált, ezért a shoot művelet a valódi játékban még nem futott: se lövés, se találat, se kalibrációs adat nincs.
- A séta közben a naplóban megjelent egy valódi hiba: "box beacon: box_aim.lua:49: attempt to get length of a sol.REManagedObject*" (ez már 02:37-kor is előfordult). A doboz-jelzés ilyenkor nem működött. Javítva (a lista hossza nélkül is olvassa az elemeket), de a javítás csak szintaxisra és a meglévő tesztekre van ellenőrizve, a valódi játékban nem.
- Még nem igazolva a valódi játékban: az ellenfél- és elkapás-tiltás, a fejcélzás és a robotpilóta szüneteltetése (nálad ki voltak kapcsolva), COMBAT-002, QTE-001 és NAV-004 tényleges futása.
- Az ellenfelek mezői valódi harcban; a menü állapot megnyitott menünél az inventory és a térkép esetén.
- Az 0.1.7 harci, isten módos és újratöltési javításai (a kiadás nem játékban tesztelt).
- A kapcsolat szkript-újratöltés és pályabetöltés közben; a beállítás megmaradása újraindítás után.
- Az NVDA tényleges kimondása automatikusan: a rendszer csak a mod kérését látja (lásd Beszédbizonyíték).
- A fejezetszám és Ashley: a megfigyelő nem látja, a jelentés külön hiányként listázza.

## Fejlesztési szakaszok

1 audit, 2 architektúra, 3 minimális felület, 4 megfigyelés, 5 valódi állapot, 6 vészleállító, 7 műveletek, 8 forgatókönyvek, 9 önálló felfedezés, 10 munkafolyamat és követés, 11 felfedező tesztelés, 12 jelentések és regresszió, 13 integráció, 14 dokumentáció. Mind kész; a játékban igazolt rész az előző szakaszban van.
