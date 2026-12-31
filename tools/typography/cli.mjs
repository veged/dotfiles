#!/usr/bin/env node

import { readFileSync } from 'node:fs'

import { typographText } from './typography.mjs'

const args = new Set(process.argv.slice(2)),
  allowed = new Set(['--compact', '--help', '-h'])

if([...args].some(arg => !allowed.has(arg))) {
  console.error('Неизвестный аргумент. Использование: typography [--compact] < текст.txt')
  process.exitCode = 1
} else if(args.has('--help') || args.has('-h')) {
  console.log(`Использование: typography [--compact] < текст.txt

Читает обычный текст UTF-8 из stdin и пишет результат в stdout.
--compact  Связывает только служебные слова длиной до двух букв.
--help, -h Показывает эту справку.

HTML и Markdown сначала разбирайте на текстовые узлы.`)
} else {
  process.stdout.write(typographText(readFileSync(0, 'utf8'), {
    mode: args.has('--compact') ? 'compact' : 'default',
  }))
}
