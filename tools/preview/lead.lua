-- frames just before a barrel roll: texlua tools/preview/lead.lua COURSE prefix
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 5
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
local want = { 70, 40, 16 }   -- segments before the roll
local wi = 1
for f=1,6000 do
  local h = {[5]=true}
  if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
  M.step(1,nil,h)
  local seg = (PL_Z / 200) % TRK_N
  local d = TRK_BARREL[0] - seg
  if wi <= #want and d <= want[wi] and d > 0 then
    M.log = {}
    M.step(1,nil,{[5]=true})
    local out = io.open(arg[2]..wi..".txt","w")
    out:write(table.concat(M.log,"\n"),"\n")
    for id,r in pairs(M.reg) do out:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
    out:close(); wi = wi + 1
  end
end
