# Autonóm tesztügynök: 1. szakasz, audit (nyilvános változat)

Dátum: 2026-12-18. Alapállapot: 0.1.7 verzió.

## Mit ellenőriztem

- Offline ellenőrzés (check.ps1): a C++ plugin lefordult, 76 Lua fájl szintaxisa jó, 105 teszt sikeres, 0 hibás, az adatfájlok rendben.
- A javításokat futó játékban nem próbáltam ki.
- A játékban eddig annyi igazolt, hogy a fájlalapú tesztcsatorna válaszol. Az utolsó teljes önellenőrzés 2026-12-10-i, 44 ellenőrzéssel, sikeres.
- Nem vizsgáltam át: a third_party mappa idegen kódját és a navigációs adatfájlok tartalmát.

## Meglévő felépítés

### Betöltés

- A re4access_main.lua tölti be a features.lua listáján szereplő, körülbelül 34 modult. Minden képkockában meghívja az on_frame és a GUI-rajzolási függvényeiket, hibavédelemmel.
- Újratöltés: a re4access_reload.txt megváltozásakor. Újratöltéskor és a szkriptek alaphelyzetbe állításakor minden modul on_unload függvénye felengedi, amit tart.
- A debug_probe beállítás külön diagnosztikai modulokat tölt be.

### Natív plugin (C++)

- Beszéd Tolkon át (NVDA), hangok XAudio2-vel.
- Billentyű- és egérbevitel SendInputtal. Lenyomás csak akkor megy, ha a játék van előtérben.
- Alacsony szintű billentyűfogó, amely az injektált eseményeket figyelmen kívül hagyja. Ezért a te fizikai billentyűid megkülönböztethetők a tesztügynökétől.
- A* útkereső és frissítő (GitHub letöltés, telepítő indítása).
- Hálózati szerver (socket, pipe) nincs.

### Akadálymentesítési működés

- Menük és képernyők felolvasása: menu_reader, screen_reader, case_reader, gui_text.
- Tájékozódás és célpontok: orientation (ajtók, tárgyak, objektumok, létrák, iratok, emberek, ellenségek, küldetésjelzők), interact (használható pontok).
- Navigáció: pathfind (kinyert navmesh), route (felvett útvonalak), autowalk, camera.
- Harc: enemies, aim_assist, qte, box_aim, combat (robotpilóta), godmode (isten mód). Az utóbbi kettő megváltoztatja a játék szabályait, alapból kikapcsolt.
- Hangjelzések: sound, beacons, walls, radar.
- Egyéb: status, weapons, player_state, settings_menu, updater, config, log, selftest.

### Fejlesztői eszközök

- Fájlalapú vezérlés: rc.ps1 (parancsfájl), play.ps1 (billentyűk be, kimondott sorok ki), say.ps1 (üzenet neked a játékban), drive.ps1 (képernyőkép).
- Építés és kiadás: check.ps1, deploy.ps1, package.ps1.

## Újrahasznosítható részek

- Célpontok: orientation.points_of, selected_target, where, waypoint_for.
- Ellenségek: enemies.live, is_dead, visible.
- Használható pontok: interact.nearby, prompt_shown, required_items.
- Útkeresés: pathfind.find, on_mesh, next_point, block.
- Járás: autowalk.start_to, active, user_took_over.
- Kamera: camera.turn_by, busy.
- Fegyver és tárgyak: weapons.current, items.name.
- Menüállapot: menu_reader.menu_active.
- Eseményfigyelés: speech.say az egyetlen beszédcsatorna, sound.lua az egyetlen hangcsatorna. Egy-egy figyelő pont elég ahhoz, hogy a teszt minden kimondott mondatot és hangjelzést lásson.
- Előfeltétel-ellenőrzés: selftest.run.
- Offline tesztek: tests/mock.lua és tests/run.lua.

## Hiányzó képességek

- Egyben lekérdezhető, gépileg olvasható állapotkép.
- Beszéd- és hangesemény-napló sorszámmal. A hangok jelenleg nincsenek naplózva.
- Kifejezett játékállapot (főcím, játék, szünet, betöltés, halál, átvezető). Ma csak annyi ismert, hogy van-e menülista és van-e játékos a jelenetben.
- Fejezetszám lekérdezése: nincs.
- Ashley: semmilyen támogatás vagy megfigyelés nincs a kódban. Ennek először felderítés kell, a teljes játék megfelelő részén.
- Halál- és folytatás-képernyő, mentés (írógép), kereskedő, eredményképernyő, rejtvények: a coverage.md szerint nyitottak.
- Mentés- és ellenőrzőpont-kezelés tesztekhez: nincs.
- Az automata járás nem ad szerkezetes eredményt, csak beszédet és naplósort.
- A kérés-válasz csatorna fejlesztői változata elkészült (azonosítók, időkorlát, ping és képességlekérdezés), de állapotlekérdezés és műveletek még nincsenek benne.
- Vészleállító és kapcsolatfigyelő: nincs.
- Forgatókönyv-formátum, JSON jelentés, időtartam-mérés: nincs.
- Bevitel-egyeztetés a modulok között: nincs.

## Javasolt felépítés

### Alapelv: kétszintű vezérlés

Egy nyelvi modell egy lépésre másodpercek alatt reagál, a játék viszont képkockánként változik. Ezért:

- A játékon belüli Lua futtatja a gyors, determinisztikus lépéseket: feltétel várása, billentyű tartása, célhoz járás, ellenőrzés, időkorlát.
- Claude kívülről célt és forgatókönyvet ad, majd az eredményt és a naplót elemzi.
- Valós idejű harcot nem a modell vezet, legfeljebb helyi reflexszkript.

### Részek

Javasolt hely: src/lua/re4access/qa/, külön fejlesztői alrendszerként, a kiadásból kihagyva.

- observer: állapotkép. Minden mező jelöli, hogy igazolt, becsült vagy nem elérhető.
- events: a beszéd-, hang- és figyelmeztető események sorszámozott puffere.
- controller: engedélyezőlistás műveletek, időkorláttal. Egyetlen ponton kezeli a lenyomott billentyűket.
- safety: aktiválás, vészleállítás, életjel-figyelés, teljes felengedés.
- bridge: kérések olvasása, válaszok írása.
- scenarios: előfeltétel, lépések, elvárt eredmény, kilépési feltétel.
- report: JSON eredmény és hibajegy.
- Claude oldalon: egy kis Python kliens a tools/qa/ mappában, később igény szerint MCP (stdio) szerverként becsomagolva.

### Kommunikációs csatorna

A lehetőségek:

- HTTP vagy TCP localhoston: a REFramework Lua nem tud socketet nyitni, saját szerver kellene a C++ pluginba. Új támadási felület.
- Named pipe: szintén C++ kód. Gyors, de most fölösleges.
- JSON kérés- és válaszfájlok: ma is működik, nem kell hálózat, csak a gépen érhető el.
- MCP szerver: nem a játékkal beszél közvetlenül, hanem a fájlprotokollra húzható rá Claude oldalán.

Javaslat: fájlalapú JSON. A kliens ideiglenes fájlba ír, majd átnevezi, így a Lua nem olvas félkész kérést. A válasznál a kliens addig olvassa újra, amíg érvényes JSON és egyezik az azonosító. Ha a késleltetés kevésnek bizonyul, a named pipe később jöhet, ugyanazzal az üzenetformátummal.

### Biztonsági modell

- Induláskor csak megfigyelés. Művelethez külön aktiválás kell.
- Vészleállítás: egy külön fizikai billentyű, emellett bármely fizikai mozgásbillentyű, fókuszvesztés, elmaradt életjel és egy leállító fájl.
- Csak felsorolt műveletek és billentyűk. Lua kód futtatása nincs a protokollban.
- Az updater, a telepítő és az "Update now" menüpont nem érhető el a tesztcsatornán.
- Minden állapotot módosító művelet naplózva.
- Teszt idején az önműködő modulok (automata felvétel, fogásból szabadulás, fejcélzás) kikapcsolhatók, és minden jelentés rögzíti, melyik volt bekapcsolva.

## Biztonsági és stabilitási kockázatok

1. Beragadt billentyűk. A rendes leállást, kikapcsolást, hibát és újratöltést a modulok kezelik. Ha viszont a játék vagy a szkript lefagy lenyomott billentyűnél, Lua nem tudja felengedni; ehhez a pluginban időzített felengedés vagy külön őrfolyamat kell (lásd lent).
2. Zavaró önműködő modulok. A robotpilóta billentyűket küld és a kamerát mozgatja, az isten mód a játék állapotát írja, az autopickup F és Escape billentyűt nyom, a qte Space-t, a célzás az egeret mozgatja, a reframework_menu menübillentyűt küld, az egér modul folyamatosan írja a menük egérfókusz-jelzőjét. Ezek meghamisíthatják a teszteredményt.
3. Mentések. A játék mentései a Steam userdata mappában vannak, és a Steam Cloud visszaírhatja a felhőbeli állapotot egy visszaállítás után. Tesztmentés-mechanizmus nincs. Javaslat: művelet előtt biztonsági másolat, a forgatókönyv ne mentsen, a felhőszinkront tesztidőre te kapcsold ki.
4. Napló. A log.lua minden sornál újraírja a teljes, legfeljebb 4000 soros fájlt. Sűrű tesztnaplózás akadozást okozhat, és a régi sorok elvesznek. A tesztsubsystem saját, hozzáfűző naplót kapjon.
5. Visszavonhatatlan játékműveletek: eladás, tárgy elhasználása, felülíró mentés, történetben továbblépés. Ezek csak kifejezetten engedélyező forgatókönyvben futhatnak.
6. Horgok. A sdk.hook nem távolítható el. A tesztrendszer ne tegyen új horgot, vagy egyszer tegye, globális őrrel.
7. Térképbetöltés. Ha a jelenet térképnevei nem olvashatók, az útkereső más térképekre esik vissza, ami hamis útvonalat adhat. Ezt az állapotkép jelölje.
8. A gépedet teszt közben az ügynök használja: a játéknak előtérben kell lennie, addig nem tudsz mást csinálni rajta.

### A harc modulban megmaradt korlátok

- A találat következtetés, nem a játék eseménye. Igazolt találatnak az számít, ha az ellenfél életereje csökkent, egy lőszer elhagyta a fegyvert, és nem volt más látható sebzésforrás. Ami ugyanabban a 0,6 másodpercben nyom nélkül sebez, azt nem lehet megkülönböztetni.
- Nincs ismert játékbeli jelzés az újratöltés végére. A mod a tárban megjelenő lőszerre vár, és 4 másodperc után tekinti úgy, hogy nincs tartalék.
- Hogy a játék a lövés után azonnal csökkenti-e a lekérdezett lőszerszámot, futás közben igazolandó. Ha nem, a találatok bizonytalanként jelennek meg.
- A találati hang minden életerő-vesztésre szól, nem csak a te ütéseidre.

## Amit nem lehet automatikusan igazolni

- Hogy az NVDA ténylegesen mit mondott ki. Csak azt látjuk, mit küldött a mod a Tolknak.
- Hogy a hang ténylegesen hogyan szólt. Csak a lejátszási kérés, az oldal, a hangerő és a magasság ellenőrizhető.
- Hogy a navigáció vakon érthető-e. Ez a te visszajelzésed.
- A képernyő tartalmát csak képernyőképpel látom, alkalmanként.

## Megvalósítási terv és bonyolultság

A bonyolultság fokozatai: kicsi, közepes, nagy.

1. Audit: kész, ez a dokumentum.
2. Architektúra és protokoll leírása: kész.
3. Minimális fájlalapú csatorna, kérés-azonosítókkal, tesztekkel: kész.
4. Megfigyelő mód, állapotkép és eseménynapló: közepes.
5. Valós állapotok ellenőrzése a játékban: közepes. Futó játék és betöltött mentés kell hozzá. A fejezet és a játékállapot felderítése bizonytalan.
6. Engedélyezőlistás műveletek: közepes.
7. Vészleállítás és biztonság, időzített billentyű-felengedés a pluginban: közepes. A játékban ki kell próbálni, mielőtt bármi önállóan fut.
8. Funkcionális forgatókönyvek: nagy. Területenként külön: beszéd, hang, objektumfelismerés, navigáció, harc és QTE. Ashley csak felderítés után.
9. Önálló játékmenet-tesztelés: nagy.
10. Claude vezérlési munkafolyamat és munkamenet-követés: közepes.
11. Felfedező tesztelés: nagy, és a legbizonytalanabb.
12. Jelentések és regresszió: kicsi vagy közepes.
13. Integrációs tesztelés (kikapcsolt állapot, újratöltés, kapcsolatvesztés): közepes.
14. Dokumentáció: kicsi.

Biztonsági sorrend: a 7. szakasz vészleállítóját javaslom a 6. szakasszal együtt elkészíteni, hogy a játékban egyetlen művelet se fusson leállító nélkül.

## Kiegészítés a visszajelzés után (2026-12-18)

### Vészleállítás: külön őrfolyamat

A meglévő billentyűfigyelő a játék folyamatában fut, ezért összeomláskor vele együtt leáll. A biztonság nem épülhet csak rá.

- Külön kis program (őr), a játéktól és a Luától független, saját billentyűfigyelővel a numerikus Delete számára.
- Az őr felenged minden engedélyezett billentyűt és egérgombot, ha: a játék kilépett; a Lua életjele 1 másodpercnél régebbi; egy billentyű a megengedettnél tovább van lenyomva; a tesztkliens leállt; megnyomtad a numerikus Delete-et.
- Leállás után a tiltás reteszelődik: ha a lefagyott játék magához tér, a plugin nem küldhet új lenyomást, amíg újra nem aktiválod.
- Kétoldalú ellenőrzés: ha az őr nem él, a plugin nem fogad el tesztbevitelt, és a saját időzítőjével felenged.
- Az őr nélkül nincs aktiválás. Próbája játék nélkül is lehetséges, szimulált lefagyással; a játékban külön is ki kell próbálni.

### Beszéd: négy külön bizonyítéki szint

A tesztjelentés minden mondatnál külön jelöli, meddig jutott.

1. A mod kérte: a naplóban say sor van. A plugin ilyenkor még eldobhatja, mert egy megszakító üzenet kiüríti a várakozó sort.
2. A Tolk elfogadta: a Tolk_Output igazat adott. Ma ez nem jut vissza a Luának, a hibát csak a REFramework naplója jelzi. A plugint bővíteni kell.
3. Az NVDA feldolgozta: az NVDA bemenet/kimenet szintű naplójában megjelenik a szöveg. Ezt még ki kell próbálni. A napló a gépelést is rögzítheti, ezért csak teszt idejére kapcsoljuk be, és csak az egyező sorokat mentjük.
4. Hallottad: ezt csak te igazolhatod.

Sikeres beszédtesztnek legalább a 3. szint számít. Ha nincs NVDA-napló, az eredmény "nem igazolt", nem sikeres. Ha az NVDA nem fut, a Tolk a Windows beszédhangjára vált, ezt a jelentés külön jelöli.

### További megállapítások

- A drive.ps1 akkor is küld billentyűt, ha nem a játék van előtérben, és a down művelet lenyomva hagyhatja a billentyűt. A tesztkliens nem használhatja bevitelre.
- Bekapcsolt debug_probe mellett a state_probe indulás után az egész jelenetet és típuslistát átvizsgálja, a gui_probe folyamatosan fájlt ír. Ez meghamisíthatja a teljesítményre és időzítésre vonatkozó teszteket.
- Az életerő maximumát adó függvény neve nincs igazolva (status.lua több nevet próbál), az állapotkép ezt becsültnek jelölje.

### Módosított sorrend

2. architektúra és protokoll; 3. fájlcsatorna és a szkriptek bővítése; 4-5. megfigyelés és beszédbizonyíték; 6. őr és vészleállítás, játékban kipróbálva; 7. csak ezután vezérelt műveletek.
