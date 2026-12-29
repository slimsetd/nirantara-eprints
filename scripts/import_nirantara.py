#!/usr/bin/env python3
"""Root-operated import of a private NIRANTARA evidence snapshot, with backups."""
import argparse, datetime as dt, grp, os, pathlib, re, stat, tempfile
P=pathlib.Path
HEADER={'usage':'eprintid period_start period_end downloads source'.split(),
        'register':'eprintid decision review_date next_review reviewer reason'.split()}
MAX=8*1024*1024
DECISIONS={'pending','retain','preserve','enrich','investigate','retention_review'}
def date(s):
    if not re.fullmatch(r'[0-9]{4}-[0-9]{2}-[0-9]{2}',s): raise ValueError('Invalid ISO date')
    d=dt.date.fromisoformat(s)
    if d.year<1900: raise ValueError('Date before 1900')
    return d
def validate(raw,kind,today):
    if len(raw)>MAX: raise ValueError('Over 8 MiB')
    s=raw.decode('utf-8-sig').replace('\r\n','\n')
    if re.search(r'[\x00-\x08\x0b-\x1f\x7f]',s): raise ValueError('Control characters')
    lines=s.split('\n')
    if lines[-1]=='': lines.pop()
    if not lines or lines.pop(0).split('\t')!=HEADER[kind]: raise ValueError('Invalid TSV header')
    if len(lines)>100000: raise ValueError('Over 100000 rows')
    seen=set(); common=None
    for n,line in enumerate(lines,2):
        v=line.split('\t')
        if len(v)!=len(HEADER[kind]) or not re.fullmatch(r'[1-9][0-9]{0,9}',v[0]) or v[0] in seen: raise ValueError(f'Invalid columns or ID on line {n}')
        seen.add(v[0])
        if kind=='usage':
            if not date(v[1])<=date(v[2])<=today or not re.fullmatch(r'[0-9]{1,9}',v[3]) or not v[4].strip() or len(v[4])>120: raise ValueError(f'Invalid usage on line {n}')
            row=(v[1],v[2],v[4])
            if common is None: common=row
            if row!=common: raise ValueError(f'Mixed periods or sources on line {n}')
        else:
            if v[1] not in DECISIONS or date(v[2])>today or (v[3] and date(v[3])<date(v[2])) or not v[4].strip() or len(v[4])>100 or not v[5].strip() or len(v[5])>1000: raise ValueError(f'Invalid review on line {n}')
    return len(seen)
def read_file(path):
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    with os.fdopen(fd,'rb') as f:
        st=os.fstat(f.fileno())
        if not stat.S_ISREG(st.st_mode) or st.st_size>MAX: raise ValueError('Not a regular input or oversized')
        raw=f.read(MAX+1)
    if len(raw)>MAX: raise ValueError('Oversized input')
    return raw
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('archive');p.add_argument('kind',choices=HEADER);p.add_argument('file',type=P)
    p.add_argument('--validate-only',action='store_true')
    p.add_argument('--group',default='www-data',help='Group allowed to read evidence (default www-data; verify your Apache/CLI group)')
    a=p.parse_args()
    if not re.fullmatch(r'[A-Za-z0-9_-]+',a.archive): raise ValueError('Invalid archive ID')
    raw=read_file(a.file)
    count=validate(raw,a.kind,dt.datetime.now(dt.timezone.utc).date())
    print(f'Validated {a.kind}: {count} rows. Validate source coverage separately.')
    if a.validate_only: return
    if os.geteuid()!=0: raise PermissionError('Run as root to save the private snapshot')
    archive=P('/opt/eprints3/archives')/a.archive
    cfg=archive/'cfg'
    if archive.is_symlink() or cfg.is_symlink() or not cfg.is_dir(): raise ValueError('Invalid archive configuration directory')
    if not (cfg/'epm/nirantara_curation').is_file(): raise ValueError('Enable NIRANTARA in this archive first')
    group=grp.getgrnam(a.group).gr_gid
    directory=cfg/'nirantara-data'
    if directory.is_symlink(): raise ValueError('Refusing symlink input directory')
    if not directory.exists():
        directory.mkdir(mode=0o750)
        os.chown(directory,0,group);os.chmod(directory,0o750)
    st=directory.stat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=0 or st.st_gid!=group or st.st_mode & 0o027: raise ValueError('Existing evidence directory is not root-owned/private with requested group')
    dest=directory/f'{a.kind}.tsv'
    if dest.is_symlink(): raise ValueError('Refusing symlink destination')
    old=None
    if dest.exists():
        old=read_file(dest)
    if old is not None:
        fd,bak=tempfile.mkstemp(prefix=f'{a.kind}.backup-',suffix='.tsv',dir=directory)
        with os.fdopen(fd,'wb') as f:
            f.write(old);f.flush();os.fsync(f.fileno())
        print('Previous snapshot backed up:',P(bak).name)
    fd,tmp=tempfile.mkstemp(prefix=f'.{a.kind}-',dir=directory)
    try:
        with os.fdopen(fd,'wb') as f:
            os.fchown(f.fileno(),0,group);os.fchmod(f.fileno(),0o640)
            f.write(raw);f.flush();os.fsync(f.fileno())
        os.replace(tmp,dest)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)
    print('Snapshot imported:',dest)
    print('No EPrints deposit or document modified. Refresh dashboard.')
if __name__=='__main__':
    try: main()
    except (OSError,ValueError,KeyError) as exc: raise SystemExit(f'STOP: {exc}')
