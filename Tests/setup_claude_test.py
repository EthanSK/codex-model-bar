#!/usr/bin/env python3
"""Exercise first-run setup in a disposable home with inert auth and service checks."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
ARCHITECTURE = os.uname().machine
REVISION = (ROOT / 'Resources/claude-bridge-revision').read_text().strip()
IDENTITY = f'{REVISION}-node22.23.5-{ARCHITECTURE}'


class ClaudeSetupTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='model-bar-setup-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.home = self.root / 'home'
        self.bin = self.root / 'bin'
        self.home.mkdir()
        self.bin.mkdir()
        script = (ROOT / 'Resources/setup-claude.sh').read_text()
        script = script.replace('/bin/launchctl', 'launchctl')
        script = '\n'.join(line for line in script.splitlines() if not line.startswith('export PATH='))
        self.script = self.root / 'setup.sh'
        self.script.write_text(script)
        self.base = self.home / 'Library/Application Support/Codex Model Bar'
        self.environment = {'HOME': str(self.home), 'PATH': f'{self.bin}:/usr/bin:/bin'}
        self.tool('launchctl', 'exit 1')
        for tool in ('npm', 'git', 'curl'):
            self.tool(tool, f'echo "{tool} should not run" >&2; exit 91')

    def tool(self, name, contents):
        path = self.bin / name
        path.write_text('#!/bin/bash\n' + contents + '\n')
        path.chmod(0o755)

    def authenticate(self, method='claude.ai'):
        self.tool('claude', f"""[ "$*" = 'auth status --json' ] || exit 1
echo '{{"loggedIn":true,"authMethod":"{method}","email":"private@example.test"}}'""")

    def add_payload(self, installer='exit 0'):
        payload = self.root / 'fixture'
        (payload / 'node/bin').mkdir(parents=True)
        (payload / 'bridge/scripts').mkdir(parents=True)
        (payload / 'revision').write_text(IDENTITY + '\n')
        node = payload / 'node/bin/node'
        node.write_text('#!/bin/bash\n[ "$1" = --version ]\n')
        node.chmod(0o755)
        (payload / 'bridge/scripts/install.sh').write_text(
            '#!/bin/bash\n[ "$1" = --packaged ] && [ -x "$2" ] || exit 92\n'
            '[ -x "$3" ] || [ "$3" = "$HOME/.local/bin/claude" ] || exit 92\n'
            + installer + '\n')
        subprocess.run(['/usr/bin/ditto', '-c', '-k', payload,
                        self.root / f'claude-bridge-{ARCHITECTURE}.zip'], check=True)

    def run_setup(self, mode='--inspect'):
        result = subprocess.run(['/bin/bash', self.script, mode], env=self.environment,
                                capture_output=True, text=True, timeout=10)
        self.assertNotIn('private@example.test', result.stdout + result.stderr)
        return result

    def test_empty_home_reports_missing_claude_without_changes(self):
        self.assertEqual(self.run_setup().returncode, 11)
        self.assertFalse(self.base.exists())

    def test_existing_service_is_untouched(self):
        path = self.home / 'Library/LaunchAgents/com.codex-claude-bridge.plist'
        path.parent.mkdir(parents=True)
        path.write_text('existing user service')
        self.assertEqual(self.run_setup('--install').returncode, 10)
        self.assertEqual(path.read_text(), 'existing user service')
        self.assertFalse(self.base.exists())

    def test_running_service_is_untouched_even_without_a_plist(self):
        self.tool('launchctl', 'exit 0')
        self.assertEqual(self.run_setup('--install').returncode, 10)
        self.assertFalse(self.base.exists())

    def test_console_sign_in_reports_subscription_sign_in_guidance(self):
        self.authenticate('anthropic-console')
        self.assertEqual(self.run_setup().returncode, 12)
        self.assertFalse(self.base.exists())

    def test_signed_out_claude_reports_sign_in_without_changes(self):
        self.tool('claude', """echo '{"loggedIn":false,"authMethod":"none"}'; exit 1""")
        self.assertEqual(self.run_setup().returncode, 12)
        self.assertFalse(self.base.exists())

    def test_missing_payload_is_reported(self):
        self.authenticate()
        self.assertEqual(self.run_setup().returncode, 13)
        self.assertFalse(self.base.exists())

    def test_checking_ready_state_leaves_home_untouched(self):
        self.authenticate()
        self.add_payload()
        self.assertEqual(self.run_setup().returncode, 14)
        self.assertFalse(self.base.exists())

    def test_installs_without_package_tools_and_leaves_stable_runtime(self):
        self.authenticate()
        self.add_payload()
        result = self.run_setup('--install')
        self.assertEqual(result.returncode, 0, result.stderr)
        target = self.base / 'Claude Bridge' / IDENTITY
        self.assertTrue((target / 'node/bin/node').is_file())
        marker = self.base / 'claude-setup-complete'
        self.assertEqual(marker.read_text().strip(), IDENTITY)
        self.assertFalse((self.base / 'claude-setup.lock').exists())

    def test_failed_install_can_retry_same_payload(self):
        self.authenticate()
        self.add_payload('[ -e "$HOME/unblock" ]')
        self.assertNotEqual(self.run_setup('--install').returncode, 0)
        self.assertFalse((self.base / 'claude-setup-complete').exists())
        (self.home / 'unblock').touch()
        result = self.run_setup('--install')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_automatic_setup_precedes_claude_install_and_sign_in(self):
        self.add_payload()
        result = self.run_setup('--automatic')
        self.assertEqual(result.returncode, 0, result.stderr)
        marker = self.base / 'claude-setup-complete'
        before = marker.read_bytes()
        self.tool('launchctl', 'exit 0')
        self.assertEqual(self.run_setup().returncode, 11)
        self.tool('claude', """echo '{"loggedIn":false}'; exit 1""")
        self.assertEqual(self.run_setup().returncode, 12)
        self.authenticate()
        self.assertEqual(self.run_setup().returncode, 10)
        self.assertEqual(marker.read_bytes(), before)

    def test_automatic_setup_respects_a_removed_completed_installation(self):
        self.base.mkdir(parents=True)
        marker = self.base / 'claude-setup-complete'
        marker.write_text('older completed setup')
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(marker.read_text(), 'older completed setup')
        self.assertFalse((self.home / 'Library/LaunchAgents').exists())


if __name__ == '__main__':
    unittest.main()
