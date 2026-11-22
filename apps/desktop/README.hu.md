# Desktop alkalmazás

A PC-s alkalmazás belépési pontja és felhasználói felülete kerül ide. Első fejlesztési cél a Windows, a Flutter projekt pedig Linux és macOS desktop platformmappákat is tartalmaz a későbbi buildhez.

A felület és a közös alkalmazási logika Flutter/Dart alapú. A hozzáadott mappákat megjegyzi, és öt másodpercenként frissíti a közvetlenül bennük található hangfájlok listáját. Az egyedileg importált fájlok listája egyelőre csak a munkamenetben él. Az eredeti fájlokhoz nem ír és nem töröl.

A **Models** ablakban a Whisper tiny, base, small, medium és large-v3 modell letölthető és kiválasztható. Windows alatt az app induláskor létrehozza a `%USERPROFILE%\Voice Trace` mappát; a `VoiceTrace.sqlite` tárolja a mappahivatkozásokat és az átiratverziókat, a modellek pedig a `Models` almappába kerülnek. A futtató kiválasztása továbbra is az alkalmazásadat-könyvtárban marad, maga a kiválasztott `whisper-cli.exe` pedig a saját helyén. Az **Open library** gomb közvetlenül megnyitja az archívumkönyvtárat. Más platformokon a modellek és a futtató kiválasztása is az alkalmazásadat-könyvtárba kerül.

Az első indítás előtt zárd be a régi verziókat. Az app átnevezi a korábbi `Voice Archive` könyvtárat, a `catalog.sqlite` adatbázisból pedig SQLite-másolatot készít `VoiceTrace.sqlite` néven; a régi adatbázist `catalog.sqlite.pre-voice-trace` néven megtartja. Windows és Linux alatt a korábbi alkalmazásadat-könyvtárat is áthelyezi. Ha a régi és az új helyen is vannak adatok, vagy egy korábbi adatbázis-átállás megszakadt, az app ütközést jelez, és nem írja felül az adatokat: készíts mentést, majd rendezd az ütközést kézzel. A macOS bundle-azonosítója a meglévő alkalmazásadatok megőrzése érdekében változatlan.

A futtatási és ellenőrzési parancsokat az angol [app README](README.md), a környezet felállítását és a futtató fordítását pedig a [Windows setup útmutató](../../docs/development/windows-setup.hu.md) tartalmazza.
