#!/usr/bin/env python3
"""Selects the test level of a change and judges the result (.github/workflows/ci.yml).

docs: only texts. small: one view or helper of the app, its own tests, light only. full: everything else. Anything that
is not clearly harmless is full (Bluetooth rights, signing, deleting, upload, CI and test tools, dependencies, the shared
core, shared app code, unknown files).

    test_level.py select      write level/looks/tests of the current GitHub event to GITHUB_OUTPUT
    test_level.py docs        check relative links and look for keys and tokens in the tracked files
    test_level.py gate        exit 1 unless every job needed for the level succeeded (env NEEDS = toJSON(needs))
    test_level.py nightly     start a full run unless the current main commit already has one
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

# The only files that may run alone after a small change, each with the tests of its area.
_HAPTICS = ['HapticsTests', 'E2ETests/testHapticsFollowTheEventsAndNeverTheHeartbeat']
_PAPER = ['LivePaperTests', 'E2ETests/testStrapLossIsShownAndStaysAsGap']
SMALL = {
    'ios/EKG/ListView.swift': ['E2ETests/testEmptyListAndStrapChoice', 'E2ETests/testMarkerCountIsTheSameEverywhere'],
    'ios/EKG/RecordView.swift': ['E2ETests/testStrapLossIsShownAndStaysAsGap'],
    'ios/EKG/StrapView.swift': ['E2ETests/testEmptyListAndStrapChoice'],
    'ios/EKG/LivePaper.swift': _PAPER,
    'ios/EKG/Haptics.swift': _HAPTICS,
    'ios/EKG/SystemHaptics.swift': _HAPTICS,
    'ios/EKGUITests/LivePaperTests.swift': ['LivePaperTests'],
    'ios/EKGUITests/HapticsTests.swift': ['HapticsTests'],
}
SECRETS = re.compile(r'-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40}'
                     r'|AKIA[0-9A-Z]{16}|DEVELOPMENT_TEAM *[=:] *"?[A-Z0-9]{10}\b')
_LINK = re.compile(r'\]\(([^)\s]+)\)')


def is_docs(path):
    if path.startswith(('ios/', 'tools/', '.github/', 'karoo/')):
        return False
    return path.startswith('docs/') or path.endswith('.md')


def select(paths, force=False):
    if force or not paths or not all(is_docs(p) or p in SMALL for p in paths):
        return {'level': 'full', 'looks': ['light', 'dark'], 'tests': []}
    names = sorted({name for p in paths for name in SMALL.get(p, [])})
    if not names:
        return {'level': 'docs', 'looks': [], 'tests': []}
    return {'level': 'small', 'looks': ['light'], 'tests': [f'-only-testing:EKGUITests/{n}' for n in names]}


def check_docs(root, files):
    """Problems as text: broken relative links in Markdown, keys or tokens in any tracked file."""
    problems = []
    for name in files:
        path = Path(root, name)
        if not path.is_file():
            continue                                    # submodule entry
        text = path.read_bytes().decode(errors='ignore')
        if SECRETS.search(text):
            problems.append(f'{name}: looks like a key, token or signing team')
        if name.endswith('.md'):
            for link in _LINK.findall(text):
                target = link.split('#')[0]
                if target and ':' not in target and not (path.parent / target).exists():
                    problems.append(f'{name}: broken link {link}')
    return problems


def gate(needs, mac_run=True):
    """Problems as text; empty = green. Jobs skipped on purpose are fine, failed or cancelled ones never. Outside a
    started run the Mac jobs are left out; that run is named `linux-check`, no proof for a merge."""
    scope = needs.get('scope', {})
    level = scope.get('outputs', {}).get('level')
    if scope.get('result') != 'success' or level not in ('docs', 'small', 'full'):
        return ['level selection did not succeed']
    required = {'docs': ['docs'], 'small': ['docs', 'ios'], 'full': ['docs', 'core', 'transfer', 'ios']}[level]
    if not mac_run:
        required = [job for job in required if job not in ('transfer', 'ios')]
    return [f'{job}: {info["result"]}' for job, info in needs.items()
            if info['result'] != 'success' and (job in required or info['result'] != 'skipped')]


BUNDLE = 'refs/heads/bundle/'


def _git(*args):
    out = subprocess.run(['git', *args], capture_output=True, check=True)
    return [p for p in out.stdout.decode().split('\0') if p]


def changed_paths(event_name, event, ref):
    """Changed files of the event, or [] (= full) where there is nothing reliable to compare with."""
    diff = ('diff', '--name-only', '--no-renames', '-z')
    if event_name == 'pull_request':
        return _git(*diff, 'HEAD^1', 'HEAD')            # merge commit of the pull request against its base
    if event_name == 'push' and ref.startswith('refs/heads/'):
        try:
            return _git(*diff, event['before'], event['after'])
        except (subprocess.CalledProcessError, KeyError):
            return []                                   # new branch or rewritten history
    if event_name == 'workflow_dispatch' and ref.startswith(BUNDLE):
        try:
            return _git(*diff, 'origin/main...HEAD')    # the Mac run of a bundle: everything it adds to main
        except subprocess.CalledProcessError:
            return []
    return []                                           # other manual runs and nightly runs


def holds_labelled_change(ref, heads):
    """A bundle holding the head of a pull request labelled `full-tests` runs everything."""
    return ref.startswith(BUNDLE) and any(
        subprocess.run(['git', 'merge-base', '--is-ancestor', head, 'HEAD'], capture_output=True).returncode == 0
        for head in heads)


def _gh(*args):
    return subprocess.run(['gh', *args], capture_output=True, text=True, check=True).stdout


def nightly():
    repo, sha = os.environ['GITHUB_REPOSITORY'], os.environ['GITHUB_SHA']
    runs = json.loads(_gh('api', f'repos/{repo}/actions/workflows/ci.yml/runs?head_sha={sha}&status=success'))
    for run in runs['workflow_runs']:
        jobs = json.loads(_gh('api', f'repos/{repo}/actions/runs/{run["id"]}/jobs?per_page=100'))['jobs']
        if any(j['name'] == 'test-scope (full)' and j['conclusion'] == 'success' for j in jobs):
            print(f'{sha} already has a green full run: {run["html_url"]}')
            return
    _gh('workflow', 'run', 'ci.yml', '--repo', repo, '--ref', 'main', '-f', 'what=full')
    print(f'full run started for {sha}')


def main(argv):
    command = argv[0] if argv else ''
    if command == 'docs':
        problems = check_docs('.', _git('ls-files', '-z'))
        print('\n'.join(problems) or 'links and secrets: ok')
        return 1 if problems else 0
    if command == 'gate':
        problems = gate(json.loads(os.environ['NEEDS']), os.environ['MAC_RUN'] == 'true')
        print('\n'.join(problems) or 'all required jobs succeeded')
        return 1 if problems else 0
    if command == 'nightly':
        nightly()
    elif command == 'select':
        with open(os.environ['GITHUB_EVENT_PATH']) as handle:
            event = json.load(handle)
        labels = [label['name'] for label in event.get('pull_request', {}).get('labels', [])]
        name, ref = os.environ['GITHUB_EVENT_NAME'], os.environ['GITHUB_REF']
        paths = changed_paths(name, event, ref)
        heads = []
        if name == 'workflow_dispatch' and ref.startswith(BUNDLE):
            heads = _gh('pr', 'list', '--state', 'open', '--label', 'full-tests', '--limit', '100',
                        '--json', 'headRefOid', '--jq', '.[].headRefOid').split()
        got = select(paths, force='full-tests' in labels or holds_labelled_change(ref, heads))
        lines = f'level={got["level"]}\nlooks={json.dumps(got["looks"])}\ntests={" ".join(got["tests"])}\n'
        print(lines, end='')
        with open(os.environ['GITHUB_OUTPUT'], 'a') as handle:
            handle.write(lines)
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
