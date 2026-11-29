# Javasolt fejlesztési sorrend

**Állapot:** első, felülvizsgálható sorrendjavaslat  
**Időbecslés:** nincs  
**Első cél:** első használható Windows-alkalmazás, utána Android, majd a többi célplatform.

A sorrend a függőségeket mutatja, nem naptári ütemterv. Az első Windows-kör elkészülési határát a [v0.7-es követelmények PC-fejezete](../../requirements/requirements-v0.7.hu.md#az-első-windows-alkalmazás-elkészülési-határa) rögzíti: a rögzítés, hangaktiválás, online és offline átírás, élő és kötegelt feldolgozás, időbélyegek és összefoglaló is része. Flutter/Dart mellett döntöttünk a közös appréteghez; a felhőszinkronizáció és a nyílt forráskódú licenc továbbra sincs eldöntve.

## 0. Windowsos Flutter alap

- A PC-s célról és munkafolyamatról lásd a [PC-alkalmazás tervezési vázlatát](../architecture/pc-application-design.hu.md).
- A jelenleg ellenőrzött Windows fejlesztői környezet felállításához lásd a [Windows setup útmutatót](windows-setup.hu.md).
- A Flutter/Dart platformdöntést a [0001-es ADR](../decisions/0001-flutter-dart-platform.hu.md) rögzíti.
- A Windows SDK, Visual C++ build eszközök és VS Code setup a [Windows setup útmutatóban](windows-setup.hu.md) van leírva.
- Következő technikai próbák: Windowsos lejátszás, hosszú rögzítés folyamatos mentése és hanggal aktivált szakaszok helyreállítása.
- A platformfüggetlen domain-/alkalmazási réteg Dart package-ekben, OS-integrációk adapterekben maradjanak.

**Kilépési feltétel:** Windows Flutter app fut és buildel, a Linux/macOS desktop scaffold megmarad; a platformhatárok és első ADR dokumentáltak.

## 1. Hangfájl-import és helyi könyvtár

- Egy vagy több meglévő hangfájl kiválasztása Windows fájlválasztóval.
- Fájlnév, formátum és méret megjelenítése; duplikált kiválasztás kihagyása.
- A forrásfájlhoz csak olvasó hivatkozás; import és listából eltávolítás nem írhat vagy törölhet eredetit.
- A [0002-es ADR](../decisions/0002-local-archive-storage.hu.md) alapján a mappahivatkozások és az átiratok SQLite-ban maradnak; az egyedi fájlimport listája jelenleg csak futás közbeni állapot.
- A felvétel és az átirat összekapcsolását stabil belső azonosítóhoz kell kötni; az átnevezés, áthelyezés és bizonytalan újracsatolás pontos módja még nyitott.
- Hibás/olvashatatlan fájl izolálása; személyes felvételek ne kerüljenek repositoryba.

**Kilépési feltétel:** több fájl behozható, a források változatlanok, az alap-metaadatok látszanak, a tesztek és Windows build sikeresek.

## 2. Helyi lejátszás és dekódolás

- Hangfájl lejátszása és a lejátszó alapvezérlései.
- STT runtime által igényelt dekódolás/normalizálás átmeneti példányba.
- Az eredeti fájl hashének változatlanságát ellenőrző teszt.
- Támogatott formátumlista rögzítése kipróbált dekódolási út alapján.

**Kilépési feltétel:** kiválasztott fájl lejátszható, az eredeti bytesorozat változatlan marad.

## 3. STT-szerződés, modellkatalógus és offline átírás

- A magyar offline modelljelölteket a [STT-modellkutatási jegyzet](../research/free-stt-models.hu.md) foglalja össze.
- Közös STT-kérés/eredmény és capability leírás; a hiányzó képesség ne blokkolja az alapátírást.
- Modellkatalógus-metaadatok, hivatalos forrás, licenc, integritás-ellenőrzés és letöltési állapot.
- Windowsos whisper.cpp referencia-integráció már működik; a többi motor, modell és platform támogatását külön kell tisztázni.
- Letöltött modell kezelése, feldolgozási állapotok, hibák és megszakítás.

**Kilépési feltétel:** egy helyi felvétel offline átírható, a motor és modell az eredményhez rögzül, az eredeti hang változatlan.

## 4. Átiratszerkesztés, verziózás és keresés

- Mondatonkénti szöveg és időbélyeg megjelenítése; mondatra kattintva a lejátszás ugorjon a megfelelő pontra.
- Kézi javítás és teljes átiratverzió-történet.
- Teljes szöveges keresés a felvételek összes átiratában, találat navigációval.
- Külön automatikus, későbbi újrafeldolgozási és felhasználói változatok; felülírás helyett új verzió.

**Kilépési feltétel:** átírás, szerkesztés és újrafeldolgozás során minden korábbi változat visszakereshető.

## 5. Automatikus feldolgozási sor és kötegelt PC-folyamatok

- Importált és rögzített anyag feldolgozási szabályainak tisztázása. Javasolt, még nem jóváhagyott alap: lezárás után automatikus offline sorba állítás; online küldés csak kifejezett engedélyezés alapján.
- Több fájl feldolgozása látható, újraindítás után is megmaradó feladatokban; offline és online munkák párhuzamosan is futhassanak.
- Egy fájl hibája ne állítsa le a többi feladatot.
- A félbeszakadt feladat újraindításkor ne vesszen el és ne fusson le észrevétlenül kétszer; újrapróbálási szabály még tisztázandó.
- Internet nélküli helyzetben az online feladat várjon; letöltött offline motor használata a beállított működés szerint történhet.

**Kilépési feltétel:** a PC-s felhasználó követni tudja a köteg minden elemét, és az alkalmazás újraindítása után sincs elveszett feladat vagy hanganyag.

## 6. Külső API-s STT, költség- és adatvédelmi kapukkal

- Saját API-kulcs biztonságos, operációs rendszerhez illeszkedő tárolása.
- Közvetlen kliensoldali API-hívás; saját proxy/backend nem része az induló iránynak.
- Legalább egy jó minőségű külső API első Windows-körben; az első jelölt OpenAI, a minőségi kiválasztás szempontjai nyitottak.
- Költségbecslés, előzetes engedélyezés és automatikus küldés szabályainak előzetes tisztázása.
- Online feldolgozás külön átiratverzióként; hiba vagy szolgáltatói kiesés nem érintheti az eredeti hangot.

**Kilépési feltétel:** a fizetős feldolgozás csak átlátható, felhasználó által beállított szabály szerint indul.

## 7. Windowsos rögzítés, élő átírás és összefoglaló

- Kézi és hanggal aktivált mikrofonrögzítés, folyamatos biztonságos írás, megszakítás utáni helyreállítás; a hangaktiválás részletszabályai nyitottak.
- Saját felvétel alapmappával, beállítható célmappával, dátum/óra szerinti almappázással és névmintával; alapértékek és ütközéskezelés tisztázandó.
- Képességtől függő élő átírás offline, online vagy mindkét motorral; a részleges és lezárt eredmény különüljön el, az átírás hibája ne állítsa le a rögzítést.
- Időbélyeges szegmensek hangra ugrással, opcionális beszélőazonosítóval; becsült időadat ne tűnjön mértnek.
- Átiratverzióhoz kötött összefoglaló; első motorja és offline/online módja még tisztázandó.

**Kilépési feltétel:** saját és importált hangból elérhető a visszahallgatás, az időbélyeges átirat és az összefoglaló; a hangaktivált szakaszok és a megszakított felvétel eredeti hangja megmarad.

**Következő validációs kör (valódi Windows-mikrofonnal, még nincs elvégezve):** a Normál és VAR rögzítést rövid és hosszú felvételeken is ki kell próbálni `tiny` és `small` offline modellel. Mérendő az élő átirat késése és feldolgozási lemaradása, az előnézetben kimaradó hangtartományok, valamint a hullámforma folytonossága és a VAR kezdő/záró jelölők illeszkedése. Szüneteltetés, csend, ismételt VAR-aktiválás és váratlan megszakítás után ellenőrizni kell a felvétel folytatását, a lezárt szakaszokat és az eredeti WAV-fájlok sértetlenségét. Az eredményeket és a mért környezetet külön próbanaplóban kell rögzíteni, mielőtt a késleltetés vagy a pufferelés finomhangolásáról döntünk.

## 8. Windowsos terjesztés és minőség

- Telepíthető Windows-csomag; frissítés, hibajelzés, naplózás és adatvédelmi ellenőrzés.
- A katalógus és az eredeti hangok együttes mentésének és helyreállításának ellenőrzése, beleértve a külső helyen maradó importált fájlokat.
- Telepített csomag próbái hosszú rögzítéssel, tárhelyhiánnyal, váratlan leállással és offline/online kötegelt feldolgozással.
- Nyilvános GitHub és kiadások; hangfelvételek, személyes adatok, API-kulcsok és modellbinárisok nélkül.

**Kilépési feltétel:** tiszta telepítésből teljesülnek a [Windows első körös követelményei](../../requirements/requirements-v0.7.hu.md#az-első-windows-alkalmazás-elkészülési-határa); a biztonsági és adatvesztési próbák nem veszélyeztetik az eredeti hangot.

## 9. Android, majd a többi platform

- A Windows első használható körét Android első használható köre kövesse; utána a többi célplatform (iOS, Linux, később macOS) fejlesztése következzen.
- A közös domain- és alkalmazáslogika fölött platformonkénti adapterek készüljenek; a Windowsos megoldás ne feltételezze, hogy minden motor és funkció minden platformon ugyanúgy működik.
- Mikrofonengedélyek, háttérrögzítés, fájltárolás, kulcstár és offline modellfuttatás platformonkénti ellenőrzése.
- Az első használható körök után a további fejlesztés párhuzamosan folytatható; ez nem jelenti a nyitott részletszabályok automatikus lezárását.

Ezek a sorrendek és a kiadási elvárások a technológiai próbák eredménye és a felhasználói prioritások alapján módosulhatnak.

## Külön nyitott ág: felhőszinkronizáció

A felhőszolgáltatók és a szinkronizáció jelenleg nyitott követelmény. Ne épüljön be korai, implicit döntésként. Külön kell tisztázni a szolgáltatókat/protokollokat, konfliktuskezelést, több tárhelyet, törlést, titkosítást és hitelesítést; ezután lehet külön fejlesztési lépést meghatározni.
