# Whisper benchmark

A WER a feliratból és az átiratból számolt szóhibaarány: minél kisebb, annál jobb. Sok beszúrt többletszó miatt 100% fölé is kerülhet. A felirat nem feltétlenül szó szerinti átirat, ezért az eredmény nem hitelesített beszédfelismerési pontosság.

A futtatás magyar nyelvvel (`-l hu`), a helyi CPU-s `whisper.cpp version: 1.9.5` futtatóval, alapértelmezett négy szállal, egymás után történt. Az idő a Whisper folyamat indulásától a kilépéséig tart; a hangkonverzió és az alkalmazásban végzett modell-ellenőrzés idejét nem tartalmazza. A gépen közben a fejlesztői alkalmazás és más rendszerfolyamatok is futottak, ezért az időeredmények tájékoztató jellegűek.
Gép: Intel(R) Core(TM) i9-14900K; 32 logikai processzor; Windows-11-10.0.26200-SP0. Minden kombinációból egyetlen mérés készült.
Betöltött CPU-backend: ggml-cpu-alderlake.dll.
A bemenet a helyi MP3, amelyet 16 kHz-es monó WAV-formátumra alakítottunk. Konverzió: ffmpeg version 9.0.2-essentials_build-www.gyan.dev Copyright (c) 2000-2026 the FFmpeg developers. Az MP3 veszteséges kódolású.
A futtató, a mellette lévő DLL-ek, a modellfájlok és a bemenetek ellenőrzőösszegét az összesítéskor rögzítettük; ez nem bizonyítja, hogy a fájlokat a mérés közben nem cserélték ki.

A szövegek Unicode-normalizálást és kisbetűsítést kaptak; az írásjeleket és a jelölt nem beszéd jellegű zenei eseményeket kihagytuk. A számokat nem alakítottuk szavakká.
Az `aILFntN2_uI` felvétel zenés, ezért a rajta mért eredmények nem feltétlenül jellemzik a hétköznapi beszéd átírását.

## Összesített eredmények

| Modell | Pontozott hangok | Szóhibaarány | Karakterhibaarány | Szóhiba / referenciaszó | Átírási idő | Idő / hanghossz |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| tiny | 1 | 76.2% | 16.2% | 16 / 21 | 1.0 s | 0.03× |

Az összesített WER referenciaszavakkal, a karakterhibaarány referencia-karakterszámmal súlyozott; utóbbi a normalizált szóközöket is számolja. A futásidő csak a pontozható hangokra vonatkozik; az idő/hanghossz aránynál az 1 alatti érték gyorsabb a valós időnél. A fájlonkénti időket és hibaszámokat a CSV tartalmazza.

## Felvételenkénti WER

| Felvétel | Hanghossz | Referenciaszavak | tiny | base | small | medium | large-v3 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| -XhCwpzPf2w | 29.8 s | 21 | 76.2% | - | - | - | - |

## Nem pontozható anyagok

- Csak felirat, helyi hangfájl nélkül: `Magyarország én így szeretlek! 🇭🇺 #shorts #stumpfpatrik #literálisan [wnbtqoFfddg].hu.vtt`.

A részletes adatok és a helyben maradó átiratok az eredménymappában találhatók.
