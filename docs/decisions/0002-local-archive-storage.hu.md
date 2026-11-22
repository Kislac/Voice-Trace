# ADR 0002: Helyi archívumkönyvtár és SQLite-katalógus

**Állapot:** Elfogadva  
**Dátum:** 2026-11-22

## Kontextus

A hangfájlok mellett több, egymástól független átiratverzió, összefoglaló és feldolgozási metaadat keletkezhet. Ha ezek alapértelmezésben az eredeti hangok mellé kerülnének, az archívum könyvtárai alkalmazásfájlokkal keverednének, és sok hangfájl esetén nehezen lennének kezelhetők. A felhasználói hangfájlokat a repositorytól elkülönítve kell megőrizni.

## Döntés

- A Voice Archive saját, helyi könyvtára Windows alatt a felhasználói profilban, `%USERPROFILE%\Voice Archive` útvonalon legyen.
- Az alkalmazás induláskor hozza létre a könyvtárat és benne a `catalog.sqlite` adatbázist, mielőtt archívumadatot ír.
- Az importált hangfájlok maradjanak az eredeti helyükön; a katalógus útvonalhivatkozásokat tároljon.
- A mappahivatkozások, átiratverziók és a későbbi feldolgozási rekordok a SQLite-katalógusba kerüljenek.
- Az alkalmazásból egy művelettel megnyitható legyen az archívumkönyvtár.
- A letöltött modellfájlok és a runtime helyi beállítása maradjon az operációs rendszer alkalmazásadat-könyvtárában, ne a repositoryban és ne az archívumkönyvtárban.

## Indoklás

Az adatbázis lehetővé teszi, hogy egy hanghoz sok verziózott feldolgozási eredmény tartozzon anélkül, hogy az eredeti mappában több száz kísérőfájl jelenne meg. A hangállományokra mutató hivatkozás megőrzi a meglévő fájlrendszeri rendszerezést és az eredeti felvételeket.

## Következmények

- A könyvtár tartalmazza a `catalog.sqlite` fájlt; mentéskor ezt és a kívánt eredeti hangmappákat együtt kell kezelni.
- A hivatkozás érvénytelenné válik, ha a felhasználó egy hangfájlt külsőleg áthelyez vagy töröl; ennek kezelése külön felhasználói munkafolyamatot igényel.
- A modellcache és a runtime beállítása az archívum könyvtárától függetlenül kezelhető.
- A felhasználói adatokat és az adatbázist nem szabad a Git-repositoryba menteni.
- Más platformokon a könyvtár platformnak megfelelő felhasználói helyét külön kell meghatározni.