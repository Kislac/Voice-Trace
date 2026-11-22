# Javasolt repository-struktúra

**Állapot:** technológiától független szerkezeti döntésjavaslat  
**Fejlesztési fókusz:** először a PC-s alkalmazás; a mobil és macOS célplatformok maradnak az architektúra részei.

A könyvtárak a felelősségi határokat rögzítik. A közös alkalmazási felület és logika Flutter/Dart alapú; ezt a [0001-es ADR](../decisions/0001-flutter-dart-platform.hu.md) rögzíti. A helyi felhasználói archívum és SQLite-katalógus elhelyezéséről a [0002-es ADR](../decisions/0002-local-archive-storage.hu.md) rendelkezik. A natív platformintegrációk és STT runtime-ok külön adapterként maradnak kezelve.

```text
Voice-Archive/
├── apps/
│   ├── desktop/                 # Windows/Linux asztali alkalmazás, később macOS
│   └── mobile/                  # Későbbi Android- és iOS-alkalmazás
├── packages/
│   ├── domain/                  # Entitások, értékek és üzleti szabályok
│   ├── application/             # Felhasználói műveletek és folyamatok
│   ├── contracts/               # Platform- és szolgáltatófüggetlen portok
│   ├── adapters/                # Konkrét fájl-, hang- és STT-integrációk
│   ├── model-catalog/           # Modellmetaadatok, nem modellfájlok
│   └── ui/                      # Megosztható UI-elemek, ha a stack lehetővé teszi
├── requirements/                # Követelményalapok és döntésfeltárás
├── docs/
│   ├── architecture/            # Architektúra és repository-szerkezet
│   ├── decisions/               # Jóváhagyott technikai döntések (ADR-ek)
│   ├── development/             # Fejlesztési sorrend és munkafolyamatok
│   ├── research/                # Technikai kutatások, modellek és jelöltek
│   └── history/                 # Nyers forrásanyagok és történeti jegyzetek
├── .github/                     # GitHub Actions és repository-szintű beállítások
├── AGENTS.md                    # Copilot/agent projektutasítások
├── README.md
└── .gitignore
```

## Mit hova tegyünk?

- **`apps/desktop/`**: asztali ablak, navigáció, képernyők, desktop-specifikus indítás és csomagolási belépési pont. Itt áll össze a felhasználói élmény, de az üzleti szabályok ne ide kerüljenek.
- **`apps/mobile/`**: később az Android- és iOS-alkalmazás belépési pontjai, engedélyei és életciklus-kezelése. A mobilkódot nem szükséges a PC-s alap megírása előtt elkezdeni.
- **`packages/domain/`**: felvétel, átiratverzió, modell és feldolgozási állapot platformfüggetlen fogalmai és invariánsai. Ne függjön UI-tól, fájlrendszertől vagy hálózattól.
- **`packages/application/`**: például felvétel importálása, automatikus átírás ütemezése, verzió létrehozása és keresés. A külső műveleteket a contracts portjain keresztül kéri.
- **`packages/contracts/`**: képességeket leíró interfészek a hangrögzítéshez, helyi adattároláshoz, STT-hez és későbbi integrációkhoz. Az interfészek ne feltételezzék, hogy minden motor támogat minden funkciót.
- **`packages/adapters/`**: az interfészek konkrét megvalósításai. A platformfüggő részeket képesség és platform szerint különítsük el; a közös csomagok ne tartalmazzanak OS-specifikus hívásokat.
- **`packages/model-catalog/`**: a letölthető modellek ellenőrzött leírásai, forrásai, licencei, ellenőrző összegei és képességei. A súlyfájlok nem kerülnek a Git-repositoryba.
- **`packages/ui/`**: csak a ténylegesen több alkalmazásban megosztott megjelenítési elemek. Ne kényszerítsünk közös UI-keretrendszert, ha az rontja a platformélményt.
- **`requirements/`**: jóváhagyott követelmények, nyitott kérdések és a követelményfeltárás rendezett összefoglalói.
- **`docs/decisions/`**: egy-egy jelentős, jóváhagyott döntés rövid ADR-je indoklással és következményekkel.
- **`docs/research/`**: összehasonlítások és kutatási eredmények; a jelöltek nem automatikusan elfogadott technológiák.
- **`docs/history/`**: forrásként megőrzött, nem normatív anyagok. Az itt lévő chat-export nem írja felül a követelményeket.

## Függőségi szabályok

1. Az alkalmazásrétegek a domain és a contracts felé függhetnek; a domain ne függjön a platformtól.
2. A platformadapterek valósítsák meg a portokat; a domain és az alkalmazás ne hívjon közvetlenül OS API-t.
3. Az STT-szolgáltató és modell részletei adapterben maradjanak; az eredmény közös átirat-adatmodellbe kerüljön.
4. Ne legyen `backend/` vagy saját szerverkomponens, amíg erre a felhasználó nem változtatja meg az irányt.
5. A felhasználói hanganyag, modell-cache, titok és helyi adatbázis a repositoryn kívüli alkalmazásadat-könyvtárba kerüljön.
6. Felhőadaptert és szinkronizációs modult csak a nyitott felhőkövetelmények tisztázása után tervezzünk meg.

## Mi nincs még eldöntve?

A konkrét STT-futtatókörnyezet és modell, importált fájlok további metaadatainak kezelése, Windows/Linux csomagolás, valamint a natív audio- és fájlpluginek részletei további technikai döntések. A struktúra megőrzi a platformhatárokat anélkül, hogy ezeket előre lezárná.
