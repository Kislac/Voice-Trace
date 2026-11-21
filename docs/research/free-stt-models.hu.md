# Ingyenes, magyar nyelvet támogató STT-modellek

**Utolsó ellenőrzés:** 2026-11-21  
**Cél:** letölthető, helyben futtatható beszédfelismerő modellek áttekintése a Voice Archive PC-s változatához.

## Rövid eredmény

A PC-s első referencia-próbához a Whisper és a Parakeet TDT v3 a legkézzelfoghatóbb jelölt. A Qwen3-ASR szintén támogatja a magyart, de a teljesítmény- és integrációs igényét külön kell mérni. Egyik modellről sem állítható mérés nélkül, hogy minden magyar felvételen ez adja a legjobb eredményt.

Az „ingyenes” itt azt jelenti, hogy a modellletöltés és a helyi futtatás nem használatalapú API-díjas. A modell, a futtatókörnyezet és a Voice Archive későbbi terjesztése külön licencfeltételek alá eshet. A licencet minden konkrét modellverziónál ellenőrizni kell.

## Modellek

| Modellcsalád / változat | Magyar | Licenc | PC-s futtatási kép | Megjegyzés |
| --- | --- | --- | --- | --- |
| OpenAI Whisper multilingual: Tiny, Base, Small, Medium, Large, Turbo | Igen | MIT (kód és modellek az OpenAI projekt szerint) | A `whisper.cpp` CPU-only futtatást és Windows/Linux támogatást is dokumentál; kvantált súlyokkal csökkenthető a tárhely- és memóriaigény. | Legjobb első általános referenciajelölt: kiforrott, sok platformon elérhető. A nagyobb változat több erőforrást igényel; a modellméret önmagában nem minőségi garancia. |
| Qwen3-ASR 0.6B / 1.7B | Igen; 30 nyelv és 22 kínai nyelvjárás szerepel a projekt leírásában | Apache-2.0 | A hivatalos futtatási út Transformers/PyTorch vagy vLLM. A `sherpa-onnx` külön int8 Qwen3-ASR 0.6B modellt és API-példákat is közzétesz; ezt érdemes PC-n kipróbálni. | Ígéretes többnyelvű jelölt. A hivatalos Qwen forced aligner nyelvlistájában a magyar nem szerepel, ezért a mondatonkénti időbélyeghez külön megoldás kellhet. |
| NVIDIA Parakeet TDT 0.6B v3 | Igen; a modellkártya 25 európai nyelvet sorol fel | CC BY 4.0 | NVIDIA NeMo-val, illetve az NVIDIA `NeMo-Speech.cpp` C++ futtatókörnyezetével használható. A modellkártya Linuxot és GPU-optimalizálást jelez; a futtatókörnyezet Windows/Linux buildjeit külön kell validálni a célgépen. | Szó- és szegmensszintű időbélyegeket támogat. A modellkártya FLEURS magyar tesztjén 15,72 WER-t közöl; ez a gyártó saját mérési eredménye, más adathalmazon kapott értékekkel nem hasonlítható közvetlenül össze. |
| Meta MMS-1B ASR | Igen; az MMS hivatalos nyelvlefedettségi táblája `hun` kóddal jelöli | CC BY-NC 4.0 | A hivatalos példa fairseq-alapú, ezért a PC-s beágyazás és karbantarthatóság külön technikai vizsgálatot igényel. | A nem kereskedelmi licenc miatt nem jó alapértelmezett katalógusjelölt egy később terjesztett alkalmazáshoz. Csak a licenc célhoz illeszkedésének jogi ellenőrzése után vehető számításba. |

A Vosk hivatalos modellkatalógusának jelenlegi listájában nem találtam magyar beszédmodellt. Emiatt nem sorolom a megerősített magyar modellek közé; egy külső vagy közösségi Vosk-modellt külön forrás-, licenc- és minőségellenőrzéssel kellene vizsgálni.

## Futtatókörnyezetek: nem modellek

| Futtatókörnyezet | Szerepe | Platform és licenc | Megjegyzés |
| --- | --- | --- | --- |
| [`whisper.cpp`](https://github.com/ggml-org/whisper.cpp) | Whisper-modellek natív C/C++ futtatása | MIT; Windows, Linux, macOS, Android, iOS és WebAssembly támogatást sorol fel | PC-first induláshoz a legegyszerűbben körülhatárolható kiindulópont. A magyar nyelvet a Whisper multilingual súlyok biztosítják, nem maga a runtime. |
| [`sherpa-onnx`](https://github.com/k2-fsa/sherpa-onnx) | Többféle ONNX/egyéb ASR-modell futtatása | Apache-2.0; Windows, Linux, macOS, Android, iOS és további platformok | Széles cross-platform irány, de az egyes modellek formátumát, licenceit és képességeit külön kell ellenőrizni. A projekt Qwen3-ASR int8 példát is publikál. |
| [`NeMo-Speech.cpp`](https://github.com/NVIDIA/NeMo-Speech.cpp) | NVIDIA beszédmodellek C++ futtatása | Apache-2.0 kód; Windows/Linux telepítési leírása van | A Parakeet modellek támogatottak. A modell licencét a runtime licencétől külön kell kezelni. |

A runtime nyelve és licence nem változtatja meg a modell súlyainak licencét. Egy-egy modellt csak akkor szabad a katalógusba tenni, ha a konkrét súlyfájl, átalakított/kvantált változat és runtime terjesztési feltételei is ismertek.

## Mit jelent a modellméret?

A lemezméret, a betöltés utáni memóriahasználat és a feldolgozási sebesség külön érték. A Whisper `whisper.cpp` projektje például külön közöl súlyfájlméretet és hozzávetőleges futásidejű memóriát; kvantálás ezekre hatással van. Qwen3-ASR és Parakeet esetén a megfelelő hardverigényt a konkrét runtime, kvantálás és célgép alapján kell mérni.

A katalógusban ezért ne egyetlen „modellméret” mező legyen: rögzítsük külön a letöltési méretet, becsült futásidejű memóriát, CPU/GPU-támogatást, nyelveket, időbélyeg- és diarizációs képességet, licencet, verziót, forrást és ellenőrző összeget.

## Javasolt PC-s összehasonlító próba

1. Ugyanazokat a magyar és angol teszthangokat futtassuk legalább Whisper Base/Small és Parakeet TDT 0.6B v3 alatt.
2. Qwen3-ASR 0.6B kerüljön a harmadik jelölt közé, ha a cél-PC-n vállalható a betöltési idő, memóriaigény és csomagolás.
3. Mérjük a felismerési hibát, feldolgozási időt, csúcsmemóriát, CPU/GPU-terhelést, hosszú fájlok viselkedését, valamint a magyar ékezeteket és neveket.
4. A tesztkészlethez legyen kézzel ellenőrzött referenciaátirat, és ne kerüljön személyes vagy bizalmas hanganyag a nyilvános repositoryba.

Ez vizsgálati javaslat, nem végleges modellválasztás.

## Hivatalos források

- [OpenAI Whisper: modellek, nyelvek, memória és licenc](https://github.com/openai/whisper)
- [`whisper.cpp`: platformok, CPU futtatás, modellméretek és kvantálás](https://github.com/ggml-org/whisper.cpp)
- [Qwen3-ASR projekt és nyelvlista](https://github.com/QwenLM/Qwen3-ASR)
- [Qwen3-ASR 0.6B modellkártya és Apache-2.0 licenc](https://huggingface.co/Qwen/Qwen3-ASR-0.6B-hf)
- [Qwen3-ASR 1.7B modellkártya](https://huggingface.co/Qwen/Qwen3-ASR-1.7B-hf)
- [NVIDIA Parakeet TDT 0.6B v3 modellkártya](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
- [NVIDIA NeMo-Speech.cpp runtime](https://github.com/NVIDIA/NeMo-Speech.cpp)
- [`sherpa-onnx` runtime és Qwen3-ASR példa](https://github.com/k2-fsa/sherpa-onnx)
- [Meta MMS nyelvlefedettség](https://dl.fbaipublicfiles.com/mms/misc/language_coverage_mms.html)
- [Meta MMS modell- és licencleírás](https://github.com/facebookresearch/fairseq/tree/main/examples/mms)
- [Vosk hivatalos modellkatalógus](https://alphacephei.com/vosk/models)

## Következtetés

A Voice Archive első PC-s prototípusához a Whisper multilingual + `whisper.cpp` páros adja a legkisebb integrációs kockázatot. Ez csak kiinduló technikai javaslat: a végső alapértelmezett modell kiválasztása előtt ugyanazon magyar/angol hangmintákon kell összevetni a Whisper, Parakeet és Qwen3-ASR eredményeit. A felhasználó által választható modellkatalógus maradjon a cél, ne egyetlen modellre épüljön a közös STT-réteg.
