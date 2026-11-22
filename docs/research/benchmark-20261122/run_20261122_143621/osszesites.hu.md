# Whisper benchmark

A WER a feliratból és az átiratból számolt szóhibaarány: minél kisebb, annál jobb. A felirat nem feltétlenül szó szerinti átirat, ezért az eredmény nem hitelesített beszédfelismerési pontosság.

A futtatás magyar nyelvvel (`-l hu`), a helyi CPU-s whisper.cpp v1.9.5 futtatóval, alapértelmezett négy szállal, egymás után történt. Az idő a Whisper folyamat indulásától a kilépéséig tart; a hangkonverzió idejét nem tartalmazza. A gépen közben a fejlesztői alkalmazás és néhány rövid teszt is futott, ezért az időeredmények tájékoztató jellegűek.

A szövegek Unicode-normalizálást és kisbetűsítést kaptak; az írásjeleket és a jelölt nem beszéd jellegű zenei eseményeket kihagytuk. A számokat nem alakítottuk szavakká.

## Összesített eredmények

| Modell | Szóhibaarány | Karakterhibaarány | Szóhiba / referenciaszó | Átírási idő |
| --- | ---: | ---: | ---: | ---: |
| tiny | 76.2% | 16.2% | 16 / 21 | 1.1 s |

Az összesített WER referenciaszavakkal, a karakterhibaarány referencia-karakterszámmal súlyozott; utóbbi a normalizált szóközöket is számolja. A futásidő csak a pontozható hangokra vonatkozik; a fájlonkénti időket és hibaszámokat a CSV tartalmazza.

## Felvételenkénti WER

| Felvétel | tiny | base | small | medium | large-v3 |
| --- | ---: | ---: | ---: | ---: | ---: |
| -XhCwpzPf2w | 76.2% | - | - | - | - |

## Nem pontozható anyagok

- Csak felirat, helyi hangfájl nélkül: `Magyarország én így szeretlek! 🇭🇺 #shorts #stumpfpatrik #literálisan [wnbtqoFfddg].hu.vtt`.

A részletes adatok és a helyben maradó átiratok az eredménymappában találhatók.
