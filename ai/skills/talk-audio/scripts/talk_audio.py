#!/usr/bin/env python3
"""Подготовка текста и сборка аудиорепетиции. Синтез выполняется отдельно."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import wave


def save_json(path, value):
    with path.open('x', encoding='utf-8') as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2)
        stream.write('\n')


def split_text(text, limit):
    start = 0
    while start < len(text):
        end = min(start + limit, len(text))
        if end < len(text):
            window = text[start:end]
            # Сначала абзац или предложение, затем любой пробел.
            for pattern in (r'\n\s*\n', r'[.!?…][»”\"]?\s+', r'\s+'):
                boundaries = [m.end() for m in re.finditer(pattern, window)
                              if m.end() >= limit // 3]
                if boundaries:
                    end = start + boundaries[-1]
                    break
        yield start, end, text[start:end]
        start = end


def prepare(args):
    raw = args.input.read_bytes()
    text = raw.decode('utf-8-sig')
    if not text.strip():
        raise ValueError('Входной текст пуст.')
    run = args.output_dir
    run.mkdir(parents=True, exist_ok=False)
    (run / 'parts').mkdir()
    (run / 'исходный-текст.txt').write_bytes(raw)
    parts = []
    for index, (start, end, chunk) in enumerate(split_text(text, args.max_chars), 1):
        name = f'{index:04d}'
        (run / 'parts' / f'{name}.txt').write_bytes(chunk.encode('utf-8'))
        parts.append({'index': index, 'start_char': start, 'end_char': end,
                      'text_file': f'parts/{name}.txt', 'audio_file': f'parts/{name}.wav'})
    save_json(run / 'manifest.json', {
        'version': 1, 'source_sha256': hashlib.sha256(raw).hexdigest(),
        'source_file': 'исходный-текст.txt', 'parts': parts,
    })
    print(f'Подготовлено частей: {len(parts)}. Каталог: {run.resolve()}')


def assemble(args):
    run = args.run_dir.resolve()
    manifest = json.loads((run / 'manifest.json').read_text(encoding='utf-8'))
    if manifest.get('version') != 1 or not manifest.get('parts'):
        raise ValueError('Неподдерживаемый или пустой manifest.json.')

    def local(name):
        path = (run / name).resolve()
        if not path.is_relative_to(run):
            raise ValueError('Путь части выходит за каталог запуска.')
        return path

    raw = local(manifest['source_file']).read_bytes()
    if hashlib.sha256(raw).hexdigest() != manifest['source_sha256']:
        raise ValueError('Сохранённый исходный текст изменился.')
    parts = manifest['parts']
    if ''.join(local(p['text_file']).read_bytes().decode('utf-8') for p in parts) != raw.decode('utf-8-sig'):
        raise ValueError('Текст частей не совпадает с исходным текстом.')
    target = run / 'доклад.wav'
    timeline = run / 'таймкоды.json'
    if target.exists() or timeline.exists():
        raise ValueError('Результат уже существует. Используйте новый каталог для новой сборки.')
    audio = []
    settings = None
    frames_total = 0
    for p in parts:
        path = local(p['audio_file'])
        with wave.open(str(path), 'rb') as reader:
            current = (reader.getnchannels(), reader.getsampwidth(), reader.getframerate())
            if reader.getcomptype() != 'NONE' or reader.getnframes() == 0:
                raise ValueError(f'Нужен непустой PCM WAV: {path}')
            if settings is not None and settings != current:
                raise ValueError(f'Формат WAV отличается: {path}')
            settings = current
            frames = reader.getnframes()
            start = frames_total / current[2]
            frames_total += frames
            audio.append({'index': p['index'], 'text_file': p['text_file'],
                          'audio_file': p['audio_file'], 'start_seconds': start,
                          'end_seconds': frames_total / current[2], 'frames': frames})
    if frames_total * settings[0] * settings[1] > 4_000_000_000:
        raise ValueError('Запись слишком велика для обычного WAV. Сохранены все части.')
    # x исключает перезапись. При сбое незавершённый WAV также сохраняется.
    with target.open('xb') as stream:
        with wave.open(stream, 'wb') as writer:
            writer.setnchannels(settings[0])
            writer.setsampwidth(settings[1])
            writer.setframerate(settings[2])
            for p in audio:
                with wave.open(str(local(p['audio_file'])), 'rb') as reader:
                    copied = 0
                    while True:
                        block = reader.readframes(65536)
                        if not block:
                            break
                        writer.writeframesraw(block)
                        copied += len(block) // (settings[0] * settings[1])
                    if copied != p['frames']:
                        raise ValueError(f"WAV обрезан: {p['audio_file']}. Частичный результат сохранён.")
    duration = frames_total / settings[2]
    save_json(timeline, {'duration_seconds': duration, 'parts': audio})
    print(f'Собрано: {target}. Длительность: {duration:.2f} с.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    prep = commands.add_parser('prepare', help='Сохранить текст и подготовить части')
    prep.add_argument('--input', type=Path, required=True, help='UTF-8 файл с речью')
    prep.add_argument('--output-dir', type=Path, required=True, help='Новый каталог запуска')
    prep.add_argument('--max-chars', type=int, default=1800, help='Рабочий размер части')
    prep.set_defaults(action=prepare)
    join = commands.add_parser('assemble', help='Склеить скачанные части WAV')
    join.add_argument('--run-dir', type=Path, required=True, help='Каталог с manifest.json')
    join.set_defaults(action=assemble)
    args = parser.parse_args()
    if getattr(args, 'max_chars', 100) < 100:
        parser.error('Размер части должен быть не меньше 100 символов.')
    try:
        args.action(args)
    except (OSError, ValueError, KeyError, TypeError, wave.Error, EOFError) as error:
        print(f'Ошибка: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
