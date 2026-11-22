# Windows fejlesztői környezet

**Cél:** a Voice Archive Flutter-alapú Windows desktop változatának fejlesztése, futtatása és buildelése VS Code-ból.  
**Utolsó ellenőrzés:** 2026-11-22.

Ez az útmutató az aktuálisan sikeresen ellenőrzött környezetet és egy új Windows gépen reprodukálható beállításokat írja le. Nem telepíti az Android SDK-t vagy iOS/macOS eszközöket; azok külön platform setupot igényelnek.

## Ellenőrzött környezet

| Eszköz | Ellenőrzött változat / állapot |
| --- | --- |
| Windows | Windows 11 25H2, build 26200.9974 |
| Flutter SDK | 3.50.1 stable, `C:\Users\kisla\develop\flutter` |
| Dart SDK | 3.14.0, a Flutter SDK része |
| Visual Studio Build Tools | 2019, 16.11.52, `Desktop development with C++` workload |
| Windows SDK | 10.0.19041.0 |
| VS Code Flutter extension | `Dart-Code.flutter` 3.146.0 |
| VS Code Dart extension | `Dart-Code.dart-code` 3.146.0 |
| Windows Developer Mode | Bekapcsolva; Flutter plugin symlinkekhez szükséges |
| FFmpeg | 8.0.1 essentials build; helyi hangkonverzióhoz |
| whisper.cpp | v1.9.5, saját fordítás, CPU-s `whisper-cli` |
| Git for Windows | Már telepítve volt; ellenőrzés: `git --version` |

Ezzel a környezettel a `flutter doctor -v` a Windows fejlesztési célt rendben találta, a Windows desktop eszköz felismerődött, és egy próbaalkalmazás release buildje sikeres lett. A Flutter telepítése felhasználói szintű volt; a Flutter bin könyvtára bekerült a felhasználói `PATH`-ba.

## Szükséges eszközök

- Git for Windows.
- Flutter stable SDK. A Dart SDK külön telepítése nem szükséges, mert a Flutter SDK tartalmazza.
- Visual Studio vagy Visual Studio Build Tools `Desktop development with C++` workloaddal és Windows SDK-val.
- Windows Developer Mode, mert a desktop Flutter plugin-ek symlinkeket használhatnak.
- VS Code. A Flutter kiegészítő a Dart kiegészítőt is telepíti.

A Visual Studio itt buildeszköz, nem a kötelező szerkesztő. A projekt fejlesztése VS Code-ban történik.

## Telepítés új Windows gépen

### 1. Git és Visual C++ buildeszközök

Telepítsd a [Git for Windows](https://git-scm.com/download/win) aktuális verzióját.

Telepítsd a [Visual Studio Build Tools](https://visualstudio.microsoft.com/downloads/#build-tools-for-visual-studio-2022) aktuális verzióját, és jelöld be a `Desktop development with C++` workloadot. A Visual Studio Installerben ellenőrizd, hogy a Windows SDK és a C++ MSVC build tools összetevő is kiválasztott.

Az ezen az útmutatón rögzített gépen a régebbi Visual Studio Build Tools 2019 (16.11.52) is megfelelt a Flutter 3.50.1 `flutter doctor` ellenőrzésén és a Voice Archive Windows buildjén. Új gépre a Visual Studio által aktuálisan támogatott Build Tools kiadás ajánlott; a tényleges toolchain állapotát mindig a `flutter doctor -v` döntse el.

### 2. Windows Developer Mode

A Flutter desktop plugin-ek Windows alatt symlinkeket készíthetnek. Ha a `flutter pub get` vagy build ezt írja: `Building with plugins requires symlink support`, kapcsold be a Developer Mode-ot:

```powershell
Start-Process 'ms-settings:developers'
```

A megnyíló Settings oldalon kapcsold be a `Developer Mode` beállítást, majd szükség esetén hagyd jóvá a Windows megerősítő kérését. Ezután zárd be és nyisd újra a terminált.

### 3. Flutter SDK telepítése felhasználói könyvtárba

Az alábbi PowerShell példa a Flutter 3.50.1 stable hivatalos archívumát tölti le, ellenőrzi a közzétett SHA-256 összeget, és a `%USERPROFILE%\develop\flutter` mappába bontja ki. A verzió és az ellenőrző összeg verzióváltáskor frissítendő.

```powershell
$ErrorActionPreference = 'Stop'
$installRoot = Join-Path $env:USERPROFILE 'develop'
$archivePath = Join-Path $env:TEMP 'flutter_windows_3.50.1-stable.zip'
$downloadUrl = 'https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.50.1-stable.zip'
$expectedSha256 = '33c1e3d4dd08f1136ddb9c7976cfd2b0ab20296f1565b78ba176a4cbb4e140eb'
$sdkPath = Join-Path $installRoot 'flutter'

if (Test-Path $sdkPath) {
    throw "Flutter SDK target already exists: $sdkPath"
}

New-Item -ItemType Directory -Path $installRoot -Force | Out-Null
Invoke-WebRequest -Uri $downloadUrl -OutFile $archivePath
$actualSha256 = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()

if ($actualSha256 -ne $expectedSha256) {
    throw "Flutter SDK checksum mismatch. Expected $expectedSha256, got $actualSha256"
}

Expand-Archive -LiteralPath $archivePath -DestinationPath $installRoot
$flutterBin = Join-Path $sdkPath 'bin'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$pathEntries = @($userPath -split ';' | Where-Object { $_ })

if ($pathEntries -notcontains $flutterBin) {
    $newUserPath = (@($pathEntries) + $flutterBin) -join ';'
    [Environment]::SetEnvironmentVariable('Path', $newUserPath, 'User')
}
```

A `PATH` módosítása után zárd be és indítsd újra a VS Code-ot és a terminálokat.

### 4. VS Code kiegészítők

VS Code terminálból telepíthetők:

```powershell
code --install-extension Dart-Code.flutter
```

A Flutter kiegészítő telepíti a Dart kiegészítőt is. Ellenőrzés:

```powershell
code --list-extensions --show-versions | Select-String 'Dart-Code\.(flutter|dart)'
```

## Telepítés ellenőrzése

Nyiss új VS Code terminált, majd futtasd:

```powershell
git --version
flutter --version
dart --version
flutter doctor -v
flutter devices
```

A Windows buildhez a Flutter és a `Visual Studio - develop Windows apps` résznél ne legyen hiba. A Windows desktop eszköznek meg kell jelennie a `flutter devices` listájában. Az app mappájában ellenőrizd a függőségek feloldását is `flutter pub get` paranccsal. Az Android SDK-ra és Xcode-ra vonatkozó figyelmeztetések ezen a Windows-only setup lépésen kívül esnek.

## Offline átírás előfeltételei

Az átíráshoz FFmpeg szükséges a `PATH`-ban. Ellenőrzés: `ffmpeg -version`. Az ellenőrzött gépen a Gyan.dev 8.0.1 essentials buildje működött. Az FFmpeg kiadásának licence és használati feltételei a build konfigurációjától függenek; ezeket terjesztés előtt külön ellenőrizni kell.

A CPU-s whisper.cpp futtató a meglévő C++ buildeszközökkel fordítható. A lenti példa friss célkönyvtárat feltételez, és a repositoryn kívül dolgozik. Az újabb Visual Studio kiadásokban a CMake útvonala eltérhet; a megfelelő `cmake.exe` útvonalát kell megadni.

```powershell
$whisperRoot = Join-Path $env:USERPROFILE 'develop\voice-archive-whisper-v1.9.5'
$cmake = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\2019\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
git clone --branch v1.9.5 --depth 1 https://github.com/ggml-org/whisper.cpp.git $whisperRoot
& $cmake -S $whisperRoot -B "$whisperRoot\build" -A x64 -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON
& $cmake --build "$whisperRoot\build" --config Release --target whisper-cli -j 4
```

Az alkalmazás **Models > Choose runtime** gombjával válaszd ki a `$whisperRoot\build\bin\Release\whisper-cli.exe` fájlt. A mellette lévő DLL fájlokat a helyükön kell hagyni. A futtató nem része az alkalmazás buildjének; másik gépen is külön kell elkészíteni vagy telepíteni. A gépen ellenőrzött CPU-s build AVX2-t használ. Az appban kiválasztott modellek közvetlenül a whisper.cpp által ajánlott forrásból töltődnek le, majd az ott közzétett SHA-1 összeggel ellenőrződnek. Az eredeti hangfájl változatlan marad; a konverzióhoz ideiglenes tárhely szükséges.

## Opcionális próbabuild

A repositorytól külön, nem ideiglenes buildkönyvtárban ellenőrizheted a teljes fordítást:

```powershell
$smokePath = Join-Path $env:USERPROFILE 'develop\flutter-windows-smoke'
flutter create --platforms=windows $smokePath
Set-Location $smokePath
flutter build windows
```

Siker esetén létrejön a `build\windows\x64\runner\Release\` alatti alkalmazás. A `%TEMP%` alól történő buildelés MSBuild figyelmeztetést adhat, ezért próbabuildhez a fenti, normál felhasználói könyvtárat használd.

## Eszközök frissítése

- A Flutter SDK-t és a VS Code kiegészítőket ne frissítsd automatikusan egy kiadás előtt; előbb ellenőrizd a frissítést egy külön ágon vagy próba-builddel.
- Flutter-verzióváltáskor frissítsd az ellenőrzött verziót, archive URL-t és SHA-256 összeget ebben a dokumentumban.
- Visual Studio vagy Windows SDK frissítés után futtasd újra a `flutter doctor -v` parancsot és a Windows próbabuildet.