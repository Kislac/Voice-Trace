# Voice Trace -- Projektkövetelmények és technikai koncepció

**Dokumentumverzió:** 0.7\
**Állapot:** követelményfeltárás / technikai tervezés\
**Dátum:** 2026-11-22\
**Utolsó pontosítás:** 2026-11-28\
**Cél:** Kiinduló projektbrief a GitHub repositoryhoz és a GitHub
Copilot munkájához.

> Ez a dokumentum az eddigi egyeztetés összefoglalója. Nem végleges
> architektúra és nem fejlesztési terv. Ahol egy döntés még nem
> született meg, azt nyitott kérdésként jelöli. A Copilot ne tekintse a
> javaslatokat automatikusan jóváhagyott követelménynek.

------------------------------------------------------------------------

## 1. A projekt célja

A **Voice Trace** többplatformos hangrögzítő, hangarchiváló és
beszédátíró alkalmazás.

Fő céljai:

-   Hangfelvételek készítése és az eredeti hangfájl megőrzése.
-   Hanganyagok automatikus átírása offline és online STT-motorokkal.
-   Magyar és angol nyelv támogatása kiemelt prioritással, de a rendszer
    legyen többnyelvű.
-   Átiratok javítása, verziózása, keresése és exportálása.
-   Opcionális AI-alapú összefoglalók és további feldolgozások.
-   A felhasználó saját tárhelyének használata; az első ütemben saját
    Voice Trace szerver nélkül.

## 2. Platformok

### Eldöntött követelmények

  -----------------------------------------------------------------------
  Platform                            Elvárás
  ----------------------------------- -----------------------------------
  Android                             Teljes értékű mobilalkalmazás

  iOS                                 Teljes értékű mobilalkalmazás

  Windows                             Telepíthető asztali alkalmazás

  Linux                               Telepíthető asztali alkalmazás

  macOS                               Későbbi portolás, már az
                                      architektúrában figyelembe kell
                                      venni
  -----------------------------------------------------------------------

A rendelkezésre álló teszteszközök:

-   Xiaomi Android telefon.
-   iPhone SE 2022 (3. generáció).
-   Windows PC.
-   Linux PC.

### Fejlesztési és terjesztési elvek

-   A forráskód nyilvános GitHub repositoryba kerül.
-   A projekt open-source licenc alatt készül. A pontos licenc még
    kiválasztandó.
-   Első körben Androidon közvetlenül telepíthető APK-k használata
    megfelelő; a Play Store-os publikálás nem előfeltétel.
-   Az iOS App Store-os publikálás későbbi lehetőség.
-   A PC-s változat telepíthető alkalmazás legyen, ne kizárólag
    böngészős PWA.
-   A macOS build lehet későbbi, de a közös kód és platformrétegek ne
    zárják ki.

### Költségelv

-   A kötelező havi előfizetés kerülendő; előnyben részesítendők az
    ingyenes vagy nyílt forrású megoldások és az egyszeri díjas
    szoftverek.
-   Az online STT használatalapú díja elfogadható lehet; az alkalmazás
    ne vállaljon át vagy rejtsen el ilyen költséget.
-   A felhőszolgáltatók saját tárhely- vagy előfizetési díjai a
    felhasználó szolgáltatói fiókjához tartoznak.

## 3. Saját szerver nélküli működés

### Eldöntött követelmények

Az első ütemben mindent saját szerver nélkül kell megoldani.

-   Nem készül saját Voice Trace backend vagy központi
    alkalmazásszerver.
-   Nem készül saját fájltároló szolgáltatás.
-   A forráskód, dokumentáció és kiadások GitHubon lehetnek.
-   A felhasználói hangfelvételek nem kerülnek a GitHubra.
-   A hangfelvételek helyben, a felhasználó eszközén tárolódnak.
-   A felhőszinkronizáció részletei egyelőre nyitott kérdések.

### Felhőszolgáltatásokkal kapcsolatos eddigi elképzelés

A felhasználó saját tárhelyszolgáltatásait szeretné használni. Felmerült
a Google Drive, OneDrive, Dropbox, valamint általános szabványos
protokollok, például WebDAV és S3-kompatibilis tárhely támogatása.

**Fontos:** ez még nem végleges felhőszinkronizációs specifikáció. A
szolgáltatók, szinkronizálási szabályok, konfliktuskezelés, titkosítás
és hitelesítés részletei nyitottak.

### Offline-first működés

-   Internetkapcsolat nélkül is lehessen hangot rögzíteni, a helyi
    felvételeket megnyitni és lejátszani, valamint a már letöltött
    offline STT-modelleket használni.
-   Az online STT-hez vagy felhőszolgáltatáshoz kötött feladatok
    kapcsolat hiányában maradjanak helyben, látható várakozó állapotban;
    a kapcsolat visszatérése önmagában ne indítson nem engedélyezett
    fizetős feldolgozást.
-   Az offline működéshez szükséges alkalmazásadatokat és felvételeket
    helyben kell megőrizni. A pontos helyi tárolási és visszaállítási
    megoldás platformfüggő tervezést igényel.

## 4. Hangrögzítés

### Eldöntött követelmények

-   A mobilalkalmazásokban és a PC-s alkalmazásban legyen hangrögzítési
    lehetőség.
-   Az eredeti hangfelvételt minden esetben meg kell őrizni.
-   Kivétel a felhasználó által kifejezetten megerősített normál felvétel-elvetés:
    csak az aktuális, sikeresen leállított új felvétel törölhető; leállítási
    hiba esetén a részleges hang megmarad. Ablakbezárás és átírási hiba nem
    jelenthet elvetést.
-   A maximális felvételi időt első körben nem korlátozzuk.
-   A folyamatos mentés kötelező követelmény: a hangadatokat rögzítés
    közben rendszeresen, biztonságosan le kell írni a háttértárra, nem
    csak a felvétel leállításakor.
-   A felvétel lezárt képernyő melletti folytatása opcionális
    funkcióként kerüljön a követelmények közé.
-   Más alkalmazás használata közben történő rögzítés lehetőségét is
    vizsgálni kell, az adott operációs rendszer korlátozásainak
    figyelembevételével.
-   Váratlan alkalmazásleállás esetén a lehető legtöbb rögzített
    hanganyag legyen visszaállítható.
-   A Normal Record és a VAR (Voice Activated Recording) Record külön főgombot
    és mellettük külön beállításgombot kapnak. A főgomb az adott mód utolsó,
    sikeresen indított mentett profilját használja; első használatkor az adott
    mód beállítóablakát nyitja. A beállítások szerkesztése vagy a sikertelen
    indítás önmagában nem módosítja a profilt. A két profil független; ha a
    mentett mikrofon indítás előtt hiányzik, látható jelzéssel a rendszer
    alapértelmezett mikrofonjára váltunk.
-   A felhasználó választhassa ki és próbálhassa ki a mikrofonbemenetet.
    Mikrofonvesztéskor az érintett rögzítést le kell állítani és a
    kimaradást jelezni; automatikus tartalék mikrofonra váltás egyelőre
    nem része a célfunkciónak.
-   A felület külön jelezze az aktív mikrofont és a hang lemezre
    mentésének állapotát. A részleges, megszakítás után visszaállítható
    fájlok legyenek felismerhetők; a mikrofon aktív állapota önmagában
    nem jelenthet sikeresen mentett felvételt.
-   Normál rögzítésnél lehessen szüneteltetni és folytatni: folytatáskor
    ugyanabba a hangfájlba íródjon a további hang, ne keletkezzen új fájl.
    Az eltelt idő és a ténylegesen rögzített hang hossza különüljön el.
-   Normál alkalmazásbezáráskor és rendszeraltatáskor az aktív felvételt
    biztonságosan le kell zárni. Ébresztés után alapértelmezés szerint
    ne folytatódjon automatikusan; a folytatás külön választható beállítás
    lehet, a platform lehetőségeinek és a hangkimaradás jelölésének
    figyelembevételével. Lemezbeteléskor a már mentett hang maradjon meg,
    a további veszteségről figyelmeztetni kell.

### VAR (Voice Activated Recording) -- az első Windows-kör része

A hagyományos rögzítés mellett az első Windows-alkalmazásban legyen
VAR (Voice Activated Recording) lehetőség. A hosszabb, akár több napos
megfigyelési időszakok pontos működési és platformkorlátai még
tisztázandók.

-   Az aktiválást első körben hangalapú, állítható hangküszöb vezérelje: az alkalmazás ne
    rögzítse folyamatosan az egész megfigyelési időszakot.
-   Az aktiválás előtti hangból állítható, 1--3 másodperces előpuffer
    kerüljön a felvételbe, hogy a hang eleje lehetőség szerint ne vesszen el.
-   A rögzítés végét állítható csendidő határozza meg; alapértéke
    3 másodperc. Az egyes rögzített
    szakaszok külön hangfájlokba kerüljenek.
-   A hangküszöb és a csendidő a megfigyelés közben is állítható legyen.
    Az aktuális bemeneti jelszint a beállításkor, az aktív rögzítés
    alatt és a szakaszok közötti figyeléskor is legyen látható.
-   A szakaszokhoz a meglévő offline és online átírási lehetőségek is
    legyenek elérhetők, az adott motor és platform képességeinek,
    valamint az online feldolgozásra vonatkozó engedélyeknek megfelelően.
-   A létrejött eredeti hangfájlokat ugyanúgy meg kell őrizni; az
    átírás hibája vagy újrafeldolgozása nem veszélyeztetheti őket.
    Az aktív szakaszra a rögzítés közbeni biztonságos mentés és a
    lehető legnagyobb mértékű helyreállíthatóság követelménye is érvényes.

Az aktiválás és a csend részletes szabályai, az előpuffer kezelése, a
szakaszok rendszerezése és a platformkorlátok még tisztázandók; lásd a
12. fejezetet. A funkció első Windows-körös cél, de ezek a részletek
nem tekinthetők lezárt követelménynek.

### Hangformátumok

A formátum nincs véglegesen kiválasztva. Több formátum támogatása
kívánatos, de ha ez túlzott bonyolultságot okoz, kezdetben egy vagy
néhány formátum is elegendő.

Felmerült formátumok:

-   M4A / AAC
-   WAV
-   FLAC
-   MP3

Az alkalmazásnak a támogatott importformátumokat és a saját rögzítési
formátumot külön is kezelnie kell.
Az első választó jelöltje WAV és MP3, valamint vizsgálandó a veszteségmentes,
tömörített FLAC. Kimeneti opció csak akkor jelenjen meg, ha az adott
Windowsos rögzítési út mellett a folyamatos mentés és a megszakítás utáni
helyreállítás követelménye igazolható. Ha ez MP3-nál nem teljesül, az
eredeti megőrzése mellett külön MP3-export vizsgálandó; a végleges
első formátumkészlet még nyitott.

## 5. Beszédfelismerés (STT)

### Általános követelmények

-   Offline és online beszédfelismerés is legyen.
-   Ha a felvételi profilban átírás van kiválasztva, a feldolgozás a
    felvétellel induljon a választott offline és/vagy online motorral.
    Kikapcsolt átírásnál ne induljon automatikus feldolgozás; a felvétel
    közbeni részleges eredmény a motor és platform képességétől függ.
-   A folyamatos, valós idejű szövegmegjelenítés nem minden motor
    esetében elvárás; az utólagos átírás kötelező.
-   Rögzítés közben törekedni kell folyamatos vagy közel valós idejű
    átírásra offline és online motorral is, amennyiben az adott motor
    támogatja. A kiválasztott átírás a felvétellel induljon; a streamingképes motornál folyamatos részleges eredmény,
    más motor esetén képességeihez illeszkedő, időzített rövid
    feldolgozási ablakok használhatók. A feldolgozási hangrészletek
    memóriája és várakozó sora legyen korlátos; a késés és az esetleges
    átírási kimaradás látható legyen. A részleges eredmény nem végleges
    átirat, és a hang lemezre mentését a feldolgozás nem akadályozhatja.
-   A felvétel utáni, utólagos átírás is legyen támogatott.
-   A rendszer többnyelvű legyen; az elérhető nyelvek az adott modelltől
    vagy szolgáltatótól függenek.
-   Elsődleges teszt- és használati nyelv: magyar és angol.
-   A nyelv automatikus felismerése és kézi megadása is vizsgálandó.
-   A modellválaszték és az STT-szolgáltatók később bővíthetők legyenek.

### Átiratkövetelmények

  -----------------------------------------------------------------------
  Azonosító               Követelmény             Státusz
  ----------------------- ----------------------- -----------------------
    STT-01                  Automatikus átírási    Kötelező
                                                    folyamat; felvétel
                                                    közbeni részleges
                                                    feldolgozás, ha a
                                                    motor támogatja

  STT-02                  Felvétel utáni átírás   Kötelező

  STT-03                  Beszélők automatikus    Opcionális, ha a motor
                          elkülönítése            támogatja
                          (diarizáció)            

  STT-04                  Mondatonkénti           Kötelező
                          időbélyegek             

  STT-05                  Kézi átiratjavítás      Kötelező

  STT-06                  Minden átiratmódosítás  Kötelező
                          verziókövetése          
  -----------------------------------------------------------------------

További következmények:

-   Az eredeti hang, az automatikus átiratok és a felhasználó által
    javított változatok külön kezelendők.
-   Egy új feldolgozás ne írja felül észrevétlenül a korábbi átiratot.
-   Az átiratverziókhoz rögzíteni kell, melyik STT-motor és modell
    készítette őket.
-   Az időbélyegek a hangfelvétel idővonalához kapcsolódjanak.
-   Egy mondatra kattintva a lejátszás ugorhasson az adott mondat
    hangrészletéhez.
-   A diarizáció nem lehet az átírás előfeltétele.
-   Ha az STT-szolgáltató vagy modell nem ad megfelelő időbélyegeket,
    külön alignment megoldás válhat szükségessé.

## 6. Offline STT modellrendszer

### Eldöntött koncepció

Az alkalmazás ne egyetlen beépített STT-modellhez kötődjön.

A felhasználó:

1.  Az alkalmazás hivatalos modellkatalógusából választhasson.
2.  A kiválasztott modellt közvetlenül a modell hivatalos vagy
    megbízható forrásából tölthesse le; ne a Voice Trace saját
    szerveréről.
3.  Saját modellfájlt is hozzáadhasson, ha az támogatott
    futtatókörnyezethez és formátumhoz tartozik.
4.  Később fejlesztői adapterekkel új STT-motorok legyenek hozzáadhatók.

A korábban felmerült 100--200 MB-os modellméret-korlátot eltávolítottuk.
Több gigabájtos modellek is elfogadhatók. A modellméret legyen
választható, a tényleges RAM-, CPU- és GPU-igény pedig legyen
feltüntetve.

A nagyobb modell nem jelent automatikusan jobb felismerést minden
nyelven és minden felvételen; a minőséget tesztelni kell.

### Felmerült offline modellek és futtatókörnyezetek

Ezek vizsgálandó jelöltek, nem mindegyik platformkompatibilitása
igazolt.

  -----------------------------------------------------------------------
  Név                     Típus / szerep          Megjegyzés
  ----------------------- ----------------------- -----------------------
  Whisper                 Többnyelvű              Első offline
                          STT-modellcsalád        referenciajelölt

  whisper.cpp             Whisper                 PC és mobil irányban is
                          futtatókörnyezet        vizsgálandó

  Qwen3-ASR               Többnyelvű STT-modell   Magyar/angol támogatás
                                                  és mobilfuttatás
                                                  ellenőrizendő

  NVIDIA Parakeet         STT-modellek            Elsősorban PC-s
                                                  használat vizsgálandó

  Vosk                    Offline STT toolkit és  Magyar modell minősége
                          modellek                ellenőrizendő

  sherpa-onnx             Több modell futtatására Több platform és
                          alkalmas keretrendszer  modellformátum
                                                  támogatása miatt
                                                  érdekes
  -----------------------------------------------------------------------

Lehetséges hivatalos projektek:

-   whisper.cpp: https://github.com/ggml-org/whisper.cpp
-   Qwen3-ASR: https://github.com/QwenLM/Qwen3-ASR
-   sherpa-onnx: https://github.com/k2-fsa/sherpa-onnx
-   Vosk: https://alphacephei.com/vosk/

A modellkatalógus minden bejegyzésénél lehetőség szerint tárolandó:

-   Modellnév és verzió.
-   Gyártó / karbantartó.
-   Hivatalos letöltési URL.
-   Fájlméret.
-   SHA-256 vagy más ellenőrző összeg.
-   Licenc és felhasználási feltételek.
-   Támogatott nyelvek.
-   Támogatott platformok és futtatókörnyezet.
-   Becsült RAM-, CPU- és GPU-igény.
-   Streaming, időbélyegzés és diarizáció képességei.

A letöltés előtt ellenőrizni kell a forrás hitelességét, a fájl
integritását és a licencet.

### Egyéni modellek

-   Támogatni kell a kiválasztott futtatókörnyezetek modellfájljainak
    kézi hozzáadását.
-   A rendszer ellenőrizze a modell és a futtatókörnyezet
    kompatibilitását.
-   Nem követelmény, hogy tetszőleges modell automatikusan működjön.
-   Később legyen lehetőség egyedi STT-adapterek fejlesztésére.
-   A modellkatalógus és a futtatómotorok kezelése legyen elkülönítve.

## 7. STT-motor kiválasztása és hibakezelés

### Eldöntött követelmények

-   A felhasználó választhassa ki az alapértelmezett STT-motort.
-   Ne válasszon az alkalmazás önállóan másik motort pusztán azért, mert
    az gyorsabbnak vagy pontosabbnak tűnik.
-   Ha egy motor nem érhető el vagy hibával leáll, az eredeti
    hangfelvétel maradjon meg.
-   A feldolgozás állapota és hibája legyen látható.
-   Automatikus motorváltás csak külön felhasználói engedéllyel
    történhet.
-   Motorváltás esetén rögzíteni kell, hogy melyik motor készítette az
    adott átiratot.

## 8. Online STT -- OpenAI

### Eldöntött irány

-   Első online STT-szolgáltatóként az OpenAI API használata.
-   A felhasználó a saját API-kulcsát adja meg.
-   A hívások közvetlenül a kliensalkalmazásból történnek; az első
    ütemben nem készül saját proxy/backend.
-   Az API-kulcsot biztonságos, platformspecifikus titoktárolóban kell
    tárolni.
-   Az API-kulcs nem kerülhet a GitHub repositoryba, naplókba vagy a
    felhőben szinkronizált felvételadatok közé.
-   Az online átírás használatalapú költségű; a költség és az árak
    változhatnak.

Az OpenAI jelenlegi dokumentációját a fejlesztés megkezdésekor újra
ellenőrizni kell:
https://developers.openai.com/api/docs/guides/speech-to-text

A felhasználó által megadott API-kulcs biztonságos tárolása
platformonként eltérő megoldást igényelhet (Android Keystore, iOS
Keychain, Windows Credential Manager/DPAPI, Linux Secret Service, macOS
Keychain).

**Fontos:** a böngészős PWA-ban megadott hosszú életű API-kulcs védelme
nem egyenértékű a natív operációs rendszer titoktárolójával. A
telepíthető PC-s alkalmazás az elsődleges PC-s cél.

## 9. Egységes STT Engine interfész -- architekturális javaslat

Javasolt elv: a Voice Trace közös STT-rétege ne függjön egyetlen
modell vagy szolgáltató API-jától.

A motorok egységes interfészen keresztül legyenek elérhetők. Az
interfész kezelje legalább:

-   motor és modell azonosítója, verziója;
-   támogatott nyelvek és képességek;
-   fájlalapú átírás;
-   streaming / élő átírás, ha támogatott;
-   megszakítás és feldolgozási állapot;
-   átiratszegmensek és időbélyegek;
-   beszélőazonosítók, ha támogatottak;
-   hibák és diagnosztikai információk;
-   modell- és szolgáltató-specifikus beállítások.

A képességeket minden motor esetében deklarálni kell. A közös felület ne
feltételezze, hogy minden modell támogatja a streaminget, diarizációt
vagy szó szintű időbélyegeket.

Ez javasolt architekturális irány, a konkrét interfész és adattípusok
még tervezendők.

## 10. PC-s alkalmazás

### Eldöntött követelmények

  -----------------------------------------------------------------------
  Azonosító               Követelmény             Státusz
  ----------------------- ----------------------- -----------------------
  PC-01                   Telepíthető asztali     Kötelező
                          alkalmazás              

  PC-02                   Windows támogatás       Kötelező

  PC-03                   Linux támogatás         Kötelező

  PC-04                   Későbbi macOS-port      Kötelező
                          lehetősége              architekturális
                                                  szempont

  PC-05                   Külső hangfájlok        Kötelező
                          importálása             

  PC-06                   Drag & drop, egy vagy   Kötelező
                          több fájl               

  PC-07                   Több felvétel kötegelt  Kötelező
                          feldolgozása            

  PC-08                   Keresés az összes       Kötelező
                          felvétel teljes         
                          átiratában              
  -----------------------------------------------------------------------

További viselkedési elvárások:

-   Importáláskor az eredeti fájl maradjon meg.
-   Több fájl feldolgozása háttérben, követhető feladatokként
    történhessen; az offline és online munkák párhuzamos futtatása is
    legyen lehetséges.
-   Egy fájl hibája ne állítsa le a teljes köteget.
-   A feldolgozási sor és az egyes feladatok állapota legyen követhető.
-   Keresési találatra kattintva megnyitható legyen a felvétel és a
    megfelelő átiratrészlet.
-   A PC-s alkalmazás legyen alkalmas nagyobb offline modellek
    kezelésére is.

### Az első Windows-alkalmazás elkészülési határa

Az első használható Windows-alkalmazáshoz az import és az offline
átírás önmagában nem elegendő. A következő célok is a Windows első
köréhez tartoznak; a pontos működési szabályok és a külső szolgáltatások
használatának feltételei a 12. fejezetben jelzett nyitott kérdések.

-   Mikrofonos rögzítés és VAR (Voice Activated Recording), folyamatos
    lemezre írással, az eredeti hang megőrzésével és megszakítás utáni
    helyreállíthatósággal. A hangaktiválás részletes érzékelési,
    előpuffer- és csendkezelési szabályai még nyitottak.
-   A saját felvételek alapértelmezett helyi mappába kerüljenek. A
    rögzítési hely, a sima mappa vagy dátum/óra szerinti almappázás,
    valamint a fájlnév prefixe, suffixe és dátum-/időelemei legyenek
    beállíthatók. A kezdő értékek és a névütközések kezelése még
    tisztázandó. Javasolt alapnév: `Recording-[YYYY-MM-DD]_[HH-MM-SS]`,
    helyi dátummal és idővel; a felhasználó dátum-/időelemeket,
    szabad prefixet és suffixet, valamint `[00001]` alakú számlálót
    illeszthessen a mintába. A felülírás tilos; az ütközés pontos
    feloldása és a stabil belső azonosító még tisztázandó.
-   Az importált és saját hangok offline átírása mellett legalább egy
    jó minőségű külső STT API is legyen használható. A szolgáltató
    minőségi kiválasztási szempontjai, adatküldési engedélye és
    költségvédelmi szabályai külön tisztázandók; az első jelölt OpenAI.
-   Több felvétel kötegelt átírása, valamint online és offline
    feladatok párhuzamos futtatása legyen lehetséges. Az eredmények
    külön verziók, nem írhatják felül egymást vagy az eredeti hangot.
-   Rögzítés közben legyen elérhető élő átírás offline, online vagy a
    két mód egyidejű használatával, az adott motorok tényleges
    képességeihez igazodva. A részleges eredmény különüljön el a
    lezárt átirattól; nem streamingképes motornál közel valós idejű,
    rövid ablakokkal történő feldolgozás is elfogadható. A késés legyen
    látható, az átírás hibája ne szakítsa meg a hangrögzítést.
-   Legyen időbélyeges, értelmes szakaszokra bontott, kereshető
    átirat, a megfelelő hangrészhez ugrással. Mondatszintű
    időbélyegzés a cél; a hiányzó vagy becsült időadatot nem szabad
    mért, pontos időbélyegként megjeleníteni. A beszélőazonosító
    opcionális adat, ha a motor támogatja.
-   Készülhessen összefoglaló az azonosítható átiratverzióból. Az
    összefoglalás első körben használt motorja és offline/online módja
    még tisztázandó; az alapvető rögzítés és átírás ettől függetlenül
    működjön.
-   A felvétel, az átiratverziók és a feldolgozási feladatok
    összerendelése ne fájlnéven vagy pusztán útvonalon alapuljon.
    Külső átnevezés vagy áthelyezés ne szakítsa el észrevétlenül a
    kapcsolatot; bizonytalan egyezésnél ne történjen téves automatikus
    hozzárendelés. A pontos azonosítási és újracsatolási módszer nyitott.
-   A hangok és a katalógus együtt legyenek menthetők és
    helyreállíthatók; egy hibás fájl ne állítsa le a többi feldolgozását.
    Az első kör használhatóságát telepített Windows-alkalmazáson,
    hosszabb felvétellel és megszakítás utáni helyreállítással is
    ellenőrizni kell.

Az első Windows-kör után az Android következik, majd a többi
célplatform; ha mindegyik elérte a saját első használható állapotát,
a további fejlesztés párhuzamosan folytatható. Ez függőségi irány,
nem naptári fejlesztési ütemterv.

### PC-s felület -- eddigi koncepció

Ez csak felületi elképzelés, nem végleges dizájn:

1.  Bal oldali navigáció: összes felvétel, kedvencek, mappák, címkék,
    feldolgozási sor.
2.  Középső felvétellista: cím, dátum, hossz, feldolgozási állapot.
3.  Új felvétel indítása és külső fájlok importálása.
4.  Részletes nézet: hanghullámforma, lejátszó, mondatonkénti átirat,
    időbélyegek.
5.  Átiratszerkesztő és verziótörténet.
6.  Opcionális AI-eszközök: összefoglalás, teendők, kulcsszavak.

A PC-s felület ne csak a mobilfelület nagyított változata legyen; legyen
kényelmes hangarchívum- és átiratkezelő munkaállomás.

### Fájl- és mappakezelés, kötegelt átírás és export

**Állapot:** 2026-11-22-én egyeztetett követelmények; a megvalósítás
és a technikai részletek ellenőrzése még hátravan. A jelenlegi fejlesztési
cél a Windows; a közös működés ne zárja ki a későbbi platformokat.

#### Könyvtár és kijelölés

-   Egy közös **Hozzáadás** műveletből külön választható legyen egy
    vagy több hangfájl, illetve egy mappa. A forrásfájlok az eredeti
    helyükön maradnak; eltávolításuk a könyvtárból nem törli őket.
-   A hozzáadott mappák és az egyedileg hozzáadott fájlok hivatkozásai
    alkalmazás-újraindítás után is maradjanak meg. Egyedi fájlnál a
    szülőmappa jelenjen meg a fában, de a többi fájl ettől még ne
    kerüljön a könyvtárba. A teljes mappa külön is hozzáadható.
-   Bal oldalon kibontható mappafa, középen a kiválasztott mappa
    hangfájljai jelenjenek meg. A mappafa sávja húzással átméretezhető
    legyen. A hozzáadott teljes mappa almappái is felfedezhetők legyenek.
-   Jelölőnégyzettel lehessen választani a közvetlen fájlok és az
    almappák fájljait is tartalmazó lista között. Rekurzív nézetben a
    relatív mappa is látszódjon. A megjelenítés hatóköre ne változtassa
    meg észrevétlenül egy átírási vagy exportművelet hatókörét.
-   Egy vagy több fájl legyen kijelölhető. Mappán indított átírásnál
    és exportnál külön választható legyen a közvetlen vagy a teljes
    almappafára kiterjedő hatókör; a művelet előtti összesítés mutassa
    a kiválasztott hatókört és fájlszámot.
-   Átfedő mappák és egyedi hozzáadások esetén ugyanaz a fájl ne
    jelenjen meg kétszer ugyanabban a listában, és ugyanabban a
    kötegben se kerüljön kétszer feldolgozásra. Az elérhetetlen
    mappákat, fájlokat és hozzáférési hibákat jelezni kell. A bejárás
    ne kerüljön ciklusba, és nagy mappafáknál se blokkolja a felületet.

#### Kötegelt átírás

-   A kijelölt fájlok vagy a kiválasztott mappahatókör átírása egy
    művelettel indítható legyen. A modell és a beszéd nyelve egyszer
    választható a kötegre; alapértelmezésben a fájlok sorban
    dolgozódjanak fel, a felhasználó pedig párhuzamos feldolgozást is
    beállíthasson.
-   Az állapot és a haladás fájlonként követhető legyen; egy fájl hibája
    ne állítsa le a többi feladatot. A sikerek és hibák legyenek
    egyértelműen láthatók. A főnézet és a feldolgozási sor mutassa a
    feldolgozott és az összes feladat számát a teljes megőrzött sorra;
    a sikeres, sikertelen, futó és várakozó feladatok külön is
    követhetők legyenek. A feldolgozott szám a sikeres és sikertelen
    feladatokat egyaránt tartalmazza.
-   A beállításokban legyen automatikus vagy kézi CPU-szálkeret, valamint
    külön állítható egyidejű fájlszám. Automatikus módban a logikai
    processzorok száma alapján egy szál lehetőleg szabadon marad;
    alapértelmezésben egy fájl fusson. A párhuzamos folyamatok osztozzanak
    a szálkereten, számuk ne haladja meg azt, és a nagyobb memóriaigényre
    figyelmeztetni kell. Az új beállítás a következő futásra érvényes.
-   Szüneteltetéskor a már futó fájlok befejeződhetnek, de új fájl ne
    induljon. A futó és várakozó feladatok modelljei feldolgozás közben
    ne legyenek törölhetők vagy felülírhatók.
-   A feldolgozási sor külön listája a várakozó és futó, illetve a
    korábbi sikeres és sikertelen feladatokat különítse el. A sor ebből
    az ablakból is folytatható legyen. Az egyes nem futó feladatok
    eltávolíthatók, a sikertelenek ismét várakozóvá tehetők legyenek;
    a feladat eltávolítása az eredeti hangot és az átiratokat nem törli.
-   Minden új átírás külön átiratverziót hozzon létre akkor is, ha a
    hangnak már van átirata. A korábbi verziók és az eredeti hang
    maradjanak meg.
-   A sor, a feladatok és állapotaik újraindítás után is maradjanak
    meg; a folytatásról a felhasználó döntsön, az ne induljon magától.
    A megszakadt aktív fájl folytatáskor az elejétől induljon, de a már
    sikeresen mentett feladatok ne készüljenek el ismét. Időközben
    eltűnt vagy hozzáférhetetlen forrásnál az adott feladat hibája
    legyen látható.

#### Lejátszás és időzített átirat

-   A kiválasztott hanghoz tartozzon lejátszó, idővonal, hullámforma és
    átiratverzió-választó. Lehessen lejátszani, szüneteltetni és az
    idővonalon ugrani. A hullámforma készítése hosszú hangnál se
    blokkolja a felületet; hibája látható legyen, és ne rejtse el az
    egyébként használható lejátszót.
-   Valóban időzített átirat esetén a lejátszott szegmens legyen
    kiemelhető, és a szövegre kattintva lehessen a megfelelő pontra
    ugrani. A pontosságot az adott motor és az esetleges illesztés
    képességei határozzák meg. A meglévő mondatszintű követelmény
    teljesülését külön igazolni kell: a motor szegmense nem feltétlenül
    mondat.
-   A régi, időzítés nélküli átiratok olvashatók és exportálhatók
    maradjanak; nem szabad hozzájuk kitalált időbélyeget rendelni.
    Időzítésükhöz újrafeldolgozás vagy külön illesztés szükséges.
    A jelenlegi Whisper-megvalósítás az új átírásokhoz
    szegmensidőzítést is ment; a korábbi, csak szöveges verziók nem
    kapnak visszamenőleg időbélyeget.

#### Átiratok exportja

-   Egy átirat, kijelölt fájlok vagy egy mappa átiratai exportálhatók
    legyenek; mappánál a közvetlen és a rekurzív hatókör is választható.
    Tömeges exportban a relatív almappaszerkezet maradjon meg.
-   Támogatandó formátum a gépi feldolgozásra alkalmas, dokumentált,
    verziózott sémájú JSON, továbbá TXT, SRT és VTT. A JSON őrizze meg
    a rendelkezésre álló szöveget, szegmenseket, időzítést,
    beszélőazonosítókat és átirat-metaadatokat; a hiányzó adatot ne
    találja ki. A teljes helyi gépi útvonal alapértelmezésben ne
    kerüljön az exportba. SRT/VTT csak ténylegesen időzített átiratból
    készülhet; a beszélők jelölése a formátum és a rendelkezésre álló
    adatok függvénye.
-   Alapértelmezésben a legfrissebb átiratverzió exportálódjon, de
    választható legyen minden verzió, illetve fájlonként más verzió is.
    A fájl- és verziónevek ne okozzanak észrevétlen adatvesztést.
-   Létező célfájlnál a felhasználó választhasson kihagyás,
    átnevezés vagy kifejezett felülírás között. Az export előzetesen
    jelezze az időzítés hiánya miatt nem exportálható átiratok számát;
    az eredményösszesítés fájlonként jelezze a kihagyásokat és hibákat.
    Ha semmi nem exportálható, ne jelenjen meg sikeres exportként; az
    alkalmazás magyarázza el az okot, és ajánlja fel a TXT/JSON-t.
-   Az eredeti hangok exportja nem következik az átiratok exportjából;
    a hang és átirat együttes exportjának részletei továbbra is nyitottak.

A felület új elemeire is vonatkoznak a témázási, lokalizációs és
akadálymentes használati elvek. A konkrét JSON-séma, fájlelnevezés,
azonosságkezelés, időzítési és illesztési megoldás, valamint a
lejátszó és hullámforma technológiája még tervezendő és ellenőrzendő.

### Kurzorhoz diktálás -- későbbi, külön PC-s funkció

-   Billentyűkombinációval lehessen diktálást indítani, és a
    felismert beszédet más alkalmazás aktív, szerkeszthető szövegmezőjébe
    a kurzornál bevinni. A használati élmény a Windows `Win+H`
    diktálási funkciójához hasonló; ez nem köti ki ugyanannak a
    billentyűkombinációnak a használatát.
-   A diktálás a felhasználó által választott STT-motorral és modellel
    működjön. A motorok és modellek képességeit, a támogatott nyelveket
    és platformkorlátokat figyelembe kell venni; nem feltételezhető,
    hogy minden motor támogat folyamatos, valós idejű átírást.
-   Offline és online motor használatakor is az általános
    motorválasztási, hibakezelési, adatvédelmi és online feldolgozási
    engedélyezési követelmények érvényesek. A diktálás külön
    munkafolyamat: nem negyedik hangarchívum-rögzítési mód, nem
    helyettesíti a meglévő rögzítési és átírási funkciókat, és nem
    veszélyeztetheti a megőrzött eredeti felvételeket.

A támogatott célalkalmazások és mezők köre, a gyorsbillentyű hatóköre és
a működés további részletei nyitottak; lásd a 12. fejezetet. A
kurzorhoz diktálás **nem része az első használható Windows-alkalmazásnak**;
a funkcióhoz nem tartozik meghatározott fejlesztési ütem.

### Szövegfelolvasás (TTS) -- hosszú távú funkció

Később a szöveg és az átiratok hangos felolvasását is támogatni szeretnénk
offline és online motorokkal. Ez külön funkció, **nem része az első
használható Windows-alkalmazásnak**. A felolvasás nem módosíthatja az
eredeti hangfelvételeket vagy az átiratverziókat; online szolgáltatóhoz
szöveg csak külön, tudatos engedélyezés alapján kerülhet. A célfelületek,
hangok, nyelvek, kimeneti hang mentése, költségkezelés és pontos
motorválasztás még tisztázandók; lásd a 12. fejezetet. A funkcióhoz nem
tartozik fejlesztési ütem.

### Megjelenési témák -- minden platformon

-   A felület kezdetben világos és sötét témát támogasson, amelyek
    közül a felhasználó választhat.
-   A felületi elemek színei központilag meghatározott, jelentésük
    szerinti témaszínekhez kapcsolódjanak, ne az egyes elemekben
    rögzített színértékekhez. Ez az újonnan hozzáadott elemekre és
    állapotaikra is vonatkozik.
-   A témarendszer tegye lehetővé további témák későbbi egyszerű
    létrehozását anélkül, hogy minden felületi elemet külön át kellene
    írni. További témák létrehozása kezdetben nem kötelező.
-   A szövegek, vezérlők és állapotjelzések mindkét témában
    olvashatók és megkülönböztethetők legyenek.

### Felületi lokalizáció -- minden platformon

-   Az alkalmazás felülete több nyelvet támogasson; az alapértelmezett
    nyelv az angol. A magyar fordítás az angollal párhuzamosan
    készülhet és támogatandó.
-   A felhasználó számára megjelenő alkalmazásszövegek -- többek között
    feliratok, gombok, üzenetek, hibák és akadálymentesítési címkék --
    fordítási erőforrásokból származzanak, ne a felületi elemekbe
    közvetlenül beírt szövegekből.
-   Új nyelv lehetőleg egy-két fordítási fájl elkészítésével legyen
    hozzáadható, a felületi elemek átírása nélkül. A rendszer kezelje a
    változókat és a nyelvfüggő többes számot, valamint a dátumok,
    időpontok és számok nyelvi formázását.
-   A felületi nyelv külön fogalom a hangfelvétel és az STT által
    támogatott nyelvek nyelvétől; az utóbbiakat a motor és a modell
    képességei határozzák meg.

### PC-s további javaslatok -- még nem elfogadott követelmények

-   Külső átiratok importálása (TXT, SRT, VTT, JSON).
-   További billentyűparancsok a diktáláson kívül.
-   Külső mikrofon kiválasztása.
-   Több felvétel együttes keresése és szűrése.

## 11. AI-funkciók

### Eddigi döntés

Az AI-funkciók opcionálisak legyenek, ne legyenek szükségesek az
alapvető rögzítéshez és átíráshoz.

Felmerült funkciók:

-   Rövid összefoglaló (summary).
-   Részletes összefoglaló.
-   Főbb pontok kiemelése.
-   Teendők és feladatok kigyűjtése.
-   Kulcsszavak, témák, nevek és dátumok kiemelése.

A szolgáltató, a modellek, az API-kulcs kezelése és az AI-funkciók
pontos köre még tisztázandó.
Az első Windows-körben összefoglaló készítése cél; hogy ez offline,
online vagy mindkét módon történjen, és melyik modell készítse,
egyelőre nyitott. Az összefoglaló kapcsolódjon a forrásul használt
átiratverzióhoz, és ne legyen előfeltétele a rögzítésnek vagy átírásnak.

## 12. Nyitott kérdések

Ezekről még nem született végleges döntés. A Copilot ne találja ki a
válaszokat, és ne tekintse őket lezárt követelménynek.

### Felhőszinkronizáció

-   Mely szolgáltatók legyenek támogatva elsőként?
-   Google Drive, OneDrive, Dropbox, WebDAV, S3-kompatibilis tárhely?
-   Egyidejűleg több tárhely használható legyen?
-   Mi legyen a szinkronizáció forrása és konfliktuskezelése?
-   Hogyan működjön offline állapotban és több eszköz között?
-   Milyen titkosítás szükséges?

### Adatvédelem és biztonság

-   Helyi fájlok titkosítása szükséges-e?
-   Felhasználó által megadott titkosítási kulcs?
-   Törlési és visszaállítási szabályok?
-   Hogyan menthető és állítható vissza együtt a helyi katalógus,
    a saját rögzítés és a külső helyen maradó importált hang?
-   API-kulcsok és hozzáférési tokenek tárolása.
-   Naplózás és diagnosztika adatvédelmi korlátai.

### Átiratok és feldolgozás

-   A valós idejű átirat hogyan kapcsolódjon az utólagos, pontosabb
    átirathoz?
-   Mely offline és online motorok szolgáltatnak élő, illetve
    utólagos átírást? Hogyan jelenjen meg a két párhuzamos élő
    eredmény, és hogyan kezeljük a csak utólagos feldolgozásra képes
    motorokat?
-   A véglegesnek jelölt vagy kézzel javított szöveg hogyan védhető az
    újrafeldolgozás felülírásától?
-   Pontos időbélyeg-formátum, alignment megoldás és a hiányzó vagy
    becsült időadat jelölése.
-   Diarizáció és beszélőnevek szerkesztése.
-   Nyelvfelismerés és többnyelvű, kódváltásos beszéd kezelése.
-   Mikor kerüljön egy importált vagy lezárt saját felvétel a sorba,
    milyen legyen az újraindítás utáni folytatás és a hiba utáni
    újrapróbálás? Javaslat: lezárás után automatikus offline sorba
    állítás, tartós feladatállapot és látható, felhasználó által
    indított újrapróbálás; ez még nem jóváhagyott szabály.

### STT-modellek

-   Pontosan mely modellek kerüljenek az első hivatalos katalógusba?
-   Milyen modellformátumok legyenek elsőként támogatva?
-   Mely futtatókörnyezetek legyenek az elsődlegesek?
-   Mobilon mely modellek és méretek reálisak?
-   Modellfrissítés, eltávolítás, tárhelykezelés.
-   Licenc- és forrásellenőrzési folyamat.
-   Modellletöltés folytatása megszakítás után.

### Hangfájlok

-   Alapértelmezett rögzítési formátum és minőség.
-   Támogatott importformátumok.
-   Hang normalizálása, csatornák, mintavételi frekvencia.
-   VAR (Voice Activated Recording) esetén mit jelentsen a szünet és
    folytatás? Normál felvételnél egyetlen fájlba folytatódik a hang.
-   Sérült vagy részleges felvételek helyreállítása.
-   Mi legyen a saját rögzítések alapmappája, az almappázás és
    fájlnévminta alapértéke? Hogyan kezeljük a névütközést és a
    beállítások módosítását meglévő felvételek mellett?
-   Milyen stabil felvételazonosító és ellenőrzési módszer alapján
    találjuk meg a külsőleg átnevezett vagy áthelyezett fájlokat?
    Mi történjen, ha a fájl hiányzik vagy több egyezés is lehetséges?

### VAR (Voice Activated Recording)

-   A hangalapú aktiválás küszöbét hogyan mérjük, állítsuk be és
    igazítsuk a környezeti zajhoz? Hogyan szűrjük a rövid zajokat?
-   Az 1--3 másodperces előpuffer alapértéke mennyi legyen? Hogyan
    kezeljük a megfigyelés indítását, amikor
    még nem áll rendelkezésre a teljes előzmény?
-   A csendidő mikor induljon és mi indítsa újra? A megfigyelés közbeni
    módosítás mikortól lépjen életbe?
    A lezárást megelőző csend maradjon-e a fájlban? Hogyan kezeljük az
    újabb aktiválást közvetlenül egy szakasz lezárása után, illetve az
    előpuffer esetleges átfedését?
-   Szükséges-e minimális aktiválási idő, minimális vagy maximális
    szakaszhossz, illetve külön indítási és leállítási küszöb a rövid
    zajok és a gyakori ki-be kapcsolás kezelésére?
-   A külön fájlokat hogyan csoportosítsuk egy megfigyelési
    munkamenethez? Milyen időbélyegek, megszakítások és kimaradt
    időközök legyenek láthatók, és hogyan kapcsolódjanak ezek a
    szakaszok átirataihoz és a kereséshez?
-   Az átírás aktív szakasz közben vagy a lezárás után induljon, illetve
    a hosszú munkamenetben keletkező sok fájl feldolgozási sora hogyan
    működjön? Milyen online feltöltési és költségjóváhagyási szabályok
    vonatkozzanak rá?
-   Hol és meddig tárolható az aktiválás előtti puffer, beleértve a
    soha nem aktiválódó hangot? Milyen adatvédelmi tájékoztatás és
    törlési viselkedés szükséges?
-   Mely platformokon és milyen feltételekkel működjön több órán vagy
    napon át, például háttérben vagy lezárt képernyővel? Hogyan legyen
    látható az aktív mikrofonfigyelés?
-   Mi történjen tárhelyhiány, akkumulátor-lemerülés, mikrofon- vagy
    jogosultságvesztés, operációs rendszer általi leállítás, illetve
    alkalmazáshiba esetén? Hogyan jelezzük a hibát, az esetleges
    kimaradást és a visszaállítható adatokat?

### Diktálás

-   Mely külső alkalmazások és szerkeszthető szövegmezők támogathatók?
    Hogyan kerüljük el a jelszómezőkbe és más érzékeny mezőkbe írást?
-   A billentyűkombináció csak az alkalmazáson belül vagy globálisan is
    működjön? Módosítható legyen-e, és hogyan kezeljük a rendszerrel
    vagy más alkalmazásokkal való ütközéseket?
-   Hogyan induljon és álljon le a diktálás, hogyan legyen látható az
    aktív mikrofon, és mi történjen, ha a célmező vagy a fókusz
    megváltozik?
-   A szöveg folyamatosan vagy csak a feldolgozás végén kerüljön a
    célmezőbe? Hogyan kezeljük a részleges és javított eredményeket,
    illetve a nem streamingképes motorokat?
-   A diktálás hangja megőrzendő felvétel legyen-e, és hogyan
    kapcsolódjon a jegyzethez és az átiratverziókhoz? Hogyan védjük a
    meglévő jegyzet tartalmát hiba vagy megszakítás esetén?
-   Mely PC-s platformokon, milyen jogosultságokkal és technikai
    korlátokkal működjön, különösen külső alkalmazások esetén?

### Szövegfelolvasás (TTS)

-   Mely szövegek és átiratverziók legyenek felolvashatók, és hogyan
    működjön a kijelölt rész vagy a lejátszás szüneteltetése?
-   Milyen offline és online motorok, hangok és nyelvek legyenek
    elérhetők; milyen képességeket kell motorról motorra jelezni?
-   Tároljuk-e a létrehozott hangot, és hogyan kezeljük a
    szolgáltatói adatküldési hozzájárulást és a költségeket?

### Keresés és rendszerezés

-   A fenti fájlrendszeri mappakezelésen túli rendszerezés, címkék és
    kedvencek.
-   Metaadatok és jegyzetek.
-   Keresés az átiratok mellett összefoglalókban is.
-   Szűrés dátum, nyelv, modell, beszélő és címke alapján.

### Megjelenési témák

-   Mi legyen az alapértelmezett téma, és kövesse-e az alkalmazás az
    operációs rendszer beállítását?
-   Hogyan őrizzük meg és szinkronizáljuk a témaválasztást?
-   Később csak az alkalmazás fejlesztői, vagy a felhasználók is
    létrehozhassanak egyéni témákat?

### Felületi lokalizáció

-   Hogyan választható ki és őrződik meg a felületi nyelv? Követhető-e
    opcionálisan az operációs rendszer nyelvi beállítása?
-   Mi történjen, ha egy támogatott nyelv valamely fordítása hiányzik,
    vagy az operációs rendszer nyelve nem támogatott?

### Export

-   A jóváhagyott TXT, SRT, VTT és JSON mellett PDF vagy más formátumok.
-   Eredeti hang és átirat együttes exportja.
-   A JSON pontos sémája és kompatibilitási szabályai, az
    exportfájlok elnevezése és a beszélőjelölések formátumspecifikus
    részletei.

### Open-source projekt

-   Végleges licenc (MIT, GPL-3.0 vagy más).
-   Harmadik féltől származó modellek és könyvtárak licenceinek
    kezelése.
-   Hozzájárulási irányelvek (CONTRIBUTING).
-   Biztonsági hibák bejelentésének folyamata.

### Költség és automatikus online feldolgozás

-   Kell-e minden fizetős online STT-feldolgozás előtt külön
    felhasználói jóváhagyás, vagy elegendő egy előzetesen bekapcsolt
    automatikus feldolgozási beállítás?
-   Szükséges-e költségkeret, becsült díjmegjelenítés vagy más
    költségvédelmi beállítás az API-hívások előtt?
-   Milyen felhasználói engedély szükséges ahhoz, hogy a hangfelvétel
    automatikusan külső STT-szolgáltatóhoz kerüljön?

------------------------------------------------------------------------

## 13. Copilotnak szóló projektirányelvek

A következő elveket a projekt fejlesztése során tartsd be:

1.  **Ne találj ki lezárt követelményt.** A fenti nyitott kérdéseket
    jelöld nyitottnak, és kérj döntést, ha a megoldásuk szükséges.
2.  **Ne vezess be saját szervert vagy kötelező backend szolgáltatást.**
    Az első ütem saját szerver nélkül működjön.
3.  **Ne tölts fel hangfelvételeket vagy személyes adatokat GitHubra.**
4.  **Az eredeti hangfelvétel megőrzése elsődleges.** Az átírás hibája
    vagy újrafeldolgozása nem veszélyeztetheti az eredeti fájlt.
5.  **Az STT legyen szolgáltató- és modellfüggetlen.** Ne építsd a
    teljes alkalmazást közvetlenül egyetlen modell API-ja köré.
6.  **A modellkatalógus ne legyen a modellfájlok tárhelye.** A
    modellfájlok a hivatalos vagy megbízható forrásból töltődjenek le.
7.  **Minden modell és futtatókörnyezet licencét ellenőrizni kell.**
8.  **A platformfüggetlen üzleti logikát válaszd el a natív
    platformfunkcióktól.**
9.  **A macOS-port lehetőségét már most vedd figyelembe.**
10. **Az API-kulcsokat és tokeneket soha ne tárold a forráskódban vagy a
    repositoryban.**
11. **A modellképességeket futásidőben vagy deklarált metaadatokból
    kezeld.** Ne feltételezd, hogy minden motor támogat minden funkciót.
12. **A verziózott átiratokat ne írd felül.** Minden módosítás és új
    feldolgozás legyen visszakövethető.
13. **A hibák legyenek izoláltak.** Egy hangfájl vagy modell hibája ne
    tegye használhatatlanná a teljes alkalmazást.
14. **Dokumentáld a technikai döntéseket.** A fontos architekturális
    döntésekhez készüljenek ADR-ek (Architecture Decision Records).
15. **Ne készíts fejlesztési időtervet vagy ütemezést, amíg a
    felhasználó ezt külön nem kéri.** Jelenleg a cél a technikai
    követelmények tisztázása.
16. **A felületet témázhatóan készítsd.** Az új elemek és állapotaik
    színeit központi, jelentés szerinti témaszínekből használd, ne
    rögzítsd őket közvetlenül az elemekben; a világos és sötét témában
    is ellenőrizd az olvashatóságot.
17. **A felületet lokalizálhatóan készítsd.** Az új vagy módosított,
    felhasználónak megjelenő alkalmazásszövegeket fordítási
    erőforrásokban kezeld, ne közvetlenül a felületi elemekben; a
    változókat és többes számokat is a lokalizációs megoldás kezelje.

## 14. Javasolt projektalapú dokumentumok

Ezek később hasznosak lehetnek a repositoryban:

-   `README.md` -- projektbemutató.
-   `REQUIREMENTS.md` -- ez a követelménylista.
-   `ARCHITECTURE.md` -- jóváhagyott rendszerarchitektúra.
-   `DECISIONS/` -- architekturális döntési naplók.
-   `CONTRIBUTING.md` -- közreműködési irányelvek.
-   `SECURITY.md` -- biztonsági hibák bejelentése és biztonsági elvek.
-   `LICENSE` -- kiválasztott open-source licenc.

**A jelen dokumentum nem jelenti azt, hogy a fenti architektúra vagy
technológiai választások már véglegesek. A jóváhagyott követelményeket
és a nyitott kérdéseket külön kell kezelni.**
