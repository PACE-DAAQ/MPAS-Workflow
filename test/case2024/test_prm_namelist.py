"""The PRM namelist options are written only when they differ from the model defaults."""
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.prm_namelist import render, positive_factor   # noqa: E402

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

    def test_factor_must_be_positive(self):
        with self.assertRaises(ValueError):
            positive_factor('0')


if __name__ == '__main__':
    unittest.main()
