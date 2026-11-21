# Javasolt fejlesztési sorrend

**Állapot:** első, felülvizsgálható sorrendjavaslat  
**Időbecslés:** nincs  
**Első cél:** telepíthető PC-s alkalmazás Windowsra és Linuxra.

A sorrend a függőségeket mutatja, nem naptári ütemterv. A felhőszinkronizáció, a pontos technológiai stack és a nyílt forráskódú licenc továbbra sincs eldöntve.

## 0. A PC-s technikai alap kiválasztása

- A PC-s célról és munkafolyamatról lásd a [PC-alkalmazás tervezési vázlatát](../architecture/pc-application-design.hu.md).
- A jelenleg ellenőrzött Windows fejlesztői környezet felállításához lásd a [Windows setup útmutatót](windows-setup.hu.md).
- Döntés a desktop-keretrendszerről, nyelvről, buildrendszerről, csomagolásról és tesztelési eszközökről.
- Rövid technikai próbák a Windows/Linux mikrofonkezelésre, hosszú felvétel folyamatos mentésére, visszaállítására és az offline STT futtathatóságára.
- A közös domain-, alkalmazás- és adapterhatárok jóváhagyása.

**Kilépési feltétel:** a PC-s célplatformokon bizonyítottan megoldható az audio-bemenet és az adatbiztonság; a választott stack rögzítve ADR-ben.

## 1. Helyi hangarchívum és rögzítés

- Új felvétel, leállítás, lejátszás, helyi lista és metaadatok.
- Rendszeres, biztonságos írás rögzítés közben és helyreállítás alkalmazás- vagy folyamatleállás után.
- Az eredeti felvétel elkülönítése a feldolgozott hanganyagtól és átiratoktól.
- Helyi tesztadatok és tesztelési forgatókönyvek; személyes felvételek ne kerüljenek repositoryba.

**Kilépési feltétel:** hosszú felvétel megszakítás után visszaállítható, és az eredeti hang lejátszható marad.

## 2. Import, lejátszás és alapvető PC-s könyvtár

- Támogatott hangfájlok megnyitása fájlválasztóval és többfájlos drag and drop-pal.
- Importáláskor az eredeti fájl megőrzése.
- Lista, részletek, lejátszás, állapotjelzések és hibák.
- Egyelőre ne bővítsük mappákkal, címkékkel vagy más nyitott rendszerezési döntésekkel.

**Kilépési feltétel:** saját felvétel és importált fájl ugyanabban a helyi archívumban biztonságosan kezelhető.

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

## 8. Mobilplatformok

- Android, majd iOS platformréteg kialakítása a közös domain- és alkalmazáslogika fölött.
- Mikrofonengedélyek, háttérrögzítés, fájltárolás, kulcstár és offline modellfuttatás platformonkénti ellenőrzése.
- A macOS desktop-cél támogatása az alkalmazás keretrendszerének és OS-adaptereinek ellenőrzésével.

Ezek a sorrendek és a kiadási elvárások a technológiai próbák eredménye és a felhasználói prioritások alapján módosulhatnak.

## Külön nyitott ág: felhőszinkronizáció

A felhőszolgáltatók és a szinkronizáció jelenleg nyitott követelmény. Ne épüljön be korai, implicit döntésként. Külön kell tisztázni a szolgáltatókat/protokollokat, konfliktuskezelést, több tárhelyet, törlést, titkosítást és hitelesítést; ezután lehet külön fejlesztési lépést meghatározni.
