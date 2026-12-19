# Fejlesztési jelentés: önálló munkamenet

## 2026-12-18, első élő futás (c6512599)
Játék: 1,7 perc játék két szeletben, a játék elején, a ház környékén. A kampány célja végig: "See what's taking so long". Cél nem változott, főellenfél vagy ellenfél nem volt, lövés nem történt.

Mit talált a munkamenet, a valódi játékban:
- A mod figyelmeztetése: "key turn stopped after N frames, N degrees left" (a billentyűs kameraforgatás nem fejeződött be). Confirmed, mod.
- Négy célpont felé nem haladt (Crude Charm, Green Herb, Object, Door); kettőnél a mod azt mondta, hogy Blocked, kettőnél semmit. Probable, navigáció.
- A "Door ahead, press F" négyszer hangzott el 10 másodpercen belül. Confirmed, beszéd. NINCS még kivizsgálva: lehet, hogy a teszt egymás utáni N-nyomásai idézik elő (face, majd tartott N), lehet, hogy valódi ismétlés.

A javítási ciklus egyszer futott végig: a vezérlő a "mod warn" miatt megállt (kilépési kód 10), a képernyő szövegfelismerése azt mutatta, hogy nyitva van a REFramework menü, a telemetria erről nem tudott. Hipotézis: az overlay elnyeli a kamera nyílbillentyűit, a W mozgat, ezért a forgatások nem végződnek be és a célpontok felé nem halad. Javítás: a QA bemenet tiltva van, amíg az overlay látszik (controller.blocked), és az állapotkép jelzi (interaction.reframework_menu_open). Bizonyíték:
- static, unit, integration: a teljes ellenőrzés zöld (173 Lua-teszt, Python tesztek), köztük az új teszt.
- in_game: a futó játékban a telemetria (true) és a képernyő szövegfelismerése egyezett, és a munkamenet a kimondott okkal várt ("the REFramework menu is open and takes keys: close it with Insert") ahelyett, hogy gombot küldött volna.
- NEM igazolt: hogy a figyelmeztetés és a célpontok felé a haladás hiánya tényleg ettől volt, és hogy bezárt overlaynél eltűnik. Ezt a következő futás mutatja meg; ha a hiba visszatér, a munkamenet regresszióként jelzi.

Ez az első valódi, játék közben talált és kijavított hiba. A kitalált hiba nem szerepelt.

## 2026-12-18, a játékos játékának megfigyelése (billentyűk, helyzet, a mod beszéde)
A felhasználó játszott, az ügynök csak olvasott (4 perc, a játékban használt billentyűk lenyomása és felengedése, a helyzet, a mod beszéde). Ebből a kampány első szakasza így néz ki, a mod saját szavaival:
1. A "Door to the north: press F to open it. A cutscene follows" ajtó zárt (az F a "Key items & treasures tab, Empty" listát nyitotta). Nem ez az út: a játékos az ajtó melletti alacsony résen guggolva (E) ment be a házba.
2. A házban asztalon fekvő iratnál és a "Hunter's Lodge Key" felvételénél az F és az Enter kell, a felvétel után a kulcs lap bezárása Escape-pel.
3. "Plank door: press F, then Enter twice to use the Hunter's Lodge Key. Then step right to the handle and press F to open": F, kétszer Enter a kulcs használatához, jobbra lépni a kilincshez, újra F.
4. "Curtain in the basement: press F to push it aside. A cutscene follows": a függöny elhúzása után jelenet jön, amit meg kell várni.

Tanulságok az ügynök számára:
- A mod mondja meg, mit kell tennie ("press F, then Enter twice"...). Az ügynök ezt a beszédet nem olvasta és nem értelmezte, hanem a legközelebbi célponthoz ment. Ez szkriptes viselkedés. A helyes ügynök a mod beszédét és a képernyőt olvassa, és abból dönt.
- A játékos nem tartja lenyomva a W-t: rövid lépésekben nyomja, az N-t pedig a nyíl (kameraforgatás) billentyűvel együtt pár másodpercenként. A follow ezt részben már utánozza (N másodpercenként), a kameraforgatás nyilakkal nem.
- A mod jelzi, hogy egy ajtó vagy függöny után jelenet jön ("A cutscene follows"), tehát előre tudható, mikor kell várni.
- Hiányzó műveletek: Enter (a kulcs használata a kulcslapon), a guggolás ideje a rés alatt (játékos döntése, nem távolság), a kilincshez lépés jobbra.
- A "key turn stopped after N frames" figyelmeztetés a játékos játékában is jelentkezett (07:27:57, 15 fok maradt): a hiba nem csak a tesztből jön, tehát a mod kameraforgatását érinti.
