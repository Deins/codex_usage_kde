#!/usr/bin/env python3
"""Read Antigravity quota from its local daemon or CLI without stored API keys."""
import argparse
import json
import os
from pathlib import Path
import shutil
import ssl
import subprocess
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


def _is_cli_binary(path):
    """Return True if path is an executable CLI binary (not the Electron desktop app)."""
    try:
        candidate = Path(path)
        if not candidate.is_file() or not os.access(candidate, os.X_OK):
            return False
        resolved_dir = candidate.resolve().parent
        if (resolved_dir / 'resources.pak').exists() or (resolved_dir / 'LICENSE.electron.txt').exists():
            return False
        return True
    except OSError:
        return False


def find_cli_binary(binary_path=''):
    """Locate the Antigravity CLI binary (explicit setting, PATH, running ACP, or Zed registry)."""
    if binary_path:
        expanded = Path(binary_path).expanduser()
        if not expanded.is_file() or not os.access(expanded, os.X_OK):
            raise RuntimeError('Configured Antigravity CLI binary was not found or is not executable. Check its path in widget settings.')
        return str(expanded)

    for name in ('agy', 'antigravity'):
        found = shutil.which(name)
        if found and _is_cli_binary(found):
            return found

    uid = os.getuid()
    for process in Path('/proc').glob('[0-9]*'):
        try:
            if process.stat().st_uid != uid:
                continue
            exe = (process / 'exe').readlink()
            if exe.name not in ('antigravity', 'agy') or not _is_cli_binary(exe):
                continue
            args = (process / 'cmdline').read_bytes().decode(errors='ignore').split('\0')
            if exe.name == 'agy' or 'antigravity-acp' in str(exe) or (len(args) > 1 and args[1] == 'acp'):
                return str(exe)
        except OSError:
            continue

    zed_registry = Path.home() / '.local/share/zed/external_agents/registry/antigravity-acp'
    if zed_registry.is_dir():
        candidates = []
        for entry in zed_registry.glob('*/antigravity'):
            if not _is_cli_binary(entry):
                continue
            lease = zed_registry / f'{entry.parent.name}.lease'
            try:
                mtime = entry.stat().st_mtime
            except OSError:
                mtime = 0
            candidates.append((lease.exists(), mtime, str(entry)))
        if candidates:
            candidates.sort(reverse=True)
            return candidates[0][2]

    return None


def normalize_cli_usage(payload):
    """Convert `antigravity usage --json` output into the widget's quotaSummary shape."""
    if not isinstance(payload, dict):
        raise RuntimeError('Antigravity CLI returned an invalid usage response.')
    command = payload.get('command')
    data = command.get('data') if isinstance(command, dict) else None
    raw_groups = data.get('groups') if isinstance(data, dict) else None
    if not isinstance(raw_groups, list):
        status = payload.get('status')
        detail = payload.get('error') or payload.get('response')
        if status and status != 'SUCCESS' and isinstance(detail, str) and detail.strip():
            raise RuntimeError(f'Antigravity CLI error: {detail.strip()}')
        raise RuntimeError('Antigravity CLI returned no quota groups. Make sure Antigravity is signed in.')

    groups = []
    for group in raw_groups:
        if not isinstance(group, dict):
            continue
        raw_buckets = group.get('buckets')
        if not isinstance(raw_buckets, list):
            continue
        buckets = []
        for bucket in raw_buckets:
            if not isinstance(bucket, dict):
                continue
            fraction = bucket.get('remainingFraction')
            if fraction is None:
                fraction = bucket.get('remaining_fraction')
            normalized = {
                'displayName': bucket.get('displayName') or bucket.get('name') or '',
                'window': bucket.get('window') or '',
                'remainingFraction': fraction,
                'disabled': bool(bucket.get('disabled', False)),
            }
            reset_time = bucket.get('resetTime') or bucket.get('reset_time')
            if reset_time:
                normalized['resetTime'] = reset_time
            buckets.append(normalized)
        if buckets:
            groups.append({
                'displayName': group.get('displayName') or group.get('name') or '',
                'buckets': buckets,
            })

    if not groups:
        raise RuntimeError('Antigravity CLI returned no quota groups. Make sure Antigravity is signed in.')
    return {'quotaSummary': {'groups': groups}}


def normalize_cli_credits(payload):
    """Convert `antigravity -p /credits --output-format json` output into userStatus.userTier."""
    if not isinstance(payload, dict):
        return None
    command = payload.get('command')
    data = command.get('data') if isinstance(command, dict) else None
    if not isinstance(data, dict):
        return None
    remaining = data.get('remaining_credits')
    if remaining is None:
        remaining = data.get('remainingCredits')
    if isinstance(remaining, bool) or remaining is None:
        return None
    if isinstance(remaining, str):
        remaining = remaining.strip()
        if not remaining:
            return None
    try:
        numeric = float(remaining)
    except (TypeError, ValueError):
        return None
    if numeric < 0 or numeric != numeric:
        return None
    amount = str(int(remaining)) if isinstance(remaining, int) else str(remaining)
    return {'userTier': {'availableCredits': [{'creditType': 'GOOGLE_ONE_AI', 'creditAmount': amount}]}}


def _run_cli_json(binary, args, timeout):
    completed = subprocess.run(
        [binary, *args],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if completed.returncode != 0:
        detail = completed.stderr.strip().splitlines()[-1] if completed.stderr.strip() else f'exit code {completed.returncode}'
        raise RuntimeError(f'Antigravity CLI command failed ({detail}). Make sure Antigravity is signed in.')
    try:
        return json.loads(completed.stdout.strip())
    except ValueError as error:
        raise RuntimeError('Antigravity CLI returned non-JSON output.') from error


def fetch_via_cli(binary_path='', timeout=20):
    """Query quota and AI credits using the Antigravity CLI."""
    binary = find_cli_binary(binary_path)
    if not binary:
        return None
    deadline = time.monotonic() + timeout
    try:
        usage_payload = _run_cli_json(binary, ['usage', '--json'], timeout=max(1, deadline - time.monotonic()))
    except subprocess.TimeoutExpired as error:
        raise RuntimeError('Antigravity CLI usage request timed out. Try refreshing again.') from error
    except OSError as error:
        raise RuntimeError(f'Failed to run Antigravity CLI: {error}') from error

    combined = normalize_cli_usage(usage_payload)

    # AI credits are exposed via the local /credits slash command (0 LLM tokens).
    # Credit failures must not hide quota groups.
    remaining_time = deadline - time.monotonic()
    if remaining_time > 1:
        try:
            credits_payload = _run_cli_json(
                binary,
                ['-p', '/credits', '--output-format', 'json'],
                timeout=min(10, remaining_time),
            )
            user_status = normalize_cli_credits(credits_payload)
            if user_status:
                combined['userStatus'] = user_status
        except (OSError, RuntimeError, subprocess.TimeoutExpired):
            pass

    return combined


def connection_candidates(port=0, token_path=''):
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


def fetch(port=0, token_path='', binary_path=''):
    # Ignore proxy environment variables for these strictly loopback requests.
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        urllib.request.HTTPSHandler(context=ssl._create_unverified_context()))
    deadline = time.monotonic() + 25
    found = False
    manual_rpc = bool(port or token_path)
    for token, ports in connection_candidates(port, token_path):
        found = True
        for candidate_port in ports:
            for scheme in ('https', 'http'):
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise RuntimeError('Antigravity quota request timed out. Try refreshing again.')
                for rpc in ('RetrieveUserQuotaSummary', 'GetUserStatus'):
                    request = urllib.request.Request(
                        f'{scheme}://127.0.0.1:{candidate_port}/exa.language_server_pb.LanguageServerService/{rpc}',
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

    if not manual_rpc:
        cli_result = fetch_via_cli(binary_path, timeout=max(5, deadline - time.monotonic()))
        if cli_result is not None:
            return cli_result

    if not found:
        raise RuntimeError('Antigravity quota service not found. Start the Antigravity app, or ensure the Antigravity CLI / Zed Antigravity agent is installed.')
    raise RuntimeError('Could not read Antigravity quota. Make sure Antigravity is signed in, then refresh.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=0)
    parser.add_argument('--token-file', default='')
    parser.add_argument('--binary', default='')
    args = parser.parse_args()
    if not 0 <= args.port <= 65535:
        parser.error('--port must be between 0 and 65535')
    try:
        print(json.dumps(fetch(args.port, args.token_file, args.binary)))
    except RuntimeError as error:
        print(f'Error: {error}', file=sys.stderr)
        sys.exit(1)
