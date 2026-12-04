"""Cylc xtrigger: hold the analysis at cycle point T until an externally cycled ensemble is ready.

Satisfied when the marker file for the ensemble initialised at T - offset_hours exists, e.g.
  ensemble_ready(marker='/path/r6_1_da_view/{prevDateTime}/COMPLETE', point=%(point)s,
                 offset_hours=6, wait_from='2024072106')
{prevDateTime} is replaced by T - offset_hours as YYYYMMDDHH. Analysis times before wait_from
(YYYYMMDDHH) read an ensemble that is not cycled with this suite and are satisfied at once.
The marker is written by the ensemble driver, never by the suite.
"""
import os
import re
from datetime import datetime, timedelta


def ensemble_ready(marker, point, offset_hours=6, wait_from='none'):
    m = re.search(r'(\d{8})T(\d{2})', str(point))
    if m is None:
        return False, {}
    valid = datetime.strptime(m.group(1) + m.group(2), '%Y%m%d%H')
    prev = (valid - timedelta(hours=int(offset_hours))).strftime('%Y%m%d%H')
    path = marker.replace('{{prevDateTime}}', prev).replace('{prevDateTime}', prev)
    results = {'marker': path, 'prev_date_time': prev}
    if wait_from not in (None, '', 'none', 'None') and valid.strftime('%Y%m%d%H') < str(wait_from):
        results['waited'] = 'no'
        return True, results
    return os.path.isfile(path), results
