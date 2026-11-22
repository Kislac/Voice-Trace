# Desktop alkalmazás

A PC-s alkalmazás belépési pontja és felhasználói felülete kerül ide. Első fejlesztési cél a Windows, a Flutter projekt pedig Linux és macOS desktop platformmappákat is tartalmaz a későbbi buildhez.

A felület és a közös alkalmazási logika Flutter/Dart alapú. A hozzáadott mappákat megjegyzi, és öt másodpercenként frissíti a közvetlenül bennük található hangfájlok listáját. Az egyedileg importált fájlok listája egyelőre csak a munkamenetben él. Az eredeti fájlokhoz nem ír és nem töröl.

A **Models** ablakban a Whisper tiny, base, small, medium és large-v3 modell letölthető és kiválasztható. Windows alatt az app induláskor létrehozza a `%USERPROFILE%\Voice Trace` mappát; a `catalog.sqlite` tárolja a mappahivatkozásokat és az átiratverziókat, a modellek pedig a `Models` almappába kerülnek. A futtató kiválasztása továbbra is az alkalmazásadat-könyvtárban marad, maga a kiválasztott `whisper-cli.exe` pedig a saját helyén. Az **Open library** gomb közvetlenül megnyitja az archívumkönyvtárat. Más platformokon a modellek és a futtató kiválasztása is az alkalmazásadat-könyvtárba kerül.

Az átnevezés a korábbi adatokat nem helyezi át automatikusan. Windows alatt mindkét alkalmazás bezárása és a régi `%USERPROFILE%\Voice Archive` mappa mentése után, a Voice Trace első indítása előtt másold át a mappa tartalmát, köztük a `catalog.sqlite` fájlt és a `Models` mappát a `%USERPROFILE%\Voice Trace` mappába. A régi mappa és az eredeti felvételek maradjanak a helyükön, mert a katalógus abszolút útvonalakat tárol. Ha a célmappában már vannak adatok, előbb készíts mentést, majd felülírás helyett kézzel egyeztesd a két könyvtárat. A futtatót a **Models** ablakban újra ki kell választani, mert az alkalmazásadatok helye megváltozhat. Más platformokon a modelleket és a futtató beállítását szintén újra ki kell választani vagy a modelleket újra le kell tölteni.

A futtatási és ellenőrzési parancsokat az angol [app README](README.md), a környezet felállítását és a futtató fordítását pedig a [Windows setup útmutató](../../docs/development/windows-setup.hu.md) tartalmazza.
