# PC-s alkalmazás: első tervezési vázlat

**Aktív fejlesztési platform:** Windows; a Linux és a macOS későbbi lehetőségét az architektúra vegye figyelembe.

**Első használati cél:** a [Windows első körös követelményeiben](../../requirements/requirements-v0.7.hu.md#az-első-windows-alkalmazás-elkészülési-határa) meghatározott rögzítési, importálási, átírási és összefoglalási munkafolyamat.
**Státusz:** a Windows-alkalmazásban a fájl- és mappakezelés, az offline átírás és a lejátszás egy része elkészült; a rögzítés, az online STT és az összefoglalás további cél. Az alábbiak tervezett viselkedést és felelősségeket is leírnak, nem mind megvalósult funkciók.

## 1. Első PC-s munkafolyamat

1. A felhasználó kézzel vagy hangaktiválással rögzít, illetve a közös hozzáadási műveletből hangfájlokat vagy mappát választ; a fájlok behúzása továbbra is követelmény.
2. Az alkalmazás az eredeti fájlok helyére hivatkozik, ellenőrzi a hozzáférést és megőrzi a forrásokat változatlanul. A teljes mappák almappái is felfedezhetők; egyedi fájlnál a szülőmappa más fájljai nem kerülnek automatikusan a könyvtárba.
3. A felhasználó mappát böngész, a közvetlen vagy rekurzív lista fájljaiból választ, vagy közvetlenül egy mappahatókört jelöl ki átírásra vagy exportra.
4. A köteghez egyszer választ modellt és nyelvet. Minden átírás önálló, állapotkövetett feladat a tartós sorban. Egy fájl hibája nem állítja le a többit; az online adatküldés és költség kapui még tisztázandók.
5. Az eredmény új átiratverzióként mentődik a rendelkezésre álló motor-, modell- és nyelvi metaadatokkal, valamint a ténylegesen rendelkezésre álló időzítéssel.
6. A felhasználó lejátszhatja a hangot, időzített szegmensekből a megfelelő időpontra ugorhat, és exportálhatja a korábbi átiratverziókat. Az átiratjavítás, a teljes archívumra kiterjedő keresés és az összefoglalás további követelmény.

A rögzítés, a hangaktiválás, az élő átírás, az online STT és az összefoglaló az első Windows-kör része. A felhőszinkronizáció továbbra is nyitott, nem előfeltétel. Az összefoglalás konkrét offline/online módja és a hangaktiválás részletes szabályai nincsenek lezárva.

## 2. Ablak és nézetek

### Könyvtár

- Bal oldalt húzással átméretezhető, kibontható mappafa; a teljesként hozzáadott mappákat és a csak egyedi fájlokat tartalmazó szülőmappákat a könyvtár eltérő tagságként kezeli.
- Fő területen a kiválasztott mappa hangfájljai és a közvetlen/rekurzív megjelenítést szabályozó jelölőnégyzet. Rekurzív listában relatív mappa is látszik; a lista több fájl kijelölését támogatja.
- Felső parancsok: egységes hozzáadási menü fájl- vagy mappaválasztással, átírás és export; a többfájlos drag and drop továbbra is követelmény.
- A mappára vonatkozó átírás és export hatóköre külön, kifejezetten közvetlen vagy rekurzív; nem függ észrevétlenül a listanézet kapcsolójától.
- Szűrés és teljes szöveges keresés a felvételek átirataiban.

### Felvételrészlet

- Lejátszó, idővonal, hullámforma és az eredeti hangfájl metaadatai. A hullámforma háttérben készül, hibája nem rejti el a működő lejátszót.
- Ténylegesen időzített átiratnál szegmenskiemelés és szövegről a megfelelő hangrészhez ugrás. A mondatonkénti időzítés külön követelmény, amelyet nem teljesít automatikusan bármilyen STT-szegmentálás.
- Átiratverzió-választó és szerkesztési előzmények.
- Látható motor/modell információ és feldolgozási hiba.

### Feldolgozási sor

- Várakozik, folyamatban, kész, hibás, megszakítva állapotok.
- Motor/modell és nyelv feladatonként látható.
- Újrapróbálás vagy másik motor választása csak felhasználói művelettel, hacsak a felhasználó külön nem engedélyez automatikus váltást.
- Az alkalmazás újraindítása után a sor megmarad, folytatása a felhasználó döntése. A megszakadt aktív fájl újra az elejétől indul, a már sikeresen mentett feladat nem hoz létre ismét átiratot.

### Átiratexport

- Egyedi, kijelölt vagy mappahatókörű export TXT, JSON, valamint tényleges időzítés esetén SRT és VTT formátumban. Több fájlnál a relatív mappaszerkezet megőrzendő.
- A legfrissebb verzió az alapértelmezés, de minden verzió és fájlonkénti verzióválasztás is rendelkezésre áll.
- A JSON dokumentált, verziózott gépi adatformátum; a szöveg és a rendelkezésre álló szegmensek, időzítések, beszélőazonosítók és átirat-metaadatok kerülnek bele. Hiányzó adatot nem pótolunk kitalált értékkel; teljes helyi útvonal alapértelmezésben nem exportálandó.
- A meglévő célfájlnál a felhasználó választhat kihagyást, átnevezést vagy felülírást. Az időzítés nélküli SRT/VTT tételeket és az egyéb sikertelen tételeket az alkalmazás előzetesen, illetve az eredményösszesítésben jelzi; teljes sikertelenség nem jelenhet meg sikeres exportként.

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
  Könyvtárkezelés, queue, transcribe, retry, export, edit-transcript és search use case-ek

packages/contracts/
  Fájlhozzáférés, audio decoder/lejátszó, local archive, STT engine,
  export, model catalog és credential store portok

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

### Jelenlegi állapot és tervezési következmények

- A SQLite-katalógus mappa- és egyedi fájlhivatkozásokat, átiratverziókat és kötegelt átírási feladatokat tartalmaz. Az alkalmazás a teljes mappákat rekurzívan és időszakosan újraolvassa, az egyedi fájlok szülőmappáinak más fájljait nem veszi fel automatikusan.
- A felvétel és az átirat kapcsolata jelenleg az útvonaltól függ; a stabil felvételazonosítás és a külső áthelyezés utáni újracsatolás még kidolgozandó.
- A Whisper-adapter az egyszerű szöveg mellett a modell JSON-kimenetéből szegmensenkénti kezdő- és végidőt ment. Ezek a hanghoz viszonyított ezredmásodpercek; a régi, időzítés nélküli átiratok megmaradnak. A létrehozási idő továbbra sem lejátszási időbélyeg.
- A fájlböngésző, a többes kijelölés, a tartós soros kötegelt átírás, a szegmensidők tárolása és az átiratverziók exportja elkészült. A kijelölt fájlok és a közvetlen vagy rekurzív mappahatókör exportjánál a legfrissebb, az összes vagy fájlonként választott verzió exportálható. A mappaexport a kijelölt mappához, a fájlkijelölés köteten belül a közös szülőhöz képest őrzi meg az almappákat; több kötet külön gyökérmappát kap. Az eredmény fájlonként és verziónként jelzi a kihagyásokat és hibákat. A TXT/JSON mellett időzített átiratnál SRT/VTT választható; az ütközések külön kezelhetők.
- A Windows-lejátszó első változata a `media_kit` libmpv audio backendjét használja. A külön FFmpeg-folyamat korlátozott számú csúcsértékkel készíti a hullámformát; hibája nem akadályozza a lejátszást. Időzített átiratnál a lejátszó kiemeli az aktuális modellszegmenst és szövegre kattintva oda ugrik; az időzítés nélküli verzió csak szövegként jelenik meg. A mondatszintű követelmény teljesülése nem igazolt. A modellfüggetlen STT-szerződés képességleírása még kidolgozandó.
- Az egyedi JSON-export UTF-8 és `schema_version: 1` verziójú; pontos mezőit az [asztali alkalmazás leírása](../../apps/desktop/README.md#json-export-schema) tartalmazza. A beszélőazonosítók jelenleg nem tároltak. A kötegelt export sémája és elnevezése további tervezést igényel.
- A mappa- és egyedifájl-hivatkozásokat, a sor állapotait és az átiratverzióhoz tartozó opcionális szegmenseket a helyi katalógus tartósan kezelje. A séma migrációja őrizze meg a régi szöveges verziókat; az időzítés nélküli állapot maradjon megkülönböztethető.
- A sor feladatának sikeres lezárása és az új átirat mentése összehangoltan történjen, hogy megszakítás után se vesszen el az eredmény, és a folytatás ne készítsen belőle újabb, nem kért verziót.
- Az átfedő gyökerek és egyedi fájlok ugyanarra a felvételre mutathatnak; a tagságot és az azonosságot külön kell kezelni. A platformfüggő útvonal-azonosság, linkek és csatolási pontok szabályait ellenőrizni kell; ciklusos bejárás nem megengedett.
- A nagy fájlfák feltérképezése és a hullámforma előállítása ne blokkolja a felületet. A nem hozzáférhető részekről és egyedi hibákról a felhasználó kapjon tájékoztatást.

## 4. Eredeti hang és feldolgozott példányok

- Az eredeti fájl legyen változatlan forrás; STT előtt csak átmeneti dekódolt/normalizált példány készülhet.
- A feladatok és az átiratok stabil felvételazonosítóhoz kapcsolódjanak, ne fájlnévhez vagy pusztán útvonalhoz, és soha ne írják felül a hangot. Külső átnevezés vagy áthelyezés után bizonytalan egyezésből ne keletkezzen téves kapcsolat.
- A saját rögzítéseknek legyen alapértelmezett helyi célmappájuk, beállítható helyük, dátum/óra szerinti almappázásuk és fájlnévmintájuk; az alapértékek és a névütközés szabályai nyitottak.
- Importálás közben az alkalmazás jelezze az olvashatatlan vagy nem támogatott formátumot, és izolálja a hibát az adott fájlra.
- Ne tároljon felvételt vagy személyes tesztadatot a Git-repositoryban.

A [0002-es ADR](../decisions/0002-local-archive-storage.hu.md) alapján az importált hang helyben marad, az archívum útvonalhivatkozást tárol. A stabil azonosítás, az áthelyezett vagy törölt források újracsatolása és a katalógus és hangfájlok együttes mentése még kidolgozandó.

## 5. Hibatűrés és kötegelt feldolgozás

- Egy feladat hibája ne állítsa le a teljes sort.
- Minden feladat kapjon önálló állapotot és diagnosztikai hibát.
- Modellbetöltési hiba, nem támogatott audio, kevés szabad tárhely és megszakított folyamat külön kezelendő.
- Az újrapróbálás ne készítsen észrevétlenül duplikált vagy felülírt átiratot.
- A jelenleg jóváhagyott köteg fájljai sorban dolgozódjanak fel; további konfigurálhatóság külön döntést igényel.
- A későbbi offline és online munkák párhuzamos működésének korlátai és az újrapróbálás alapértelmezései további döntést igényelnek.

## 6. Első használható Windows-változat ellenőrzési feltételei

- Több audiofájl behozható fájlválasztóval és drag and drop-pal; a mappafa, az egyedi fájlok és a rekurzív listázás a jóváhagyott hatókörök szerint működnek újraindítás után is.
- Kézi és hangaktivált rögzítés biztonságosan ment; váratlan leállás után az addig megőrzött hang helyreállítható és lejátszható.
- Az eredeti fájl bitazonosan megmarad, és az alkalmazás képes lejátszani.
- A felhasználó választhat telepített offline modellt, vagy láthatóan letölthet egy katalógusból.
- Több fájl feldolgozása során egyetlen fájl hibája nem állítja le a többit.
- A feladatok állapota alkalmazás-újraindítás után is megmarad; a felhasználó által indított folytatás nem ismétli meg a sikeres feladatokat.
- Az átirat és a motor/modell metaadata külön verzióként mentődik; a korábbi eredmény visszanézhető.
- A lejátszó és hullámforma használható; valóban időzített magyar tesztátiratnál a kiemelés és az idővonalra ugrás ellenőrizhető. Az időzítés nélküli régi átiratok olvashatók maradnak.
- Egyedi és kötegelt exportnál a verzióválasztás, a mappaszerkezet, a formátumok korlátai, az ütközések és az összesített hibák ellenőrizhetők.
- A későbbi online átírás és élő feldolgozás hibája nem szakítja meg a rögzítést; az összefoglaló egy kiválasztott átiratverzióból készülhet.

## 7. A további megvalósítás előtt tisztázandó PC-s döntések

- Windows/Linux csomagolás és frissítési mód.
- Natív audio- és fájlhozzáférési adapterek, illetve a Windows/Linux/macOS pluginképességek megosztása.
- Az időzített Whisper-kimenet tényleges pontossága, a mondatszintű követelmény és a szükséges illesztés; az adapterek időzítési képességeinek leírása.
- A kötegelt JSON és exportfájlok elnevezése, az útvonal-azonosság és az átfedő mappák kezelése.
- A stabil felvételazonosítás, külső áthelyezés felismerése, újracsatolás és közös mentési folyamat részletei.
- A Windowsos whisper.cpp referencia-integráció után további offline motorok és modellek; jelöltek a [modell-összefoglalóban](../research/free-stt-models.hu.md).
- A támogatott importformátumok végleges listája és a dekódolási/normalizálási réteg.
- A külső STT minőségi kiválasztása, online adatküldés jóváhagyása és költségvédelme.
- Hangaktiválás, élő feldolgozás és összefoglalás részletszabályai; a funkciók első Windows-körös célok, nem későbbi opcionális bővítések.

A pontos technológiai döntéseket ne tekintsük a jelen tervből automatikusan elfogadottnak.
