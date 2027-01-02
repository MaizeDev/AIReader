"""In-memory selection and CLI regressions; no simulator state is changed."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'select_simulator.py'
SPEC = importlib.util.spec_from_file_location('select_simulator', SCRIPT)
selector = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(selector)
MINIMUM = (26, 1, 0)


def phone(udid, *, state='Booted', available=True, device_type='iPhone-18', name=None):
    return {'udid': udid, 'name': name or udid, 'state': state, 'isAvailable': available,
            'deviceTypeIdentifier': f'com.apple.CoreSimulator.SimDeviceType.{device_type}'}


def runtime(version, platform='iOS'):
    return f'com.apple.CoreSimulator.SimRuntime.{platform}-{version}'


def project(default='26.1', override='26.1'):
    contents = f'options:\n  deploymentTarget:\n    iOS: "{default}"\ntargets:\n  AIReader:\n    settings:\n      base:\n'
    if override is not None:
        contents += f'        IPHONEOS_DEPLOYMENT_TARGET: "{override}"\n'
    return contents


class SelectSimulatorTests(unittest.TestCase):
    def test_automatic_selection_rejects_ios_26_0(self):
        with self.assertRaisesRegex(ValueError, '26.1.0'):
            selector.select({runtime('26-0'): [phone('too-old')]}, None, MINIMUM)

    def test_full_version_boundary_accepts_26_1_and_26_1_0(self):
        for version in ['26-1', '26-1-0', '26-1-1']:
            with self.subTest(version=version):
                self.assertEqual(selector.select({runtime(version): [phone('compatible')]}, None, MINIMUM), 'compatible')

    def test_explicit_device_cannot_bypass_minimum_version(self):
        for version in ['25-0', '26', '26-0', '26-0-9']:
            with self.subTest(version=version), self.assertRaisesRegex(ValueError, '指定设备 too-old'):
                selector.select({runtime(version): [phone('too-old')]}, 'too-old', MINIMUM)

    def test_explicit_device_must_be_available_ios_iphone(self):
        cases = [({runtime('27-2'): [phone('chosen', available=False)]}, 'chosen'),
                 ({runtime('27-2'): [phone('chosen', device_type='iPad-Pro')]}, 'chosen'),
                 ({runtime('27-2', 'tvOS'): [phone('chosen')]}, 'chosen'),
                 ({runtime('27-2'): [phone('available')]}, 'missing')]
        for devices, requested in cases:
            with self.subTest(devices=devices, requested=requested), self.assertRaises(ValueError):
                selector.select(devices, requested, MINIMUM)

    def test_explicit_compatible_device_is_honored_even_if_shutdown(self):
        devices = {runtime('27-2'): [phone('booted'), phone('chosen', state='Shutdown')]}
        self.assertEqual(selector.select(devices, 'chosen', MINIMUM), 'chosen')

    def test_booted_compatible_device_precedes_newer_shutdown_device(self):
        devices = {runtime('26-1'): [phone('booted')], runtime('27-2'): [phone('newer', state='Shutdown')]}
        self.assertEqual(selector.select(devices, None, MINIMUM), 'booted')

    def test_highest_runtime_wins_among_booted_devices(self):
        devices = {runtime('26-1'): [phone('older')], runtime('27-2'): [phone('newer')]}
        self.assertEqual(selector.select(devices, None, MINIMUM), 'newer')

    def test_highest_compatible_shutdown_device_is_fallback(self):
        devices = {runtime('26-0'): [phone('old-booted')],
                   runtime('26-1'): [phone('older', state='Shutdown')],
                   runtime('27-2'): [phone('newer', state='Shutdown')]}
        self.assertEqual(selector.select(devices, None, MINIMUM), 'newer')

    def test_tie_breaking_is_deterministic_independent_of_input_order(self):
        phones = [phone('a', name='same'), phone('b', name='same')]
        for ordered in [phones, list(reversed(phones))]:
            self.assertEqual(selector.select({runtime('27-2'): ordered}, None, MINIMUM), 'b')

    def test_non_ios_and_malformed_runtimes_are_not_candidates(self):
        devices = {runtime('27-2', 'tvOS'): [phone('tv')], runtime('27-2-0-1'): [phone('invalid')],
                   runtime('26-1'): [phone('valid')]}
        self.assertEqual(selector.select(devices, None, MINIMUM), 'valid')

    def test_deployment_versions_are_normalized_and_inherited(self):
        self.assertEqual(selector.deployment_target(project(override='26.1.0')), MINIMUM)
        self.assertEqual(selector.deployment_target(project(override=None)), MINIMUM)
        self.assertEqual(selector.deployment_target(project(default='27.2', override='27.2')), (27, 2, 0))

    def test_missing_conflicting_or_unsupported_deployment_configuration_fails(self):
        for contents in ['', 'targets:\n  AIReader:\n    IPHONEOS_DEPLOYMENT_TARGET: "26.1"\n',
                         project(override='26.0'), project(default='$(IOS_MINIMUM)'),
                         project() + 'options:\n  deploymentTarget:\n    iOS: "26.1"\n']:
            with self.subTest(contents=contents), self.assertRaises(ValueError):
                selector.deployment_target(contents)

    def test_unrelated_ios_scalar_does_not_override_deployment_target(self):
        contents = project() + 'custom:\n  iOS: "99.0"\n'
        self.assertEqual(selector.deployment_target(contents), MINIMUM)

    def test_cli_outputs_only_selected_udid_on_stdout(self):
        devices = {runtime('26-1'): [phone('booted')], runtime('27-2'): [phone('newer', state='Shutdown')]}
        environment = {**os.environ, 'SIMULATOR_UDID': '', 'PYTHONDONTWRITEBYTECODE': '1'}
        result = subprocess.run([sys.executable, '-B', str(SCRIPT)], input=json.dumps({'devices': devices}),
                                text=True, capture_output=True, env=environment, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, 'booted\n')
        self.assertIn('26.1.0', result.stderr)

    def test_cli_fails_for_explicit_old_device_without_selecting_fallback(self):
        devices = {runtime('26-0'): [phone('old')], runtime('27-2'): [phone('compatible')]}
        environment = {**os.environ, 'SIMULATOR_UDID': 'old', 'PYTHONDONTWRITEBYTECODE': '1'}
        result = subprocess.run([sys.executable, '-B', str(SCRIPT)], input=json.dumps({'devices': devices}),
                                text=True, capture_output=True, env=environment, check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, '')
        self.assertIn('指定设备 old', result.stderr)


if __name__ == '__main__':
    unittest.main()
