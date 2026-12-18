# Tesztrendszer: használati útmutató

Fejlesztői útmutató; önkéntes tesztelőknek a TESTER_GUIDE.hu.md szól. A részletes leírás: architecture.hu.md.

## Mire jó

A mod játékbeli működésének ellenőrzése: a tesztrendszer megfigyeli a játékot, korlátozott, naplózott billentyűket küld, és jelentést ír. Két használata van: funkcionális tesztek (forgatókönyvek) és önálló felfedezés. Amit nem lát (például hogy az NVDA kimondott-e valamit), azt "nem igazolt"-nak jelöli, sosem sikeresnek.

## Biztonsági szabályok

- Alapból minden kikapcsolt. A játékban a Backspace menü Other kategóriájában a Test bridge a megfigyeléshez kell, a Test input a bevitelhez. A Test input minden játékmenetben kikapcsolva indul.
- Vészleállítás mindig: numerikus Delete. Az őrprogram (külön folyamat) ettől, a szívverés elmaradásától, a játék eltűnésétől vagy 10 másodpercnél hosszabb gombtartástól is felenged mindent.
- Bevitel csak előtérben lévő játéknál, az őr élő szívverésével, és csak az engedélyezőlistáról (mozgás, fordulás, néhány gomb). Fizikai WASD, Szóköz, Escape vagy nyíl megnyomása leállítja.
- Játék közben soha nem megy ki tetszőleges parancs vagy Lua-kód; a mentéseidet a rendszer nem írja. Fontosabb futtatás előtt készíts mentésmásolatot.
- A játékból semmit nem lehet futtatni; a kommunikáció csak helyi fájlokon át megy.

## Előkészület

1. scripts\deploy.ps1 (zárt játéknál, vagy a lua-k újratöltődnek).
2. A játékban: Backspace, Other, Test bridge be. Bevitelhez Test input is be.
3. Ellenfélmentes, biztonságos hely, zárt menü.

## Parancsok (python tools/qa/qa.py ...)

- plan: mi futna, és kész-e a helyzet. Nem küld bevitelt.
- run [ID ...] [--allow-walk] [--repro N]: forgatókönyvek, összevetés az előzményekkel, a bukók ismétlése.
- regress: minden forgatókönyv, a bukók kétszer ismételve; a regressziót külön jelzi.
- explore --allow-walk: önálló felfedezés a közeli célpontok között.
- report: haladás és nyitott hibák.
- defects: hibajelentések (szöveg és JSON) a kért formában.
- resolve ISSUE-ID "megjegyzés": hibajegy lezárása.

Külön: python tools/qa/exploratory.py --allow-input [--seed N] [--steps 20] [--replay jelentés.json]: magból ismételhető felfedező tesztelés biztonságos bevitelekkel.

Kilépési kód: 0 rendben, 1 új hiba vagy regresszió, 2 nincs kapcsolat vagy nem készen.

## Jelentések

A build/qa-reports mappában: *-run.json (futás), explore-*.json, exploratory-*.json, defects-*.json és history.json (az összes futás és hibajegy). A forgatókönyvek eredménye: pass, fail, not_verified, not_run, error. A hibajegy besorolása: Megerősített (ismétléskor is bukik), Valószínű (egyszer látott), Megerősítetlen megfigyelés, Lehetséges kockázat, Hiányzó funkció. Reprodukálást csak a rögzítettből ad; javaslatot nem talál ki.

## Ellenőrzés fejlesztéskor

powershell scripts\check.ps1: fordítás, Lua-szintaxis, a Lua tesztek, az őr tesztjei és a Python tesztek kitalált játékkal. Zöld nélkül nincs telepítés vagy commit. A zöld ellenőrzés nem jelent játékbeli igazolást: azt a "Futás közben igazolva" rész sorolja fel.

## Ismert korlátok

- A beszéd bizonyítéka csak a mod kérése; az NVDA kimondását a felhasználó igazolja.
- A fejezetszám és Ashley nem figyelhető meg.
- A mod önműködő részei (automata felvétel, QTE, célzássegéd) is küldhetnek billentyűt, és teszt közben összekeveredhetnek vele.
- A harc, a QTE és Ashley forgatókönyvei hiányoznak; ehhez ellenfél és a te jelenléted kell.
