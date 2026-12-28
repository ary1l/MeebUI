R=$1; cd "$(dirname "$0")"; mkdir -p out; rm -f /tmp/t_*.txt
for t in party races melee aside shop reload err_town parts listspot check foldlist folds hover cover own small doom pull_run jitter walk look style calm offbar; do (luajit sim.lua $R $t.lua out/t_$t > /tmp/t_$t.txt 2>&1) & done
for s in 1 2 3; do SEED=$s luajit sim.lua $R err.lua out/e$s > /tmp/t_err$s.txt 2>&1 & done
luajit person.lua $R > /tmp/t_person.txt 2>&1 & luajit sleep.lua $R > /tmp/t_sleep.txt 2>&1 & luajit acts_ws.lua $R > /tmp/t_acts.txt 2>&1 & wait
for f in /tmp/t_*.txt; do echo "== $f"; tail -8 $f | cut -c1-190; done
