-- Lua-op profile by function:  texlua tools/preview/prof.lua [course]
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg and arg[1]) or 0
init(); M.step(1,4); M.step(2); GM_SEL=course; Game.attract_reset(course); M.step(1,5); M.step(60*3+10,nil,{[5]=true})
local cnt = {}
debug.sethook(function()
  local i = debug.getinfo(2, "S")
  local k = (i and i.short_src == "rr") and i.linedefined or -1
  cnt[k] = (cnt[k] or 0) + 100
end, "", 100)
local FR = 300
for f=1,FR do
  local h = {[5]=true}
  if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
  M.step(1,nil,h)
end
debug.sethook()
local L = M.lines()
local ks = {}; local tot = 0
for k,v in pairs(cnt) do ks[#ks+1]=k; tot = tot + v end
table.sort(ks, function(a,b) return cnt[a]>cnt[b] end)
io.write(string.format("total ops/frame %.0f\n", tot/FR))
for i=1,math.min(14,#ks) do local k=ks[i]
  io.write(string.format("  %7.0f ops/fr  %s\n", cnt[k]/FR, (L[k] or "?"):sub(1,70)))
end
