#!/usr/bin/env python3
"""Tests of the test level selection: python3 -I tools/test_level_test.py"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tools'))
import test_level as t  # noqa: E402


class Selection(unittest.TestCase):
    def level(self, *paths, **kw):
        return t.select(list(paths), **kw)['level']

    def test_every_risk_area_is_full(self):
        for risk, path in {
            'rights (Bluetooth authorization)': 'ios/EKG/Bluetooth.swift',
            'rights and encryption declaration': 'ios/project.yml',
            'privacy manifest': 'ios/EKG/PrivacyInfo.xcprivacy',
            'secrets (signing)': 'ios/Config.xcconfig',
            'deleting a recording': 'ios/EKG/DetailView.swift',
            'recording logic': 'ios/EKG/AppModel.swift',
            'upload': 'tools/testflight.sh',
            'export options': 'ios/ExportOptions.plist',
            'CI file': '.github/workflows/ci.yml',
            'test tool': 'tools/ios-e2e.sh',
            'level selection itself': 'tools/test_level.py',
            'end to end tests': 'ios/EKGUITests/E2ETests.swift',
            'dependency': 'build.gradle.kts',
            'shared core': 'karoo',
            'shared drawing': 'ios/EKG/Paper.swift',
            'shared look': 'ios/EKG/Theme.swift',
        }.items():
            with self.subTest(risk):
                self.assertEqual(self.level(path), 'full')

    def test_unknown_file_is_full(self):
        self.assertEqual(self.level('something/new.bin'), 'full')
        self.assertEqual(self.level('ios/EKG/NewView.swift'), 'full')

    def test_texts_are_docs(self):
        self.assertEqual(self.level('README.md', 'docs/entscheidungen.md', 'docs/screenshots/list-light.jpg'), 'docs')

    def test_small_view_runs_light_and_only_its_tests(self):
        got = t.select(['ios/EKG/ListView.swift', 'README.md'])
        self.assertEqual(got['level'], 'small')
        self.assertEqual(got['looks'], ['light'])
        self.assertIn('-only-testing:EKGUITests/E2ETests/testEmptyListAndStrapChoice', got['tests'])

    def test_full_runs_both_looks_and_all_tests(self):
        got = t.select(['karoo'])
        self.assertEqual((got['looks'], got['tests']), (['light', 'dark'], []))

    def test_one_risky_file_makes_the_change_full(self):
        self.assertEqual(self.level('ios/EKG/ListView.swift', 'ios/EKG/AppModel.swift'), 'full')

    def test_label_and_empty_change_are_full(self):
        self.assertEqual(self.level('README.md', force=True), 'full')
        self.assertEqual(self.level(), 'full')

    def test_selected_tests_exist(self):
        sources = {p.stem: p.read_text() for p in (ROOT / 'ios/EKGUITests').glob('*.swift')}
        for path, tests in t.SMALL.items():
            self.assertTrue((ROOT / path).is_file(), path)
            for name in tests:
                suite, _, method = name.partition('/')
                self.assertIn(f'final class {suite}:', sources[suite], name)
                if method:
                    self.assertRegex(sources[suite], rf'func {re.escape(method)}\(', name)


class Bundle(unittest.TestCase):
    """A bundle gets its Mac run by hand (workflow_dispatch): the level follows everything it adds to main."""

    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.root)
        self.git('init', '-qb', 'main')
        self.commit('ios/EKG/LivePaper.swift', 'one')
        self.git('update-ref', 'refs/remotes/origin/main', 'HEAD')

    def git(self, *args):
        subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@t', *args], check=True, capture_output=True)

    def commit(self, path, text):
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        Path(path).write_text(text)
        self.git('add', '-A')
        self.git('commit', '-qm', text)

    def level(self, ref, labelled=()):
        paths = t.changed_paths('workflow_dispatch', {}, ref)
        return t.select(paths, force=t.holds_labelled_change(ref, labelled))['level']

    def test_small_bundle_runs_only_the_affected_tests(self):
        self.commit('ios/EKG/LivePaper.swift', 'two')
        self.commit('ios/EKG/ListView.swift', 'three')
        self.assertEqual(self.level('refs/heads/bundle/2026-12-28-1'), 'small')

    def test_one_risky_change_makes_the_bundle_full(self):
        self.commit('tools/ios-e2e.sh', 'two')
        self.commit('ios/EKG/LivePaper.swift', 'three')
        self.assertEqual(self.level('refs/heads/bundle/2026-12-28-1'), 'full')

    def test_labelled_pull_request_in_the_bundle_is_full(self):
        self.commit('ios/EKG/LivePaper.swift', 'two')
        head = subprocess.run(['git', 'rev-parse', 'HEAD'], capture_output=True, text=True, check=True).stdout.strip()
        self.assertEqual(self.level('refs/heads/bundle/x', labelled=[head]), 'full')
        self.assertEqual(self.level('refs/heads/bundle/x', labelled=['0' * 40]), 'small')

    def test_main_and_other_branches_stay_full_by_hand(self):
        self.commit('ios/EKG/LivePaper.swift', 'two')
        self.assertEqual(self.level('refs/heads/main'), 'full')
        self.assertEqual(self.level('refs/heads/brain/something'), 'full')


class Gate(unittest.TestCase):
    def needs(self, level, **results):
        jobs = {'scope': 'success', 'docs': 'success', 'core': 'success', 'transfer': 'success', 'ios': 'success'} | results
        needs = {name: {'result': result, 'outputs': {}} for name, result in jobs.items()}
        needs['scope']['outputs'] = {'level': level}
        return needs

    def test_skipped_on_purpose_is_green(self):
        self.assertEqual(t.gate(self.needs('docs', core='skipped', transfer='skipped', ios='skipped')), [])
        self.assertEqual(t.gate(self.needs('small', core='skipped', transfer='skipped')), [])
        self.assertEqual(t.gate(self.needs('full')), [])

    def test_without_a_mac_run_the_mac_jobs_are_left_out(self):
        self.assertEqual(t.gate(self.needs('full', transfer='skipped', ios='skipped'), mac_run=False), [])
        self.assertEqual(t.gate(self.needs('small', core='skipped', transfer='skipped', ios='skipped'), mac_run=False), [])
        self.assertTrue(t.gate(self.needs('full', core='skipped', ios='skipped'), mac_run=False))
        self.assertTrue(t.gate(self.needs('full', ios='cancelled'), mac_run=False))

    def test_missing_failed_or_cancelled_is_red(self):
        self.assertTrue(t.gate(self.needs('full', core='skipped')))
        self.assertTrue(t.gate(self.needs('full', transfer='skipped')))
        self.assertTrue(t.gate(self.needs('small', ios='skipped')))
        self.assertTrue(t.gate(self.needs('small', core='cancelled')))
        self.assertTrue(t.gate(self.needs('docs', docs='failure')))
        self.assertTrue(t.gate(self.needs('', docs='success')))


class IOSBuildSetup(unittest.TestCase):
    def test_build_runs_alone_on_the_generic_destination_and_only_needed_fixtures_start(self):
        cases = [
            (t.select(['ios/EKG/LivePaper.swift'])['tests'], False),
            (['-only-testing:EKGUITests/KarooTests'], True),
            ([], True),
        ]
        for selectors, expect_karoo in cases:
            with self.subTest(selectors=selectors), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                for directory in ('ios', 'tools', 'karoo', 'bin'):
                    (root / directory).mkdir()
                for script in ('ios-e2e.sh', 'java-home.sh'):
                    shutil.copy(ROOT / 'tools' / script, root / 'tools' / script)
                (root / 'karoo/settings.gradle.kts').touch()
                commands = {
                    'karoo/gradlew': 'touch "$RUNNER_LOG/karoo-started"; echo classpath',
                    'bin/java': 'echo "control 12345"',
                    'bin/xcodegen': 'exit 0',
                    'bin/xcrun': """case "$2" in
                        list) echo '{"runtimes":[{"isAvailable":true,"platform":"iOS",
                            "version":"27.3","identifier":"iOS",
                            "supportedDeviceTypes":[{"productFamily":"iPhone","identifier":"iPhone-17e"}]}]}' ;;
                        create) echo simulated-device ;;
                        bootstatus) echo boot >> "$RUNNER_LOG/calls" ;;
                        get_app_container) exit 1 ;;
                        shutdown|delete) echo "$2" >> "$RUNNER_LOG/calls" ;;
                    esac""",
                    'bin/xcodebuild': '''echo "$1" >> "$RUNNER_LOG/calls"
                        if [ "$1" = build-for-testing ]; then
                            printf "%s\\n" "$@" > "$RUNNER_LOG/build"
                            mkdir -p "$EKG_DERIVED_DATA/Build/Products" && touch "$EKG_DERIVED_DATA/Build/Products/EKG.xctestrun"
                        else
                            printf "%s\\n" "$@" > "$RUNNER_LOG/test"
                        fi''',
                }
                for name, body in commands.items():
                    command = root / name
                    command.write_text(f'#!/bin/bash\n{body}\n')
                    command.chmod(0o755)
                run = subprocess.run(
                    ['bash', str(root / 'tools/ios-e2e.sh'), *selectors],
                    env=os.environ | {
                        'PATH': f'{root}/bin:{os.environ["PATH"]}',
                        'JAVA_HOME': folder,
                        'RUNNER_LOG': folder,
                        'EKG_DERIVED_DATA': f'{folder}/dd',
                        'GITHUB_ACTIONS': 'true',
                    },
                    capture_output=True, text=True, timeout=10,
                )
                self.assertEqual(run.returncode, 1, run.stdout + run.stderr)
                # the runner is thrown away afterwards: no time is spent shutting the device down
                # a booting simulator takes the runner's three cores: nothing is built while it starts
                self.assertEqual((root / 'calls').read_text().split(),
                                 ['build-for-testing', 'boot', 'test-without-building'])
                self.assertEqual((root / 'karoo-started').is_file(), expect_karoo)
                build_args = (root / 'build').read_text().splitlines()
                self.assertIn('generic/platform=iOS Simulator', build_args)
                self.assertIn(f'ARCHS={os.uname().machine}', build_args)
                self.assertNotIn('-arch', build_args)
                # tests start from the built bundle: opening the project would resolve its packages a second time
                test_args = (root / 'test').read_text().splitlines()
                self.assertIn(f'{folder}/dd/Build/Products/EKG.xctestrun', test_args)
                self.assertNotIn('-project', test_args)
                for selector in selectors:
                    self.assertIn(selector, test_args)
                for selector in selectors:
                    self.assertIn(selector, build_args)


class Docs(unittest.TestCase):
    def check(self, files):
        with tempfile.TemporaryDirectory() as folder:
            for name, text in files.items():
                path = Path(folder, name)
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text)
            return t.check_docs(folder, list(files))

    def test_good_links_pass(self):
        self.assertEqual(self.check({'README.md': '[a](docs/a.md#x) [b](https://example.org) [c](#y)', 'docs/a.md': 'x'}), [])

    def test_broken_link_and_key_are_found(self):
        self.assertEqual(len(self.check({'README.md': '![a](docs/missing.jpg)'})), 1)
        self.assertEqual(len(self.check({'notes.txt': '-----BEGIN ' + 'PRIVATE KEY-----'})), 1)
        self.assertEqual(len(self.check({'x.xcconfig': 'DEVELOPMENT_TEAM = ' + 'ABCDE12345'})), 1)
        self.assertEqual(len(self.check({'x.yml': 'token: ghp_' + 'a' * 36})), 1)


if __name__ == '__main__':
    unittest.main()
