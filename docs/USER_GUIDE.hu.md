# RE4 Access – Használati útmutató

Az RE4 Access képernyőolvasós akadálymentesítő mod a Resident Evil 4-hez (a 2023-as remake Steam-es kiadásához), vak és gyengénlátó játékosoknak. A mod a képernyőolvasón keresztül felolvassa a menüket, a képernyőket és az aktatáskát, megmondja, merre vannak az ajtók, a tárgyak és az ellenségek, és oda is tud vezetni. A játékmenetet módosító segítségek külön kapcsolhatók, és többségük alapból ki van kapcsolva.

Ez egy korai előzetes kiadás (0.1.9-es verzió). Vakon végigjátszották a játék elejétől a falun át az utána következő részig; a későbbi fejezetek még nincsenek kipróbálva. Hibákra számíts, és kérlek, jelezd, ami nem működik.

## Követelmények

- Resident Evil 4 (2023), Steam-es kiadás, Windows 10 vagy 11 (64 bites).
- Képernyőolvasó: NVDA ajánlott, a JAWS és a Tolk által támogatott többi olvasó is működik. Képernyőolvasó nélkül a mod a Windows hangjával (SAPI) beszél.
- Billentyűzet. A mod billentyűzetes játékra készült, a játék alapértelmezett billentyűkiosztásával.

## Telepítés

A modot kétféleképpen lehet telepíteni, mindkettő ugyanazokat a fájlokat tartalmazza. Telepítés előtt zárd be a játékot.

### Telepítővel (ajánlott)

1. Futtasd az RE4Access-Setup-0.1.9.exe fájlt.
2. A telepítő megkeresi a játékot a Steam-könyvtárban. Ellenőrizd a megadott mappát: annak kell lennie, amelyikben az re4.exe van. Szükség esetén módosítsd.
3. Fejezd be a telepítést, és indítsd a játékot a Steamből.

A telepítő a REFramework modbetöltőt (dinput8.dll) is felteszi, ha még nincs a játék mappájában. A már meglévő REFrameworkhöz nem nyúl.

### Zip fájlból

1. Nyisd meg a játék mappáját. A Steamben: jobb gomb a Resident Evil 4-en, Kezelés, Helyi fájlok tallózása.
2. Csomagold ki az RE4Access-0.1.9.zip teljes tartalmát ebbe a mappába, a mappaszerkezetet megtartva. Utána a játék mappájában az re4.exe mellett ott lesz a dinput8.dll és a reframework mappa.
3. Indítsd el a játékot.

### Az első indítás

Induláskor elhangzik: "RE4 Access loaded". A REFramework az első indításkor megnyitja a saját menüjét, ezt a mod magától bezárja. Ha a játék nem reagál a billentyűzetre, nyomd meg egyszer a REFramework menübillentyűjét (alapból Insert).

A Windows Defender vagy más vírusirtó figyelmeztethet a dinput8.dll miatt, mert a REFramework a játékba töltődve működik. Engedélyezd, ha megbízol a letöltés forrásában.

## Alapok

A mod minden menüben felolvassa a kijelölt elemet, az értékét (csúszka, kapcsoló) és a helyét, például "Subtitles, On, 3 of 12". A leírás rövid szünet után hangzik el. A lista nélküli képernyőket (fényerő, figyelmeztetések, töltőképernyő) megjelenéskor olvassa fel.

Játék közben bemondja a célokat, a feliratokat, a tippeket, a kézben lévő fegyvert, az életerő-figyelmeztetéseket, a közeledő ellenséget, és azt, hogy "Blocked", ha akadálynak mész. Amikor a játék új célt ad, a mod bemondja a térképjelzőjének távolságával és irányával együtt (Announce new objectives, a beállítások menü Navigation kategóriájában).

A játék saját billentyűi változatlanok: W A S D mozgás, a nyilak a kamerát forgatják, F vagy Enter a használat, jobb Ctrl vagy jobb egérgomb a fegyver felemelése, jobb Shift vagy bal egérgomb a lövés, R az újratöltés, Szóköz a kés, E a guggolás, Q a gyors megfordulás, Tab vagy I az aktatáska, V vagy M a térkép, Escape vagy P a szünet menü.

## A mod billentyűi

Információ:

- H: életerő és a kézben lévő fegyver lőszere.
- O: az aktuális cél, és a célpont jelzőjének távolsága és iránya.
- F1: az aktuális képernyő gombtippjeinek felolvasása.
- F2: átvezető kihagyása (ha a játék engedi).
- F4: akadályradar: nyolc irányban mennyire van a legközelebbi akadály.
- Control: a mod beszédének leállítása.
- Backspace (játék közben): a beállítások menü, lásd lent.

Tájékozódás:

- F5 és F6: előző és következő közeli célpont (ajtók, tárgyak, objektumok, létrák, dokumentumok) távolsággal és iránnyal.
- F3: a kiválasztott célpont ismétlése.
- PageUp és PageDown: célpont-kategória váltása (mind, ajtók, tárgyak stb.).
- L: célpontok az egész területen vagy csak ebben a szobában.
- N vagy F7: navigációs segéd. Egy nyomásra a kamera a következő útpont felé fordul, abból az irányból hang szól, és elhangzik a távolság. Ha nincs választott cél, a játék feladatához vezet. Nyomva tartva a kamera folyamatosan követi az utat, és a hang emelkedik, majd középre áll, ahogy szembenézel vele. Elengedéskor megáll.
- F8: automatikus séta a kiválasztott célponthoz; újra megnyomva leáll. Akkor is leáll, ha megnyomod az S, A, D vagy Ctrl billentyűt. Az utat elzáró szekeret útközben eltolja.
- K: vissza a rögzített útvonal követéséhez.
- Vessző és Pont: a kamera 45 fokos fordítása balra vagy jobbra.
- End: a kamera vízszintbe állítása.
- Home: az egérmutató félretolása, ha egy menü nem reagál.

Listák (amíg nyitva vannak, a nyilakat, az Entert és az Escape-et a lista kapja):

- U: közeli használható dolgok (ajtók, zárak, létrák, karok, tárgyak). Fel és Le nyíl lép, az Enter odavezet, és amikor megjelenik a játék jelzése, elhangzik: "In position: press F". Backspace, Escape vagy U zár be. A záraknál elhangzik, melyik kulcstárgy kell hozzájuk.
- X: tárgykereső: tárgyak, dokumentumok és megvizsgálható dolgok a környéken. Az Enter odavezet. Escape vagy X zár be.
- Y: ellenséglista, a legközelebbi elöl. A Szóköz kijelöl, az Enter átadja a kijelölteket a célzássegédnek, és az elsőt az N célpontjává teszi, így lopakodva megközelítheted, a Delete törli a kijelölést, Escape vagy Y zár be.

Harc:

- C: ládacélzás: a kamera a legközelebbi látható faládára fordul; emeld fel a fegyvert, és lődd szét.
- A fejcélzás-segédet és az automatikus tárgyfelvételt a beállítások menüben lehet be- és kikapcsolni. Bekapcsolt segédnél a kamera célzás közben a nézet közepéhez legközelebbi ellenség fejét követi; bekapcsolt felvételnél a szabadon fekvő tárgyakat felveszi, ha elhaladsz mellettük, és a név felolvasása után bezárja a tárgyképernyőt.

Szabadulás megragadásból: ha egy ellenség elkap, a mod nyomja helyetted a kiszabadulás billentyűjét (Szóköz), ami a késes kiszabadulást is elvégzi, ha a játék felkínálja. Ez a beállítások menüben kikapcsolható (Fighting, Grab escape help).

Automatikus hárítás: amikor a játék hárítást kínál fel, a mod nyomja helyetted a kés billentyűjét. A késnek épnek kell lennie. A beállítások menüben kikapcsolható (Fighting, Auto parry).

Zárt kapuk: ha egy ajtó vagy kapu nem nyílt ki az F-re, és tovább nyomulsz neki, a mod bemondja, hogy zárva van.

Találatjelzés: rövid kattanás, ha egy lövésed eltalál egy ellenséget (az ellenség irányából), és mély hang "Enemy down" bemondással, ha egy ellenség meghal. A beállításfájlban kikapcsolható (hit_cues).

## Hangok körülötted

Ezek a hangok játék közben szólnak, abból az irányból, amerre a dolog van. Fül alapján úgy tanulhatod meg őket, hogy a beállítások menüben elindítod a Sound test elemet.

Jelzőhangok: kétmásodpercenként megszólal a 10 méteren belüli legközelebbi kulcstárgy, tárgy, ajtó, létra és ládában lévő tárgy, mindegyik a saját hangján, egyszerre legfeljebb három. Ami mögötted van, halkabb. Ami másik emeleten van, néma.

Törhető ládák: a legközelebbi ép faládából éles kattanás szól, másodpercenként többször. A magasabb kattanás azt jelenti, hogy a láda a célkereszt fölött van, a mélyebb azt, hogy alatta. Minél pontosabban célzol rá, annál gyorsabb a kattogás, telitalálatnál a leggyorsabb.

Falak: mozgás közben hang figyelmeztet az utadban lévő falra, minél közelebb van, annál magasabb és szaporább. Halk kattanás jelzi a közvetlenül melletted lévő falat, a tompa puffanás pedig azt, hogy nekimentél.

Medvecsapdák: ha élesített medvecsapda van 7 méteren belül, a mod egyszer bemondja a távolságát és az irányát. 3 méteren belül mély hang szól az irányából, minél közelebb vagy, annál szaporábban. Az automatikus séta kikerüli.

Mindegyik kikapcsolható a beállítások menü Sounds kategóriájában, a hangerők és a távolságok is ott állíthatók.

## Aktatáska és dokumentumok

A Tab vagy az I nyitja meg az aktatáskát. A fül neve váltáskor elhangzik (Q és E vált). Az Items fülön a kijelölt tárgy neve, leírása és adatai hangzanak el. A Files fülön a Fel és Le nyíl választ dokumentumot, és a teljes szövege elhangzik; az A és a D lapoz. Az alfüleket a Z és a C váltja (magyar billentyűzeten Y és C). A még meg nem talált bejegyzések neve "Not found yet".

Kulcstárgy használata zárnál: a kulcstárgy-képernyő megmondja, mi kell a zárhoz. A Szóköz használja a kijelölt tárgyat, az Escape visszalép.

## Frissítések

A játék indulása után körülbelül 20 másodperccel a mod megkérdezi a GitHubot, jelent-e meg újabb verzió. Ha igen, elhangzik: "RE4 Access x.y.z is available". A beállítások menüben az Update now (Frissítés most) elem letölti. A mod ellenőrzi a letöltést a kiadás ellenőrzőösszegeivel, a telepítő pedig magától lefut, amikor bezárod a játékot; ekkor a Windows engedélyt kér. Az Update now kérésre is megnézi, van-e frissítés.

Az ellenőrzés játékindításonként egy kérést küld a GitHubnak (api.github.com). Kikapcsolható a beállításfájlban: check_updates legyen false.

## Beállítások menü

Játék közben a Backspace megnyitja a beállítások menüt (listában, az aktatáskában vagy tárgynézetben nem). Minden beállításnál ezt hallod: a neve, az értéke, magyarázat arról, mit csinál, és a helye ("3 of 9"). A menü szövegei angolul szólalnak meg, mint a mod többi beszéde.

- Fel és Le: előző és következő beállítás.
- PageUp és PageDown: előző és következő kategória: Sounds (hangok), Speech (beszéd), Navigation (navigáció), Fighting (harc), Other (egyéb).
- Balra és Jobbra állítja az értéket; az Enter és a Szóköz is. A kapcsolók be- és kikapcsolnak, a számok lépésenként nőnek vagy csökkennek, a választások végigmennek a lehetőségeken. A műveleteket (Sound test, Update now) az Enter indítja.
- Home és End: a kategória első és utolsó beállítása.
- A Backspace zárja be. Az Escape is bezárja, de azon a gombon a játék a pauzemenüt nyitja meg. A változások azonnal mentődnek.

A hangteszt, az útvonalhang, a frissítés, a célzás és a felvétel kapcsolójának korábban saját billentyűje volt (F9, F10, F11, J, 9). Ezek most a menüben vannak, a billentyűk szabadok. A beállítófájlban bármelyik újra hozzárendelhető.

## Robotpilóta és isten mód

Két segítség a játék szabályait változtatja meg. Mindkettő alapból ki van kapcsolva.

- Robotpilóta (Backspace menü, Fighting kategória): a mod maga céloz, lő, újratölt és késel, amíg be van kapcsolva. Menüben és fogás közben nem nyom billentyűt. A végén megmondja, hány lövés volt, hány igazolt találat és hány bizonytalan.
- Isten mód (Backspace menü, Other kategória): nem halhatsz meg, az életerőd visszatöltődik, és a kézben tartott lőfegyver tára mindig tele. A kés eltörhet.

A mod bemondja, amikor bármelyik be- vagy kikapcsol.

## Beállítófájl

A beállítások a játék mappájában, a reframework\data\re4access_config.json fájlban vannak. Az első indításkor jön létre, és zárt játéknál Jegyzettömbbel szerkeszthető. Minden billentyű itt átállítható; az üres érték ("") kikapcsolja a billentyűt. Hasznos beállítások:

- sound_cues, sound_volume: hangjelzések be/ki és hangerejük (0 és 1 között).
- read_descriptions: a menüleírások felolvasása.
- announce_blocked: "Blocked" bemondása akadálynál.
- enemy_cues, enemy_cue_volume: hangjelzés a közeli ellenségekről (a három legközelebbi, egymás után) és a hangereje (0 és 1 között).
- hit_cues: találat- és öléshang.
- qte_auto: automatikus kiszabadulás.
- auto_parry: automatikus hárítás.
- auto_pickup, auto_pickup_close: automatikus tárgyfelvétel és a tárgyképernyő bezárása.
- aim_assist_head: a fejcélzás-segéd (false = ki).
- mouse_park_auto: az egérmutató félretolása menü megnyitásakor.
- check_updates, update_key: a frissítés keresése induláskor és a billentyűje.

A mod naplót ír ide: reframework\data\re4access_log.txt. Az előző játékmenet naplója re4access_log_previous.txt néven megmarad, így a játék újraindítása után is bejelenthető a hiba. Hibabejelentéskor kérlek, csatold a naplót.

## Eltávolítás

- Telepítős változat: Windows Gépház, Alkalmazások, RE4 Access, Eltávolítás. A REFramework (dinput8.dll) megmarad, mert más modok is használhatják; ha azt is el akarod távolítani, töröld a dinput8.dll fájlt a játék mappájából.
- Zip-es változat: töröld a játék mappájából a reframework\autorun\re4access_main.lua fájlt, a reframework\autorun\re4access mappát, a reframework\plugins mappából a re4access_speech.dll, Tolk.dll, nvdaControllerClient64.dll és SAAPI64.dll fájlt, valamint a reframework\data mappából a re4access_ kezdetű fájlokat és mappákat. A REFramework eltávolításához töröld a dinput8.dll fájlt és a reframework mappát is.

A Steam "Játékfájlok integritásának ellenőrzése" nem távolítja el a modot, mert a mod csak hozzáad fájlokat, a játékéit nem módosítja.

## Ismert korlátok

- A játék elejétől a falun és az utána következő farmon át tesztelve. A későbbi részeken lehetnek olyan képernyők, amelyeket a mod még nem olvas fel.
- Az automatikus séta a játék navigációs hálóin keres utat, de lépcsőknél, szűk helyeken és szkriptelt ajtóknál még elakadhat. Ilyenkor nyomd meg újra az F8-at, lépj néhányat magad, és próbáld újra.
- A célzássegéd közelről és közepes távolságból segít a legtöbbet; a tömeg és a gyors ellenségek továbbra is nehezek.
- Egy játékfrissítés átnevezheti azt, amit a mod olvas. A mod induláskor ellenőrzi ezt, és szól, ha valami hiányzik.
- Csak a játék Steam-es kiadásával próbáltuk.

## Készítők és licencek

- RE4 Access: MIT licenc, lásd LICENSE.txt.
- REFramework (praydog): MIT licenc.
- Tolk (Davy Kager és társai): LGPL-3.0. NVDA Controller Client: LGPL-2.1.
- A Resident Evil 4 a Capcom védjegye. Ez a mod nem hivatalos rajongói projekt, és nem tartalmaz játékkódot vagy játékfájlt.
