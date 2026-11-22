# Verziókezelési és Git-fejlesztési stratégia

**Állapot:** javasolt fejlesztési szabályzat  
**Első célplatform:** Windows  
**Alkalmazási keretrendszer:** Flutter/Dart

Ez a dokumentum a Voice Archive fejlesztési branch-eit, a commit- és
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
- Hangfelvétel, személyes adat, API-kulcs, token és modellbináris nem kerülhet
  a repositoryba.

## Branch-struktúra

Kezdetben csak a következő branch-típusok szükségesek:

```text
main
feature/<rovid-leiras>
fix/<rovid-leiras>
chore/<rovid-leiras>
docs/<rovid-leiras>
refactor/<rovid-leiras>
```

Példák:

```text
feature/transcript-versioning
fix/windows-file-picker
chore/update-dependencies
docs/release-process
```

Minden fejlesztési branch a `main` aktuális állapotából indul:

```text
main -> feature/transcript-versioning
```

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
