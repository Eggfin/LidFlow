"""Run from an unprivileged terminal with the PID of the running Swift probe."""
import base64, plistlib, subprocess, sys, uuid
pid = int(sys.argv[1])
assert pid > 1
boot = subprocess.check_output(['/usr/sbin/sysctl','-n','kern.bootsessionuuid'],text=True).strip()
assert str(uuid.UUID(boot)).upper() == boot.upper()
common = r'''
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
umask 022
label=local.lidflow.actrial
file=/Library/LaunchDaemons/$label.plist
dir=/private/var/db/$label
state() { pmset -g | awk '$1=="SleepDisabled"{print $2}'; }
safe() {
    kill -0 PROBEPID 2>/dev/null &&
    pmset -g batt | awk 'NR==1{ac=/AC Power/} NR==2{ok=($3+0>=20 && $3 ~ /%/)} END{exit !(ac && ok)}'
}
lid() { ioreg -r -n IOPMrootDomain -d1 | awk '$1=="\"AppleClamshellState\""{print $3}'; }
'''.replace("PROBEPID",str(pid))
guard = common + r'''
restore() {
    trap - EXIT
    if test -f "$dir/original-0"; then
        if test "$(state)" != 0; then pmset -a disablesleep 0 || exit 1; fi
        test "$(state)" = 0 || exit 1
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
if test MODE = crash; then kill -KILL $$; fi
safe && test "$(state)" = 0 || exit 1
pmset -a disablesleep 1 || exit 1
test "$(state)" = 1 || exit 1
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
def job(mode):
    data = dict(Label='local.lidflow.actrial',ProgramArguments=['/bin/sh','-c',guard.replace('MODE',mode)],
                RunAtLoad=True,KeepAlive=dict(SuccessfulExit=False),ThrottleInterval=2)
    return base64.b64encode(plistlib.dumps(data)).decode()
install = common + r'''
set -e
runjob() {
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
    echo "guard cleaned, SleepDisabled=0"
}
runjob CRASHJOB
runjob LIVEJOB
'''.replace('CRASHJOB',job('crash')).replace('LIVEJOB',job('live'))
for script in [install,guard]:
    subprocess.run(['/bin/sh','-n','-c',script],check=True)
if '--run' in sys.argv:
    source = 'on run argv\n do shell script (item 1 of argv) with administrator privileges\nend run'
    subprocess.run(['/usr/bin/osascript','-e',source,install],check=True)
