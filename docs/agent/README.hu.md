# Önálló munkamenet: játék, megfigyelés, javítás

A rendszer egy tartós munkamenet, ami szeletekben játszik, közben megfigyel és ítél, és ha a mod hibáját találja, megáll javításra, majd ugyanabból az állapotból folytatja. A kód a tools/agent mappában van, a meglévő QA rendszerre (tools/qa) épül, nem váltja le.

## Meglévő részek, amiket újrahasznál
- A játékon belüli QA híd (bridge, observer, controller, events, status), a vészleállító őrprogram, a Noémi hangú bejelentés.
- A tools/qa/session.py (a játék Python oldali képe, a biztonságos munkamenet), a play.py (célpont választás, a mod saját navigációja, ajtónyitás, harc), a scenarios.py (a QA forgatókönyvek, az ügynök egyik eszköze).
- A scripts/check.ps1, deploy.ps1 (a Lua forró újratöltése) és a git.

## Új részek (tools/agent)
- core.py: a tartós állapot (build/agent/session.json, összeomlás után is visszaolvasva) és a napló (build/agent/agent_log.txt, időbélyeges, NVDA-val olvasható; ugyanezek a sorok a Noémi hangon is elhangzanak).
- vision.py: a játékablak pillanatképe és a helyi szövegfelismerés (Tesseract, angol és magyar). Csak akkor készít képet, ha a játék az előtérben lévő ablak, így semmi más nem kerül képre.
- perceive.py: a három forrás (telemetria, a mod eseményei és beszéde, a képernyő) összevetése és az akadálymentességi ítélet: hibajegy-jelöltek (Confirmed, Probable, Potential, Unverified), a bizonyítékkal és a bizonyossággal.
- orchestrator.py: a központi vezérlő. Szeletekben játszik (a play.py a memóriájával, hogy ne járja újra a zsákutcákat), minden szelet után megfigyel, ítél, a kampányt és az ellenőrzőpontokat vezeti, és eldönti, mikor kell megállni javításra vagy emberre.
- ops.py: ellenőrzőpontok (a mentések másolata és git címke), a javítási ciklus mechanikája (korlátozott próbálkozás, hibakeret, az ellenőrzések futtatása, forró újratöltés, a játék naplójának vizsgálata, visszagörgetés) és a javítás bizonyítékszintjei.
- tools.py és mcp_server.py: az eszközregiszter és az MCP-kiszolgáló (stdio). Az eszközök: get_agent_status, get_game_state, get_current_objective, get_campaign_progress, get_player_status, get_inventory (nem elérhető), get_nearby_enemies, get_nearby_objects, get_mod_events, get_speech_log, capture_game_screen, send_game_input, release_all_inputs, pause_gameplay, resume_gameplay, get_findings, run_qa_test, inspect_mod_logs, run_mod_tests, build_mod, reload_lua_scripts, create_checkpoint, restore_checkpoint, begin_fix, verify_in_game, finish_fix, rollback_fix.
- agent.py: a parancssor.

Ki a döntéshozó: a játékot a vezérlő játssza (egyetlen író, az őrprogram a vészleállító). A hiba okának megkeresése és a kód javítása Claude Code dolga, ez a munkamenet gondolkodó rétege: a vezérlő megáll (kilépési kód 10), Claude kijavítja az ok forrását az ops.py eszközeivel, és újraindítja a futást. Ez a megosztás szándékos: a javítást nem végzi el forgatókönyv, ezért nincs két ügynök, ami ugyanazt a fájlt írná.

## Telepítés
- Python 3.12, és `python -m pip install -r tools/agent/requirements.txt` (pillow, numpy, windows-capture; ez az opencv-python-ot is behúzza).
- Tesseract OCR a gépen (C:\Program Files\Tesseract-OCR, angol és magyar adat). Más helyen a TESSERACT környezeti változó adja meg.
- A játékban a Test bridge, a Test input és a Test combat bekapcsolva, a REFramework menüje zárva (Insert).

## Indítás, leállítás, folytatás
- Új munkamenet: `python tools/agent/agent.py start`. A régi állapotot session.old.json néven megtartja.
- Futtatás: `python tools/agent/agent.py run --minutes 30 --slice 60`. A játék legyen elöl, a Test input és a Test combat legyen bekapcsolva, és az őr élesítését a futtatás maga intézi. Kilépési kód: 0 lejárt vagy leállították, 10 javítás kell, 11 ember kell.
- Állapot: `agent.py status` (`--say`: a Noémi hangon is bemondja). A játékban az F10 a teszt állapotát mondja fel.
- Leállítás: `agent.py stop` (a szelet végén áll le), vagy a numerikus Delete (azonnal, az őrprogram).
- Folytatás: `agent.py resume`, majd `agent.py run`. A munkamenet a tárolt állapotból megy tovább: a kampány, a play memória, a hibajegyek és a javítási nyilvántartás megmarad. Ha a gép vagy a játék újraindult, a run újra élesít és folytat.
- MCP: a tools/agent/mcp.example.json bejegyzését a Claude Code beállításába kell tenni. Minden eszköz ugyanaz a függvény, mint a parancssoré.

## Megfigyelés: mit jelent valójában
A képernyőt a vision.Watcher figyeli. Forrása élő videó: a Windows Graphics Capture (windows-capture csomag) a játékablak képét kapja, a játék saját ütemében, itt mérve 48 képkocka másodpercenként. Ez csak azt az egy ablakot veszi, és akkor is működik, ha a játék más ablakok mögött van. A képeket nem mind elemzi: másodpercenként néhányat (a munkamenetben 8-at), régiónként (felirat, felszólítás, felső sáv) összeveti az előzővel, és a lassú szövegfelismerést csak ott futtatja, ahol változott a kép, régiónként legfeljebb másodpercenként egyszer. Mért értékek (1920x1200): képkocka átvétele 8 ms, összevetés 5 ms képkockánként, egy régió szövegfelismerése kb. 0,3 s. Ami két elemzett kép közé esik és eltűnik, azt nem látja. Ha a csomag hiányzik, tartalékként a képernyőmásolás marad, ami csak elöl lévő játéknál működik, és akkor sem vesz képre mást. A billentyűküldéshez a játéknak továbbra is elöl kell lennie, csak a látáshoz nem. Az `agent.py watch 15` megméri a sebességet és kiírja, mit olvasott. A szelet végén a munkamenet a futás alatt beolvasott szövegeket kapja, a mért adatokat a last_slice.observation tárolja. A szövegfelismerés közelítő, minden sorhoz tartozik bizonyosság (0 és 100), és 70 alatt nem használja bizonyítéknak (sötét jelenetben sok kis bizonyosságú zaj lesz).

Összevetések: a mod hibái és figyelmeztetései, a túl gyakori ismétlés, a telemetria által látott, de ki nem mondott felszólítás, a képernyőn látható felirat és a mod beszédének egyezése, a képernyőn látható felszólítás és a telemetria. Nem mér még: késést, ellentmondó bejelentéseket két rendszer között.

## Javítási ciklus
begin_fix (git címke a visszagörgetéshez, legfeljebb 3 próbálkozás találatonként, 8 sikertelen javítás egy munkamenetben) → az ok és a hipotézis → a legkisebb javítás → run_mod_tests → reload_lua_scripts → a javítás ellenőrzése a futó játékban (verify_in_game vagy közvetlen mérés) → finish_fix. A bizonyítékszintek: static, unit, integration, in_game. Csak az in_game szint számít a játékban igazoltnak. Ha egy javított hiba visszatér, a találat regressziónak minősül. A C++ részek újraépítése után a játékot újra kell indítani (a plugin DLL-t futó játékban nem cseréli).

## Biztonság
Mentést nem ír felül: az ellenőrzőpont csak másol; a visszaállításhoz kifejezett jóváhagyás kell, zárt játék, és a jelenlegi mentést előbb félreteszi. Nem tesz fel semmit távoli tárolóra. A QA híd korlátai (engedélyezőlista, őr, Test input, Test combat, localhost, ajtónyitás feltételei) változatlanok. Az MCP-kiszolgáló csak a regiszter függvényeit futtatja, nincs benne tetszőleges parancs.

## Korlátok
- A mod nem tudja olvasni a leltárat és a fejezetszámot (get_inventory nem elérhető, a fejezet ismeretlen).
- A kampány előrehaladását a célpont-választás és az ajtók, tárgyak, ellenfelek kezelése adja, nem a történet értelmezése. Rejtvényeket, főellenfeleket, gyorsidő-eseményeket és Ashley védelmét a munkamenet még nem old meg önállóan. Ahol nincs több elérhető célpont, megáll és embert kér.
- Tárgyakat a teszt nem vesz fel (az F csak ajtónyitásra küldhető), leltárat nem kezel.
- Az előtérben lévő játék kell. A háttérbeli vezérlés nem igazolt (docs/qa/architecture.hu.md).
- A játék újraindítása automatikusan nincs megoldva, a plugin cseréjekor ember zárja be és indítja a játékot.
