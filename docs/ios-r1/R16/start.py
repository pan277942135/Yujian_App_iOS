#!/usr/bin/env python3
"""Unpack the original R16 visual kit outside Git. Requires Python 3 and OpenSSL."""
import getpass
import hashlib
import io
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

NAME = 'Yujian_iOS_R1_6_Visual_Kit.zip'
CIPHER = 'b4bf63aa63b4a70951061352f76900e937ec357494a9046aeb73686a9781b2d0'
PLAIN = '5512ccb572e1b1bd37e781f1b7ab5d008da64c75bd49c70221f6e44eeb03e1e5'
REFS = {
    '01_Home_R3_Rest.png': '581daa047ce63804f66313453ac7cde5bed356983d54a80c0d1c25a920c5c819',
    '02_Home_R3_Swipe.png': '34af7340ac2f7f2ad6534f81dcc4f62f7b5511537dccd2980ff54851c0e2e23d',
    'Home_Dawn_Original.png': '3a997ada5a157277a8d935d6de422ad39696dece64b2e591f15ca03f43227c95',
}
HERE = Path(__file__).resolve().parent
def require(condition, message):
    if not condition:
        raise SystemExit(message)
def digest(data):
    return hashlib.sha256(data).hexdigest()

def main():
    os.umask(0o077)
    parts = [HERE / (NAME+'.enc.part%02d' % index) for index in range(3)]
    require(all(p.is_file() for p in parts), 'Export all three R16 encrypted parts.')
    encrypted = b''.join(p.read_bytes() for p in parts)
    require(digest(encrypted) == CIPHER, 'Missing or mismatched encrypted kit. Export the entire R16 folder from the pinned commit.')
    if sys.argv[1:] == ['--verify-only']:
        print('Encrypted package SHA-256 verified. No private files written.')
        return
    require(not sys.argv[1:], 'Supply passphrase via console or stdin only.')
    require(shutil.which('openssl'), 'OpenSSL with enc -pbkdf2 is required.')
    secret = getpass.getpass('Kit passphrase: ') if sys.stdin.isatty() else sys.stdin.readline().strip()
    require(bool(secret), 'Missing kit passphrase.')
    with tempfile.TemporaryDirectory(prefix='yj-enc-', dir='/tmp') as scratch:
        joined = Path(scratch)/'kit.enc'
        joined.write_bytes(encrypted)
        proc = subprocess.run(['openssl','enc','-d','-aes-256-cbc','-md','sha256','-pbkdf2',
                               '-iter','200000','-in',str(joined),'-pass','stdin'],
                              input=(secret+'\n').encode(),capture_output=True)
    require(proc.returncode==0 and digest(proc.stdout)==PLAIN, 'Unlock failed. Check passphrase and OpenSSL support.')
    with zipfile.ZipFile(io.BytesIO(proc.stdout)) as z:
        names=z.namelist()
        require(len(set(names))==len(names)==20 and z.testzip() is None,'Unexpected kit structure.')
        require(all(f.startswith('R16/') and '..' not in Path(f).parts for f in names),'Unexpected path.')
        require('R16/README.md' in names,'Missing R16/README.md')
        for f,h in REFS.items():
            require(digest(z.read('R16/reference/'+f))==h, 'Reference hash mismatch.')
        # A fixed system temp root prevents an inherited project TMPDIR from exposing references.
        base = Path(tempfile.mkdtemp(prefix='Yujian-Visual-',dir='/tmp'))
        try:
            require(not any((p/'.git').exists() for p in base.parents), 'Temporary target inside Git.')
            (base/NAME).write_bytes(proc.stdout)
            z.extractall(base)
            kit=base/'R16'
            subprocess.run([sys.executable,'-I',str(kit/'tools/check.py')],check=True,cwd=kit)
            print('ZIP_SHA256='+PLAIN)
            print('KIT_DIR='+str(kit))
            print('READ='+str(kit/'README.md'))
            print('REFERENCES=3/3. Keep this directory outside repositories, CI, app and preview roots.')
        except BaseException:
            shutil.rmtree(base,ignore_errors=True)
            raise
if __name__=='__main__':
    main()
