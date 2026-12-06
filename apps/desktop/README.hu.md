# Desktop alkalmazás

A PC-s alkalmazás belépési pontja és felhasználói felülete kerül ide. Első fejlesztési cél a Windows, a Flutter projekt pedig Linux és macOS desktop platformmappákat is tartalmaz a későbbi buildhez.

A felület és a közös alkalmazási logika Flutter/Dart alapú. A hozzáadott mappákat megjegyzi, és öt másodpercenként frissíti a közvetlenül bennük található hangfájlok listáját. Az egyedileg importált fájlok listája egyelőre csak a munkamenetben él. Az eredeti fájlokhoz nem ír és nem töröl.

A **Beállítások** menüben világos vagy sötét téma, illetve angol vagy magyar felületi nyelv választható. A változtatások azonnal érvényesülnek, és az alkalmazás bezárásáig maradnak meg. A felület nyelve független a felvételekben felismert nyelvtől. A fordítások a `lib/l10n/app_*.arb` fájlokban találhatók; a Flutter ezekből generálja a lokalizációs kódot.

A fordítások módosítása után a tesztek előtt futtasd a `flutter gen-l10n` parancsot.

A **Modellek** ablakban a Whisper tiny, base, small, medium és large-v3 modell egyenként vagy az **Összes letöltése** gombbal letölthető, kiválasztható és eltávolítható. A lista nyelv szerint szűrhető, a modellre kattintva a támogatott nyelvek láthatók. A nyelv angol vagy saját nyelvű nevére lehet keresni. A kiválasztást az alkalmazás megjegyzi. Windows x64 alatt az első letöltéskor vagy modellhasználatkor a whisper.cpp és az FFmpeg automatikusan letöltődik és települ; ehhez internet szükséges, az átírás ezután offline működik. Az FFmpeg letöltése körülbelül 109 MiB. A futtatócsomagokat az app rögzített SHA-256 összeggel ellenőrzi.

A modellválasztó melletti gomb párbeszédablakában megadható és megerősíthető az alapértelmezett beszédnyelv; kezdetben az automatikus felismerés van kiválasztva. Átírás indításakor az alapértelmezett modell és nyelv jelenik meg, de mindkettő külön módosítható az adott felvételhez anélkül, hogy az alapértelmezés megváltozna. A modell vagy nyelv alapértelmezése újraindítás után is megmarad. Ha a kiválasztott modell nem támogatja a korábbi nyelvet, az alkalmazás jelzéssel automatikus felismerésre vált.

Az új átiratoknál a választott nyelv vagy az automatikus mód és a futtató által felismert nyelv is megjelenik. Ha a futtató nem közöl felismerést, a nyelv nem érhető el. A korábbi, nyelvi adat nélküli átiratok nyelve ismeretlenként látható.

A **Beállítások > Offline eszközök** alatt másik, whisper.cpp CLI-vel kompatibilis futtató és másik FFmpeg is kiválasztható, illetve visszaállítható az automatikus kezelés. A korábban beállított érvényes Whisper-útvonal megmarad. A kézzel kiválasztott futtatható fájlokat az alkalmazás nem törli. Más STT-motor integrációja még nem támogatott.

Windows alatt az app induláskor létrehozza a `%USERPROFILE%\Voice Trace` mappát; a `VoiceTrace.sqlite` tárolja a mappahivatkozásokat és az átiratverziókat, a modellek pedig a `Models` almappába kerülnek. A futtatók és a beállításaik az alkalmazásadat-könyvtárban vannak. Az átirattal rendelkező felvételeket pipás dokumentumikon jelzi, a Whisper feldolgozása közben százalékos állapot látható. Az **Open library** gomb közvetlenül megnyitja az archívumkönyvtárat.

A Voice Trace saját adatbázist és alkalmazásadat-könyvtárat használ. Az adatbázis frissítése a benne tárolt korábbi átiratokat megőrzi.

Az új normál és VAR (Voice Activated Recording) profilok alapból a beállított rögzítési gyökér `Normal`, illetve `VAR` almappájába mentenek. A korábban mentett profilok célmappája és a meglévő felvételek változatlanok. A jobb oldali hangtár alapból a legutóbb módosított fájlt mutatja legfelül; a fejlécben idő vagy név szerint, mindkét irányban rendezhető.

A normál és a VAR rögzítési ablakban külön választható telepített Whisper-modell az opcionális automatikus offline átíráshoz. A választás az adott mód profiljában marad meg, és nem módosítja az alkalmazás általános alapmodelljét. A korábbi, modell nélküli profilok továbbra is az általános választást használják. Telepített modell nélkül is lehet rögzíteni.

Bekapcsolt automatikus offline átírásnál a rögzítési ablak külön, nem mentett élő előnézetet mutat nagyjából 10 másodperces hangablakokból. VAR (Voice Activated Recording) módban csak a ténylegesen mentett szegmensek hangja kerül az előnézetbe; a rövidebb szegmensek lezáráskor indulnak átírásra. A felület jelzi az átírásra váró hang hosszát, a lemaradás miatt kimaradt hangot és a modellhibát; ezek nem szakítják meg és nem módosítják a felvételt. Lassú modellnél az előnézet hiányos lehet. A teljes átirat a felvétel vagy VAR-szegmens lezárása után, külön készül el; az előnézet nem kerül átiratverzióként a tárba. Online élő átírás még nincs.

A fájlnévszűrő melletti átiratkeresővel minden mentett átiratverzió teljes szövegében lehet keresni. A találat a felvételt, a verziót és az egyező szövegrészletet mutatja; kiválasztva az adott verzió nyílik meg az átiratok között. A fájlnév szerinti szűrés ettől független.

A mentett átiratverzió **Átirat szerkesztése** gombjával javítható a teljes szöveg. A **Mentés új verzióként** külön, kézzel javított változatot hoz létre; sem a forrásváltozatot, sem a hangot nem módosítja. A javított verzió nem örökli az eredeti szakaszidőket, mert az igazítás pontatlanná válhat. Az eredeti időbélyeges átirat továbbra is elérhető.

A futtatási és ellenőrzési parancsokat az angol [app README](README.md), a környezet felállítását és a futtató fordítását pedig a [Windows setup útmutató](../../docs/development/windows-setup.hu.md) tartalmazza.
