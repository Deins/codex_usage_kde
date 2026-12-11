import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    'gemini_usage', Path(__file__).resolve().parents[1] / 'package/contents/scripts/gemini_usage.py')
gemini = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gemini)


class DaemonDiscoveryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.registry = self.home / '.gemini/antigravity/daemon'
        self.registry.mkdir(parents=True)
        self.home_patch = patch.object(gemini.Path, 'home', return_value=self.home)
        self.home_patch.start()
        self.addCleanup(self.home_patch.stop)

    def write(self, **overrides):
        info = dict(pid=os.getpid(), csrfToken='test-token', httpsPort=12345, httpPort=12346)
        info.update(overrides)
        (self.registry / 'hub.json').write_text(json.dumps(info))

    def test_current_daemon_without_command_line_token(self):
        self.write()
        self.assertEqual(list(gemini.daemon_servers()), [('test-token', [12345, 12346])])

    def test_stale_daemon_is_ignored(self):
        self.write(pid=99999999)
        self.assertEqual(list(gemini.daemon_servers()), [])

    def test_invalid_token_is_ignored(self):
        self.write(csrfToken='bad\nheader')
        self.assertEqual(list(gemini.daemon_servers()), [])

    def test_invalid_ports_are_ignored(self):
        self.write(httpsPort=0, httpPort='12345')
        self.assertEqual(list(gemini.daemon_servers()), [])

    def test_corrupt_registry_does_not_prevent_valid_discovery(self):
        (self.registry / 'broken.json').write_text('{')
        self.write()
        self.assertEqual(len(list(gemini.daemon_servers())), 1)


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
        with patch.object(gemini, 'connection_candidates', return_value=iter([('test-token', [12345])])), \
             patch.object(gemini.urllib.request, 'build_opener') as build:
            build.return_value.open.side_effect = open_request
            return gemini.fetch()

    def test_summary_is_combined_with_current_ai_credits(self):
        tier = {'availableCredits': [{'creditType': 'GOOGLE_ONE_AI', 'creditAmount': '2479'}]}
        result = self.fetch({'userStatus': {'userTier': tier, 'email': 'private@example.test'}})
        self.assertIn('quotaSummary', result)
        self.assertEqual(result['userStatus'], {'userTier': tier})

    def test_credit_failure_preserves_quota_summary(self):
        result = self.fetch(OSError('unavailable'))
        self.assertIn('quotaSummary', result)
        self.assertNotIn('userStatus', result)


if __name__ == '__main__':
    unittest.main()
