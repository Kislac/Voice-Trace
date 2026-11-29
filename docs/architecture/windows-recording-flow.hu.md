# Windowsos rögzítési folyamat - tervezési javaslat

**Állapot:** egyeztetendő terv, nem jóváhagyott működési specifikáció. Nem fejlesztési ütemterv. A [v0.7-es követelmények](../../requirements/requirements-v0.7.hu.md) az irányadók; az ott nyitott kérdéseket ez a dokumentum nem dönti el.

## Kiinduló állapot és cél

A Windows-alkalmazás jelenleg egy felső sávban lévő Record / Stop recording gombbal készít 16 kHz-es, mono PCM WAV-ot, folyamatos lemezre írással. A mentési mappa választható, az alaphely `%USERPROFILE%\Voice Trace\Recordings`. A fájl a leállítás után jelenik meg a könyvtárban. Nincs még külön rögzítési párbeszédablak, hanghullám, VAR (Voice Activated Recording), felvételhez kötött automatikus átírás vagy más kimeneti formátum. Egy WAV méretkorlátja miatt a többnapos rögzítéshez szakaszolás kell.

A cél három jól megkülönböztethető belépési pont és egy közös, élő rögzítési nézet. Mindhárom ugyanazokat az adatmegőrzési és hibakezelési szabályokat használja; a hang mentése ne függjön modellletöltéstől vagy hálózattól.

## Belépési pontok és navigáció

- A könyvtár elsődleges műveletei között legyen **Quick Record** mikrofon ikonnal, **Normal Record...** beállításokat jelző ikonnal és **VAR (Voice Activated Recording) Record...** hangaktiválási ikonnal. Keskeny ablaknál a beállítást nyitó két művelet rögzítési menübe kerülhet; a gyorsindítás és az aktív állapot maradjon könnyen elérhető.
- **Quick Record:** az utolsó, beállítóablakból sikeresen elindított Normal Record mentett profiljával azonnal próbálja indítani a felvételt, beállító ablak nélkül, majd megnyitja az élő nézetet. A tényleges beállítás és a célhely mindig látszódjon. Új telepítéskor külön, még egyeztetendő alapérték kell. Eszközhiba esetén ne jelenjen meg hamis "rögzít" állapot.
- **Normal Record...:** ugyanazt a rögzítési beállítóablakot nyitja meg normál módra állítva. **VAR (Voice Activated Recording) Record...:** ezt az ablakot hangaktivált módra állítva nyitja meg, a kapcsolódó mezők fókuszával. A gombok ne külön rögzítőmotorokat jelentsenek: indítás után közös állapotkezelés és élő nézet következik.
- A beállítóablak **Felvétel indítása** művelete csak érvényes konfigurációval aktív; **Mégse** nem hoz létre fájlt és nem változtat profilt. A sikeresen elindított Normal Record konfigurációja válik a Quick Record mentett profiljává; sikertelen indításkor maradjon a korábbi profil. A mentés sikertelenségét jelezni kell. A VAR (Voice Activated Recording) Record... hatását a mentett profilra még el kell dönteni.
- Aktív felvételkor az indítógombok helyén vagy mellett tartós, minden képernyőről elérhető **Rögzítés folyik / Vissza a felvételhez** jelzés kell. A párbeszédablak bezárása vagy az ablak minimalizálása önmagában ne állítsa le a felvételt; a leállítás legyen tudatos művelet.
- Az aktív felvétel alatt ne lehessen második rögzítést véletlenül indítani vagy a célmappát az éppen nyitott fájl alatt módosítani. A beállítások módosításának hatálya csak a következő felvételre terjedjen ki; ezt a felület jelezze.

## Felvétel előtti beállítások

| Csoport | Javasolt kezelőelemek és visszajelzések |
| --- | --- |
| Célhely | Alapértelmezett vagy egyéni mappa választása, tényleges útvonal kijelzése, írási jogosultság és szabad hely ellenőrzése. Korábbi fájlokat a váltás nem helyez át és nem töröl. |
| Fájlnév és rendszerezés | Prefix, suffix, dátum- és időelemek, valamint lapos vagy dátum/óra szerinti almappák; élő előnézet a létrejövő teljes útról. Windowsban tiltott karakterek, hosszkorlát, üres név és ütközés ellenőrzése; meglévő fájl felülírása tilos. A dátum időzónája és a névütközés szabálya még eldöntendő. |
| Formátum és minőség | Csak a kiválasztott eszközön valóban támogatott kimenetek jelenjenek meg (jelenleg WAV). WAV, MP3, FLAC és M4A/AAC vizsgálata: kodek/elérhetőség, minőség, fájlméret, folyamatos mentés és megszakítás utáni javíthatóság. Ne tegyünk úgy, mintha az importálható formátum automatikusan rögzíthető is lenne. |
| Átírás | Kikapcsolva, offline, online vagy mindkettő; külön motor/modell, nyelv és lehetőség szerint futási időzítés. A nem támogatott élő eredmény helyett a lezárás utáni feldolgozás állapotát mutassuk. Online módhoz kifejezett adatküldési engedély, költségkorlát és hálózati hibastratégia kell. Az offline átírás nem blokkolhatja a hang mentését. |
| Rögzítési mód | Hagyományos vagy VAR (Voice Activated Recording). A hangaktiválás részletes mezői csak ebben a módban jelenjenek meg. |
| Mikrofonbemenet | Rendszeralapértelmezett vagy név szerint kiválasztott input, bemeneti szintjelző és rövid próba. Mentett eszköz hiányakor legyen világos jelzés és tudatos helyettesítő választás, ne csöndes átváltás másik mikrofonra. Eszközváltás, leválás és engedélyhiány kezelése szükséges. |

**VAR (Voice Activated Recording) beállításainak javaslata:** látható, próbahanggal ellenőrizhető hangküszöb; csendidő; a követelmény szerinti 2-3 másodperces előpuffer; külön szakaszfájlnév-minta és csoportosítás munkamenethez. A kezelőfelület külön mutassa a megfigyelés időtartamát és a ténylegesen rögzített hang hosszát. A küszöb mértéke, a beszéd/hang megkülönböztetése, a hiszterézis és a túl rövid szakaszok szabálya még nincs eldöntve. A soha nem aktiválódó előpuffer kezelését adatvédelmi szempontból külön tisztázni kell.

**Profilok:** a Quick Record a legutóbb sikeresen elindított Normal Record beállításait használja; ezt az indítás után kell tartósan menteni. A VAR (Voice Activated Recording) Record... profilhatása és az első indítás alapértékei még nyitottak. Online adatküldést a Quick Record nem kapcsolhat be észrevétlenül: csak korábban kifejezetten jóváhagyott online beállítással történhet, az aktív állapot jól látható jelzésével.

## Több egyidejű mikrofon: mérhető kísérlet

Ez külön vizsgálat, nem az első mikrofonválasztó kötelező része és nem automatikus ígéret a jobb átiratra. Egy távoli mikrofon és egy közeli mikrofon eltérő beszélőt vagy zajt foghat; egyszerű keverésük ronthatja is a felismerést. A több audioforrást első körben külön eredeti fájlokba érdemes menteni, közös munkamenet-azonosítóval, azonosított eszközökkel és egy közös szinkronjellel/időreferenciával; a kevert vagy tisztított változat csak származtatott fájl lehet. Az eredetiek soha nem íródhatnak felül.

A próba két vagy több eltérő mikrofont, azonos beszédhelyzetet és egymástól független átírást használjon. Mérjük a magyar/angol szöveg pontosságát, a beszélők lefedettségét, az időbélyegek eltérését, a CPU/tárhelyigényt és az eszközleválási hibákat az egybemenetes alaphoz képest. Pozitív eredmény után lehet kiválasztani, hogy a legjobb bemenetet választjuk, beszélőnként külön átírást készítünk, vagy igazoltan jobb, szinkronizált származtatott hangot adunk az STT-nek. Az időeltolódáson túl a két eszköz óráinak lassú eltérését is kezelni kell; időbélyeg alapján vakon összeilleszteni nem elég. Több bemenet esetén a célmappák, fájlnevek, részleges fájlok és átírások összerendelését külön kell tervezni.

## Élő rögzítési nézet

- Nagy, egyértelmű állapot: **Indítás / Rögzít / VAR (Voice Activated Recording): figyel / hangaktivált szakasz rögzítése / Leállítás / Mentés / Hiba**. A mikrofonfigyelés akkor is legyen látható, amikor a hangaktivált mód éppen nem ír fájlt. A felvételi nézet ne legyen az egyetlen állapotjelző.
- Élő hanghullám vagy jelszint a valódi mikrofonmintákból; vizuális jelzés néma vagy leválasztott bemenetre. A kirajzolás ritkítva, az audiofolyam mentésétől elkülönítve fusson. Szín mellett szöveg és akadálymentes állapotjelzés is kell.
- Eltelt munkamenet-idő, aktuális fájl vagy szakasz időtartama, célmappa, aktuális fájlnév, a legutóbbi biztonságos lemezre írás és elegendő szabad hely jelzése. VAR (Voice Activated Recording) esetén szakaszszám, utolsó szakasz és csendidőből hátralévő idő, ha értelmezhető.
- **Leállítás és mentés** világos visszajelzéssel. A szünet/folytatás külön döntés: hagyományos felvételnél egy vagy több fájl legyen-e, hangaktivált módban mit jelent a szünet. A bezárás és a kilépés viselkedése ne legyen azonos a fájl törlésével.
- Átírás panel: motoronként külön állapot (nem indult, folyamatban, kész, hibás), a tényleges késés és az utolsó feldolgozott hangidő. Streamingképes motornál folyamatos részleges szöveg, más motornál a lehetőségekhez mérten rövid, időzített feldolgozási ablakok; ha egyik sem támogatott, világos "lezárás után" jelzés. Online és offline eredmények ne írják felül egymást, a részleges szöveg ne tűnjön véglegesnek.
- VAR (Voice Activated Recording) esetén a lezárt szakaszok listája időbélyeggel, fájlnévvel, hosszal és átírási állapottal. A felvétel után a könyvtárból a munkamenet és az egyedi fájlok is visszakereshetők legyenek; az összekapcsoláshoz stabil azonosító szükséges, nem csak fájlnév.

## Későbbi, alkalmazáson kívüli diktálás

A Windows `Win+H` élményéhez hasonló, saját választható STT-motorral működő diktálás külön funkció: más alkalmazás aktív szövegmezőjének kurzorához történő bevitel, nem negyedik hangarchívum-rögzítési gomb. A [követelményekben](../../requirements/requirements-v0.7.hu.md) későbbi PC-s cél, nem az első Windows-kör készültségi feltétele. Külön vizsgálandó a globális gyorsbillentyű és az ütközések, a célablak/fókusz engedélyezett kezelése, a részleges és javított szöveg beszúrása duplikáció nélkül, a nem streamingképes motorok késése, a jelszómezők és az érzékeny alkalmazások kizárása, valamint a hang megőrzésének vagy eldobásának szabálya. A szövegküldés nem használhatja felülírásra az eredeti rögzítéseket. Az offline/online szövegfelolvasás (TTS) szintén későbbi, ettől és a hangarchívum-rögzítéstől külön funkció.

## Adatbiztonság és hibahelyzetek

- Az eredeti hang folyamatosan lemezre íródik és megmarad átírási, hálózati vagy alkalmazáshiba után is. Újraindításkor a részleges fájlok külön "helyreállítható" állapotot kapjanak; javítás soha ne írja felül az egyetlen eredetit.
- A névütközés, újraindítás, lemezbetelés, írásvédett/eltűnt célmappa, mikrofonvesztés és leállítás közbeni hiba kapjon egyértelmű, cselekvést segítő jelzést. A rögzítési hibát ne fedje el a sikeres átírás, és az átírási hiba ne törölje a hangot.
- Mikrofonvesztéskor csak előre jóváhagyott tartalék bemenetre lehet automatikusan váltani; különben az érintett rögzítés leáll. A váltás, az időbeli kimaradás, a mikrofon aktivitása és a tényleges lemezre írás állapota egymástól megkülönböztetve jelenjen meg.
- A hang mentése és az átíráshoz szükséges, időbélyegzett memóriabeli hangrészletek kezelése legyen egymástól független. A feldolgozási sor korlátos legyen: ha a motor lemarad, az átírás késése vagy kimaradása látszódjon, de az eredeti hang folyamatos írása ne álljon meg. Az ablakok hossza, átfedése és a lemaradás kezelése motoronként tisztázandó.
- Hosszú rögzítésnél fájlméret-alapú biztonságos szegmentálás és a szakaszok közötti folytonosság/kimaradás jelölése kell; enélkül a jelenlegi WAV-korlát nem teljesíti a korlátlan felvételi célkitűzést.
- Online feldolgozás előtt felhasználói hozzájárulás, szolgáltató, továbbított adatok és várható költség bemutatása; titkok nem kerülhetnek felvételfájlba vagy naplóba. Az offline mód maradjon használható kapcsolat nélkül.

## Ellenőrizhető elfogadási pontok (tervezet)

- Quick Record egy művelettel a legutóbb sikeresen indított Normal Record mentett profiljával indul; a beállítások szerkesztése vagy sikertelen indítás nem változtatja meg azt. Normal Record... és VAR (Voice Activated Recording) Record... ugyanazt a beállítóablakot nyitja eltérő előválasztott móddal. Mindhárom ugyanabba az élő nézetbe jut, azonos mentési garanciával.
- A rögzítési nézet állapota, ideje, hullámformája és célfájlja összhangban van a valódi mentéssel; ablak bezárásakor és alkalmazás újraindításakor nem vész el észrevétlenül a hang.
- A fájlnév-előnézet megfelel a tényleges fájlnak, a hangaktivált szakaszok ugyanahhoz a munkamenethez tartoznak, és egyik út sem ír felül korábbi eredetit.
- Offline, online, mindkettő és kikapcsolt átírás külön-külön ellenőrizhető, az egyes motorok képességeinek és az adatküldési engedélynek megfelelően. A hang akkor is elkészül, ha egyik átírás sem sikerül.
- Valódi Windows-mikrofonnal, mindkét témában és angol/magyar felületen ellenőrzött indítás, leállítás, VAR (Voice Activated Recording) aktiválás, hiba és megszakítás utáni visszaállítás.

## Egyeztetendő döntések, megvalósítás előtt

1. Az első Normal Record előtt milyen alapértékkel induljon a Quick Record? A korábban jóváhagyott online átírásra van-e mindig érvényes hozzájárulás, vagy indításkor újra meg kell erősíteni?
2. A VAR (Voice Activated Recording) Record... sikeres indítása módosítsa-e a Quick Record profilját, vagy legyen a hangaktivált módnak külön mentett profilja?
3. Mely kimeneti formátumok és minőségek kerülnek ténylegesen az első választóba, milyen megszakítás utáni helyreállítási garanciával?
4. Mi legyen a fájlnév- és almappaminta alapértéke, időzónája és ütközéskezelése? Milyen stabil munkamenet- és szakaszazonosító kell?
5. Pontosan mikor induljon az offline/online átírás, mely motornál működik folyamatos stream és hol csak közel valós idejű ablakos feldolgozás? Milyen hosszú és átfedő legyen az ablak, mi történjen lemaradáskor, és hogyan kezeljük a kettős eredményt és a költséghatárt?
6. VAR (Voice Activated Recording): hang vagy beszéd indítson, mennyi előpuffer/csend maradjon a fájlban, mikor zárjon szakaszt, és hogyan jelenjenek meg a kimaradások?
7. Mit tegyen a felület ablakbezáráskor, rendszeraltatáskor, eszközvesztéskor és lemezbeteléskor? Legyen-e szünet gomb, és hogyan folytatható biztonságosan?
8. A tartalék mikrofon előzetes jóváhagyása és a kimaradás időbélyegzése hogyan működjön? Több bemenet esetén milyen mérhető javulás igazolja a szinkronizálás költségét?
9. A későbbi diktálás mely külső alkalmazások aktív mezőjébe írhat? Mi legyen a gyorsbillentyű és a diktált hang megőrzésének szabálya?

E döntések után a közös rögzítési állapotok és profil, a Windows mikrofon/mentés adapter, majd a párbeszédablakok és az átírási sor külön-külön tesztelhető feladatokra bonthatók. Ez függőségi bontás, nem időbeli vállalás.