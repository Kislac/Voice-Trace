# PC-s alkalmazás: első tervezési vázlat

**Célplatformok:** Windows és Linux; a macOS későbbi portját az architektúra vegye figyelembe.  
**Első használati cél:** meglévő hangfájlok importálása és átírása letölthető offline STT-modellekkel.  
**Státusz:** Flutter/Dart desktop scaffold elkészült; az alábbiak a következő viselkedési és felelősségi célokat írják le.

## 1. Első PC-s munkafolyamat

1. A felhasználó egy vagy több hangfájlt választ ki, vagy behúzza azokat az alkalmazásba.
2. Az alkalmazás ellenőrzi a fájlokat, kiolvassa az alap-metaadatokat, és megőrzi az eredeti fájlt változatlanul.
3. A fájlok felvételekként megjelennek a könyvtárban; a felhasználó feldolgozási motort választhat, vagy használhatja az előre beállított alapértelmezettet.
4. Minden átírás önálló, állapotkövetett feladat a sorban. Egy fájl hibája nem állítja le a többi feldolgozását.
5. Az eredmény új átiratverzióként mentődik, az engine/model azonosítójával, verziójával, nyelvével és időbélyegeivel.
6. A felhasználó lejátszhatja a hangot, javíthatja a szöveget, megtekintheti a korábbi verziókat, és kereshet az archívum átirataiban.

A felvétel közbeni rögzítés, a felhőszinkronizáció, a generatív összefoglalók és az online STT nem szükségesek ahhoz, hogy az első importálási-átírási folyamat használható legyen. Ezek későbbi, külön engedélyezett bővítések; a meglévő követelményalapokat nem törlik.

## 2. Ablak és nézetek

### Könyvtár

- Bal oldalt: Könyvtár, Feldolgozási sor, Modellek és Beállítások.
- Fő területen: táblázatos felvétellista címmel/fájlnévvel, dátummal, időtartammal, nyelvvel és feldolgozási állapottal.
- Felső parancsok: fájlimportálás, többfájlos drag and drop, átírás indítása.
- Szűrés és teljes szöveges keresés a felvételek átirataiban.

### Felvételrészlet

- Lejátszó, idővonal és az eredeti hangfájl metaadatai.
- Átirat mondatonként, időbélyeggel; egy mondatra kattintva a lejátszás oda ugrik.
- Átiratverzió-választó és szerkesztési előzmények.
- Látható motor/modell információ és feldolgozási hiba.

### Feldolgozási sor

- Várakozik, folyamatban, kész, hibás, megszakítva állapotok.
- Motor/modell és nyelv feladatonként látható.
- Újrapróbálás vagy másik motor választása csak felhasználói művelettel, hacsak a felhasználó külön nem engedélyez automatikus váltást.
- Az alkalmazás újraindítása után a feladat és az eredeti hang állapota helyreállítható legyen.

### Modellkezelő

- Letölthető hivatalos modellkatalógus és telepített modellek listája.
- Modellnév/verzió, letöltési méret, licenc, nyelvek, támogatott futtatókörnyezet és becsült erőforrásigény.
- Letöltés, integritás-ellenőrzés, eltávolítás és kompatibilitási állapot.
- Saját modellfájl hozzáadása csak támogatott formátum/futtatókörnyezet esetén.

## 3. Kódfelelősségek a tervezett struktúrában

```text
apps/desktop/
  Flutter desktop app, nézetek, navigáció, desktop belépési pontok

packages/domain/
  Recording, TranscriptVersion, TranscriptionJob, Engine és Model fogalmak

packages/application/
  Import, queue, transcribe, retry, edit-transcript és search use case-ek

packages/contracts/
  Audio decoder, local archive, STT engine, model catalog és credential store portok

packages/adapters/
  Windows/Linux fájl- és folyamat-integrációk, dekódolás, helyi adatbázis/fájltárolás,
  valamint az egyes STT-runtime adapterek

packages/model-catalog/
  Ellenőrzött modell-metaadatok; modellbinárisok nem kerülnek a repositoryba

packages/ui/
  Csak valóban újrahasznosítható megosztott vezérlők
```

A `domain` és az `application` ne függjön Windows-, Linux- vagy későbbi macOS-API-tól. Az alkalmazásréteg képességleírást kérdezzen le az STT-adaptertől; ne feltételezze, hogy minden modell streaminget, diarizációt vagy mondatszintű időbélyeget ad.

A platformkötött kód a capability-adapterek platformváltozataiba kerüljön. A mobilalkalmazás később ugyanazokat a domain- és alkalmazási szerződéseket használhatja, miközben saját mikrofon-, háttérfeladat-, fájl- és titoktárolási adaptereket ad hozzá.

A jelenlegi importlista csak futás közbeni állapot: app újraindításakor kiürül, és még nincs STT-feldolgozás. Ez szándékos kezdő lépés, nem teljes archívumfunkció.

## 4. Eredeti hang és feldolgozott példányok

- Az eredeti fájl legyen változatlan forrás; STT előtt csak átmeneti dekódolt/normalizált példány készülhet.
- A feladatok és az átiratok az eredeti felvételhez kapcsolódjanak, de soha ne írják felül a hangot.
- Importálás közben az alkalmazás jelezze az olvashatatlan vagy nem támogatott formátumot, és izolálja a hibát az adott fájlra.
- Ne tároljon felvételt vagy személyes tesztadatot a Git-repositoryban.

**Nyitott döntés:** importáláskor az alkalmazás másolja-e az eredetit a saját archívumába, vagy alapértelmezésben a külső fájl helyére hivatkozzon. A másolás biztonságosabb az áthelyezés/törlés ellen, a hivatkozás kevesebb tárhelyet igényel; a választást adatvesztési és hordozhatósági próbával kell meghozni.

## 5. Hibatűrés és kötegelt feldolgozás

- Egy feladat hibája ne állítsa le a teljes sort.
- Minden feladat kapjon önálló állapotot és diagnosztikai hibát.
- Modellbetöltési hiba, nem támogatott audio, kevés szabad tárhely és megszakított folyamat külön kezelendő.
- Az újrapróbálás ne készítsen észrevétlenül duplikált vagy felülírt átiratot.
- A köteg feldolgozási sorrendje és párhuzamossága legyen konfigurálható, de alapértelmezés csak teszt után választható.

## 6. Első használható PC-s változat ellenőrzési feltételei

- Több audiofájl behozható fájlválasztóval és drag and drop-pal.
- Az eredeti fájl bitazonosan megmarad, és az alkalmazás képes lejátszani.
- A felhasználó választhat telepített offline modellt, vagy láthatóan letölthet egy katalógusból.
- Több fájl feldolgozása során egyetlen fájl hibája nem állítja le a többit.
- A feladatok állapota alkalmazás-újraindítás után is megmarad.
- Az átirat és a motor/modell metaadata külön verzióként mentődik; a korábbi eredmény visszanézhető.
- A magyar tesztfájl átirata a hang idővonalán megnyitható és lejátszható.

## 7. A további megvalósítás előtt tisztázandó PC-s döntések

- Tartós metaadat-adatbázis, hangfájlok alkalmazásarchívumba másolása vagy külső útvonalra hivatkozása.
- Windows/Linux csomagolás és frissítési mód.
- Natív audio- és fájlhozzáférési adapterek, illetve a Windows/Linux/macOS pluginképességek megosztása.
- Első offline modell és futtatókörnyezet; javasolt összehasonlító jelöltek a [modell-összefoglalóban](../research/free-stt-models.hu.md).
- A támogatott importformátumok végleges listája és a dekódolási/normalizálási réteg.
- Fizetős OpenAI STT későbbi bekapcsolásának költség- és adatküldési jóváhagyása.
- PC-s mikrofonos felvétel az importközpontú első használható verzió része legyen-e, vagy külön vertikális lépés.

A pontos technológiai döntéseket ne tekintsük a jelen tervből automatikusan elfogadottnak.
