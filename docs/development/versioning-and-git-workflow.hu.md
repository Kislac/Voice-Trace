# Verziókezelési és Git-fejlesztési stratégia

**Állapot:** javasolt fejlesztési szabályzat  
**Első célplatform:** Windows  
**Alkalmazási keretrendszer:** Flutter/Dart

Ez a dokumentum a Voice Trace fejlesztési branch-eit, a commit- és
verzióazonosítást, valamint a GitHub-os kiadási folyamatot írja le. A
stratégia kezdetben egy fejlesztővel is kezelhető, később több fejlesztő és
több célplatform esetén bővíthető.

## Alapelvek

- A `main` mindig fordítható és lehetőleg kiadható állapotban marad.
- A fejlesztés rövid életű saját branch-eken történik.
- A `main`-be Pull Requesten keresztül kerülhet változás.
- A hivatalos kiadás mindig Git tagből készül.
- A branch neve nem verziószám és nem helyettesíti a build azonosítását.
- Az alkalmazásverzió, a build azonosító és a helyi adatmodell verziója
  külön fogalom.
- Egy közös funkció forráskód-szinten minden célplatformra érvényes legyen,
  vagy legyen egyértelműen dokumentálva, ha valamelyik platformon még nem
  támogatott.
- Hangfelvétel, személyes adat, API-kulcs, token és modellbináris nem kerülhet
  a repositoryba.

## Branch-struktúra

Kezdetben csak a következő branch-típusok szükségesek:

```text
main
feature/<rovid-leiras>
feature/Vxxx-<rovid-leiras>
fix/<rovid-leiras>
chore/<rovid-leiras>
docs/<rovid-leiras>
refactor/<rovid-leiras>
```

Példák:

```text
feature/transcript-versioning
feature/V001-transcript-versioning
fix/windows-file-picker
chore/update-dependencies
docs/release-process
```

Minden fejlesztési branch a `main` aktuális állapotából indul:

```text
main -> feature/transcript-versioning
```

A VS Code `Voice Trace: New Feature Branch` task a megadott, kisbetűs ASCII
nevet használja, fetcheli az `origin` távoli repositoryt, majd az
`origin/main` állapotából létrehozza a következő
`feature/Vxxx-<név>` branchet. A sorszám a helyi és távoli ilyen feature
branchek között közös, és nem az alkalmazás verziószáma. Sikertelen fetch
vagy nem tiszta munkakönyvtár esetén nem hoz létre branchet.

Elkészülés után Pull Request készül a `main` branch-re. A PR ellenőrzései
legalább a formázást, a statikus elemzést, a teszteket és az elsődleges
Windows buildet fedjék le. Sikeres ellenőrzés és átnézés után a PR merge-elhető,
majd a branch törölhető.

### Miért nincs kezdetben `develop`?

Az egyszemélyes fejlesztéshez a `develop` gyakran csak párhuzamos állapotot és
plusz merge-elési feladatot jelent. A `main` lehet az integrációs és egyben
kiadásra jelölt ág, ha a feature branch-ek rövid életűek és a PR-ellenőrzések
kötelezők.

`develop` később bevezethető, ha:

- több, hosszabb ideig párhuzamosan készülő feature-t kell integrálni;
- a `main`-t hosszabb ideig kizárólag stabil kiadási állapotban kell tartani;
- rendszeres, több platformot összehangoló kiadási ciklusok alakulnak ki.

Ebben az esetben a szerepek:

```text
main       = legutóbbi stabil kiadás
develop    = következő kiadás integrációs állapota
feature/*  = develop-ból induló fejlesztés
release/*  = egy kiadás véglegesítése, csak szükség esetén
hotfix/*   = production javítása
```

## Commitok

Javasolt a Conventional Commits egyszerű formája:

```text
feat: add transcript version history
fix: preserve original recording during retry
docs: document release workflow
chore: update Flutter dependencies
refactor: separate transcription provider interface
test: add recording recovery tests
```

Ez egységes történetet és később automatikusan előállítható changelogot tesz
lehetővé.

## Alkalmazásverzió

A felhasználói kiadások Semantic Versioning formátumot használnak:

```text
MAJOR.MINOR.PATCH
```

- `MAJOR`: inkompatibilis változás;
- `MINOR`: új, visszafelé kompatibilis funkció;
- `PATCH`: hibajavítás vagy kisebb korrekció.

Az első stabil kiadás előtt a `0.x` verziószám használata megfelelő:

```text
0.1.0 = első használható prototípus
0.2.0 = új nagyobb funkciócsoport
0.2.1 = hibajavítás
1.0.0 = első stabil kiadás
```

Nem kell minden commitnál kézzel növelni a `PATCH` értékét. A patch-verzió
kiadási változást jelöl, nem minden fejlesztési állapotot.

## Fejlesztési build azonosítása

Minden buildnek legyen egyedi, visszakereshető azonosítója. A build legalább
ezeket tartalmazza:

```text
Version: 0.2.0-dev
Channel: development
Build: 20261122.37
Commit: f7e6e2c
Platform: Windows x64
```

Az alkalmazás Névjegy képernyőjén is jelenjen meg a verzió, a csatorna, a
buildszám és a rövid commit SHA. Így egy feature branch-ről készült tesztbuild
akkor is pontosan azonosítható, ha a branch-et később átnevezik vagy törlik.

Fejlesztési buildre használható például:

```text
0.2.0-dev
0.2.0-beta.1
```

A tényleges egyediséget a CI buildszáma és a commit SHA adja. A Flutter
`pubspec.yaml` `version` mezője és a build során megadott `--build-name`,
illetve `--build-number` értékek legyenek összehangolva, de ne legyen szükség
kézi verziómódosításra minden commit után.

## Többplatformos fejlesztés

Az első célplatform a Windows, de a projekt célja a Windows, Linux, Android,
iOS és később a macOS támogatása. Ezért egy új funkciót nem pusztán
„Windows-funkcióként” kell megtervezni, hanem funkcionális és platformrétegre
bontva.

### Közös kód és platformkód

Egy funkció alapértelmezés szerint a közös rétegekbe kerüljön:

- domain- és alkalmazási logika a közös Dart package-ekbe;
- adatmodellek és szerződések közös package-ekbe;
- platformfüggetlen UI- és állapotkezelési logika a közös alkalmazási
  rétegbe;
- Windows, Linux, Android, iOS és macOS specifikus műveletek külön
  adapterekbe vagy platformimplementációkba.

Például egy rögzítési funkciónál a közös réteg tartalmazza a felvétel
életciklusát és állapotait, míg a mikrofon és a háttérben futó feladat
platformspecifikus adapteren keresztül működik.

Egy platform eltérő UI-ja vagy technikai korlátozása nem indokolja a közös
üzleti logika lemásolását. Ha egy képesség az adott platformon nem lehetséges,
azt a capability-kben és a felhasználói felületen láthatóan kell kezelni.

### Feature- és Pull Request-szabály

Minden olyan feature-nél, amelynek több platformon is működnie kell, a
feladatnak tartalmaznia kell egy platformmátrixot:

```text
Windows  - implementálva és ellenőrizve
Linux    - implementálva / későbbi platformmunka
Android  - implementálva / későbbi platformmunka
iOS      - implementálva / későbbi platformmunka
macOS    - implementálva / későbbi platformmunka
```

A PR leírása jelezze:

- melyik közös réteg változott;
- mely platformadapterek változtak;
- mely platformokon teszteltük a funkciót;
- mely platformokon maradt még munka;
- van-e dokumentált, elfogadott platformkorlátozás.

Egy Windows-only PR merge-elhető, ha a feature eredetileg Windowsra készül,
de ekkor a PR és a kapcsolódó feladat ne állítsa azt, hogy a funkció már
minden platformon kész. A későbbi platformmunka külön PR-ekben végezhető el,
ugyanahhoz a funkcióhoz és követelményhez kapcsolódva.

A VS Code `Voice Trace: PR Summary` task a feature branch és a helyi
`origin/main` közötti commitokból és diffből készít PR-anyagot. A `Template`
opció létrehozza a PR-sablont, de nem írja felül a meglévő kézi leírást.
A `Template + AI summary` opció a GitHub Copilot CLI-vel helyi vázlatot készít;
ehhez a `copilot` indítása után a `/login` paranccsal be kell jelentkezni.
A képernyőképes mód csak akkor rögzíti a futó Windows app kliensfelületét,
ha az AI a branch változásai alapján indokoltnak tartja. A képet feltöltés
előtt helyben meg kell nézni, és a terminálban külön jóvá kell hagyni;
személyes adatot tartalmazó vagy félrevezető képet nem szabad jóváhagyni.
Az alapértelmezett opció a sablont, AI-leírást, szükség szerinti képet és a
`main` célágú PR létrehozását/frissítését egy futásban végzi. A külön
`PR create/update` opció a már szerkesztett helyi leírást teszi közzé.
A közzétételhez az `origin` helyi Git-konfigurációjában lévő GitHub PAT és
az aktuális commit pusholása szükséges; a task nem pushol. A PAT-et csak
a PR- és képfeltöltési hívások idejére adja át a GitHub CLI-nek, így az
AI-leírás továbbra is a céges Copilot-belépést használja. Az URL-be írt PAT
helyben olvasható titok: nem kerülhet naplóba vagy commitba, és elvesztése
esetén vissza kell vonni. A jóváhagyott PNG-ket a távoli `voice-trace-pr-media`
branchre tölti fel, a helyi Git branch váltása nélkül, a PR URL-jét pedig
kiírja a terminálra. A branch-enkénti leírások és képek a Git által figyelmen
kívül hagyott `.pr-summary/` könyvtárban maradnak. A SIA webes GIF-felvételi
lépése nem része ennek a Windows Flutter munkafolyamatnak.

Ez csak fejlesztési köztes állapot. Amikor egy új platformot hivatalosan
bevonunk, a már meglévő közös funkciókhoz is készíteni kell az adott platform
adapterét, tesztjét és szükség esetén UI-illesztését. Egy funkció csak akkor
tekinthető többplatformos kiadási funkciónak, ha az aktuálisan támogatott
platformokon elkészült és ellenőrzött, vagy a kivétel dokumentált és tudatosan
elfogadott.

### CI és platformellenőrzés

A CI fokozatosan bővüljön:

1. Kezdetben minden PR-en formázás, elemzés, teszt és Windows build.
2. Linux és Android bevonásakor ezek buildjei és célzott tesztjei is
   kerüljenek a PR-ellenőrzésbe.
3. iOS és macOS esetén a szükséges Apple környezet rendelkezésre állásakor
   platform-specifikus build- és tesztellenőrzés készüljön.

Azok a közös csomagok és tesztek, amelyek nem igényelnek operációs rendszer
integrációt, minden PR-ben fussanak. A platformfüggő ellenőrzés csak az érintett
platformokon legyen kötelező, amíg az adott platform még nincs a projekt
tesztelt célplatformjai között.

### Közös kiadás, külön artefaktumok

Ha egy funkció minden szükséges platformon elkészült és a kiadásra került,
ugyanaz a Git commit és Git tag legyen a forrásalap:

```text
v0.5.0
 ├── Windows installer
 ├── Linux package
 ├── Android APK
 ├── iOS build
 └── macOS package
```

Az alkalmazásverzió azonos legyen a platformokon. A telepítő vagy bináris
platformspecifikus lehet, de ne kapjon eltérő funkcionális verziót csak azért,
mert más operációs rendszeren készült.

Ha egy platform technikai vagy kiadási okból később készül el, két elfogadott
megoldás van:

- ugyanahhoz a release taghez később feltöltjük a hiányzó artefaktumot;
- külön platform-előzetes build készül, amely nem állítja magáról, hogy a
  teljes többplatformos kiadás.

Az első megoldás legyen az alapértelmezett. Külön platformverzió csak akkor
indokolt, ha a platform funkciókészlete vagy kiadási állapota ténylegesen
eltér.

## Git tag és GitHub Release

### Mikor legyen tag?

**Nem minden feature branch merge után.**

Tag akkor készüljön, amikor a `main` aktuális állapota tudatosan kiadásra
alkalmas, és eldőlt a kiadási verzió. A sorrend:

```text
feature/* -> Pull Request -> main -> ellenőrzés -> tag -> GitHub Release
```

Például:

```text
v0.1.0
v0.2.0
v0.2.1
v1.0.0
```

A tag a már merge-elt `main` megfelelő commitjára kerüljön. A tag pusholása
indítsa el a GitHub Actions kiadási folyamatát:

- Windows build;
- telepítő vagy ZIP csomag készítése;
- build artefaktum feltöltése;
- GitHub Release létrehozása;
- changelog és release note hozzáadása.

### Mikor legyen GitHub Release?

GitHub Release akkor készüljön, amikor a változás felhasználóknak szánt,
tesztelt kiadás. Egy feature merge önmagában még nem release, mert több
feature összevonása is alkothat egy kiadást.

Például:

```text
feature/a merge -> main       # nincs automatikus hivatalos release
feature/b merge -> main       # nincs automatikus hivatalos release
main release readiness check  # kiadási döntés
v0.2.0 tag                     # hivatalos kiadás
GitHub Release                 # build és közzététel
```

A `main` merge után ettől még készülhet automatikus fejlesztési artefaktum
tesztelésre, de ez ne legyen összetéveszthető a hivatalos release-szel.

### Előzetes kiadások

Ha egy nagyobb feature-t a stabil kiadás előtt külsőleg is tesztelni kell,
használható előzetes tag:

```text
v0.3.0-beta.1
v0.3.0-beta.2
v0.3.0-rc.1
v0.3.0
```

Az előzetes verzió GitHub Release-e legyen `pre-release`, a végleges verzióé
pedig normál release.

## Kiadási döntési ellenőrzőlista

Tag és release előtt ellenőrizni kell:

- a tervezett funkciók elkészültek;
- a PR-ellenőrzések sikeresek;
- a Windows build sikeres;
- a regressziós és érintett unit tesztek sikeresek;
- a changelog elkészült;
- a verziószám helyes;
- nincs személyes adat, hangfelvétel, kulcs vagy token a csomagban;
- a kiadási csomag tiszta telepítésből is kipróbálható.

## Adatbázis- és dokumentumverzió

Az alkalmazás verziója nem azonos a helyi adatmodell verziójával. Ezek külön
azonosítandók:

```text
Application version: 0.4.0
Database schema: 3
Transcript format: 2
```

SQLite esetén a séma saját migrációs verzióval rendelkezzen. Például:

```text
schema 3 -> schema 4
```

A migráció nem írhatja felül vagy veszélyeztetheti az eredeti hangfelvételeket.
Az újrafeldolgozás és az átiratváltozatok új verzióként kezelendők.

## Javasolt minimális szabályzat

1. Közvetlen fejlesztés nem történik a `main` branch-en.
2. Minden változás saját branch-en indul.
3. Minden branch Pull Requesten keresztül kerül a `main`-be.
4. A PR-en fut a formázás, elemzés, teszt és Windows build.
5. Hivatalos kiadás csak tudatos kiadási döntés után készül.
6. A hivatalos kiadás Git tagből készül.
7. Minden stabil kiadás `vX.Y.Z` tag-et kap.
8. A fejlesztési build verziót, buildszámot és commit SHA-t tartalmaz.
9. Az adatbázis-séma külön verziózódik.
10. A `develop` csak akkor kerül bevezetésre, ha a projekt mérete ezt
    ténylegesen indokolja.
