"""Select only the staged synthetic original in Android DocumentsUI on emulator-5556."""
import argparse
import os
import re
import subprocess
import time
from pathlib import Path
from xml.etree import ElementTree


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('run')
    parser.add_argument('log', type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r'[0-9]{8}-[0-9]{6}', args.run):
        raise ValueError('Expected timestamp YYYYMMDD-HHMMSS')
    sdk = Path(os.environ.get('ANDROID_HOME') or Path(os.environ['LOCALAPPDATA']) / 'Android' / 'Sdk')
    adb = [str(sdk / 'platform-tools' / 'adb.exe'), '-s', 'emulator-5556']
    def shell(*args):
        return subprocess.run(adb + ['shell', *args], stdout=subprocess.PIPE, timeout=12).stdout.decode('utf-8', 'replace')
    def tap(node):
        x,y,x2,y2 = map(int,re.findall(r'\d+',node.attrib['bounds']))
        shell('input','tap',str((x+x2)//2),str((y+y2)//2))
    deadline = time.monotonic()+1000
    done=set(); searching=None
    while time.monotonic()<deadline:
        time.sleep(1)
        raw=args.log.read_bytes() if args.log.exists() else b''
        log=raw.decode('utf-16' if raw.startswith(b'\xff\xfe') else 'utf-8','replace')
        matches=re.findall(r'E2E (KR|UK|PH) PICK (ill-e2e-[^\s]+\.txt)',log)
        if 'All tests passed!' in log or 'Some tests failed.' in log: return
        if not matches: continue
        market,filename=matches[-1]
        if market in done or filename != f'ill-e2e-{market}-{args.run}.txt':continue
        if 'documentsui' not in shell('dumpsys','activity','activities').split('topResumedActivity=')[-1][:270].lower():continue
        shell('uiautomator','dump','/sdcard/ill-qa-picker.xml')
        xml=shell('cat','/sdcard/ill-qa-picker.xml')
        try: nodes=list(ElementTree.fromstring(xml).iter('node'))
        except ElementTree.ParseError: continue
        # Search history and the input field may also display this exact name.
        # A document row exposes a preview control alongside its non-editable title.
        target = None
        if any(n.get('content-desc') == f'Preview the file {filename}' for n in nodes):
            target = next((n for n in nodes
                           if n.get('text') == filename
                           and n.get('resource-id') == 'android:id/title'), None)
        if target is not None:
            print(f'DocumentsUI selected {filename}',flush=True);tap(target);time.sleep(.6)
            shell('uiautomator','dump','/sdcard/ill-qa-picker.xml');xml=shell('cat','/sdcard/ill-qa-picker.xml')
            try: controls=list(ElementTree.fromstring(xml).iter('node'))
            except ElementTree.ParseError:controls=[]
            confirm=next((n for n in controls if 'documentsui' in n.get('package','') and n.get('text','').upper() in {'OPEN','SELECT'} and n.get('enabled')=='true'),None)
            if confirm is not None:tap(confirm)
            done.add(market);continue
        if searching!=market:
            search=next((n for n in nodes if n.get('content-desc')=='Search' or n.get('resource-id','').endswith('/option_menu_search')),None)
            if search is not None:
                tap(search);time.sleep(.4);shell('input','text',filename);shell('input','keyevent','66');searching=market
    raise TimeoutError('Android picker companion timed out')

if __name__=='__main__':main()
