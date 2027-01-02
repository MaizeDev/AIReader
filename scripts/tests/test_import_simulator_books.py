"""Exercise the real shell script with command stubs; retain every sandbox fixture."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]

COMMAND_STUB = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
root = pathlib.Path(os.environ['F06_TEST_ROOT'])
args = sys.argv[1:]
name = pathlib.Path(sys.argv[0]).name
with (root / 'events.jsonl').open('a') as log:
    log.write(json.dumps([name] + args) + '\n')
if name in ('xcodegen', 'xcodebuild'):
    (root / 'project/build/SimulatorBookImport').mkdir(parents=True, exist_ok=True)
elif args[:2] == ['simctl', 'get_app_container']:
    print(root / 'container')
elif args[:2] == ['simctl', 'terminate']:
    error = os.environ.get('F06_TERMINATE_ERROR', '')
    if error:
        print(error, file=sys.stderr)
        sys.exit(1)
elif args[:1] == ['swiftc']:
    if os.environ.get('F06_COMPILE_FAILURE'):
        sys.exit(1)
    output = pathlib.Path(args[args.index('-o') + 1])
    output.write_text(HELPER_STUB)
    output.chmod(0o700)
'''

HELPER_STUB = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
root = pathlib.Path(os.environ['F06_TEST_ROOT'])
with (root / 'events.jsonl').open('a') as log:
    log.write(json.dumps(['cleanup'] + sys.argv[1:]) + '\n')
if os.environ.get('F06_CLEANUP_FAILURE'):
    print('injected cleanup failure', file=sys.stderr)
    sys.exit(1)
target = root / 'container/Library/Caches/AIReaderSimulatorImport'
target.mkdir(parents=True)
print(target)
'''


class ImportSimulatorBooksTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        base = ROOT / 'build' / 'review-fixes'
        cls.sandbox = Path(tempfile.mkdtemp(prefix='f06-shell-tests-', dir=base))
        print(f'All shell fixtures retained at {cls.sandbox}')

    def setUp(self):
        self.root = self.sandbox / self._testMethodName
        self.root.mkdir(mode=0o700)
        self.project = self.root / 'project'
        scripts = self.project / 'scripts'
        scripts.mkdir(parents=True)
        shutil.copyfile(ROOT / 'scripts/import_simulator_books.sh', scripts / 'import_simulator_books.sh')
        self.script = scripts / 'import_simulator_books.sh'
        self.books = self.root / 'books | with spaces'
        self.books.mkdir()
        for name in ('normal.epub', 'line\nbreak.txt', '-leading | name.pdf'):
            (self.books / name).write_text('self-created fixture only')
        (self.root / 'container').mkdir()
        commands = self.root / 'commands'
        commands.mkdir()
        stub = COMMAND_STUB.replace('output.write_text(HELPER_STUB)', f'output.write_text({HELPER_STUB!r})')
        for name in ('xcrun', 'xcodegen', 'xcodebuild'):
            path = commands / name
            path.write_text(stub)
            path.chmod(0o700)
        self.env = dict(os.environ, PATH=str(commands) + os.pathsep + os.environ['PATH'],
                        F06_TEST_ROOT=str(self.root), AI_READER_BOOKS_DIR=str(self.books), SIMULATOR_UDID='fixture-device')

    def run_script(self, **environment):
        return subprocess.run(['/bin/bash', str(self.script)], env=dict(self.env, **environment),
                              capture_output=True, text=True, check=False)

    def events(self):
        return [json.loads(line) for line in (self.root / 'events.jsonl').read_text().splitlines()]

    def assert_stopped_before_cleanup(self, result):
        self.assertNotEqual(result.returncode, 0)
        events = self.events()
        self.assertFalse(any(event[0] == 'cleanup' for event in events))
        self.assertFalse(any(event[:2] == ['xcrun', 'swiftc'] for event in events))
        self.assertFalse(any(event[:3] == ['xcrun', 'simctl', 'launch'] for event in events))
        self.assertFalse((self.root / 'container/Library').exists())

    def test_termination_precedes_cleanup_and_special_filenames_survive(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        events = self.events()
        terminate = next(i for i, event in enumerate(events) if event[:3] == ['xcrun', 'simctl', 'terminate'])
        cleanup = next(i for i, event in enumerate(events) if event[0] == 'cleanup')
        launch = next(i for i, event in enumerate(events) if event[:3] == ['xcrun', 'simctl', 'launch'])
        self.assertLess(terminate, cleanup)
        self.assertLess(cleanup, launch)
        copied = self.root / 'container/Library/Caches/AIReaderSimulatorImport'
        self.assertEqual(sorted(path.name for path in copied.iterdir()), sorted(path.name for path in self.books.iterdir()))
        self.assertIn('3 books', result.stdout)

    def test_explicit_not_running_posix_code_three_is_allowed(self):
        result = self.run_script(F06_TERMINATE_ERROR='An error was encountered (domain=NSPOSIXErrorDomain, code=3):\nNo such process')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_other_termination_errors_stop_before_cleanup(self):
        result = self.run_script(F06_TERMINATE_ERROR='An error (domain=NSPOSIXErrorDomain, code=13): denied')
        self.assert_stopped_before_cleanup(result)

    def test_code_thirty_is_not_mistaken_for_code_three(self):
        self.assert_stopped_before_cleanup(self.run_script(F06_TERMINATE_ERROR='error (domain=NSPOSIXErrorDomain, code=30): failure'))

    def test_other_domain_code_three_is_not_ignored(self):
        self.assert_stopped_before_cleanup(self.run_script(F06_TERMINATE_ERROR='error (domain=OtherDomain, code=3): failure'))

    def test_cleanup_failure_prevents_copy_and_launch(self):
        result = self.run_script(F06_CLEANUP_FAILURE='1')
        self.assertNotEqual(result.returncode, 0)
        events = self.events()
        self.assertEqual(sum(event[0] == 'cleanup' for event in events), 1)
        self.assertFalse(any(event[:3] == ['xcrun', 'simctl', 'launch'] for event in events))
        self.assertFalse((self.root / 'container/Library').exists())

    def test_helper_compile_failure_prevents_cleanup(self):
        result = self.run_script(F06_COMPILE_FAILURE='1')
        self.assertNotEqual(result.returncode, 0)
        events = self.events()
        self.assertFalse(any(event[0] == 'cleanup' for event in events))
        self.assertFalse(any(event[:3] == ['xcrun', 'simctl', 'launch'] for event in events))


if __name__ == '__main__':
    unittest.main()
