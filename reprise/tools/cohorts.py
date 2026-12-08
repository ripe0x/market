"""Address cohorts shared by the fixture, preview and comparison tools."""
import hashlib


def fresh(i):
    """The handoff's demo rule: A001-A100 are i = 0..99, B001-B100 are i = 100..199."""
    return '0x' + hashlib.sha256(f'reprise-02-fresh:{i}'.encode()).hexdigest()[:40]


def stress(i):
    return '0x' + hashlib.sha256(f'reprise-neutral-solidity-v1-stress:{i}'.encode()).hexdigest()[:40]


EDGES = [('ZERO', '0x' + '00' * 20), ('MAX', '0x' + 'ff' * 20)]
STRESS_COUNT = 1000


def labelled():
    """(label, address) for A, B, edges and the stress cohort, in fixture order."""
    out = [(f'A{i + 1:03}', fresh(i)) for i in range(100)]
    out += [(f'B{i + 1:03}', fresh(100 + i)) for i in range(100)]
    out += EDGES
    out += [(f'S{i + 1:04}', stress(i)) for i in range(STRESS_COUNT)]
    return out
