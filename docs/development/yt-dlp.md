
A `yt-dlp` a legfontosabb parancssori videó- és hangletöltő eszköz. Alább találod a leggyakrabban használt parancsokat csoportosítva. [[1](https://techwok.hu/2025/11/26/videok-letoltese-terminalban/), [2](https://ostechnix.com/yt-dlp-tutorial/)]

Alapvető letöltés és minőség

* **Legjobb elérhető minőség letöltése:** `yt-dlp "URL"`
* **Elérhető formátumok és felbontások listázása:** `yt-dlp -F "URL"`
* **Max 720p videó + hang letöltése:** `yt-dlp -f "bestvideo[height<=720]+bestaudio/best[height<=720]" "URL"`
* **MP4 formátum előnyben részesítése:** `yt-dlp -f "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4] / bv*+ba/b" "URL"` [[1](https://magyarlinux.hu/youtube-letoltes-yt-dlp-segitsegevel/), [2](https://www.studocu.com/row/document/abia-state-university/mass-communication/yt-dlp-cheat-sheet-50-useful-yt-dlp-commands/102876374), [3](https://ytdlp.online/ytdlp-help.html), [4](https://linuxmint.hu/blog/2023/05/yt-dlp-a-youtube-letolto)]

Hanganyag kinyerése (MP3, M4A, Opus)

* **Csak hang letöltése MP3-ként:** `yt-dlp -x --audio-format mp3 "URL"`
* **Eredeti legjobb hangminőség megtartása:** `yt-dlp -x --audio-quality 0 "URL"`
* **Borítókép és metaadatok beágyazása hangfájlba:** `yt-dlp -x --audio-format mp3 --embed-thumbnail --add-metadata "URL"` [[1](https://linuxmint.hu/blog/2023/05/yt-dlp-a-youtube-letolto), [2](https://ytdlp.online/ytdlp-help.html), [3](https://www.studocu.com/row/document/abia-state-university/mass-communication/yt-dlp-cheat-sheet-50-useful-yt-dlp-commands/102876374)]

Lejátszási listák és tömeges letöltés

* **Teljes lejátszási lista letöltése:** `yt-dlp --yes-playlist "URL"`
* **Csak az egy videó letöltése lista-linkről:** `yt-dlp --no-playlist "URL"`
* **Adott elemek letöltése (pl. 1–5. videó):** `yt-dlp -I 1:5 "URL"`
* **Linkek letöltése szövegfájlból (soronként egy URL):** `yt-dlp -a linkek.txt`
* **Már letöltött videók kihagyása naplófájllal:** `yt-dlp --download-archive letoltve.txt "URL"` [[1](https://magyarlinux.hu/youtube-letoltes-yt-dlp-segitsegevel/), [2](https://ytdlp.online/ytdlp-help.html), [3](https://www.studocu.com/row/document/abia-state-university/mass-communication/yt-dlp-cheat-sheet-50-useful-yt-dlp-commands/102876374), [4](https://linuxmint.hu/blog/2023/05/yt-dlp-a-youtube-letolto)]

Feliratok, fájlnév és karbantartás

* **Feliratok letöltése (pl. magyar és angol):** `yt-dlp --write-subs --write-auto-subs --sub-langs "hu,en" "URL"`
* **Felirat beégetése/beágyazása a videóba:** `yt-dlp --write-subs --sub-langs "hu,en" --embed-subs "URL"`
* **Egyedi fájlnév és mentési mappa:** `yt-dlp -o "~/Letöltések/%(title)s.%(ext)s" "URL"`
* **Sebességkorlátozás (pl. 2 MB/s):** `yt-dlp -r 2M "URL"`
* **A `yt-dlp` frissítése:** `yt-dlp -U` [[1](https://ostechnix.com/yt-dlp-tutorial/), [2](https://ytdlp.online/ytdlp-help.html), [3](https://magyarlinux.hu/youtube-letoltes-yt-dlp-segitsegevel/)]
