#!/usr/bin/env python3
"""Write optional plume-rise-model (PRM) settings into the &plumerisemodel group of a forecast namelist.

Each option is written only when it differs from the model default, so suites that do not set it keep a
namelist identical to the one generated before the option existed (and older executables never see it).

  --flamefrac-factor  config_prm_flamefrac_factor  multiplier on the vegetation-class flaming fraction (default 1.0)
  --smold-pbl         config_prm_smold_pbl         smoldering share spread through the boundary layer (default false)
  --firesize-diurnal  config_prm_firesize_diurnal  daily fire size scaled by the hourly emission profile (default false)
  --smold-zmin        config_prm_smold_zmin        minimum depth (m) of the smoldering layer when --smold-pbl is on (default 0)
"""
import argparse
import math
import re
from pathlib import Path

GROUP = 'plumerisemodel'


def positive_factor(value):
    """A finite, strictly positive multiplier."""
    result = float(value)
    if not math.isfinite(result) or result <= 0:
        raise ValueError('PRM factors must be finite and positive')
    return result


def as_bool(value):
    """Accept True/False in any case, as written by config/auto/model.csh."""
    text = str(value).strip().lower()
    if text in ('true', '.true.', '1', 'yes'):
        return True
    if text in ('false', '.false.', '0', 'no', ''):
        return False
    raise ValueError(f'not a logical value: {value}')


def nonnegative(value):
    """A finite depth in metres, zero or larger."""
    result = float(value)
    if not math.isfinite(result) or result < 0:
        raise ValueError('PRM depths must be finite and nonnegative')
    return result


def set_option(content, key, value):
    """Replace key in the &plumerisemodel group, or add it as the group's first line."""
    pattern = rf'(?im)^\s*{key}\s*=.*$'
    line = f'    {key} = {value}'
    if re.search(pattern, content):
        return re.sub(pattern, line, content)
    content, count = re.subn(rf'(?im)^\s*&{GROUP}\s*$', lambda match: match[0] + '\n' + line, content)
    if count != 1:
        raise ValueError(f'expected exactly one &{GROUP} namelist group')
    return content


def render(path, flamefrac_factor, smold_pbl, firesize_diurnal, smold_zmin=0.0):
    """Write the non-default PRM options into the namelist file at path."""
    namelist = Path(path)
    content = namelist.read_text()
    if flamefrac_factor != 1.0:
        content = set_option(content, 'config_prm_flamefrac_factor', f'{flamefrac_factor:.6g}')
    if smold_pbl:
        content = set_option(content, 'config_prm_smold_pbl', 'true')
    if firesize_diurnal:
        content = set_option(content, 'config_prm_firesize_diurnal', 'true')
    if smold_zmin != 0.0:
        content = set_option(content, 'config_prm_smold_zmin', f'{smold_zmin:.6g}')
    namelist.write_text(content)


def expected_options(flamefrac_factor, smold_pbl, firesize_diurnal, smold_zmin):
    """The namelist lines render() must have written for these settings, as {key: value}."""
    expected = {}
    if flamefrac_factor != 1.0:
        expected['config_prm_flamefrac_factor'] = flamefrac_factor
    if smold_pbl:
        expected['config_prm_smold_pbl'] = 'true'
    if firesize_diurnal:
        expected['config_prm_firesize_diurnal'] = 'true'
    if smold_zmin != 0.0:
        expected['config_prm_smold_zmin'] = smold_zmin
    return expected


def check(path, flamefrac_factor, smold_pbl, firesize_diurnal, smold_zmin=0.0):
    """Return the list of requested options that are missing or wrong in the namelist file."""
    content = Path(path).read_text()
    problems = []
    for key, value in expected_options(flamefrac_factor, smold_pbl, firesize_diurnal, smold_zmin).items():
        match = re.search(rf'(?im)^\s*{key}\s*=\s*(\S+)', content)
        if match is None:
            problems.append(f'{key} missing (expected {value})')
            continue
        found = match.group(1)
        if isinstance(value, float):
            ok = abs(float(found) - value) < 1e-6 * max(1.0, abs(value))
        else:
            ok = found.lower() == value
        if not ok:
            problems.append(f'{key} = {found} (expected {value})')
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--namelist', required=True)
    parser.add_argument('--flamefrac-factor', default='1.0')
    parser.add_argument('--smold-pbl', default='False')
    parser.add_argument('--firesize-diurnal', default='False')
    parser.add_argument('--smold-zmin', default='0.0')
    parser.add_argument('--check', action='store_true',
                        help='do not write; exit 1 if any requested option is missing or wrong in the namelist')
    args = parser.parse_args()
    settings = (positive_factor(args.flamefrac_factor), as_bool(args.smold_pbl),
                as_bool(args.firesize_diurnal), nonnegative(args.smold_zmin))
    if args.check:
        problems = check(args.namelist, *settings)
        for problem in problems:
            print(f'prm_namelist check: {problem}')
        raise SystemExit(1 if problems else 0)
    render(args.namelist, *settings)


if __name__ == '__main__':
    main()
