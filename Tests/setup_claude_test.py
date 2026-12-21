#!/usr/bin/env python3
"""Exercise first-run setup in a disposable home with inert auth and service checks."""
import os
import json
import plistlib
import shlex
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
ARCHITECTURE = os.uname().machine
REVISION = (ROOT / 'Resources/claude-bridge-revision').read_text().strip()
IDENTITY = f'{REVISION}-node22.23.5-{ARCHITECTURE}'


class ModelDefaultsCaptureTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='model defaults capture-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        (self.root / 'scripts').mkdir()
        (self.root / 'Resources').mkdir()
        self.profile = self.root / 'Resources/model-defaults.json'
        self.profile.write_text(json.dumps({'schemaVersion': 1, 'hiddenModelIDs': [], 'modelOrder': []}))
        self.commands = self.root / 'commands'
        defaults = self.root / 'defaults'
        defaults.write_text(f'#!/bin/sh\necho "$*" >> "{self.commands}"\n')
        defaults.chmod(0o755)
        script = (ROOT / 'scripts/capture-model-defaults.sh').read_text()
        self.script = self.root / 'scripts/capture-model-defaults.sh'
        self.script.write_text(script.replace('/usr/bin/defaults', shlex.quote(str(defaults))))
        self.app = self.root / 'Candidate.app'
        (self.app / 'Contents/MacOS').mkdir(parents=True)

    def candidate(self, capable=True):
        data = self.root / 'snapshot.json'
        data.write_text(json.dumps({'schemaVersion': 1, 'hiddenModelIDs': ['gpt-old'], 'modelOrder': ['gemini-4-neon']}))
        info = '{"modelDefaultsExport":1}' if capable else '{"build":"68"}'
        binary = self.app / 'Contents/MacOS/CodexModelBar'
        binary.write_text(f'''#!/bin/bash
case "$1" in
--check-packaged-launch) echo '{info}' ;;
--export-model-defaults-v1) cat '{data}' ;;
*) exit 91 ;;
esac
''')
        binary.chmod(0o755)

    def run_capture(self, mode='--capture'):
        return subprocess.run(['/bin/bash', self.script, self.app, mode], capture_output=True, text=True)

    def test_capture_writes_only_profile_and_binding_is_explicit(self):
        self.candidate()
        self.assertEqual(self.run_capture().returncode, 0)
        self.assertEqual(json.loads(self.profile.read_text())['modelOrder'], ['gemini-4-neon'])
        self.assertFalse(self.commands.exists())
        self.assertEqual(self.run_capture('--bind-maintainer').returncode, 0)
        self.assertIn(str(self.profile), self.commands.read_text())

    def test_old_binary_and_foreign_profile_are_preserved(self):
        self.candidate(False)
        before = self.profile.read_bytes()
        self.assertNotEqual(self.run_capture().returncode, 0)
        self.assertEqual(self.profile.read_bytes(), before)
        self.candidate()
        self.profile.write_text('{"schemaVersion":2,"private":"preserve"}')
        before = self.profile.read_bytes()
        self.assertNotEqual(self.run_capture().returncode, 0)
        self.assertEqual(self.profile.read_bytes(), before)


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

    def add_payload(self, installer='exit 0', claude=()):
        payload = self.root / 'fixture'
        (payload / 'node/bin').mkdir(parents=True)
        (payload / 'bridge/scripts').mkdir(parents=True)
        (payload / 'bridge/src').mkdir(parents=True)
        (payload / 'bridge/src/models.json').write_text(json.dumps([
            *claude,
            {'slug': 'gemini-4-neon', 'displayName': 'Gemini 4 Neon', 'antigravityModel': 'gemini-4-neon'}]))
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

    def owned_package(self, config, *, installed=(), claude=()):
        self.add_payload(claude=claude)
        runtime = self.base / 'Claude Bridge' / IDENTITY
        (runtime / 'node/bin').mkdir(parents=True)
        (runtime / 'bridge/src').mkdir(parents=True)
        actual_node = subprocess.check_output(['node', '-p', 'process.execPath'], text=True).strip()
        (runtime / 'node/bin/node').symlink_to(actual_node)
        (runtime / 'bridge/src/antigravityAdapter.js').write_text('fixture, never executed')
        (runtime / 'bridge/src/models.json').write_text(json.dumps(installed))
        (self.base / 'claude-setup-complete').write_text(IDENTITY)
        plist = self.home / 'Library/LaunchAgents/com.codex-claude-bridge.plist'
        plist.parent.mkdir(parents=True)
        plist.write_bytes(plistlib.dumps({'ProgramArguments': [str(runtime / 'node/bin/node'), str(runtime / 'bridge/src/server.js')]}))
        config_path = self.home / '.codex-claude-bridge/config.json'
        config_path.parent.mkdir(parents=True)
        config_path.write_text(json.dumps(config))
        return plist, config_path

    old = {'slug': 'claude-opus-5-5', 'displayName': 'Opus 5.5', 'claudeModel': 'claude-opus-5-5'}
    new = {'slug': 'claude-opus-5-6', 'displayName': 'Opus 5.6', 'claudeModel': 'claude-opus-5-6'}
    routes = [new, dict(old, hidden=True)]

    def test_older_package_upgrades_claude_once_without_replacing_runtime_or_losing_gemini(self):
        gemini = {'slug': 'gemini-4-neon', 'displayName': 'Gemini 4 Neon', 'antigravityModel': 'gemini-4-neon'}
        plist, config = self.owned_package({'port': 18787}, installed=[self.old, gemini], claude=self.routes)
        runtime = self.base / 'Claude Bridge' / IDENTITY / 'bridge/src/models.json'
        original = plist.read_bytes(), runtime.read_bytes()
        result = self.run_setup('--automatic')
        self.assertEqual(result.returncode, 16, result.stderr)
        updated = json.loads(config.read_bytes())
        self.assertEqual(updated['models'], self.routes)
        self.assertEqual(updated['antigravityModels'], [gemini])
        self.assertEqual(updated['port'], 18787)
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)
        self.assertEqual((plist.read_bytes(), runtime.read_bytes()), original)
        updated['models'][0]['displayName'] = 'My model'
        config.write_text(json.dumps(updated))
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)

    def test_claude_upgrade_preserves_explicit_gemini_opt_out(self):
        _, config = self.owned_package({'antigravityModels': []}, installed=[self.old], claude=self.routes)
        self.assertEqual(self.run_setup('--automatic').returncode, 16)
        updated = json.loads(config.read_bytes())
        self.assertEqual(updated['antigravityModels'], [])
        self.assertEqual(updated['models'], self.routes)
        self.assertNotIn('modelBarDefaultAntigravityModels', updated)

    def test_explicit_models_prevent_opus_replacement(self):
        _, config = self.owned_package({'models': [self.old]}, installed=[self.old], claude=self.routes)
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)

    def test_older_app_cannot_roll_back_a_newer_catalogue(self):
        _, config = self.owned_package({}, installed=self.routes, claude=[self.old])
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)

    def test_custom_provider_slug_conflict_preserves_config(self):
        custom = {'slug': self.new['slug'], 'displayName': 'Work', 'antigravityModel': 'custom'}
        _, config = self.owned_package({'antigravityModels': [custom]}, installed=[self.old], claude=self.routes)
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)

    def test_owned_older_package_gets_model_data_without_replacing_its_service(self):
        original = {'port': 18787, 'claudePath': 'claude', 'unrelated': 'keep'}
        plist, config = self.owned_package(original)
        service_before = plist.read_bytes()
        result = self.run_setup('--automatic')
        self.assertEqual(result.returncode, 16, result.stderr)
        updated = json.loads(config.read_text())
        self.assertEqual({k: updated[k] for k in original}, original)
        self.assertEqual(updated['antigravityModels'][0]['slug'], 'gemini-4-neon')
        self.assertEqual(plist.read_bytes(), service_before)
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)
        changed = json.loads(before)
        changed['antigravityModels'] = []
        config.write_text(json.dumps(changed))
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)

    def test_owned_package_preserves_explicit_provider_and_catalogue_choices(self):
        for settings in ({'antigravityModels': []}, {'models': []}):
            if self.base.exists():
                shutil.rmtree(self.base)
                shutil.rmtree(self.home / 'Library/LaunchAgents')
                shutil.rmtree(self.home / '.codex-claude-bridge')
                shutil.rmtree(self.root / 'fixture')
            _, config = self.owned_package(settings)
            before = config.read_bytes()
            self.assertEqual(self.run_setup('--automatic').returncode, 10)
            self.assertEqual(config.read_bytes(), before)

    def test_marker_does_not_grant_ownership_of_another_service(self):
        plist, config = self.owned_package({})
        plist.write_bytes(plistlib.dumps({'ProgramArguments': ['/usr/local/bin/node', '/other/server.js']}))
        before = config.read_bytes()
        self.assertEqual(self.run_setup('--automatic').returncode, 10)
        self.assertEqual(config.read_bytes(), before)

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
