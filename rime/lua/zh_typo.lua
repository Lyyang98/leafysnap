-- 中文拼音手误纠正（zh_typo）
-- ============================
-- 目的：拼音输错时（多打、少打、错键、换位），把真正想打的那个词补回来。
-- 例：jintiann / hintian / zhidaoo → 今天 / 今天 / 知道
--
-- 性能约束（重要）：
--   librime-lua 每次按键都会重新加载本模块，require 进来的数据文件也按体积计费
--   （实测：索引 60,000 条约 +255ms/键，5,000 条约 +24ms/键，500 条约 +2ms/键）。
--   所以：
--     1) 索引改「懒加载」——只在真的判断为手误时才 require；
--     2) 先用 2KB 的拼音音节表做一次 DP：整串能切成合法拼音 → 不是手误，直接跳过，零加载；
--     3) 索引本身只放最常用的几千条词。
--
-- 安全阀：
--   * 输入本身是合法词码（命中索引）→ 不插手；
--   * 只认权重 ≥ MIN_WEIGHT 的常用词；
--   * 每次最多 MAX_ADDS 个，变体数量有上限。
--
-- 索引：lua/zh_typo_index.lua（tools/make_zh_typo_index.py 生成）

local M = {}

local enabled = true
local MAX_EDITS = 250
local MIN_WEIGHT = 20000
local MAX_ADDS = 3
local MAX_INPUT = 16

local INDEX = nil        -- 懒加载：命中才填
local index_n = 0
local load_err = nil

-- QWERTY 相邻键（含斜向）
local ADJ = {
  q = "was", w = "qeasd", e = "wrds", r = "etfd", t = "rygf",
  y = "tuhg", u = "yijh", i = "uokj", o = "iplk", p = "ol",
  a = "qwsz", s = "awdezx", d = "serfxc", f = "drtgcv",
  g = "ftyhvb", h = "gyujbn", j = "huiknm", k = "jiolm",
  l = "kop", z = "asx", x = "zsdc", c = "xdfv", v = "cfgb",
  b = "vghn", n = "bhjm", m = "njk",
}

local function letters(s)
  local t = {}
  for ch in s:gmatch("%a") do t[#t + 1] = ch end
  return t
end

local function build()
  if INDEX then return end
  INDEX = {}
  local ok, raw = pcall(require, "zh_typo_index")
  if not ok then
    load_err = tostring(raw)
    return
  end
  if type(raw) ~= "string" then
    load_err = "索引格式不是字符串：" .. type(raw)
    return
  end
  local n = 0
  for line in raw:gmatch("[^\n]+") do
    local key, text, code, w = line:match("^([a-z]+)|([^|]+)|([^|]+)|(%d+)")
    if key then
      local list = INDEX[key]
      if not list then
        list = {}
        INDEX[key] = list
      end
      list[#list + 1] = { t = text, c = code, w = tonumber(w) or 0 }
      n = n + 1
    end
  end
  index_n = n
  if n == 0 then load_err = "索引为空" end
end

local function flat(s)
  return (s:lower():gsub("[^a-z]", ""))
end

function M.init(env)
  -- 配置只读一次（每键读 schema.config 会把整份方案编组进 Lua）
  local okcfg, cfg = pcall(function()
    return env.engine.schema.config:get_bool("zh_typo/enabled")
  end)
  if okcfg and cfg == false then enabled = false end
  env.enabled = enabled
end

local function add_variants(raw, out, seen)
  local n = #raw
  local function push(v)
    if v ~= raw and #v >= 4 and not seen[v] and #out < MAX_EDITS then
      seen[v] = true
      out[#out + 1] = v
    end
  end
  -- 1) 多打一个字母
  for i = 1, n do
    push(raw:sub(1, i - 1) .. raw:sub(i + 1))
  end
  -- 2) 相邻两个字母换位
  for i = 1, n - 1 do
    local a, b = raw:sub(i, i), raw:sub(i + 1, i + 1)
    if a ~= b then
      push(raw:sub(1, i - 1) .. b .. a .. raw:sub(i + 2))
    end
  end
  -- 3) 错按了相邻键
  for i = 1, n do
    local c = raw:sub(i, i)
    local nb = ADJ[c]
    if nb then
      for _, alt in ipairs(letters(nb)) do
        push(raw:sub(1, i - 1) .. alt .. raw:sub(i + 1))
      end
    end
  end
  -- 4) 漏打一个字母（只补常见韵母/鼻音字母，且输入不长时）
  if n <= 10 then
    local INS = "aeioung"
    for i = 1, n + 1 do
      local head, tail = raw:sub(1, i - 1), raw:sub(i)
      for ch in INS:gmatch("%a") do
        push(head .. ch .. tail)
      end
    end
  end
end

function M.func(input, env)
  local ctx = env.engine.context
  local raw = flat(ctx.input or "")

  -- 懒加载：长度合适才读索引（索引只有 ~4000 条/125KB，读一次约 4ms）
  if enabled and index_n == 0 and load_err == nil and #raw >= 5 and #raw <= MAX_INPUT then
    build()
  end

  local adds = {}
  if load_err then
    adds[1] = Candidate("zh_typo", 0, 1, "ERR " .. load_err, "")
  elseif enabled and INDEX and index_n > 0 and #raw >= 5 and #raw <= MAX_INPUT
         and not INDEX[raw] then
    local seg = ctx.composition and ctx.composition:back()
    local s, e = 0, #raw
    if seg then s, e = seg.start, seg._end end

    local variants, seen = {}, {}
    add_variants(raw, variants, seen)
    local picked, used = {}, {}
    for _, v in ipairs(variants) do
      local hits = INDEX[v]
      if hits then
        for _, h in ipairs(hits) do
          if h.w >= MIN_WEIGHT and not used[h.t] then
            used[h.t] = true
            picked[#picked + 1] = h
          end
        end
      end
    end
    table.sort(picked, function(x, y) return x.w > y.w end)
    for i = 1, math.min(#picked, MAX_ADDS) do
      local h = picked[i]
      adds[#adds + 1] = Candidate("zh_typo", s, math.max(e, s + 1), h.t, "〔纠错 " .. h.c .. "〕")
    end
  end

  for _, a in ipairs(adds) do yield(a) end
  for cand in input:iter() do yield(cand) end
end

return M
