-- GPU budget + Lua-op profile of racing frames:  texlua tools/preview/cost.lua [course]
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg and arg[1]) or 0
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
local FR, tot, totc, totops, worst, nfr = 240, 0, 0, 0, 0, 0
local agg, aggn = {}, {}
for f=1,FR do
  M.reset_stats()
  local h = {[5]=true}
  if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
  M.step(1,nil,h)
  totc = totc + M.stats.cost; tot = tot + M.stats.draws; totops = totops + M.ops
  if M.stats.cost > worst then worst = M.stats.cost end
  for k,b in pairs(M.stats.byline) do agg[k]=(agg[k] or 0)+b.c; aggn[k]=(aggn[k] or 0)+b.n end
end
local SC = 640*360; local print = io.write
local L = M.lines()
io.write(string.format("course %d  avg draws/frame %.0f  GPU %.2f screens (worst %.2f of 9)  Lua ops/frame %.0f\n", course, tot/FR, totc/FR/SC, worst/SC, totops/FR))
local ks = {}
for k in pairs(agg) do ks[#ks+1]=k end
table.sort(ks, function(a,b) return agg[a]>agg[b] end)
for i=1,math.min(14,#ks) do local k=ks[i]
  io.write(string.format("  line %5d  %.2f scr  %5.1f draws/fr   %s\n", k, agg[k]/FR/SC, aggn[k]/FR, (L[k] or ""):gsub("^%s+",""):sub(1,60)))
end

-- optional frame dump: texlua tools/preview/cost.lua COURSE FRAMES_AHEAD out.txt
if arg and arg[3] then
  for _=1,(tonumber(arg[2]) or 600) do
    local h = {[5]=true}
    if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
    M.step(1, nil, h)
  end
  M.log = {}
  M.step(1, nil, {[5]=true})
  local f = io.open(arg[3], "w")
  f:write(table.concat(M.log, "\n"), "\n")
  for id,r in pairs(M.reg) do f:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
  f:write(string.format("I %.4f %.4f %.4f\n", PL_ROLL or 0, PL_CAMROLL or 0, PL_BANK or 0))
  f:close()
end
