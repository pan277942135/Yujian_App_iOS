#!/usr/bin/env python3
"""Extract the verified development kit outside the repo. Never applies source changes."""
import argparse,hashlib,io,os,stat,subprocess,sys,tempfile,zipfile
from pathlib import Path

def protected_git(parent):
    # Some Cloud roots have an ordinary empty .git placeholder. Never follow a link.
    import stat
    marker=parent/'.git'
    try:
        mode=marker.lstat().st_mode
    except FileNotFoundError:
        return False
    except OSError:
        return True
    if not stat.S_ISDIR(mode):
        return True
    try:
        return next(marker.iterdir(),None) is not None
    except OSError:
        return True

HERE=Path(__file__).resolve().parent
DIGEST='62aea37592ec65ab4426240b6b0e7d9c10b8aa6c96b34e7cecc827bc1b33c3d1'
NAME='Yujian_iOS_R20_Closeout_Kit.zip'
def require(ok,msg):
    if not ok:raise SystemExit('BLOCKED '+msg)
def sha(data):return hashlib.sha256(data).hexdigest()
def run(*xs):
    subprocess.run([sys.executable,'-I',*map(str,xs)],check=True)
def main():
    os.umask(0o077)
    p=argparse.ArgumentParser()
    p.add_argument('--repo',help='Existing checkout, no writes')
    p.add_argument('--main',help='Locally available full Git commit to compare')
    a=p.parse_args()
    require(bool(a.main)==bool(a.repo),'provide --repo and --main together or neither')
    require(sys.version_info>=(3,9),'Python 3.9+ required')
    raw=(HERE/NAME).read_bytes()
    require(sha(raw)==DIGEST,'wrong kit digest or LFS pointer')
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names=z.namelist()
        require(len(names)==len(set(names)) and z.testzip() is None,'archive header or CRC')
        for i in z.infolist():
            path=Path(i.filename)
            require(i.filename.startswith('Closeout/') and '..' not in path.parts and path.as_posix()==i.filename and not stat.S_ISLNK(i.external_attr>>16),'unsafe package member')
        manifest=z.read('Closeout/SHA256SUMS').decode().splitlines()
        pairs=[x.split('  ',1) for x in manifest]
        require(sorted('Closeout/'+f for _,f in pairs)==sorted(set(names)-{'Closeout/SHA256SUMS'}),'file list')
        for h,f in pairs:require(sha(z.read('Closeout/'+f))==h,'kit member '+f)
        require(z.read('Closeout/CONTRACT.md')==(HERE/'CONTRACT.md').read_bytes(),'wrong contract')
        if (HERE/'README.md').is_file():require(z.read('Closeout/GUIDE.md')==(HERE/'README.md').read_bytes(),'wrong guide')
        work=Path(tempfile.mkdtemp(prefix='YJ-Closeout-',dir='/tmp'))
        require(not any(protected_git(d) for d in work.parents),'temporary directory belongs to Git')
        z.extractall(work)
    kit=work/'Closeout'
    tools=kit/'tools'
    print('KIT_DIR='+str(kit),flush=True)
    print('WORK_DIR='+str(work),flush=True)
    print('Verified archive entries:',len(names),flush=True)
    run(tools/'motion.py')
    run(kit/'tests/selftest.py')
    if a.repo:run(tools/'verify.py','baseline',Path(a.repo).resolve(),a.main)
    print('Read CONTRACT.md and GUIDE.md. Continue in the existing checkout. No product tests or pushes were performed by this launcher.')
if __name__=='__main__':
    try:main()
    except (OSError,zipfile.BadZipFile,ValueError) as e:raise SystemExit('BLOCKED '+str(e))
    except subprocess.CalledProcessError as e:raise SystemExit(e.returncode)
