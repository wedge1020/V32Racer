-- find frames showing emotes: texlua tools/preview/emote.lua COURSE prefix
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 0
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
local want = {sweat=false, star=false, alert=false}
local cnt = {0,0,0}
for f=1,6000 do
  local h = {[5]=true}
  if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
  M.step(1,nil,h)
  local kind
  for i=0,6 do if RIV_EMO[i]==1 then kind="sweat" elseif RIV_EMO[i]==2 then kind="star" end end
  if PL_ALERT==1 then kind = kind or "alert" end
  if kind then cnt[#kind%3+1]=cnt[#kind%3+1]+1 end
  if kind and not want[kind] then
    want[kind]=true
    M.log = {}
    M.step(1,nil,{[5]=true})
    local out = io.open(arg[2]..kind..".txt","w")
    out:write(table.concat(M.log,"\n"),"\n")
    for id,r in pairs(M.reg) do out:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
    out:close(); print("captured", kind, f)
  end
end
