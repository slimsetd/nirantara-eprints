#!/usr/bin/env python3
"""Construct the new package from verified, unchanged EPM envelope and source."""
import base64, hashlib, sys
from pathlib import Path
from xml.etree import ElementTree as ET
NS='http://eprints.org/ep2/data/2.0'
ET.register_namespace('',NS)
def q(x): return '{'+NS+'}'+x
def require(cond, msg):
    if not cond:
        raise RuntimeError(msg)
def readmanifest(p):
    return {name: digest for digest,name in (l.strip().split(None,1) for l in p.read_text().splitlines() if l.strip())}
def icheck(p,version):
    for tag, val in [('epmid','nirantara_curation'),('version',version),('controller','EPMC')]:
        require(p.findtext(q(tag))==val, f'Incorrect {tag}')
def payload(f):
    d=f.find(q('data'))
    require(d is not None and d.get('encoding')=='base64','Expected base64 payload')
    b=base64.b64decode(''.join((d.text or '').split()),validate=True)
    size=f.findtext(q('filesize')); h=f.findtext(q('hash')); alg=f.findtext(q('hash_type'))
    if size is not None: require(int(size)==len(b),'Incorrect size')
    if h: require(alg and hashlib.new(alg.lower().replace('-',''),b).hexdigest()==h.lower(),'Incorrect hash')
    return b
def main():
    old,src,baseline,out=map(Path,sys.argv[1:])
    hashes=readmanifest(baseline)
    tree=ET.parse(old);root=tree.getroot();icheck(root,'0.2.0')
    meta=ET.parse(src/'metadata/nirantara_curation.xml').getroot();icheck(meta,'0.2.1')
    expected={p.relative_to(src/'lib').as_posix():p for p in (src/'lib').rglob('*') if p.is_file()}
    require(set('lib/'+x for x in expected)=={x for x in hashes if x.startswith('lib/')},'File manifest mismatch')
    seen=set()
    for f in root.findall('.//'+q('file')):
        name=f.findtext(q('filename'))
        require(name in expected and name not in seen,'Unexpected/duplicate package file')
        data=payload(f)
        require(hashlib.sha256(data).hexdigest()==hashes['lib/'+name],f'Baseline payload mismatch: {name}')
        new=expected[name].read_bytes()
        if new!=data:
            # Keep the existing EPrints file metadata, update byte-dependent fields.
            d=f.find(q('data'));d.text=base64.b64encode(new).decode()
            size=f.find(q('filesize'))
            if size is not None: size.text=str(len(new))
            h=f.find(q('hash'))
            if h is not None and h.text:
                alg=f.findtext(q('hash_type'))
                h.text=hashlib.new(alg.lower().replace('-',''),new).hexdigest()
        require(payload(f)==new,f'New payload mismatch: {name}')
        print('PASS:',name)
        seen.add(name)
    require(seen==set(expected),'Missing package payloads')
    for tag in ('version','title','description','requirements','home_page'):
        target=root.find(q(tag))
        require(target is not None and meta.find(q(tag)) is not None,'Missing metadata '+tag)
        target.text=meta.findtext(q(tag))
    icheck(root,'0.2.1')
    tree.write(out,encoding='utf-8',xml_declaration=True)
    final=ET.parse(out).getroot();icheck(final,'0.2.1')
    for f in final.findall('.//'+q('file')):
        name=f.findtext(q('filename'));require(payload(f)==expected[name].read_bytes(),'Written payload mismatch')
    print('Original payload and new EPM integrity: PASS')
if __name__=='__main__': main()
