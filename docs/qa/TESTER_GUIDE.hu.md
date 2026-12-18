# Tesztelői útmutató

Azoknak a játékosoknak szól, akik ki akarják próbálni a RE4 Access modot, és jelenteni akarják, amit találnak. Nem kötelező: a rendes mod enélkül is működik, és a rendes telepítő nem tartalmazza.

## Mit csinál

A tesztrendszer megfigyeli a játékot, néhány korlátozott, naplózott billentyűt küld (egy lépés, fordulás, a szünet menü megnyitása), és jelentést ír. Azt írja, amit mért, és "nem igazolt"-at ír, ha nem tudhatja, például hogy a képernyőolvasód tényleg kimondott-e egy mondatot. Ezt te hallod, ezért a véleményed a teszt része.

## Biztonság

- Alapból minden kikapcsolt. A játékban Backspace, Other kategória, "Test bridge" be. A "Test input" külön kapcsoló, minden játékmenet elején kikapcsolt.
- Vészleállítás: numerikus Delete. Külön őrprogram is felenged minden billentyűt, ha a játék lefagy, megszakad a kapcsolat, vagy egy gomb 10 másodpercnél tovább le van tartva. Ha te magad nyomsz W, A, S, D, Szóköz, Escape vagy nyílbillentyűt, a teszt leáll.
- Semmi nem megy az internetre. A tesztrendszer a játék mappájában lévő fájlokon át beszél a játékkal, és soha nem futtat parancsot a játékból. A mentéseidet nem írja, de hosszabb futtatás előtt készíts róluk másolatot.
- Az Enter és az F (a menüben választó és használó gombok) nem küldhető: nincsenek az engedélyezett listán, és semmi, amit egy kliens küld, nem oldja fel őket. Soha nem harcol, és nem használ tárgyat magától. Ha 20 méteren belül ellenfél van, vagy elkapás zajlik, maga a mod tagad meg minden tesztbevitelt.
- A teszt ideje alatt az automata felvétel, a fejcélzás és a harci robotpilóta szünetel, csak memóriában (a beállításfájlod nem változik), egyszer bemondva, és visszakapod, amikor a teszt véget ér vagy ellenfél közeledik. A gyors reakciós események automatikus válasza soha nem szünetel. Az önálló séta (explorer) ajtót nyithat és tárgyat vehet fel útközben, ezért kéri a --allow-walk kapcsolót.

## Telepítés

1. Előbb telepítsd a rendes modot, ugyanabban a verzióban (lásd a főoldali README-t).
2. Csomagold ki a tesztelői csomagot. A `game` mappa tartalmát másold a játék mappájára (ahol a re4.exe van). Ez fájlokat ad a reframework\autorun\re4access alá.
3. Telepíts Python 3-at. Nyiss terminált a kicsomagolt mappában.
4. Ha a játék nem az alap Steam mappában van, állítsd be a RE4_GAME_DIR környezeti változót, vagy add meg a --game-dir kapcsolót.
5. Indítsd a játékot, kapcsold be a "Test bridge"-et (mozgási tesztekhez a "Test input"-ot is).

## Harc (nem kötelező)

A `python tools\qa\play.py --allow-play` a küldetés felé sétál, és lő a látott ellenfelekre, a mod fejcélzásával, a harci robotpilóta nélkül, és rögzíti, mennyire volt pontos minden lövés. Egy második játékbeli kapcsoló kell hozzá, a "Test combat" (Backspace, Other), ami minden játékindításkor kikapcsolt. Megáll, ha az életerő egy határ alá esik, elkapásnál, menü megnyílásakor és a numerikus Delete-re. A játék játék közben maga ment: tarts másolatot a mentéseidről.

## A teszt követése hallás alapján

Bekapcsolt Test bridge mellett a mod rövid üzenetekben mondja, mi történik: indulás, forgatókönyv, eredmény, hiba, helyreállítási kísérlet, befejezés. Ezek sorba állnak más beszéd mögött. Az F10 (vagy a beállítások Other, Test status pontja) felolvassa a jelenlegi állapotot és az utolsó eredményeket. A teljes, időbélyeges lista a `reframework/data/re4access_qa/status_log.txt` fájlban van. Az Other, Test announcements kikapcsolja a beszédet, a fájl marad.

## Futtatás

- `python tools\qa\qa.py plan`: megmutatja, mi futna. Nem küld semmit.
- `python tools\qa\qa.py run`: a forgatókönyvek (célpontok, egy lépés, egy fordulás, a szünet menü). Állj biztonságos helyre, 20 méteren belül ellenfél nélkül, zárt menüvel.
- `python tools\qa\qa.py explore --allow-walk`: magától sétál a közeli pontokhoz, ellenfél közeledtére megáll.
- `python tools\qa\exploratory.py --allow-input --seed 1`: magból ismételhető, véletlen sorrendű biztonságos bevitelek. Ugyanaz a mag ugyanazokat a lépéseket ismétli.
- `python tools\qa\qa.py defects`: az eddig talált problémák jelentés formában.

A jelentések a build\qa-reports mappába kerülnek (a kicsomagolt mappában, hozd létre, ha nincs). Valódi példajelentések a tárolóban vannak, a docs\qa\reports mappában.

## Oszd meg, amit találtál

Nyiss hibabejelentést a tárolóban a "Test report" sablonnal. Csatold a JSON jelentést. A jelentés a játék állapotát tartalmazza (pozíciók, a küldetés neve, amit a mod mondott), a nevedet nem. Küldés előtt nézd át. Írd meg azt is, mit hallottál a képernyőolvasótól, és érezted-e valamit rossznak, mert ezt a teszt nem tudja.

Több forgatókönyv (harc, gyors reakciós események, Ashley) eddig csak utánzott játékon futott, valódi játékban nem. A jelentés a nem futtathatót not_run-nak jelöli, sosem sikeresnek. Hibát csak akkor nevez Megerősítettnek, ha megismétlődött. Az egyszeri megfigyelést annak jelöli.
