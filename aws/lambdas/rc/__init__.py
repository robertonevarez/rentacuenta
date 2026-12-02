"""RentaCuenta backend on AWS Lambda (Python). See aws/PORTING.md."""

import os as _os
import sys as _sys

_vendor = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))), "_vendor")
if _os.path.isdir(_vendor) and _vendor not in _sys.path:
    _sys.path.append(_vendor)
