# Desktop alkalmazás

A PC-s alkalmazás belépési pontja és felhasználói felülete kerül ide. Első fejlesztési cél a Windows, a Flutter projekt pedig Linux és macOS desktop platformmappákat is tartalmaz a későbbi buildhez.

A felület és a közös alkalmazási logika Flutter/Dart alapú. A hozzáadott mappákat megjegyzi, és öt másodpercenként frissíti a közvetlenül bennük található hangfájlok listáját. Az egyedileg importált fájlok listája egyelőre csak a munkamenetben él. Az eredeti fájlokhoz nem ír és nem töröl.

A **Beállítások** menüben világos vagy sötét téma, illetve angol vagy magyar felületi nyelv választható. A változtatások azonnal érvényesülnek, és az alkalmazás bezárásáig maradnak meg. A felület nyelve független a felvételekben felismert nyelvtől. A fordítások a `lib/l10n/app_*.arb` fájlokban találhatók; a Flutter ezekből generálja a lokalizációs kódot.

A fordítások módosítása után a tesztek előtt futtasd a `flutter gen-l10n` parancsot.

A **Models** ablakban a Whisper tiny, base, small, medium és large-v3 modell letölthető és kiválasztható. Windows alatt az app induláskor létrehozza a `%USERPROFILE%\Voice Trace` mappát; a `VoiceTrace.sqlite` tárolja a mappahivatkozásokat és az átiratverziókat, a modellek pedig a `Models` almappába kerülnek. A futtató kiválasztása továbbra is az alkalmazásadat-könyvtárban marad, maga a kiválasztott `whisper-cli.exe` pedig a saját helyén. Az **Open library** gomb közvetlenül megnyitja az archívumkönyvtárat. Más platformokon a modellek és a futtató kiválasztása is az alkalmazásadat-könyvtárba kerül.

A Voice Trace saját adatbázissal és alkalmazásadat-könyvtárral indul. A korábbi verziók adatait nem importálja.

A futtatási és ellenőrzési parancsokat az angol [app README](README.md), a környezet felállítását és a futtató fordítását pedig a [Windows setup útmutató](../../docs/development/windows-setup.hu.md) tartalmazza.
