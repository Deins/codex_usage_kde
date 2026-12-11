#!/usr/bin/env python3
"""Read Antigravity's local language-server quota without stored credentials."""
import argparse
import json
from pathlib import Path
import ssl
import sys
import time
import urllib.error
import urllib.request


def daemon_servers():
    """Current Antigravity publishes connection details in its daemon registry."""
    for directory in (Path.home() / '.gemini/antigravity/daemon',
                      Path.home() / '.gemini/antigravity-cli/daemon'):
        for path in sorted(directory.glob('*.json')):
            try:
                info = json.loads(path.read_text())
                pid = info.get('pid')
                token = info.get('csrfToken')
                if not isinstance(pid, int) or pid <= 0 or not Path(f'/proc/{pid}').exists():
                    continue
                if not isinstance(token, str) or not token or '\n' in token or '\r' in token:
                    continue
                ports = [info.get('httpsPort'), info.get('httpPort')]
                ports = [p for p in ports if type(p) is int and 0 < p <= 65535]
                if ports:
                    yield token, ports
            except (OSError, ValueError, TypeError, AttributeError):
                continue


def servers():
    """Find this user's language servers and their actual listening ports."""
    import os

    yield from daemon_servers()

    for process in Path('/proc').glob('[0-9]*'):
        try:
            if process.stat().st_uid != os.getuid():
                continue
            args = (process / 'cmdline').read_bytes().decode().split('\0')
            if not args:
                continue
            # argv[0] may be a short name; the executable path identifies
            # installations outside PATH (for example ~/tools/Antigravity).
            try:
                executable = str((process / 'exe').readlink())
            except OSError:
                executable = args[0]
            if 'language_server' not in executable and 'language_server' not in args[0]:
                continue
            if not any('antigravity' in a.lower() for a in [executable] + args):
                continue
            token = None
            for i, arg in enumerate(args):
                if arg.startswith('--csrf_token='):
                    token = arg.split('=', 1)[1]
                elif arg == '--csrf_token' and i + 1 < len(args):
                    token = args[i + 1]
            if not token:
                continue
            sockets = set()
            for fd in (process / 'fd').iterdir():
                try:
                    target = fd.readlink().as_posix()
                    if target.startswith('socket:['):
                        sockets.add(target[8:-1])
                except OSError:
                    continue
            ports = set()
            for table in ('tcp', 'tcp6'):
                for line in (process / 'net' / table).read_text().splitlines()[1:]:
                    fields = line.split()
                    if fields[3] == '0A' and fields[9] in sockets:
                        ports.add(int(fields[1].split(':')[1], 16))
            yield token, sorted(ports)
        except (OSError, UnicodeError, ValueError):
            continue


def connection_candidates(port=0, token_path=""):
    token = None
    if token_path:
        try:
            token = Path(token_path).expanduser().read_text().strip()
        except (OSError, UnicodeError) as error:
            raise RuntimeError('Cannot read the Antigravity CSRF token file. Check its path and permissions.') from error
        if not token or any(c in token for c in ('\r', '\n')):
            raise RuntimeError('The Antigravity CSRF token file must contain one non-empty token.')
    if port and token:
        yield token, [port]
        return
    for detected_token, detected_ports in servers():
        yield token or detected_token, [port] if port else detected_ports


def fetch(port=0, token_path=""):
    # Ignore proxy environment variables for these strictly loopback requests.
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        urllib.request.HTTPSHandler(context=ssl._create_unverified_context()))
    deadline = time.monotonic() + 25
    found = False
    for token, ports in connection_candidates(port, token_path):
        found = True
        for port in ports:
            for scheme in ('https', 'http'):
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise RuntimeError('Antigravity quota request timed out. Try refreshing again.')
                for rpc in ('RetrieveUserQuotaSummary', 'GetUserStatus'):
                    request = urllib.request.Request(
                        f'{scheme}://127.0.0.1:{port}/exa.language_server_pb.LanguageServerService/{rpc}',
                        data=b'{"metadata":{"ideName":"antigravity"}}',
                        headers={'Content-Type': 'application/json', 'Connect-Protocol-Version': '1',
                                 **({'X-Codeium-Csrf-Token': token} if token else {})})
                    try:
                        with opener.open(request, timeout=min(3, max(0.1, deadline - time.monotonic()))) as response:
                            result = json.load(response)
                        if not isinstance(result, dict):
                            continue
                        summary = result.get('response')
                        if isinstance(summary, dict) and summary.get('groups'):
                            combined = {'quotaSummary': summary}
                            # Current AI credits live in GetUserStatus, not the
                            # quota summary. Credit failures must not hide quotas.
                            credit_request = urllib.request.Request(
                                request.full_url.rsplit('/', 1)[0] + '/GetUserStatus',
                                data=request.data, headers=dict(request.header_items()))
                            try:
                                with opener.open(credit_request, timeout=min(3, max(0.1, deadline - time.monotonic()))) as credit_response:
                                    credit_status = json.load(credit_response).get('userStatus', {})
                                combined['userStatus'] = {'userTier': credit_status.get('userTier', {})}
                            except (OSError, ValueError, AttributeError, urllib.error.URLError):
                                pass
                            return combined
                        if isinstance(result.get('userStatus'), dict):
                            return result
                    except (OSError, ValueError, urllib.error.URLError):
                        continue
    if not found:
        raise RuntimeError('Antigravity language server not found. No Antigravity quota service was detected. Check that the Antigravity app is running and accessible to the widget.')
    raise RuntimeError('Could not read Antigravity quota. Make sure Antigravity is signed in, then refresh.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=0)
    parser.add_argument('--token-file', default='')
    args = parser.parse_args()
    if not 0 <= args.port <= 65535:
        parser.error('--port must be between 0 and 65535')
    try:
        print(json.dumps(fetch(args.port, args.token_file)))
    except RuntimeError as error:
        print(f'Error: {error}', file=sys.stderr)
        sys.exit(1)
