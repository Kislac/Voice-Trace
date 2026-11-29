# Whisper benchmark: felfüggesztett mérés

**Állapot:** felhasználói kérésre leállítva, 2026-11-22. A benchmarkfolyamatok nem futnak. A végleges összehasonlítás még nem készült el.

## Mérés

- A helyi mintákból hat MP3-hanghoz az öt jelenlegi Whisper-modellt terveztük futtatni: összesen 30 kombináció. A különböző médiaformátumok azonos videóhoz tartozó példányait nem számoltuk új mintának.
- Négy hang rendelkezik összehasonlításra alkalmas, nem néma hanggal és magyar WebVTT-felirattal. Két hang néma; az egyikhez felirat sincs. Egy további felirathoz nincs helyi hang. A néma és referencia nélküli anyagok nem részei a pontossági átlagnak.
- Az alkalmazás által letöltött Windows x64 `whisper.cpp 1.9.5` futtatót és FFmpeg 9.0.2 essentials buildet használjuk, CPU-n, négy szállal. A gép Intel Core i9-14900K; a kezelt futtató Alder Lake CPU-backendet töltött be.
- Minden hangból ideiglenes, 16 kHz-es monó WAV készül. A Whisper a magyar nyelvet kifejezetten megkapja (`-l hu`); ez a mérés nem vizsgálja az automatikus nyelvfelismerést. A mért idő csak a Whisper-folyamatra vonatkozik, nem tartalmazza a konverziót és az alkalmazás modell-ellenőrzését.
- A referencia és az átirat Unicode-normalizálást és kisbetűsítést kap; az írásjeleket és a jelölt zenét kihagyjuk. A `webvtt-py` kezeli a feliratokat, a `jiwer` számolja a szó- és karakterhibaarányt. Python 3.14.0, `webvtt-py` 0.8.0 és `jiwer` 4.0.0 volt használatban.
- A WER a felirathoz viszonyít, nem ember által ellenőrzött szó szerinti átirathoz. Az ének, a nem szó szerinti vagy hiányos felirat, a számok eltérő írásmódja és a hallható beszéd nélküli feliratszöveg torzíthatja. Az összesített WER referenciaszavakkal súlyozott; a futásidők egyetlen sorozatból származnak, más folyamatok is terhelték a gépet.

## Mentett állapot

Az alkalmazás saját futtatójával indított helyi sorozatból **18/30** eredmény mentődött: 13 pontozott, öt néma hanghoz tartozó; mentett sikertelen mérés nincs. A következő kombináció közben történt a leállítás. A már lefutott mérési eredményeket megőriztük, nem tekintjük a részleges sorozatot végső rangsornak.

Ellenőrzéskor mind a 18 eredményhez megvolt a TXT és LOG állomány, duplikált kombináció nem volt, a CSV is 18 adatsort tartalmazott. A leállított kombinációnál 0 bájtos napló maradt, ez nem befejezett eredmény. A fő mérés kezdete után, 15:06:11-kor készült próbamérési pillanatkép mind a 12 hang- és feliratfájl SHA-256 összegét tartalmazza; ezek a leállítás után mind egyeztek. Ez nem igazolja az állományok változatlanságát a mérés kezdetétől a pillanatképig.

A megőrzött részletek, felvétel- és modellenkénti állapot, félbeszakadt kombináció, futtatók pontos helye, átiratok és a mérőprogram a `docs/research/benchmark-20261122` könyvtárban találhatók. Lásd a [benchmark-útmutatót](benchmark-20261122/README.hu.md). A benchmark dokumentációja és nem érzékeny mérési adatai verziózhatók; a személyes adatokat vagy jogosulatlanul terjesztett szövegeket tartalmazó fájlok nem kerülhetnek a repositoryba.

A már befejezett, gyakorlatilag néma minta csúcsszintje az MP3-ban és a megőrzött eredeti hangsávban is −91 dBFS volt. Az alkalmazási futtató ennek ellenére mind az öt modellel szöveget generált; a normalizált kimenetek 13–533 szót tartalmaztak. Ez hibás kimenet kockázatára hívja fel a figyelmet, de nem pontozható beszédátírásként.

Korábban a helyi `1.9.5-dev` Whisper binárissal is indult egy 28 eredményt tartalmazó részfutás. Ezt külön megőriztük, de az alkalmazás `1.9.5` futtatójával készült mérésekhez nem keverjük. A binárisok különböznek; az aktuális forráscheckout commitja nem bizonyítja, hogy a fejlesztői bináris abból készült.

Az alapértelmezett beszédnyelv főablakbeli választója közben megerősítést és megszakítást támogató párbeszédablakra változott. A kapcsolódó widgettesztek és a Windows release build sikeresek; az alkalmazás hot reloaddal frissült.

## Folytatás

1. A mentett eredmények megőrzése mellett implementálni kell a folytatást: a sikeres, már rögzített `(felvétel, modell)` párokat ki kell hagyni, a félbeszakadt párt újra kell futtatni, majd a 12 hiányzó kombinációt befejezni. A jelenlegi script alapértelmezett futtatása **új teljes sorozatot indít**, nem folytatja a részfutást.
2. A mérőprogram bemeneti útvonalát az áthelyezés után javítani kell: a felvételek továbbra is a `recordings/other/auto_download` könyvtárban vannak. Ezután egyeztetni kell a modelleket, a futtatókat, a bemeneteket és a mérési paramétereket. Az első futás kezdetén ellenőrzőösszegek nem készültek, ezért az állományok közbeni változatlansága utólag nem igazolható teljes bizonyossággal. Eltérést dokumentálni kell; nem szabad eltérő mérési sorozatokat jelzés nélkül összevonni.
3. Teljes futás után el kell készíteni a helyi összesítőt és a szószintű illesztést, ellenőrizni a mentett kombinációkat és az ellenőrzőösszegeket, majd a modellenkénti és felvételenkénti eredményeket a fenti korlátokkal értelmezni.