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
DIGEST='5442ab1a68b88c8ef2f2a76b7de2a0eb9f3152d28f568d6d4f9cf842889498b7'
NAME='Yujian_iOS_R2_0_Kit.zip'
def require(ok,msg):
    if not ok:raise SystemExit('BLOCKED '+msg)
def sha(data):return hashlib.sha256(data).hexdigest()
def run(*xs):
    subprocess.run([sys.executable,'-I',*map(str,xs)],check=True)
def main():
    os.umask(0o077)
    p=argparse.ArgumentParser()
    p.add_argument('--repo',help='Optional verified existing R1.6 checkout, with --input')
    p.add_argument('--input',action='append',help='Actual preview Swift input file or precise input dir, repeatable')
    p.add_argument('--aux',action='append',help='Additional external preview generator or map file, repeatable')
    p.add_argument('--main',help='Verified full Git SHA for main. Supply with --pr.')
    p.add_argument('--pr',help='Verified full Git SHA for PR #1.')
    a=p.parse_args()
    require(not a.aux or a.repo,'pass --aux with --repo and --input')
    require(bool(a.input)==bool(a.repo),'pass --repo with --input, or neither')
    require(bool(a.main)==bool(a.pr) and (not a.main or a.repo),'pass both hashes with repo and input')
    require(sys.version_info>=(3,9),'Python 3.9+ required')
    raw=(HERE/NAME).read_bytes()
    require(sha(raw)==DIGEST,'wrong kit digest or LFS pointer')
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names=z.namelist()
        require(len(names)==len(set(names)) and z.testzip() is None,'archive header or CRC')
        for i in z.infolist():
            path=Path(i.filename)
            require(i.filename.startswith('R20/') and '..' not in path.parts and path.as_posix()==i.filename and not stat.S_ISLNK(i.external_attr>>16),'unsafe package member')
        manifest=z.read('R20/SHA256SUMS').decode().splitlines()
        pairs=[x.split('  ',1) for x in manifest]
        require(sorted('R20/'+f for _,f in pairs)==sorted(set(names)-{'R20/SHA256SUMS'}),'file list')
        for h,f in pairs:require(sha(z.read('R20/'+f))==h,'kit member '+f)
        require(z.read('R20/CONTRACT.md')==(HERE/'CONTRACT.md').read_bytes(),'wrong contract')
        if (HERE/'README.md').is_file():require(z.read('R20/GUIDE.md')==(HERE/'README.md').read_bytes(),'wrong guide')
        work=Path(tempfile.mkdtemp(prefix='YJ-R20-',dir='/tmp'))
        require(not any(protected_git(d) for d in work.parents),'temporary directory belongs to Git')
        z.extractall(work)
    kit=work/'R20'
    tools=kit/'tools'
    print('KIT_DIR='+str(kit),flush=True)
    print('WORK_DIR='+str(work),flush=True)
    print('Verified archive entries:',len(names),flush=True)
    run(tools/'motion.py')
    run(tools/'quality.py','init',work/'run.csv')
    run(tools/'quality.py','check',work/'run.csv')
    if a.repo:
        if not a.main:
            lines=subprocess.check_output([sys.executable,'-I',str(tools/'refs.py'),a.repo],text=True)
            d=dict(v.split('=',1) for v in lines.splitlines())
            a.main,a.pr=d['MAIN'],d['PR1']
        print('MAIN='+a.main+'\nPR1='+a.pr,flush=True)
        run(tools/'audit.py','scan','--repo',a.repo,'--main',a.main,'--pr',a.pr,*[v for i in a.input for v in ('--input',i)],*[v for i in a.aux or [] for v in ('--aux',i)])
    print('Read CONTRACT.md and GUIDE.md. Finish actual three-line review and seal it before implementation.')
if __name__=='__main__':
    try:main()
    except subprocess.CalledProcessError as e:raise SystemExit(e.returncode)
