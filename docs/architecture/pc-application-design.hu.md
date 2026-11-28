# PC-s alkalmazás: első tervezési vázlat

**Célplatformok:** Windows és Linux; a macOS későbbi portját az architektúra vegye figyelembe.  
**Első használati cél:** a [Windows első körös követelményeiben](../../requirements/requirements-v0.7.hu.md#az-első-windows-alkalmazás-elkészülési-határa) meghatározott rögzítési, importálási, átírási és összefoglalási munkafolyamat.\
**Státusz:** Windows Flutter-alkalmazás helyi importtal, mappahivatkozásokkal, modellkezeléssel és kézi offline Whisper-átírással; az alábbiak tervezett célok, nem mind megvalósult funkciók.

## 1. Első PC-s munkafolyamat

1. A felhasználó kézzel vagy hangaktiválással rögzít, illetve egy vagy több meglévő hangfájlt választ ki vagy húz be az alkalmazásba.
2. Az alkalmazás ellenőrzi a fájlokat, kiolvassa az alap-metaadatokat, és megőrzi az eredeti fájlt változatlanul.
3. A fájlok felvételekként megjelennek a könyvtárban; a felhasználó feldolgozási motort választhat, vagy használhatja az előre beállított alapértelmezettet.
4. Minden offline vagy online átírás önálló, állapotkövetett feladat. A köteg feldolgozása és a két mód párhuzamos működése nem állhat le egyetlen fájl hibája miatt; az online adatküldés és költség kapui még tisztázandók.
5. Az eredmény új átiratverzióként mentődik, az engine/model azonosítójával, verziójával, nyelvével és időbélyegeivel.
6. A felhasználó lejátszhatja a hangot, a szegmensekből a megfelelő időpontra ugorhat, javíthatja a szöveget, megtekintheti a korábbi verziókat, kereshet az átiratokban és összefoglalót készíthet egy kiválasztott átiratverzióból.

A rögzítés, a hangaktiválás, az élő átírás, az online STT és az összefoglaló az első Windows-kör része. A felhőszinkronizáció továbbra is nyitott, nem előfeltétel. Az összefoglalás konkrét offline/online módja és a hangaktiválás részletes szabályai nincsenek lezárva.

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

A jelenlegi egyedi fájlimport listája futás közbeni állapot; a mappahivatkozások és a szöveges átiratverziók SQLite-ban megmaradnak. A Windowsos Whisper-átírás kézzel indítható. Az átiratok még nem tartalmaznak időbélyeges szegmenseket, és a kapcsolat jelenleg a fájl útvonalától függ; ez nem teljesíti az első körös archívumkövetelményt.

## 4. Eredeti hang és feldolgozott példányok

- Az eredeti fájl legyen változatlan forrás; STT előtt csak átmeneti dekódolt/normalizált példány készülhet.
- A feladatok és az átiratok stabil felvételazonosítóhoz kapcsolódjanak, ne fájlnévhez vagy pusztán útvonalhoz, és soha ne írják felül a hangot. Külső átnevezés vagy áthelyezés után bizonytalan egyezésből ne keletkezzen téves kapcsolat.
- A saját rögzítéseknek legyen alapértelmezett helyi célmappájuk, beállítható helyük, dátum/óra szerinti almappázásuk és fájlnévmintájuk; az alapértékek és a névütközés szabályai nyitottak.
- Importálás közben az alkalmazás jelezze az olvashatatlan vagy nem támogatott formátumot, és izolálja a hibát az adott fájlra.
- Ne tároljon felvételt vagy személyes tesztadatot a Git-repositoryban.

A [0002-es ADR](../decisions/0002-local-archive-storage.hu.md) alapján az importált hang helyben marad, az archívum útvonalhivatkozást tárol. A stabil azonosítás és a külsőleg áthelyezett vagy eltűnt fájl újracsatolásának módja, valamint a katalógus és a hangfájlok együttes mentési folyamata még kidolgozandó.

## 5. Hibatűrés és kötegelt feldolgozás

- Egy feladat hibája ne állítsa le a teljes sort.
- Minden feladat kapjon önálló állapotot és diagnosztikai hibát.
- Modellbetöltési hiba, nem támogatott audio, kevés szabad tárhely és megszakított folyamat külön kezelendő.
- Az újrapróbálás ne készítsen észrevétlenül duplikált vagy felülírt átiratot.
- A kötegben offline és online munkák párhuzamosan is futhassanak. A sorrend, a párhuzamosság korlátai, a sorba állítás és az újrapróbálás alapértelmezései még tesztet és döntést igényelnek.

## 6. Első használható Windows-változat ellenőrzési feltételei

- Több audiofájl behozható fájlválasztóval és drag and drop-pal.
- Kézi és hangaktivált rögzítés biztonságosan ment; váratlan leállás után az addig megőrzött hang helyreállítható és lejátszható.
- Az eredeti importált fájl bitazonosan megmarad; átnevezése nem szakítja el észrevétlenül az átirattól.
- A felhasználó választhat telepített offline modellt, vagy láthatóan letölthet egy katalógusból.
- Egy külső API is használható engedélyezett online átíráshoz; több fájl feldolgozása és az offline/online párhuzamos futás során egy fájl hibája nem állítja le a többit.
- A feladatok állapota alkalmazás-újraindítás után is megmarad.
- A képességekkel összhangban rögzítés közben offline, online vagy mindkét módon elérhető élő átírás; az átírás hibája nem szakítja meg a rögzítést.
- Az átirat és a motor/modell metaadata külön verzióként mentődik; az időbélyeges szegmensek hangra ugorhatók, a beszélő csak rendelkezésre álló adatként jelenik meg.
- Egy kiválasztott átiratverzióból összefoglaló készülhet; a katalógus és a hangok együtt menthetők és visszaállíthatók.

## 7. A további megvalósítás előtt tisztázandó PC-s döntések

- A stabil felvételazonosítás, külső áthelyezés felismerése, újracsatolás és közös mentési folyamat részletei.
- Windows/Linux csomagolás és frissítési mód.
- Natív audio- és fájlhozzáférési adapterek, illetve a Windows/Linux/macOS pluginképességek megosztása.
- A Windowsos whisper.cpp referencia-integráció után további offline motorok és modellek; jelöltek a [modell-összefoglalóban](../research/free-stt-models.hu.md).
- A támogatott importformátumok végleges listája és a dekódolási/normalizálási réteg.
- A külső STT minőségi kiválasztása, online adatküldés jóváhagyása és költségvédelme.
- Hangaktiválás, élő feldolgozás és összefoglalás részletszabályai; a funkciók első Windows-körös célok, nem későbbi opcionális bővítések.

A pontos technológiai döntéseket ne tekintsük a jelen tervből automatikusan elfogadottnak.
