#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-3.0-only
"""Refresh uploaded GitHub release-asset downloads, separate from owner traffic."""
import json, os, re, sys
from datetime import datetime, timezone
from pathlib import Path
import urllib.error, urllib.request

REPO = 'slimsetd/nirantara-eprints'
README = Path(__file__).resolve().parents[1] / 'README.md'
token = os.environ.get('GH_TOKEN') or os.environ.get('GITHUB_TOKEN')
headers = {'Accept':'application/vnd.github+json','X-GitHub-Api-Version':'2022-11-28','User-Agent':'NIRANTARA-download-statistics'}
if token:
    headers['Authorization'] = 'Bearer ' + token

def api(path):
    with urllib.request.urlopen(urllib.request.Request('https://api.github.com/repos/'+REPO+path,headers=headers),timeout=30) as r:
        return json.load(r)

def pages(path):
    page=1
    while True:
        items=api(f'{path}?per_page=100&page={page}')
        if not isinstance(items,list):
            raise ValueError('Unexpected GitHub response')
        yield from items
        if len(items)<100: return
        page+=1

def counts():
    z=e=other=0
    for release in pages('/releases'):
        if release.get('draft'): continue
        for asset in pages('/releases/'+str(release['id'])+'/assets'):
            n=asset['download_count']
            if type(n) is not int or n<0: raise ValueError('Invalid download count')
            name=asset['name'].lower()
            if name.endswith('.zip'): z+=n
            elif name.endswith('.epm'): e+=n
            else: other+=n
    return z,e,other,z+e+other

def refresh():
    vals=counts()  # if API fails, never overwrite the previous snapshot
    s=README.read_text(encoding='utf-8')
    start='<!-- DIFOSS-DOWNLOADS-START -->';end='<!-- DIFOSS-DOWNLOADS-END -->'
    if s.count(start)!=1 or s.count(end)!=1: raise ValueError('Missing/duplicate stats markers')
    prefix,rest=s.split(start,1);body,suffix=rest.split(end,1)
    now=datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')
    def replace_row(label,value):
        nonlocal body
        body,n=re.subn(r'(?m)^\| '+re.escape(label)+r' \| [^|\n]* \|$',lambda _:f'| {label} | {value} |',body)
        if n!=1: raise ValueError('Missing/duplicate stats row: '+label)
    for label,v in zip(('Source / Release ZIP downloads','EPM downloads','Other release asset downloads','Total release asset downloads'),vals):
        replace_row(label,v)
    body,n=re.subn(r'(?m)^Release asset counts updated:.*$','Release asset counts updated: '+now,body)
    if n!=1: raise ValueError('Missing/duplicate stats timestamp')
    try:
        clones=api('/traffic/clones');views=api('/traffic/views')
        traffic=(clones['count'],clones['uniques'],views['count'])
        if any(type(n) is not int or n<0 for n in traffic): raise ValueError('Invalid traffic count')
    except (urllib.error.HTTPError,urllib.error.URLError,KeyError,ValueError):
        print('Owner-only traffic unavailable; keeping prior snapshot.',file=sys.stderr)
    else:
        for label,v in zip(('Git clones (14 days)','Unique cloners (14 days)','Repository views (14 days)'),traffic):
            replace_row(label,v)
        body,n=re.subn(r'(?m)^Traffic last measured:.*$','Traffic last measured: '+now,body)
        if n!=1: raise ValueError('Missing/duplicate traffic timestamp')
    README.write_text(prefix+start+body+end+suffix,encoding='utf-8')
    print('ZIP / EPM / other / total:',*vals)
if __name__=='__main__': refresh()
