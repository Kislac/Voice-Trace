# ADR 0001: Flutter és Dart a cross-platform alkalmazásréteghez

**Állapot:** Elfogadva  
**Dátum:** 2026-11-22

## Kontextus

A Voice Archive első futtatható célja Windows desktop. Később Linux és macOS desktop, Android és iOS támogatás is szükséges. A közös domain- és alkalmazási logikát el kell választani az operációsrendszer-specifikus fájl-, audio-, háttérfolyamat- és titoktárolási képességektől.

A fejlesztés fő környezete Visual Studio Code. A Windows gépen Flutter 3.50.1 stable, Dart 3.14.0 és Visual Studio Build Tools 2019 C++ workloaddal ellenőrizve lett; a Windows desktop próbabuild sikerült.

## Döntés

- A felhasználói felület és a platformfüggetlen alkalmazási logika Flutter/Dart alapú.
- A Windows desktop az első fejlesztési és futtatási cél.
- A Flutter projekt Windows, Linux és macOS desktop platformmappákat is tartalmaz.
- Natív platformképességeket platformadaptereken keresztül kapcsolunk be; a domain logika ne függjön közvetlenül operációsrendszer API-tól.
- Az STT runtime, a helyi adatbázis, a hangfájl-archívum másolási/hivatkozási módja és a csomagolás nem része ennek a döntésnek.

## Indoklás

Egy Dart kódbázis használható a desktop és mobil apprétegek megosztására, miközben a Flutter desktop natív Windows/Linux/macOS buildet biztosít. A VS Code-os Dart/Flutter támogatás illeszkedik a meglévő fejlesztői munkafolyamathoz. A technológiát a gépen elkészített próba-build validálta.

## Következmények

- Az alkalmazásmodulok Dart package-ként szervezhetők; platformfüggő integrációk pluginokban vagy külön adapterekben maradnak.
- A Windows fejlesztői környezet reprodukálható lépéseit a [Windows setup útmutató](../development/windows-setup.hu.md) dokumentálja.
- Minden használt plugin platformtámogatását, biztonságát, verzióit és licencét külön ellenőrizni kell.
- Flutter választása nem jelenti azt, hogy minden üzleti szabályt vagy adatmodellt az UI-csomagba kell tenni.
- Az STT és fájltárolás később cserélhető adapter marad; egyetlen futtatókörnyezet vagy adatbázis most sem rögzül.

## Elutasított alternatívák

- **Tauri + webes frontend + Rust:** alkalmas desktopra és egyes mobil célokra, de több nyelv és réteg párhuzamos bevezetését igényelné.
- **Külön natív appok:** platformonkénti fejlesztést és több üzleti logika karbantartását jelentené.

Ezek nem általános elutasítások; a döntés a jelenlegi cross-platform célokra és fejlesztési környezetre vonatkozik.