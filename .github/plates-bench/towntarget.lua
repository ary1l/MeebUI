-- which targets bring the target bar up in a town / field, all on screen
local src=io.open('offbar.lua'):read('*a'); local cutat=src:find('for _, first in ipairs%(%{ false, true %}%)'); 
local body=src:sub(1,cutat-1)..[==[
local s=function(t) return math.ceil(t/DT) end
print('defaults: you', cfg.you, 'players', cfg.players, 'pals', cfg.pals, 'npcs', cfg.npcs, 'luopans', cfg.luopans)
local function setup() for i in pairs(E) do E[i]=nil end TARGET,WNAME=0,''; CAM.yaw,CAM.z=0,-14;
 E[1024]={name='Aldine',kind='pc',x=0,z=0,hp=100,sid=100,status=0}; for k=1,3 do E[1024+k]={name='Party'..k,kind='pc',x=k*2-4,z=2,hp=100,sid=100+k,status=0} end
 E[1200]={name='Stranger',kind='pc',x=3,z=5,hp=100,sid=900,status=0}; E[300]={name='Shopkeeper',kind='npc',x=-4,z=5,hp=100,sid=0x1000000+300}; E[401]={name='Bat',kind='mob',x=2,z=6,hp=60,sid=0x1000000+401,type=2,tall=1.6,status=0};
 E[0x710]={name='Trust',kind='pal',x=1,z=4,hp=100,sid=0x1000000+0x710,status=0};
 group({1024,1025,1026,1027}) end
local list={self=1024,party=1025,stranger=1200,npc=300,mob=401,trust=0x710}
for _,you in ipairs{true,false} do cfg.you=you
for _,zone in ipairs{289,230} do ZONE=zone setup() NOW=NOW+100 run(s(3))
 for nm,i in pairs(list) do TARGET=i local n,at=run(s(3)) print(you and 'you on ' or 'you off',zone==230 and 'town ' or 'field',nm,'bar frames',n,'of',s(3),at) TARGET=0 run(s(1)) end
 -- stacked party
 for k=1,3 do E[1024+k].x,E[1024+k].z=k*0.05,k*0.05 end run(s(2)) for nm,i in pairs{self=1024,party=1026} do TARGET=i local n=run(s(3)) print('  stacked',nm,n) TARGET=0 run(s(1)) end
 for k=1,3 do E[1024+k].x,E[1024+k].z=k*2-4,2 end
end end
]==]
assert(loadstring(body))()
