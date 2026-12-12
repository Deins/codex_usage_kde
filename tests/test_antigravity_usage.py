import importlib.util
import io
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    'antigravity_usage', Path(__file__).resolve().parents[1] / 'package/contents/scripts/antigravity_usage.py')
antigravity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(antigravity)


def make_executable(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('#!/bin/sh\n')
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class DaemonDiscoveryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.registry = self.home / '.gemini/antigravity/daemon'
        self.registry.mkdir(parents=True)
        self.home_patch = patch.object(antigravity.Path, 'home', return_value=self.home)
        self.home_patch.start()
        self.addCleanup(self.home_patch.stop)

    def write(self, **overrides):
        info = dict(pid=os.getpid(), csrfToken='test-token', httpsPort=12345, httpPort=12346)
        info.update(overrides)
        (self.registry / 'hub.json').write_text(json.dumps(info))

    def test_current_daemon_without_command_line_token(self):
        self.write()
        self.assertEqual(list(antigravity.daemon_servers()), [('test-token', [12345, 12346])])

    def test_stale_daemon_is_ignored(self):
        self.write(pid=99999999)
        self.assertEqual(list(antigravity.daemon_servers()), [])

    def test_invalid_token_is_ignored(self):
        self.write(csrfToken='bad\nheader')
        self.assertEqual(list(antigravity.daemon_servers()), [])

    def test_invalid_ports_are_ignored(self):
        self.write(httpsPort=0, httpPort='12345')
        self.assertEqual(list(antigravity.daemon_servers()), [])

    def test_corrupt_registry_does_not_prevent_valid_discovery(self):
        (self.registry / 'broken.json').write_text('{')
        self.write()
        self.assertEqual(len(list(antigravity.daemon_servers())), 1)


class CreditFetchTests(unittest.TestCase):
    def fetch(self, credit_response):
        summary = {'response': {'groups': [{'displayName': 'Gemini Models', 'buckets': []}]}}
        def open_request(request, timeout):
            if request.full_url.endswith('/RetrieveUserQuotaSummary'):
                return io.BytesIO(json.dumps(summary).encode())
            self.assertTrue(request.full_url.endswith('/GetUserStatus'))
            self.assertEqual(request.get_header('X-codeium-csrf-token'), 'test-token')
            if isinstance(credit_response, Exception):
                raise credit_response
            return io.BytesIO(json.dumps(credit_response).encode())
        with patch.object(antigravity, 'connection_candidates', return_value=iter([('test-token', [12345])])), \
             patch.object(antigravity.urllib.request, 'build_opener') as build:
            build.return_value.open.side_effect = open_request
            return antigravity.fetch()

    def test_summary_is_combined_with_current_ai_credits(self):
        tier = {'availableCredits': [{'creditType': 'GOOGLE_ONE_AI', 'creditAmount': '2479'}]}
        result = self.fetch({'userStatus': {'userTier': tier, 'email': 'private@example.test'}})
        self.assertIn('quotaSummary', result)
        self.assertEqual(result['userStatus'], {'userTier': tier})

    def test_credit_failure_preserves_quota_summary(self):
        result = self.fetch(OSError('unavailable'))
        self.assertIn('quotaSummary', result)
        self.assertNotIn('userStatus', result)


class CliFallbackTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.home_patch = patch.object(antigravity.Path, 'home', return_value=self.home)
        self.home_patch.start()
        self.addCleanup(self.home_patch.stop)

    def test_electron_desktop_binary_is_rejected_as_cli(self):
        desktop = make_executable(self.home / 'tools/Antigravity-x64/antigravity')
        (desktop.parent / 'resources.pak').write_text('electron')
        self.assertFalse(antigravity._is_cli_binary(desktop))

    def test_finds_leased_zed_acp_binary(self):
        registry = self.home / '.local/share/zed/external_agents/registry/antigravity-acp'
        old_bin = make_executable(registry / 'v_1.5.20/antigravity')
        new_bin = make_executable(registry / 'v_1.5.29/antigravity')
        (registry / 'v_1.5.29.lease').write_text('')
        os.utime(old_bin, (100, 100))
        os.utime(new_bin, (200, 200))
        real_glob = Path.glob
        def fake_glob(path_self, pattern):
            if path_self == Path('/proc'):
                return []
            return real_glob(path_self, pattern)
        with patch.object(antigravity.shutil, 'which', return_value=None), \
             patch.object(antigravity.Path, 'glob', autospec=True, side_effect=fake_glob):
            self.assertEqual(antigravity.find_cli_binary(), str(new_bin))

    def test_explicit_missing_binary_raises(self):
        with self.assertRaises(RuntimeError):
            antigravity.find_cli_binary(str(self.home / 'missing-antigravity'))

    def test_normalizes_cli_usage_json(self):
        payload = {
            'status': 'SUCCESS',
            'command': {
                'name': 'usage',
                'data': {
                    'groups': [
                        {
                            'name': 'Gemini Models',
                            'buckets': [
                                {
                                    'id': 'gemini-weekly',
                                    'name': 'Weekly Limit Remaining',
                                    'window': 'weekly',
                                    'remaining_fraction': 0,
                                    'reset_time': '2026-12-12T22:09:28Z',
                                },
                                {
                                    'id': 'gemini-5h',
                                    'name': 'Five Hour Limit Remaining',
                                    'window': '5h',
                                    'disabled': True,
                                    'remaining_fraction': 0.99,
                                },
                            ],
                        },
                    ],
                },
            },
        }
        result = antigravity.normalize_cli_usage(payload)
        self.assertEqual(result, {
            'quotaSummary': {
                'groups': [
                    {
                        'displayName': 'Gemini Models',
                        'buckets': [
                            {
                                'displayName': 'Weekly Limit Remaining',
                                'window': 'weekly',
                                'remainingFraction': 0,
                                'disabled': False,
                                'resetTime': '2026-12-12T22:09:28Z',
                            },
                            {
                                'displayName': 'Five Hour Limit Remaining',
                                'window': '5h',
                                'remainingFraction': 0.99,
                                'disabled': True,
                            },
                        ],
                    },
                ],
            },
        })

    def test_normalizes_cli_credits_json(self):
        self.assertEqual(
            antigravity.normalize_cli_credits({'command': {'name': 'credits', 'data': {'remaining_credits': 1173}}}),
            {'userTier': {'availableCredits': [{'creditType': 'GOOGLE_ONE_AI', 'creditAmount': '1173'}]}},
        )
        self.assertEqual(
            antigravity.normalize_cli_credits({'command': {'name': 'credits', 'data': {'remaining_credits': 0}}}),
            {'userTier': {'availableCredits': [{'creditType': 'GOOGLE_ONE_AI', 'creditAmount': '0'}]}},
        )
        for bad in (None, {}, {'command': {'data': {'remaining_credits': True}}},
                    {'command': {'data': {'remaining_credits': -1}}},
                    {'command': {'data': {'remaining_credits': ''}}}):
            self.assertIsNone(antigravity.normalize_cli_credits(bad))

    def test_fetch_falls_back_to_cli_with_credits_when_no_daemon_found(self):
        usage_json = json.dumps({
            'status': 'SUCCESS',
            'command': {
                'name': 'usage',
                'data': {
                    'groups': [{'name': 'Gemini Models', 'buckets': [{'window': 'weekly', 'remaining_fraction': 0.5}]}],
                },
            },
        })
        credits_json = json.dumps({
            'status': 'SUCCESS',
            'command': {'name': 'credits', 'data': {'remaining_credits': 1173}},
        })
        def fake_run(cmd, **kwargs):
            if cmd[1:] == ['usage', '--json']:
                return subprocess.CompletedProcess(cmd, 0, stdout=usage_json, stderr='')
            if cmd[1:] == ['-p', '/credits', '--output-format', 'json']:
                return subprocess.CompletedProcess(cmd, 0, stdout=credits_json, stderr='')
            raise AssertionError(f'Unexpected command: {cmd}')
        with patch.object(antigravity, 'connection_candidates', return_value=iter([])), \
             patch.object(antigravity, 'find_cli_binary', return_value='/usr/bin/antigravity'), \
             patch.object(antigravity.subprocess, 'run', side_effect=fake_run):
            result = antigravity.fetch()
        self.assertEqual(result['quotaSummary']['groups'][0]['displayName'], 'Gemini Models')
        self.assertEqual(result['quotaSummary']['groups'][0]['buckets'][0]['remainingFraction'], 0.5)
        self.assertEqual(
            result['userStatus'],
            {'userTier': {'availableCredits': [{'creditType': 'GOOGLE_ONE_AI', 'creditAmount': '1173'}]}},
        )

    def test_cli_credit_failure_preserves_quota_summary(self):
        usage_json = json.dumps({
            'status': 'SUCCESS',
            'command': {
                'name': 'usage',
                'data': {
                    'groups': [{'name': 'Gemini Models', 'buckets': [{'window': 'weekly', 'remaining_fraction': 0.5}]}],
                },
            },
        })
        def fake_run(cmd, **kwargs):
            if cmd[1:] == ['usage', '--json']:
                return subprocess.CompletedProcess(cmd, 0, stdout=usage_json, stderr='')
            return subprocess.CompletedProcess(cmd, 1, stdout='', stderr='credits unavailable')
        with patch.object(antigravity, 'connection_candidates', return_value=iter([])), \
             patch.object(antigravity, 'find_cli_binary', return_value='/usr/bin/antigravity'), \
             patch.object(antigravity.subprocess, 'run', side_effect=fake_run):
            result = antigravity.fetch()
        self.assertIn('quotaSummary', result)
        self.assertNotIn('userStatus', result)

    def test_manual_port_override_does_not_fall_back_to_cli(self):
        with patch.object(antigravity, 'connection_candidates', return_value=iter([])), \
             patch.object(antigravity, 'fetch_via_cli') as cli_mock:
            with self.assertRaises(RuntimeError):
                antigravity.fetch(port=12345)
        cli_mock.assert_not_called()


if __name__ == '__main__':
    unittest.main()
