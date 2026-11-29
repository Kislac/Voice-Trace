# Helyi Whisper benchmark

Ez a benchmarkkönyvtár a `docs/research/benchmark-20261122` útvonalon található. A mérés bemenetei továbbra is a helyi [`recordings/other/auto_download`](../../../recordings/other/auto_download) mappában vannak; a mérés a hangfájlokat és a feliratokat csak olvassa, nem módosítja őket.

A benchmark dokumentációja és nem érzékeny mérési adatai verziózhatók. Az eredménymappa átiratokat és a feliratok szövegét is tartalmazhatja: felvételeket, személyes adatokat és jogosulatlanul terjesztett tartalmakat ne commitolj; megosztás előtt ellenőrizd a jogosultságokat.

## Felfüggesztett mérés: 2026-11-22

Az alkalmazás futtatójával készült, később folytatandó sorozat: `run_20261122_150246`. Felhasználói kérésre le lett állítva. A 30 tervezett kombinációból **18 befejezett eredmény** maradt a `results.json` és `results.csv` fájlban: 13 felirattal pontozott és 5 néma hanghoz tartozó eredmény; mentett sikertelen futás nincs. A futás végén készülő `osszesites.hu.md` és `alignments.txt` ehhez a részfutáshoz még nem készült el.

| Felvétel azonosítója | Mentett modellek | Állapot |
| --- | --- | --- |
| `-XhCwpzPf2w` | tiny, base, small, medium, large-v3 | Pontozva |
| `_FTjZhu2nFo` | tiny, base, small, medium, large-v3 | Néma hang, felirat nélkül; nem pontozható |
| `aILFntN2_uI` | tiny, base, small, medium, large-v3 | Pontozva; zenés anyag |
| `BCU7fFcNuPQ` | tiny, base, small | Pontozva; a medium futás leállításkor félbeszakadt, egy 0 bájtos napló maradt |
| `h1dAxhZYHyI` | nincs | Öt modell hátravan; a hang néma, ezért nem pontozható |
| `W98a8Z-LuJI` | nincs | Öt modell hátravan |

Az `h1dAxhZYHyI` és `_FTjZhu2nFo` MP3-fájl, valamint a hozzájuk tartozó eredeti hangsávok mért csúcsszintje −91 dBFS. A `wnbtqoFfddg` azonosítójú külön felirathoz nincs helyi hangfájl. A néma, már lefutott `_FTjZhu2nFo` anyagnál az alkalmazási futtató is szöveget hozott létre: a normalizált kimeneti szószám tiny: 16, base: 13, small: 369, medium: 533, large-v3: 38. Ezek nem hallható beszéd átiratai, és pontossági mérésként nem értelmezhetők.

A leállítás után mind a 18 mentett kombinációhoz megtaláltuk a TXT-átiratot és a LOG-naplót; duplikált kombináció nincs, a CSV is 18 sort tartalmaz. A korábbi próbamérés `run_20261122_150229/results.json` fájljában 15:06:11-kor rögzített 12 MP3- és VTT-bemenet SHA-256 összege a leállítás utáni ellenőrzéskor mind egyezett. Ez a pillanatkép a fő mérés kezdete után készült, ezért a kezdettől a pillanatképig tartó időszak változatlanságát nem igazolja. A próbamérés metadataadataiban a futtató és DLL-jei, az FFmpeg és a tiny modell akkori ellenőrzőösszege is szerepel; a többi négy modellre nincs indulás előtti mérési pillanatkép.

### Eddig mentett részadatok

A százalékok az adott felirat szavaihoz viszonyított WER-ek; alacsonyabb érték jobb. Ez nem végleges modellrangsor: a felirat nem feltétlenül szó szerinti, a második minta zenés, és az egyik felvételhez két modell még hiányzik. WER 100% fölött is lehet, ha sok a beszúrt többletszó.

| Felvétel | tiny | base | small | medium | large-v3 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `-XhCwpzPf2w` | 76,2% | 61,9% | 33,3% | 19,0% | 9,5% |
| `aILFntN2_uI` | 61,1% | 38,9% | 105,6% | 16,7% | 33,3% |
| `BCU7fFcNuPQ` | 68,3% | 50,7% | 36,6% | nincs kész | nincs kész |

**Folytatás előtt:** a jelenlegi script még **nem tudja folytatni** a megadott mappát; a sima futtatása új, teljes sorozatot kezd. Előbb folytatási módot kell készíteni, amely a meglévő mentett `(felvétel, modell)` kombinációkat kihagyja, a félbeszakadt `BCU7fFcNuPQ / medium` futást újraindítja, és a hiányzó 12 kombinációt futtatja. A meglevő eredményeket a folytatás előtt meg kell őrizni, az esetleges félkész átiratokat nem szabad kész eredménynek tekinteni. Ellenőrizni kell, hogy a futtató, FFmpeg, modellek és bemenetek azonosak-e; ezek ellenőrzőösszege az első futás kezdetén nem lett rögzítve, így a változatlanság utólag nem bizonyítható teljes bizonyossággal. Az esetleges eltérést jelezni kell, és nem szabad különböző futásokat észrevétlenül egyesíteni. Teljes befejezés után kell a referencia- és modell-ellenőrzőösszegeket vizsgálni, az összesítőt és szószintű illesztést elkészíteni.

## Módszer és futtatás

A futtatáshoz Python, a `jiwer` és `webvtt-py` csomagok és a Voice Trace által letöltött Windows x64 Whisper- és FFmpeg-futtatók szükségesek. A script az alkalmazás által használt, `1.9.5` verziót jelentő CPU-s whisper.cpp futtatót és a Voice Trace modellkönyvtárát használja. Az eredményt új, időbélyeges almappába írja. A korábbi, `1.9.5-dev` binárissal indított `run_20261122_143627` részfutás 28 mentett eredménnyel külön mappában megmaradt, de nem keverjük az alkalmazási futtató eredményeivel:

**Áthelyezés utáni teendő:** a mérőprogram jelenleg még a régi elhelyezéshez viszonyítva keresi az `auto_download` mappát. Az alábbi parancsok futtatása vagy a mérés folytatása előtt a program bemeneti útvonalát külön javítani kell; az áthelyezés a korábbi naplók és metaadatok történeti útvonalait nem változtatta meg.

```powershell
py -m pip install jiwer webvtt-py
py .\run_benchmark.py --self-test
py .\run_benchmark.py
py .\run_benchmark.py --rescore .\run_ÉÉÉÉHHNN_ÓÓPPMM
```

A teljes futás végén a program ellenőrzi a modellfájlok SHA-1 összegét, és elkészíti az `osszesites.hu.md` fájlt. Az utolsó parancs a meglévő átiratokat nem futtatja újra: az aktuális normalizálással újraszámolja a pontszámokat és frissíti az összesítőt. A `results.json` és `results.csv` a részletes, fájlonkénti és modellenkénti értékeket, az `alignments.txt` a normalizált feliratok és átiratok szószintű összehasonlítását, az egyéb TXT-fájlok az átiratokat, a LOG-fájlok a futtató naplóit tartalmazzák.

A mérés kifejezetten magyar nyelvet ad meg a Whispernek; nem méri az automatikus nyelvfelismerést. A WER a felirat és az átirat közötti szóhibaarány, a CER a karakterhibaarány; egyik sem bizonyítja az élő beszédhez viszonyított pontosságot. Az írásjeleket, a kis- és nagybetűk különbségét és a jelölt zenét kihagyja, de a számok eltérő írásmódja, a nem szó szerinti felirat, az ének vagy a feliratban szereplő, hang nélkül megjelenített szöveg továbbra is növelheti a hibaarányt. A néma hangok és a hiányzó feliratok nem szerepelnek a pontozott átlagban.

A futásidők a konkrét gépre, az adott időpont terhelésére és a négy alapértelmezett CPU-szálra vonatkoznak; a konverzió idejét nem tartalmazzák. A különböző felvételekhez kapott eredmények eltérhetnek.