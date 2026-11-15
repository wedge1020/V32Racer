-- dump frames from a barrel roll: texlua tools/preview/barrel.lua COURSE prefix
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 3
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
local n, want = 0, {0.5, 1.6, 3.14, 4.4}
local wi = 1
local prev = 0
for f=1,4000 do
  local h = {[5]=true}
  if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
  M.step(1,nil,h)
  if PL_RX > 0.2 and wi <= #want and PL_RX >= want[wi] and prev < want[wi] then
    M.log = {}
    M.step(1,nil,{[5]=true})
    local out = io.open(arg[2]..wi..".txt","w")
    out:write(table.concat(M.log,"\n"),"\n")
    for id,r in pairs(M.reg) do out:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
    out:close(); wi = wi + 1
  end
  prev = PL_RX
end
