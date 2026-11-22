# Desktop alkalmazás

A PC-s alkalmazás belépési pontja és felhasználói felülete kerül ide. Első fejlesztési cél a Windows, a Flutter projekt pedig Linux és macOS desktop platformmappákat is tartalmaz a későbbi buildhez.

A felület és a közös alkalmazási logika Flutter/Dart alapú. A hozzáadott mappákat megjegyzi, és öt másodpercenként frissíti a közvetlenül bennük található hangfájlok listáját. Az egyedileg importált fájlok listája egyelőre csak a munkamenetben él. Az eredeti fájlokhoz nem ír és nem töröl.

A **Models** ablakban a Whisper tiny, base, small, medium és large-v3 modell letölthető és kiválasztható. Az egyszer beállítandó whisper.cpp futtató és az FFmpeg helyben végzi az átírást. A felvételek mellett a dokumentum ikonnal a korábbi átiratok is megnyithatók. Az app induláskor létrehozza a `%USERPROFILE%\Voice Archive` mappát; a `catalog.sqlite` tárolja a mappahivatkozásokat és az átiratverziókat. Az **Open library** gomb közvetlenül megnyitja ezt a könyvtárat. A modellek és a futtató kiválasztása továbbra is az alkalmazásadatok között marad.

A futtatási és ellenőrzési parancsokat az angol [app README](README.md), a környezet felállítását és a futtató fordítását pedig a [Windows setup útmutató](../../docs/development/windows-setup.hu.md) tartalmazza.
