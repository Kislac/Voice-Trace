# Javasolt fejlesztési sorrend

**Állapot:** első, felülvizsgálható sorrendjavaslat  
**Időbecslés:** nincs  
**Első cél:** telepíthető PC-s alkalmazás Windowsra és Linuxra.

A sorrend a függőségeket mutatja, nem naptári ütemterv. Flutter/Dart mellett döntöttünk a közös appréteghez; a felhőszinkronizáció és a nyílt forráskódú licenc továbbra sincs eldöntve.

## 0. Windowsos Flutter alap

- A PC-s célról és munkafolyamatról lásd a [PC-alkalmazás tervezési vázlatát](../architecture/pc-application-design.hu.md).
- A jelenleg ellenőrzött Windows fejlesztői környezet felállításához lásd a [Windows setup útmutatót](windows-setup.hu.md).
- A Flutter/Dart platformdöntést a [0001-es ADR](../decisions/0001-flutter-dart-platform.hu.md) rögzíti.
- A Windows SDK, Visual C++ build eszközök és VS Code setup a [Windows setup útmutatóban](windows-setup.hu.md) van leírva.
- Következő technikai próbák: Windows/Linux fájlkezelés, hangdekódolás, hosszú rögzítés folyamatos mentése és offline STT-futtathatóság.
- A platformfüggetlen domain-/alkalmazási réteg Dart package-ekben, OS-integrációk adapterekben maradjanak.

**Kilépési feltétel:** Windows Flutter app fut és buildel, a Linux/macOS desktop scaffold megmarad; a platformhatárok és első ADR dokumentáltak.

## 1. Hangfájl-import és munkamenet-könyvtár

- Egy vagy több meglévő hangfájl kiválasztása Windows fájlválasztóval.
- Fájlnév, formátum és méret megjelenítése; duplikált kiválasztás kihagyása.
- A forrásfájlhoz csak olvasó hivatkozás; import és listából eltávolítás nem írhat vagy törölhet eredetit.
- Első körben a lista csak futás közbeni állapot, amíg a tartós tárolási döntés nincs meghozva.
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
- Egy kiválasztott offline motor referencia-integrációja. A konkrét modell és futtatókörnyezet még döntést igényel.
- Letöltött modell kezelése, feldolgozási állapotok, hibák és megszakítás.

**Kilépési feltétel:** egy helyi felvétel offline átírható, a motor és modell az eredményhez rögzül, az eredeti hang változatlan.

## 4. Átiratszerkesztés, verziózás és keresés

- Mondatonkénti szöveg és időbélyeg megjelenítése; mondatra kattintva a lejátszás ugorjon a megfelelő pontra.
- Kézi javítás és teljes átiratverzió-történet.
- Teljes szöveges keresés a felvételek összes átiratában, találat navigációval.
- Külön automatikus, későbbi újrafeldolgozási és felhasználói változatok; felülírás helyett új verzió.

**Kilépési feltétel:** átírás, szerkesztés és újrafeldolgozás során minden korábbi változat visszakereshető.

## 5. Automatikus feldolgozási sor és kötegelt PC-folyamatok

- Importált és rögzített anyag automatikus átírásra sorba állítása a felhasználó által beállított alapértelmezett motorral.
- Több fájl feldolgozása háttérsorban, látható állapotokkal és újrapróbálással.
- Egy fájl hibája ne állítsa le a többi feladatot.
- Internet nélküli helyzetben az online feladat várjon; letöltött offline motor használata a beállított működés szerint történhet.

**Kilépési feltétel:** a PC-s felhasználó követni tudja a köteg minden elemét, és az alkalmazás újraindítása után sincs elveszett feladat vagy hanganyag.

## 6. OpenAI online STT, költség- és adatvédelmi kapukkal

- Saját API-kulcs biztonságos, operációs rendszerhez illeszkedő tárolása.
- Közvetlen kliensoldali API-hívás; saját proxy/backend nem része az induló iránynak.
- Költségbecslés, előzetes engedélyezés és automatikus küldés szabályainak előzetes tisztázása.
- Online feldolgozás külön átiratverzióként; hiba vagy szolgáltatói kiesés nem érintheti az eredeti hangot.

**Kilépési feltétel:** a fizetős feldolgozás csak átlátható, felhasználó által beállított szabály szerint indul.

## 7. Windows/Linux terjesztés és PC-s minőség

- Telepíthető csomag Windowsra és Linuxra.
- Frissítés, hibajelzés, naplózás és adatvédelmi ellenőrzés.
- Telepített csomag tesztjei, hosszú rögzítés és kötegelt feldolgozás valós körülmények között.
- Nyilvános GitHub és kiadások; hangfelvételek, személyes adatok, API-kulcsok és modellbinárisok nélkül.

**Kilépési feltétel:** tiszta telepítésből használható PC-s kiadás, amely az alapvető rögzítési, importálási, átírási és keresési folyamatokat teljesíti.

## 8. Windowsos rögzítés és felvétel-visszaállítás

- Mikrofonrögzítés, szünet/leállítás, lejátszás és helyi felvétellista.
- Rendszeres, biztonságos írás és helyreállítás váratlan leállás után.
- Az eredeti felvétel elkülönítése az átiratoktól és dekódolt feldolgozási példányoktól.

**Kilépési feltétel:** megszakított vagy lezárt felvétel után az elmentett hang visszaállítható és lejátszható.

## 9. Mobilplatformok

- Android, majd iOS platformréteg kialakítása a közös domain- és alkalmazáslogika fölött.
- Mikrofonengedélyek, háttérrögzítés, fájltárolás, kulcstár és offline modellfuttatás platformonkénti ellenőrzése.
- A macOS desktop-cél támogatása az alkalmazás keretrendszerének és OS-adaptereinek ellenőrzésével.

Ezek a sorrendek és a kiadási elvárások a technológiai próbák eredménye és a felhasználói prioritások alapján módosulhatnak.

## Külön nyitott ág: felhőszinkronizáció

A felhőszolgáltatók és a szinkronizáció jelenleg nyitott követelmény. Ne épüljön be korai, implicit döntésként. Külön kell tisztázni a szolgáltatókat/protokollokat, konfliktuskezelést, több tárhelyet, törlést, titkosítást és hitelesítést; ezután lehet külön fejlesztési lépést meghatározni.
