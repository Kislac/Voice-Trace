# ADR 0002: Helyi archívumkönyvtár és SQLite-katalógus

**Állapot:** Elfogadva  
**Dátum:** 2026-11-22

## Kontextus

A hangfájlok mellett több, egymástól független átiratverzió, összefoglaló és feldolgozási metaadat keletkezhet. Ha ezek alapértelmezésben az eredeti hangok mellé kerülnének, az archívum könyvtárai alkalmazásfájlokkal keverednének, és sok hangfájl esetén nehezen lennének kezelhetők. A felhasználói hangfájlokat a repositorytól elkülönítve kell megőrizni.

## Döntés

- A Voice Trace saját, helyi könyvtára Windows alatt a felhasználói profilban, `%USERPROFILE%\Voice Trace` útvonalon legyen.
- Az alkalmazás induláskor hozza létre a könyvtárat és benne a `VoiceTrace.sqlite` adatbázist, mielőtt archívumadatot ír.
- Az importált hangfájlok maradjanak az eredeti helyükön; a katalógus útvonalhivatkozásokat tároljon.
- A mappahivatkozások, átiratverziók és a későbbi feldolgozási rekordok a SQLite-katalógusba kerüljenek.
- Az alkalmazásból egy művelettel megnyitható legyen az archívumkönyvtár.
- Windows alatt a letöltött modellfájlok a `%USERPROFILE%\Voice Trace\Models` könyvtárba kerüljenek.
- A runtime kiválasztott elérési útja maradjon az operációs rendszer alkalmazásadat-könyvtárában; maga a kiválasztott runtime maradjon a saját helyén.
- Nem Windows platformokon a letöltött modellfájlok is az operációs rendszer alkalmazásadat-könyvtárába kerüljenek.
- A modellfájlok és a helyi beállítások ne kerüljenek a repositoryba.

## Indoklás

Az adatbázis lehetővé teszi, hogy egy hanghoz sok verziózott feldolgozási eredmény tartozzon anélkül, hogy az eredeti mappában több száz kísérőfájl jelenne meg. A hangállományokra mutató hivatkozás megőrzi a meglévő fájlrendszeri rendszerezést és az eredeti felvételeket.

## Következmények

- Windows alatt a könyvtár tartalmazza a `VoiceTrace.sqlite` adatbázist és a `Models` modellkönyvtárat; mentéskor ezeket és a kívánt eredeti hangmappákat együtt kell kezelni.
- A hivatkozás érvénytelenné válik, ha a felhasználó egy hangfájlt külsőleg áthelyez vagy töröl; ennek kezelése külön felhasználói munkafolyamatot igényel.
- A runtime beállítása az archívum könyvtárától függetlenül kezelhető. A kiválasztott runtime futtatható fájlja nem másolódik az archívumba.
- A felhasználói adatokat és az adatbázist nem szabad a Git-repositoryba menteni.
- Más platformokon a könyvtár platformnak megfelelő felhasználói helyét külön kell meghatározni.