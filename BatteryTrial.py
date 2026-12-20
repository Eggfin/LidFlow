"""Run from an unprivileged terminal with the PID of the running Swift probe."""
import base64, plistlib, subprocess, sys, uuid
pid = int(sys.argv[1])
if pid <= 1: raise ValueError("invalid PID")
boot = subprocess.check_output(['/usr/sbin/sysctl','-n','kern.bootsessionuuid'],text=True).strip()
boot = str(uuid.UUID(boot)).upper()
common = r'''
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
umask 022
label=local.lidflow.battrial
file=/Library/LaunchDaemons/$label.plist
dir=/private/var/db/$label
state() { pmset -g | awk '$1=="SleepDisabled"{print $2}'; }
powerOK() {
    awk -v expected="$1" -v fake="$2" '
    NR==1{source=(expected=="AC" ? /AC Power/ : /Battery Power/)}
    NR==2{ok=($3 ~ /^[0-9]+%;$/ && $3+0>=20 && $3+0<=100 && (fake=="" || fake+0>=20))}
    END{exit !(source && ok)}'
}
safe() {
    kill -0 PROBEPID 2>/dev/null &&
    pmset -g batt | powerOK "$expected" "$fake"
}
lid() { ioreg -r -n IOPMrootDomain -d1 | awk '$1=="\"AppleClamshellState\""{print $3}'; }
'''.replace("PROBEPID",str(pid))
guard = common + r'''
expected=SOURCE
fake=""
restore() {
    trap - EXIT
    if test -f "$dir/original-0"; then
        if test "$(state)" != 0; then pmset -a disablesleep 0 || exit 1; fi
        test "$(state)" = 0 || exit 1
    fi
    if test MODE = client && test -f "$dir/original-0" && test "$(lid)" = Yes; then
        if system_profiler SPDisplaysDataType | awk '/Resolution:/{n++} /Connection Type: Internal/{b++} END{exit !(n==1 && b==1)}' &&
           test "$(state)" = 0 && test "$(lid)" = Yes; then
            pmset sleepnow
        fi
    fi
    rm -f "$file" || exit 1
    rm -f "$dir/original-0" "$dir/permit"
    rmdir "$dir" || exit 1
    exit 0
}
trap restore EXIT
trap 'exit 1' TERM INT HUP
test "$(sysctl -n kern.bootsessionuuid)" = BOOTID || exit 1
test -f "$dir/permit" || exit 1
rm "$dir/permit" || exit 1
safe && test "$(lid)" = No && test "$(state)" = 0 || exit 1
touch "$dir/original-0" || exit 1
sync

safe && test "$(state)" = 0 || exit 1
pmset -a disablesleep 1 || exit 1
test "$(state)" = 1 || exit 1
if test MODE = crash; then sleep 3; kill -KILL $$; fi
if test MODE = low; then sleep 3; fake=19; fi
closed=0
end=$(( $(date +%s) + 115 ))
count=0
while test "$count" -lt 58 && test "$(date +%s)" -lt "$end" && safe; do
    case "$(lid)" in
        Yes) closed=1 ;;
        No) test "$closed" = 0 || break ;;
        *) break ;;
    esac
    count=$((count+1))
    sleep 2
done
'''.replace('BOOTID',boot)
def job(mode,source):
    data = dict(Label='local.lidflow.battrial',ProgramArguments=['/bin/sh','-c',guard.replace('MODE',mode).replace('SOURCE',source)],
                RunAtLoad=True,KeepAlive=dict(SuccessfulExit=False),ThrottleInterval=2)
    return base64.b64encode(plistlib.dumps(data)).decode()
install = common + r'''
set -e
runjob() {
    expected=$2
    safe && test "$(lid)" = No && test "$(state)" = 0 || exit 2
    test ! -e "$file" || exit 3
    if launchctl print system/$label >/dev/null 2>&1; then exit 4; fi
    mkdir -m 700 "$dir"
    touch "$dir/permit"
    echo "$1" | base64 -D > "$dir/job"
    plutil -lint "$dir/job"
    mv "$dir/job" "$file"
    launchctl bootstrap system "$file" || {
        rm -f "$file" "$dir/permit"
        rmdir "$dir"
        exit 5
    }
    i=0
    while test -d "$dir" && test "$i" -lt 135; do
        sleep 1
        i=$((i+1))
    done
    test ! -d "$dir" && test "$(state)" = 0 || exit 6
    launchctl print system/$label | grep "runs ="
    launchctl bootout system/$label
    echo "$3 cleaned, SleepDisabled=0"
    if test "$3" = low; then sleep 4; fi
}
'''
plans = {'transition':[('crash','AC'),('unplug','AC'),('battery','BAT')],
         'safety':[('low','BAT'),('client','BAT')],
         'battery':[('battery','BAT')]}
for mode,source_name in plans[sys.argv[2]]:
    install += f'runjob {job(mode,source_name)} {source_name} {mode}\n'
for script in [install,guard]:
    subprocess.run(['/bin/sh','-n','-c',script],check=True)
if '--check' in sys.argv:
    for value in ('0','19','20','21','90','101','bad'):
        for supply in ('Battery','AC'):
            for expected in ('BAT','AC'):
                for fake in ('','19'):
                    data = f"Now drawing from '{supply} Power'\n -InternalBattery-0 (id=1) {value}%; discharging\n"
                    result = subprocess.run(['/bin/sh','-c',common+'\npowerOK "$1" "$2"','check',expected,fake],input=data,text=True)
                    want = (supply[:2]==expected[:2] or (supply=='Battery' and expected=='BAT')) and value in ('20','21','90') and not fake
                    if (result.returncode==0)!=want: raise ValueError((value,supply,expected,fake))
    print("56 power checks passed")
elif '--run' in sys.argv:
    source = 'on run argv\n do shell script (item 1 of argv) with administrator privileges\nend run'
    sys.exit(subprocess.run(['/usr/bin/osascript','-e',source,install]).returncode)
