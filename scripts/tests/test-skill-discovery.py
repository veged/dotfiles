#!/usr/bin/env python3
"""Проверка обнаружения навыков без изменения их инструкций и ресурсов."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'sync-skill-discovery'


class DiscoveryTest(unittest.TestCase):
    def test_mblode_routes_cover_discovery(self):
        skills = SCRIPT.parents[1] / 'ai/skills'
        expected = json.loads((skills / 'discovery.json').read_text())['plugins']['mblode']
        text = (skills / 'mblode/SKILL.md').read_text()
        routes = [name for line in text.splitlines() if line.startswith('* ')
                  for name in re.findall(r'`([a-z][a-z0-9-]*)`', line)]
        self.assertCountEqual(routes, expected)

    def test_external_links_are_never_written(self):
        with tempfile.TemporaryDirectory(prefix='discovery-links-') as directory:
            root = Path(directory)
            home = root / 'home'
            outside = root / 'work'
            manifest = root / 'discovery.json'
            manifest.write_text(json.dumps({'user_skills': ['alias', 'meta', 'file'],
                                            'plugins': {'kit': ['audit']}}))
            text = '---\nname: audit\n---\nОписание\n'
            (outside / 'skills/audit').mkdir(parents=True)
            (outside / 'skills/audit/SKILL.md').write_text(text)
            (outside / 'SKILL.md').write_text(text)
            (outside / 'yaml').write_text('policy: {}\n')
            for alias in ['.codex/plugins/dotfiles-local/kit', '.claude/plugins/cache/dotfiles-local/kit/1.0',
                          '.agents/skills/alias']:
                link = home / alias
                link.parent.mkdir(parents=True, exist_ok=True)
                link.symlink_to(outside, target_is_directory=True)
            for name in ['meta', 'file']:
                skill = home / '.agents/skills' / name
                skill.mkdir()
                (skill / 'SKILL.md').write_text(text)
                if name == 'meta':
                    (skill / 'agents').symlink_to(outside)
                else:
                    (skill / 'agents').mkdir()
                    (skill / 'agents/openai.yaml').symlink_to(outside / 'yaml')
            portable = home / '.agents/plugins/dotfiles-local/plugins/kit'
            (portable / '.claude/skills/audit').mkdir(parents=True)
            (portable / '.claude/skills/audit/SKILL.md').write_text(text)
            (portable / 'skills').symlink_to('.claude/skills')
            command = [str(SCRIPT), '--home', str(home), '--manifest', str(manifest)]
            result = subprocess.run(command, capture_output=True, text=True, check=True)
            self.assertIn('пропущена ссылка', result.stderr)
            self.assertEqual((outside / 'SKILL.md').read_text(), text)
            self.assertEqual((outside / 'skills/audit/SKILL.md').read_text(), text)
            self.assertEqual((outside / 'yaml').read_text(), 'policy: {}\n')
            self.assertFalse(any(outside.rglob('openai.yaml')))
            self.assertIn('disable-model-invocation: true', (portable / 'skills/audit/SKILL.md').read_text())
            subprocess.run([*command, '--check'], capture_output=True, check=True)
            (portable / 'skills/audit').rename(portable / 'skills/new')
            result = subprocess.run([*command, '--check'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn('Не найден навык', result.stderr)
            self.assertIn('Навык вне политики', result.stderr)

    def test_sync_preserves_metadata_and_resources(self):
        with tempfile.TemporaryDirectory(prefix='skill-discovery-') as directory:
            root = Path(directory)
            manifest = root / 'discovery.json'
            manifest.write_text(json.dumps({'user_skills': ['course'], 'plugins': {'kit': ['audit']}}))
            canonical = root / '.agents/skills/course'
            stable = root / '.codex/plugins/dotfiles-local/kit/skills/audit'
            cache = root / '.codex/plugins/cache/dotfiles-local/kit/1.0/skills/audit'
            unrelated = root / '.agents/skills/other'
            for skill in [canonical, stable, cache, unrelated]:
                (skill / 'references').mkdir(parents=True)
                (skill / 'SKILL.md').write_text('Исходная инструкция\n')
                (skill / 'references/input.md').write_text('Исходный ресурс\n')
            portable = root / '.agents/plugins/dotfiles-local/plugins/kit/skills/audit'
            claude_cache = root / '.claude/plugins/cache/dotfiles-local/kit/1.0/skills/audit'
            frontmatter = '---\nname: audit\ndescription: Проверка\n---\nИсходная инструкция\n'
            for skill in [portable, claude_cache]:
                skill.mkdir(parents=True)
                (skill / 'SKILL.md').write_text(frontmatter)
            projection = root / '.codex/skills/course'
            projection.parent.mkdir(parents=True)
            projection.symlink_to(canonical, target_is_directory=True)
            metadata = canonical / 'agents/openai.yaml'
            metadata.parent.mkdir()
            original = '# сохранить комментарий\ninterface:\n  display_name: "Курс"\ndependencies:\n  tools:\n    - type: mcp\n      value: example\npolicy:\n  allow_implicit_invocation: true\n'
            metadata.write_text(original)
            before = {p: p.read_bytes() for skill in [canonical, stable, cache, unrelated] for p in skill.rglob('*') if p.is_file() and p != metadata}
            command = [str(SCRIPT), '--home', str(root), '--manifest', str(manifest)]
            self.assertEqual(subprocess.run([*command, '--check'], capture_output=True).returncode, 1)
            result = subprocess.run(command, check=True, capture_output=True, text=True)
            self.assertIn('проверено 5', result.stdout)
            hidden = '---\nname: audit\ndescription: Проверка\ndisable-model-invocation: true\n---\nИсходная инструкция\n'
            for skill in [portable, claude_cache]:
                self.assertEqual((skill / 'SKILL.md').read_text(), hidden)
                self.assertFalse((skill / 'agents').exists())
            for skill in [canonical, stable, cache]:
                data = subprocess.check_output(['yq', '-o=json', '.', str(skill / 'agents/openai.yaml')], text=True)
                self.assertFalse(json.loads(data)['policy']['allow_implicit_invocation'])
            data = json.loads(subprocess.check_output(['yq', '-o=json', '.', str(metadata)], text=True))
            self.assertEqual(data['interface'], {'display_name': 'Курс'})
            self.assertEqual(data['dependencies'], {'tools': [{'type': 'mcp', 'value': 'example'}]})
            self.assertIn('# сохранить комментарий', metadata.read_text())
            self.assertFalse((unrelated / 'agents/openai.yaml').exists())
            self.assertTrue(all(p.read_bytes() == value for p, value in before.items()))
            synced = {p: p.read_bytes() for p in root.rglob('openai.yaml')}
            subprocess.run(command, check=True, capture_output=True)
            self.assertTrue(all(p.read_bytes() == value for p, value in synced.items()))
            subprocess.run([*command, '--check'], check=True, capture_output=True)
            # Обновление пакета вернуло исходные метаданные: повторная синхронизация восстанавливает политику.
            metadata.write_text(original)
            (portable / 'SKILL.md').write_text(frontmatter)
            subprocess.run(command, check=True, capture_output=True)
            self.assertEqual(metadata.read_bytes(), synced[metadata])
            self.assertEqual((portable / 'SKILL.md').read_text(), hidden)


if __name__ == '__main__':
    unittest.main()
