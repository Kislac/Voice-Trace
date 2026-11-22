import argparse
import csv
from collections import Counter
import hashlib
import importlib.metadata
import itertools
import json
import os
import platform
import re
import shutil
import subprocess
import tempfile
import time
import unicodedata
import winreg
from datetime import datetime
from pathlib import Path

import jiwer
import webvtt


SOURCE = Path(__file__).parent.parent / 'auto_download'
MODELS = Path.home() / 'Voice Trace' / 'Models'
RUNTIMES = Path(os.environ['APPDATA']) / 'com.example' / 'Voice Trace' / 'runtimes'
CLI = RUNTIMES / 'whisper-b5454-x64' / 'Release' / 'whisper-cli.exe'
FFMPEG = RUNTIMES / 'ffmpeg-9.0.2-essentials' / 'ffmpeg-9.0.2-essentials_build' / 'bin' / 'ffmpeg.exe'
FFPROBE = FFMPEG.with_name('ffprobe.exe')
MODEL_IDS = ('tiny', 'base', 'small', 'medium', 'large-v3')
MODEL_SHA1 = {
    'tiny': 'bd577a113a864445d4c299885e0cb97d4ba92b5f',
    'base': '465707469ff3a37a2b9b8d8f89f2f99de7299dac',
    'small': '55356645c2b361a969dfd0ef2c5a50d530afd8d5',
    'medium': 'fd9727b6e1217c2f614f9b698455c4ffd82463b4',
    'large-v3': 'ad82bf6a9043ceed055076d0fd39f5f186ff8062',
}
NON_SPEECH = re.compile(r'[\[(]\s*(?:zene|music|taps|applause|nevetés|laughter|hanghatás)\s*[\])]', re.IGNORECASE)
MUSIC = re.compile(r'♪[^♪]*♪')
SLASHED_NON_SPEECH = re.compile(r'/\s*(?:zene|music|taps|applause|nevetés|laughter)\s*/', re.IGNORECASE)


def normalize(text):
    text = unicodedata.normalize('NFKC', SLASHED_NON_SPEECH.sub(' ', MUSIC.sub(' ', text))).casefold()
    text = NON_SPEECH.sub(' ', text)
    text = ''.join(character if character.isalnum() or character.isspace() else ' ' for character in text)
    return ' '.join(text.split())


def read_reference(path):
    cues = []
    previous = None
    for caption in webvtt.read(str(path)):
        text = caption.text.strip()
        if text and text != previous:
            cues.append(text)
            previous = text
    return normalize(' '.join(cues))


def reference_timing(path):
    captions = list(webvtt.read(str(path)))
    return {
        'cue_count': len(captions),
        'last_cue_end_seconds': max((caption.end_in_milliseconds for caption in captions), default=0) / 1000,
    }


def measure(reference, transcript):
    normalized = normalize(transcript)
    words = jiwer.process_words(reference, normalized)
    characters = jiwer.process_characters(reference, normalized)
    return {
        'reference_words': words.hits + words.substitutions + words.deletions,
        'hits': words.hits,
        'substitutions': words.substitutions,
        'deletions': words.deletions,
        'insertions': words.insertions,
        'wer': words.wer,
        'reference_characters': characters.hits + characters.substitutions + characters.deletions,
        'character_errors': characters.substitutions + characters.deletions + characters.insertions,
        'cer': characters.cer,
    }


def repetition_counts(text):
    lines = [line for line in (normalize(value) for value in text.splitlines()) if line]
    if not lines:
        return 0, 0
    total = max(Counter(lines).values())
    consecutive = max(sum(1 for _ in group) for _, group in itertools.groupby(lines))
    return total, consecutive


def save_results(directory, metadata, rows):
    (directory / 'results.json').write_text(
        json.dumps({'metadata': metadata, 'runs': rows}, ensure_ascii=False, indent=2),
        encoding='utf-8',
    )
    fields = ['recording', 'model', 'status', 'duration_seconds', 'elapsed_seconds',
              'max_volume_dbfs', 'transcript_words', 'reference_words', 'hits', 'substitutions',
              'deletions', 'insertions', 'wer', 'reference_characters', 'character_errors', 'cer',
              'max_repeated_line', 'max_consecutive_line']
    with (directory / 'results.csv').open('w', encoding='utf-8-sig', newline='') as output:
        writer = csv.DictWriter(output, fieldnames=fields, extrasaction='ignore')
        writer.writeheader()
        writer.writerows(rows)


def rescore(directory):
    directory = directory.resolve()
    if directory.parent != Path(__file__).parent.resolve():
        raise ValueError('The benchmark directory must be beside this script')
    data = json.loads((directory / 'results.json').read_text(encoding='utf-8'))
    metadata = data['metadata']
    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r'HARDWARE\DESCRIPTION\System\CentralProcessor\0') as processor_key:
        processor = winreg.QueryValueEx(processor_key, 'ProcessorNameString')[0].strip()
    metadata['machine'] = {'processor': processor, 'logical_processors': os.cpu_count(), 'os': platform.platform()}
    metadata['python_version'] = platform.python_version()
    runtime = Path(metadata.get('runtime', str(CLI)))
    ffmpeg = metadata.get('ffmpeg', shutil.which('ffmpeg'))
    metadata['runtime_sha256'] = file_hash(runtime, 'sha256')
    metadata['runtime_dll_sha256'] = {path.name: file_hash(path, 'sha256') for path in sorted(runtime.parent.glob('*.dll'))}
    runtime_version = subprocess.run([str(runtime), '--version'], capture_output=True, text=True, check=True)
    metadata['runtime_version'] = (runtime_version.stdout or runtime_version.stderr).strip()
    metadata['cpu_backends'] = sorted({
        Path(match.group(1).strip()).name
        for path in directory.glob('*.log')
        for match in re.finditer(r'load_backend: loaded CPU backend from (.+)', path.read_text(encoding='utf-8', errors='replace'))
    })
    metadata['packages'] = {name: importlib.metadata.version(name) for name in ('jiwer', 'webvtt-py')}
    metadata['ffmpeg_executable'] = ffmpeg
    metadata['ffmpeg_sha256'] = file_hash(Path(ffmpeg), 'sha256')
    metadata['ffmpeg_version'] = subprocess.run(
        [str(ffmpeg), '-version'], capture_output=True, text=True, check=True,
    ).stdout.splitlines()[0]
    metadata['checksums_verified_at'] = datetime.now().isoformat(timespec='seconds')
    metadata['input_sha256'] = {
        path.name: file_hash(path, 'sha256')
        for path in sorted([*SOURCE.glob('*.mp3'), *SOURCE.glob('*.hu.vtt')])
    }
    metadata['model_sha1'] = {model: file_hash(MODELS / f'ggml-{model}.bin', 'sha1') for model in metadata['model_ids']}
    for model, checksum in metadata['model_sha1'].items():
        if checksum != MODEL_SHA1[model]:
            raise ValueError(f'Model checksum mismatch: {model}')
    metadata['scoring'] = ('jiwer word error rate; Unicode NFKC/casefold, punctuation removed, '
                           'music cues and known non-speech annotations excluded')
    rows = data['runs']
    metadata['original_silent_peaks'] = {}
    for recording in {row['recording'] for row in rows if row['status'] == 'silent_audio_not_scored'}:
        candidates = [SOURCE / f'{recording}.f251.webm', SOURCE / f'{recording}.webm']
        original = next((path for path in candidates if path.exists()), None)
        if original is not None:
            volume = subprocess.run(
                [str(ffmpeg), '-nostdin', '-hide_banner', '-i', str(original), '-af', 'volumedetect', '-f', 'null', '-'],
                capture_output=True, text=True, check=True,
            )
            match = re.search(r'max_volume:\s*(-?(?:\d+(?:\.\d+)?|inf))\s*dB', volume.stderr)
            if match:
                metadata['original_silent_peaks'][recording] = {
                    'file': original.name,
                    'sha256': file_hash(original, 'sha256'),
                    'max_volume_dbfs': match.group(1),
                }
    alignments = []
    for row in rows:
        transcript = directory / f'{row["recording"]}__{row["model"]}.txt'
        if not transcript.exists():
            continue
        text = transcript.read_text(encoding='utf-8')
        row['transcript_words'] = len(normalize(text).split())
        row['max_repeated_line'], row['max_consecutive_line'] = repetition_counts(text)
        if row['status'] == 'scored':
            reference = read_reference(SOURCE / f'{row["recording"]}.hu.vtt')
            row.update(measure(reference, text))
            alignment = jiwer.process_words(reference, normalize(text))
            alignments.append(
                f'=== {row["recording"]} / {row["model"]} ===\n\n'
                + jiwer.visualize_alignment(alignment, show_measures=False, skip_correct=False, line_width=120)
            )
    scored = [row for row in rows if row['status'] == 'scored']
    recordings = sorted({row['recording'] for row in scored})
    metadata['subtitle_timings'] = {
        recording: reference_timing(SOURCE / f'{recording}.hu.vtt')
        for recording in recordings
    }
    save_results(directory, metadata, rows)
    (directory / 'alignments.txt').write_text('\n\n'.join(alignments), encoding='utf-8')
    lines = [
        '# Whisper benchmark',
        '',
        'A WER a feliratból és az átiratból számolt szóhibaarány: minél kisebb, annál jobb. '
        'Sok beszúrt többletszó miatt 100% fölé is kerülhet. A felirat nem feltétlenül szó szerinti átirat, '
        'ezért az eredmény nem hitelesített beszédfelismerési pontosság.',
        '',
        f'A futtatás magyar nyelvvel (`-l hu`), a helyi CPU-s `{metadata["runtime_version"]}` futtatóval, '
        'alapértelmezett négy szállal, egymás után történt. Az idő a Whisper folyamat indulásától a kilépéséig tart; '
        'a hangkonverzió és az alkalmazásban végzett modell-ellenőrzés idejét nem tartalmazza. '
        'A gépen közben a fejlesztői alkalmazás és más rendszerfolyamatok is futottak, '
        'ezért az időeredmények tájékoztató jellegűek.',
        f'Gép: {metadata["machine"]["processor"]}; {metadata["machine"]["logical_processors"]} logikai processzor; '
        f'{metadata["machine"]["os"]}. Minden kombinációból egyetlen mérés készült, a modellek rögzített '
        f'{", ".join(metadata["model_ids"])} sorrendben futottak.',
        f'Betöltött CPU-backend: {", ".join(metadata["cpu_backends"]) or "a naplóban nem szerepel"}.',
        f'A bemenet a helyi MP3, amelyet 16 kHz-es monó WAV-formátumra alakítottunk. '
        f'Konverzió: {metadata["ffmpeg_version"]}. Az MP3 veszteséges kódolású.',
        'A futtató, a mellette lévő DLL-ek, a modellfájlok és a bemenetek ellenőrzőösszegét az összesítéskor rögzítettük; '
        'ez nem bizonyítja, hogy a fájlokat a mérés közben nem cserélték ki.',
        '',
        'A szövegek Unicode-normalizálást és kisbetűsítést kaptak; az írásjeleket és a jelölt '
        'nem beszéd jellegű zenei eseményeket kihagytuk. A számokat nem alakítottuk szavakká.',
        'Az `aILFntN2_uI` felvétel zenés, ezért a rajta mért eredmények nem feltétlenül jellemzik a hétköznapi beszéd átírását.',
        '',
        '## Összesített eredmények',
        '',
        '| Modell | Pontozott hangok | Szóhibaarány | Karakterhibaarány | Szóhiba / referenciaszó | Átírási idő | Idő / hanghossz |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for model in MODEL_IDS:
        group = [row for row in scored if row['model'] == model]
        if not group:
            continue
        errors = sum(row['substitutions'] + row['deletions'] + row['insertions'] for row in group)
        words = sum(row['reference_words'] for row in group)
        character_errors = sum(row['character_errors'] for row in group)
        characters = sum(row['reference_characters'] for row in group)
        seconds = sum(row['elapsed_seconds'] for row in group)
        duration = sum(row['duration_seconds'] for row in group)
        lines.append(f'| {model} | {len(group)} | {100 * errors / words:.1f}% | {100 * character_errors / characters:.1f}% | {errors} / {words} | {seconds:.1f} s | {seconds / duration:.2f}× |')
    lines += [
        '',
        'Az összesített WER referenciaszavakkal, a karakterhibaarány referencia-karakterszámmal súlyozott; '
        'utóbbi a normalizált szóközöket is számolja. A futásidő csak a pontozható hangokra vonatkozik; '
        'az idő/hanghossz aránynál az 1 alatti érték gyorsabb a valós időnél. '
        'A fájlonkénti időket és hibaszámokat a CSV tartalmazza.',
        '',
        '## Felvételenkénti WER',
        '',
        '| Felvétel | Hanghossz | Utolsó felirat vége | Referenciaszavak | tiny | base | small | medium | large-v3 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for recording in recordings:
        values = []
        for model in MODEL_IDS:
            match = next((row for row in scored if row['recording'] == recording and row['model'] == model), None)
            values.append(f'{100 * match["wer"]:.1f}%' if match else '-')
        first = next(row for row in scored if row['recording'] == recording)
        last_cue = metadata['subtitle_timings'][recording]['last_cue_end_seconds']
        lines.append(f'| {recording} | {first["duration_seconds"]:.1f} s | {last_cue:.1f} s | {first["reference_words"]} | ' + ' | '.join(values) + ' |')
    lines += ['', 'A felirat vége utáni hangszakasz nem feltétlenül beszéd; a jelölés önmagában nem bizonyít hiányzó feliratot.']
    repeated = [row for row in rows if row.get('max_consecutive_line', 0) >= 5]
    if repeated:
        lines += ['', '## Ismétlődő sorok jelzése', '',
                  'A táblázat legalább ötször egymás után előforduló, normalizálás után azonos sorokat jelez. '
                  'Ez lehet hibás ismétlés, de nem bizonyíték rá: tényleges ismétlődő beszéd vagy dalszöveg is előfordulhat.', '',
                  '| Felvétel | Modell | Leghosszabb sorozat |', '| --- | --- | ---: |']
        for row in repeated:
            lines.append(f'| {row["recording"]} | {row["model"]} | {row["max_consecutive_line"]} |')
    lines += ['', '## Nem pontozható anyagok', '']
    for recording in sorted({row['recording'] for row in rows if row['status'] != 'scored'}):
        group = [row for row in rows if row['recording'] == recording]
        reasons = []
        if any(row['status'] == 'silent_audio_not_scored' for row in group):
            reasons.append('néma hang')
            original = metadata['original_silent_peaks'].get(recording)
            if original is not None:
                reasons.append(f'eredeti hangsáv csúcsa {original["max_volume_dbfs"]} dBFS')
        if not (SOURCE / f'{recording}.hu.vtt').exists():
            reasons.append('nincs magyar felirat')
        if any(row['status'] == 'missing_or_empty_reference' for row in group):
            reasons.append('hiányzó vagy üres referencia')
        if any(row['status'].startswith('failed') for row in group):
            reasons.append('legalább egy modell futtatása sikertelen')
        lines.append(f'- `{recording}`: ' + ', '.join(reasons) + '.')
    for subtitle in metadata['unmatched_subtitles']:
        lines.append(f'- Csak felirat, helyi hangfájl nélkül: `{subtitle}`.')
    silent_recordings = sorted({row['recording'] for row in rows if row['status'] == 'silent_audio_not_scored'})
    if silent_recordings:
        lines += ['', '### Néma hangra létrehozott szavak', '',
                  'A számok a normalizált kimeneti szavak számát mutatják; a néma felvételekhez kapott szöveg nem pontossági mérés. '
                  'A Whisper [hivatalos modellkártyája](https://github.com/openai/whisper/blob/main/model-card.md) '
                  'is figyelmeztet nem elhangzott és ismétlődő szöveg előállításának lehetőségére.', '',
                  '| Felvétel | tiny | base | small | medium | large-v3 |',
                  '| --- | ---: | ---: | ---: | ---: | ---: |']
        for recording in silent_recordings:
            values = []
            for model in MODEL_IDS:
                match = next((row for row in rows if row['recording'] == recording and row['model'] == model), None)
                values.append(str(match.get('transcript_words', '-')) if match else '-')
            lines.append(f'| {recording} | ' + ' | '.join(values) + ' |')
    lines += ['', 'A [szószintű illesztés](alignments.txt), a részletes adatok és a helyben maradó átiratok az eredménymappában találhatók. '
              'Az illesztés normalizált szövegeket használ; S = csere, D = kihagyás, I = beszúrás.', '']
    (directory / 'osszesites.hu.md').write_text('\n'.join(lines), encoding='utf-8')
    print(f'Rescored {len(rows)} runs: {directory}', flush=True)


def file_hash(path, algorithm):
    with path.open('rb') as source:
        return hashlib.file_digest(source, algorithm).hexdigest()


def run():
    parser = argparse.ArgumentParser()
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--smoke', action='store_true')
    parser.add_argument('--rescore', type=Path)
    args = parser.parse_args()
    if args.self_test:
        assert normalize('Árvíz, ♪ zene ♪ TŰRŐ (zene) tükör!') == 'árvíz tűrő tükör'
        assert measure('egy kettő', 'egy három')['wer'] == 0.5
        assert repetition_counts('ismétlés\nismétlés\neltérő\nismétlés') == (3, 2)
        assert read_reference(SOURCE / '-XhCwpzPf2w.hu.vtt').startswith('a narradívák csapata')
        assert 'zene' not in read_reference(SOURCE / '-XhCwpzPf2w.hu.vtt')
        assert 'zene' not in read_reference(SOURCE / 'aILFntN2_uI.hu.vtt')
        assert reference_timing(SOURCE / '-XhCwpzPf2w.hu.vtt')['last_cue_end_seconds'] == 26.311
        with tempfile.TemporaryDirectory(dir=Path(__file__).parent) as temporary:
            directory = Path(temporary)
            (directory / '_FTjZhu2nFo__tiny.txt').write_text('példa', encoding='utf-8')
            (directory / '-XhCwpzPf2w__tiny.txt').write_text('a narradívák csapata', encoding='utf-8')
            (directory / 'aILFntN2_uI__tiny.txt').write_text('milyen kevés marad', encoding='utf-8')
            save_results(directory, {'model_ids': ['tiny'], 'unmatched_subtitles': []}, [
                {'recording': '_FTjZhu2nFo', 'model': 'tiny', 'status': 'silent_audio_not_scored'},
                {'recording': '-XhCwpzPf2w', 'model': 'tiny', 'status': 'scored', 'elapsed_seconds': 1.0, 'duration_seconds': 30.0},
                {'recording': 'aILFntN2_uI', 'model': 'tiny', 'status': 'scored', 'elapsed_seconds': 2.0, 'duration_seconds': 90.0},
                {'recording': '-XhCwpzPf2w', 'model': 'base', 'status': 'failed (1)'},
            ])
            rescore(directory)
            report = (directory / 'osszesites.hu.md').read_text(encoding='utf-8')
            assert 'néma hang' in report and 'nincs magyar felirat' in report
            assert 'legalább egy modell futtatása sikertelen' in report
            assert 'Karakterhibaarány' in report and '| -XhCwpzPf2w |' in report
            assert 'REF:' in (directory / 'alignments.txt').read_text(encoding='utf-8')
            data = json.loads((directory / 'results.json').read_text(encoding='utf-8'))
            assert data['runs'][0]['transcript_words'] == 1
            assert data['runs'][1]['reference_words'] > 0
            scored = [row for row in data['runs'] if row['status'] == 'scored']
            errors = sum(row['substitutions'] + row['deletions'] + row['insertions'] for row in scored)
            words = sum(row['reference_words'] for row in scored)
            assert f'{errors} / {words}' in report
            assert f'{100 * errors / words:.1f}%' in report
        print('Parser and WER checks passed.', flush=True)
        return
    if args.rescore:
        rescore(args.rescore)
        return

    for model in MODEL_IDS:
        if not (MODELS / f'ggml-{model}.bin').is_file():
            raise FileNotFoundError(f'Model missing: {model}')
    if not CLI.is_file():
        raise FileNotFoundError('Whisper executable is missing')
    if not FFMPEG.is_file() or not FFPROBE.is_file():
        raise FileNotFoundError('Application FFmpeg or FFprobe is missing')
    inputs = [SOURCE / '-XhCwpzPf2w.mp3'] if args.smoke else sorted(SOURCE.glob('*.mp3'))
    model_ids = MODEL_IDS[:1] if args.smoke else MODEL_IDS
    directory = Path(__file__).parent / datetime.now().strftime('run_%Y%m%d_%H%M%S')
    directory.mkdir()
    metadata = {
        'created_at': datetime.now().isoformat(timespec='seconds'),
        'language': 'hu',
        'runtime': str(CLI),
        'ffmpeg': str(FFMPEG),
        'model_directory': str(MODELS),
        'source_directory': str(SOURCE),
        'model_ids': model_ids,
        'scoring': 'jiwer word error rate; Unicode NFKC/casefold, punctuation removed, known non-speech annotations excluded',
        'limitations': 'Captions may differ from verbatim speech; silent audio and missing captions are not scored.',
        'unmatched_subtitles': [path.name for path in SOURCE.glob('*.hu.vtt') if not (SOURCE / (path.name[:-7] + '.mp3')).exists()],
    }
    rows = []
    print(f'Output: {directory}', flush=True)
    with tempfile.TemporaryDirectory(prefix='voice_trace_benchmark_') as temporary:
        for audio in inputs:
            recording = audio.stem
            reference_path = SOURCE / f'{recording}.hu.vtt'
            reference = read_reference(reference_path) if reference_path.exists() else None
            probe = subprocess.run([str(FFPROBE), '-v', 'error', '-show_entries', 'format=duration', '-of', 'default=noprint_wrappers=1:nokey=1', str(audio)], capture_output=True, text=True, check=True)
            duration = float(probe.stdout.strip())
            wav = Path(temporary) / f'{recording}.wav'
            subprocess.run([str(FFMPEG), '-nostdin', '-v', 'error', '-i', str(audio), '-ar', '16000', '-ac', '1', '-c:a', 'pcm_s16le', str(wav)], check=True)
            volume = subprocess.run([str(FFMPEG), '-nostdin', '-hide_banner', '-i', str(wav), '-af', 'volumedetect', '-f', 'null', '-'], capture_output=True, text=True, check=True)
            match = re.search(r'max_volume:\s*(-?(?:\d+(?:\.\d+)?|inf))\s*dB', volume.stderr)
            max_volume = float(match.group(1)) if match else None
            silent = max_volume is not None and max_volume <= -60
            print(f'{recording}: {duration:.1f}s, max volume {max_volume} dBFS, reference={reference is not None}', flush=True)
            for model in model_ids:
                stem = directory / f'{recording}__{model}'
                command = [str(CLI), '-m', str(MODELS / f'ggml-{model}.bin'), '-f', str(wav), '-l', 'hu', '-otxt', '-of', str(stem)]
                print(f'START {recording} {model}', flush=True)
                started = time.monotonic()
                process = subprocess.run(command, capture_output=True)
                elapsed = round(time.monotonic() - started, 2)
                (directory / f'{recording}__{model}.log').write_bytes(process.stderr)
                row = {'recording': recording, 'model': model, 'duration_seconds': duration,
                       'elapsed_seconds': elapsed, 'max_volume_dbfs': max_volume}
                transcript_path = stem.with_suffix('.txt')
                if process.returncode != 0 or not transcript_path.exists():
                    row['status'] = f'failed ({process.returncode})'
                elif silent:
                    row['status'] = 'silent_audio_not_scored'
                elif not reference:
                    row['status'] = 'missing_or_empty_reference'
                else:
                    row['status'] = 'scored'
                    row.update(measure(reference, transcript_path.read_text(encoding='utf-8')))
                rows.append(row)
                save_results(directory, metadata, rows)
                print(f'DONE {recording} {model}: {elapsed:.1f}s, {row["status"]}, WER={row.get("wer", "n/a")}', flush=True)
    rescore(directory)
    print(f'COMPLETE {len(rows)} runs: {directory}', flush=True)


if __name__ == '__main__':
    run()