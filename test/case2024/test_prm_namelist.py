"""The PRM namelist options are written only when they differ from the model defaults."""
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.prm_namelist import render, check, positive_factor   # noqa: E402
import re   # noqa: E402
import shutil   # noqa: E402
import subprocess   # noqa: E402

TEMPLATE = ROOT / 'config/mpas/forecast/namelist.atmosphere'


class PrmNamelistTest(unittest.TestCase):

    def render_copy(self, *args):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'namelist.atmosphere'
            path.write_text(TEMPLATE.read_text())
            render(path, *args)
            return path.read_text()

    def test_defaults_leave_namelist_unchanged(self):
        self.assertEqual(self.render_copy(1.0, False, False), TEMPLATE.read_text())

    def test_options_go_into_plumerisemodel_group(self):
        text = self.render_copy(1.6, True, True)
        group = text[text.index('&plumerisemodel'):]
        group = group[:group.index('/')]
        self.assertIn('config_prm_flamefrac_factor = 1.6', group)
        self.assertIn('config_prm_smold_pbl = true', group)
        self.assertIn('config_prm_firesize_diurnal = true', group)
        self.assertNotIn('config_prm_smold_zmin', group)

    def test_smoldering_floor(self):
        text = self.render_copy(1.6, True, True, 200.0)
        self.assertIn('config_prm_smold_zmin = 200', text)

    def test_check_passes_after_render(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'namelist.atmosphere'
            path.write_text(TEMPLATE.read_text())
            render(path, 1.6, True, True, 200.0)
            self.assertEqual(check(path, 1.6, True, True, 200.0), [])

    def test_check_reports_missing_floor(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'namelist.atmosphere'
            path.write_text(TEMPLATE.read_text())
            render(path, 1.6, True, True, 0.0)
            problems = check(path, 1.6, True, True, 200.0)
            self.assertEqual(len(problems), 1)
            self.assertIn('config_prm_smold_zmin', problems[0])

    def test_forecast_script_does_not_shadow_environment(self):
        # In tcsh a shell variable hides the environment variable of the same name, so Forecast.csh
        # must not "set" any of the names exported by config/auto/model.csh.
        script = (ROOT / 'bin/Forecast.csh').read_text()
        for name in ('prmFlamefracFactor', 'prmSmoldPbl', 'prmFiresizeDiurnal', 'prmSmoldZmin'):
            self.assertIsNone(re.search(rf'(?m)^\s*set\s+{name}\b', script), name)

    @unittest.skipIf(shutil.which('tcsh') is None, 'tcsh not available')
    def test_tcsh_reads_environment_floor(self):
        # the PRM block of Forecast.csh, run in tcsh with the environment that config/auto/model.csh sets
        script = (ROOT / 'bin/Forecast.csh').read_text()
        start = script.index('set prmFlamefrac = 1.0')
        end = script.index('python3 ${mainScriptDir}/tools/prm_namelist.py', start)
        block = script[start:end] + 'echo "$prmZminArg"\n'
        env = {'PATH': '/usr/bin:/bin', 'prmSmoldZmin': '200.0', 'prmSmoldPbl': 'True'}
        result = subprocess.run(['tcsh', '-f', '-c', block], capture_output=True, text=True, env=env)
        self.assertEqual(result.stdout.strip(), '200.0', result.stderr)

    def test_factor_must_be_positive(self):
        with self.assertRaises(ValueError):
            positive_factor('0')


if __name__ == '__main__':
    unittest.main()
