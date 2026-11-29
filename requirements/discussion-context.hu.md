# Követelményfeltárási összefoglaló

**Forrás:** [A korábbi ChatGPT-beszélgetés nyers exportja](../docs/history/chatgpt-export-raw.hu.md), valamint a későbbi követelményegyeztetések.

**Állapot:** háttéranyag; a jóváhagyott követelményeket a [requirements-v0.7.hu.md](requirements-v0.7.hu.md) tartalmazza.

Ez a dokumentum a hosszú beszélgetés döntés szempontjából fontos részeit rendezi. A beszélgetésben szereplő asszisztensi javaslatok, terméknevek, árak és technológiai ötletek önmagukban nem jóváhagyott követelmények.
A későbbi Windows-elsőkörös pontosításokat a [követelményalap PC-fejezete](requirements-v0.7.hu.md#az-első-windows-alkalmazás-elkészülési-határa), a helyi tárolás elfogadott döntését a [0002-es ADR](../docs/decisions/0002-local-archive-storage.hu.md) tartalmazza; az alábbi korábbi beszélgetési összefoglaló nem írja felül ezeket.

## Megerősített projektirány

- A Voice Trace többplatformos hangrögzítő, hangarchívum és átíró alkalmazás.
- A felhasználó által rögzített eredeti hangfájl elsődleges adat, azt átírás vagy újrafeldolgozás nem írhatja felül.
- Internet nélkül is lehessen rögzíteni és a helyi archívumot használni; offline átírás letöltött, kompatibilis modell esetén is legyen elérhető.
- A kezdeti PC-s alkalmazás telepíthető asztali alkalmazás legyen Windows és Linux alatt. A macOS-t már az architektúrában figyelembe kell venni.
- Android és iOS teljes értékű célplatformok; a mobilos megvalósítás később következhet.
- Az első fejlesztési cél a PC-s alkalmazás. Ez fejlesztési prioritás, nem a többi platform elhagyása.
- A közös app/UI réteg Flutter/Dart alapú lesz; Windows az első futtatási cél, a desktop projekt Linux/macOS platformmappákat is tartalmaz.
- Nem készül saját Voice Trace backend, központi fiók vagy saját fájltároló szolgáltatás.
- A nyilvános GitHub-repository forráskódot és dokumentációt tartalmazhat, felhasználói hanganyagot, személyes adatot vagy titkot nem.
- A kötelező havi előfizetés kerülendő. Ingyenes és nyílt forrású megoldások, illetve egyszeri díjak előnyösek; online STT használatalapú díja elfogadható lehet.

## Funkcionális követelmények

### Rögzítés és archívum

- A maximális rögzítési időt első körben nem korlátozzuk.
- A hangot rögzítés közben rendszeresen, biztonságosan menteni kell; váratlan leállás után a lehető legtöbb adat legyen helyreállítható.
- A lezárt képernyő melletti rögzítés opcionális, és platformonként ellenőrizendő.
- A formátumválasztás nyitott. Az importformátumok és a saját rögzítési formátum külön kezelendők.
- A hanggal aktivált rögzítés állítható küszöbbel, 2--3 másodperces
  előpufferrel és csendidő szerinti lezárással szerepelt a korábbi
  beszélgetésben; a szakaszok külön fájlokba kerülnek. A későbbi
  pontosítás szerint az első Windows-kör része, de a működés részletei
  továbbra is nyitottak.

### Átírás és feldolgozás

- Online és offline STT is szükséges; a nyelvek és képességek modelltől vagy szolgáltatótól függenek. Magyar és angol az elsődleges tesztnyelv.
- Az átírás automatikusan induljon a felhasználó által beállított alapértelmezett motorral. Felvétel közbeni részleges feldolgozás lehetséges, de a folyamatos, valós idejű szövegmegjelenítés nem minden motornál elvárás.
- Utólagos átírás kötelező. Az offline és online, illetve kézzel javított változatokat külön, visszakövethető verzióként kell kezelni.
- Mondatonkénti időbélyeg szükséges. A diarizáció opcionális, ha az adott motor támogatja.
- Hiba esetén az eredeti hang maradjon meg, a feldolgozási állapot legyen látható, és motorváltás csak külön felhasználói engedéllyel történhessen.

### STT-motorok és modellek

- Legyen hivatalos modellkatalógus; a modellfájlok közvetlenül a hivatalos vagy megbízható forrásból tölthetők le, nem a Voice Trace szerveréről.
- A modellméret nincs korlátozva; a katalógus lehetőség szerint jelezze a méretet, licencet, nyelveket, platformokat, futtatókörnyezetet és erőforrásigényt.
- A felhasználó támogatott futtatókörnyezethez tartozó saját modellfájlt is hozzáadhasson. Tetszőleges modell automatikus kompatibilitása nem elvárás; később fejlesztői adapterekkel bővíthető legyen.
- A felhasználó választja ki az alapértelmezett motort. Az alkalmazás ne váltson át észrevétlenül másik motorra.
- Első online szolgáltatóként az OpenAI API szerepel. A felhasználó saját kulcsát biztonságos, platformfüggő tárban kell tartani; a konkrét megvalósítás még nincs kiválasztva.

### PC-s alkalmazás

- Telepíthető Windows- és Linux-alkalmazás, későbbi macOS-port lehetőségével.
- Külső hangfájlok egyenként és tömegesen importálhatók, többek között drag and drop használatával.
- Több fájl feldolgozható háttérsorban; egy fájl hibája nem állíthatja le a többit.
- A 2026-11-22-i egyeztetés alapján közös hozzáadási menü, tartós
  fájl- és mappahivatkozások, átméretezhető mappafa, közvetlen vagy
  rekurzív fájllista és kijelölés, valamint mappahatókörű kötegelt
  átírás szükséges. Egyedileg hozzáadott fájl esetén a szülőmappa más
  fájljai nem kerülnek automatikusan a könyvtárba.
- A köteg újraindítás után megmarad, folytatásáról a felhasználó dönt;
  az új átírás új verziót hoz létre. A lejátszóhoz hullámforma és a
  rendelkezésre álló időzítéssel követhető átirat tartozik; a régi,
  időzítés nélküli átiratok megmaradnak.
- Egyedi és tömeges átiratexport szükséges TXT, SRT, VTT és
  gépi feldolgozásra alkalmas, verziózott JSON formátumban. A
  felhasználó a legfrissebb, az összes vagy fájlonként kiválasztott
  átiratverziókat exportálhatja; az ütközésekről dönthet. Az időzítés
  nélküli átirat nem exportálható kitalált időkkel SRT/VTT-be.
- A teljes átiratállományban lehessen keresni, és a találat nyissa meg a megfelelő felvételt és szövegrészt.
- Későbbi PC-s funkcióként billentyűkombinációval indítható diktálás
  legyen egy adott jegyzetbe, a felhasználó által választott STT-motorral
  és modellel. A céljegyzet köre és a működés részletei még nyitottak.

### Megjelenés

- Minden platform felülete támogassa a választható világos és sötét témát.
- Az elemek és állapotaik színei központi, jelentés szerinti témaszínekből
  származzanak, hogy később további témák is egyszerűen létrehozhatók
  legyenek; további témák kezdetben nem kötelezők.
- A felületi nyelv alapértelmezésben angol; magyar fordítás párhuzamosan
  készülhet. A felhasználónak megjelenő alkalmazásszövegek fordítási
  erőforrásokból származzanak, hogy további nyelvek lehetőleg egy-két
  fordítási fájllal, a felület átírása nélkül hozzáadhatók legyenek.
- A felületi lokalizáció külön kezelendő a felvétel és az STT nyelvétől.

### Költségek és opcionális AI

- Az összefoglalók és egyéb generatív AI-funkciók opcionálisak; az alapvető rögzítéshez és átíráshoz nem szükségesek.
- A fizetős, használatalapú STT elfogadható, de az automatikus feltöltéshez és a várható költség kezeléséhez felhasználói szabályokra van szükség.

## Nyitott döntések

- Felhőszinkronizálás: elsőként támogatott szolgáltatók és protokollok, egy vagy több tárhely, konfliktuskezelés, offline működés és titkosítás. Google Drive, OneDrive, Dropbox, WebDAV és S3 kompatibilis tárhely csak felmerült lehetőség.
- Adatvédelem: helyi és felhős titkosítás, törlés és visszaállítás, diagnosztikai naplózás.
- Fizetős online STT: automatikus indításhoz szükséges jóváhagyás, költségbecslés vagy felhasználói keret.
- Pontos hangformátumok, sérült felvételek helyreállítása és szüneteltetés/folytatás.
- A hanggal aktivált rögzítés érzékelési és csendkezelési szabályai,
  előpufferének adatvédelme, szakaszainak rendszerezése, feldolgozása
  és platformonkénti hosszú távú működése.
- Első modellkatalógus, modellformátumok és futtatókörnyezetek.
- Átiratverziók kapcsolata az élő, utólagos és kézzel javított szöveg között.
- A diktálás célja, gyorsbillentyűjének hatóköre, szövegbevitele,
  hangjának megőrzése és platformonkénti lehetőségei.
- A jóváhagyott exportformátumokon túli formátumok, a JSON pontos
  sémája, a hang és átirat együttes exportja, valamint a jóváhagyott
  mappakezelésen túli rendszerezés, címkék, jegyzetek és keresési
  szűrők.
- A téma alapértelmezése, rendszerbeállításhoz igazítása, megőrzése és
  szinkronizálása, valamint a későbbi egyéni témák létrehozásának módja.
- A felületi nyelv kiválasztása és megőrzése, a rendszernyelv opcionális
  követése és a hiányzó fordítások kezelése.
- Nyílt forráskódú licenc.
- A helyi SQLite-katalógust és a külső importfájlokra mutató hivatkozásokat a [0002-es ADR](../docs/decisions/0002-local-archive-storage.hu.md) már rögzíti; a stabil felvételazonosítás és újracsatolás, a közös mentési folyamat, a Windows/Linux csomagolás, a natív audio/fájl adapterek és a további offline STT runtime-ok részletei nyitottak.

## Nem tekintendő eldöntöttnek

A beszélgetésben szereplő React, TypeScript, Capacitor, Tauri, PWA, IndexedDB, Qwen3-ASR, Parakeet, Vosk, sherpa-onnx, S3, Cloudflare Workers és konkrét API-árak javaslatok vagy korabeli állítások voltak. A későbbi közös munka során Flutter/Dart lett kiválasztva a cross-platform app/UI alapnak, a SQLite-katalógust és az importált hangokra mutató hivatkozásokat a 0002-es ADR rögzítette. Windowsra whisper.cpp referencia-integráció készült; ez nem dönti el a későbbi platformok és motorok támogatását.

A beszélgetés korábbi részeiben szerepelt kötelező saját backend/proxy és PWA-központú elképzelés, valamint 100–200 MB-os modellkeret. Ezeket a későbbi felhasználói pontosítás felülírta: saját backend nem cél, a PC-alkalmazás telepíthető legyen, a modellméret pedig választható és korlátlan lehet.
