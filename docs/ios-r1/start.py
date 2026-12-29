#!/usr/bin/env python3
"""Prepare the contract without touching a running preview, repo working files or network."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

here=Path(__file__).resolve().parent
kit=here/'Yujian_iOS_R1_Kit.zip'
expected='9770b2601a102627f6346796d77f8107983921bd64ec75eb3d423a16c5474f03'
if hashlib.sha256(kit.read_bytes()).hexdigest()!=expected:
    raise SystemExit('BLOCKED: resource mismatch. Fetch the exact binary, not a link or pointer.')
work=Path(tempfile.mkdtemp(prefix='Yujian-iOS-R1-'))
root=work/'R1'
with zipfile.ZipFile(kit) as z:
    for name in z.namelist():
        if '/' not in name or root not in (work/name).resolve().parents:
            raise SystemExit('BLOCKED: package path')
    z.extractall(work)
if (root/'CONTRACT.md').read_bytes()!=(here/'CONTRACT.md').read_bytes():
    raise SystemExit('BLOCKED: contract mismatch. Check package and commit together.')
subprocess.run([sys.executable,str(root/'tools/verify.py')],check=True)
subprocess.run([sys.executable,str(root/'tools/cases.py'),'init',str(work/'run.csv')],check=True)
print('KIT_DIR='+str(root))
print('RUN_CSV='+str(work/'run.csv'))
print('Read CONTRACT.md and START.md. This only verifies the kit and prepares the ledger.')
