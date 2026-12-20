"""Simulate a new boot using temporary files and a fake pmset. No admin rights."""
import os, runpy, subprocess, sys, tempfile
from pathlib import Path
if os.geteuid() == 0:
    sys.exit("Run as a standard user")
sys.argv = ['BatteryTrial.py', str(os.getpid()), 'battery']
trial = runpy.run_path(str(Path(__file__).with_name('BatteryTrial.py')))
script = trial['guard'].replace('MODE','battery').replace('SOURCE','BAT')
script = script.replace('file=/Library/LaunchDaemons/$label.plist','file=./job').replace('dir=/private/var/db/$label','dir=./state')
if '/Library/' in script or '/private/' in script:
    sys.exit("unexpected system path")
script = r'''
sysctl() { echo changed-boot; }
pmset() {
    case "$*" in
        "-g") echo "SleepDisabled $(cat ./value)" ;;
        "-a disablesleep 0") echo restore >> ./calls; test "$FAIL" = no || return 1; echo 0 > ./value ;;
        *) echo unexpected >> ./calls; return 1 ;;
    esac
}
''' + script
for owned, original, fail in [(True,1,False),(True,0,False),(False,1,False),(True,1,True)]:
    with tempfile.TemporaryDirectory(dir='.') as base:
        p = Path(base)
        (p/'state').mkdir()
        if owned: (p/'state/original-0').touch()
        for name in ('state/permit','job','calls'): (p/name).touch()
        (p/'value').write_text(str(original))
        ret = subprocess.run(['/bin/sh','-c',script],cwd=p,env={'FAIL':'yes' if fail else 'no'})
        checks = [ret.returncode == int(fail), (p/'job').exists()==fail,
                  (p/'state/original-0').exists()==fail,
                  int((p/'value').read_text())==(0 if owned and not fail else original),
                  (p/'calls').read_text()==('restore\n' if owned and original else '')]
        if not all(checks): raise RuntimeError((owned,original,fail,checks))
print("4 simulated boot recovery checks passed")
