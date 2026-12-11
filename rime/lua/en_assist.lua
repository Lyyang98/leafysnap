-- ============================================================
--  中英混输 · 英文识别器（filter）
--
--  为什么是 filter 而不是 translator：
--    librime 对 3 个字母以内的输入走「简拼」路径，此时不会查询 translator，
--    导致 py / hel / wor 这类短前缀永远拿不到 English 候选。
--    filter 拿到的是整段候选列表，可以自己决定插在哪里，不受分段影响。
--
--  功能：
--    1) 英文补全：py → python、hel → hello/help/held …
--    2) 键盘误打纠正：hlelo → hello、teh → the、thnaks → thanks
--       （相邻键位替换 / 相邻两键打反 / 漏字 / 多字）
--    3) 只在「输入不像完整拼音」时出手，纯拼音输入（zhongguo / nihao）完全不打扰
--
--  数据：lua/en_words.lua、lua/pinyin_syllables.lua（tools/make_mixed_data.py 生成）
--  开关：en_assist（方案选单里 英·关 / 英·开）
-- ============================================================

local M = {}

-- 索引只在第一次 init 时构建，之后跨会话复用
local WORDS = nil        -- [[{code=, text=, weight=}]]
local CODE_MAP = nil     -- 小写编码 -> 词条
local BY2 = nil          -- 前两个字母 -> {词条下标...}（补全用，桶很小）
local LEN_FIRST = nil    -- [长度][首字母] -> {词条下标...}（误打用）
local SYL = nil          -- 拼音音节集合

-- QWERTY 相邻键（含斜向）
local ADJ = {
    q = { w = true, a = true, s = true },
    w = { q = true, e = true, a = true, s = true, d = true },
    e = { w = true, r = true, s = true, d = true, f = true },
    r = { e = true, t = true, d = true, f = true, g = true },
    t = { r = true, y = true, f = true, g = true, h = true },
    y = { t = true, u = true, g = true, h = true, j = true },
    u = { y = true, i = true, h = true, j = true, k = true },
    i = { u = true, o = true, j = true, k = true, l = true },
    o = { i = true, p = true, k = true, l = true },
    p = { o = true, l = true },
    a = { q = true, w = true, s = true, z = true },
    s = { a = true, w = true, e = true, d = true, z = true, x = true },
    d = { s = true, e = true, r = true, f = true, x = true, c = true },
    f = { d = true, r = true, t = true, g = true, c = true, v = true },
    g = { f = true, t = true, y = true, h = true, v = true, b = true },
    h = { g = true, y = true, u = true, j = true, b = true, n = true },
    j = { h = true, u = true, i = true, k = true, n = true, m = true },
    k = { j = true, i = true, o = true, l = true, m = true },
    l = { k = true, o = true, p = true },
    z = { a = true, s = true, x = true },
    x = { z = true, s = true, d = true, c = true },
    c = { x = true, d = true, f = true, v = true },
    v = { c = true, f = true, g = true, b = true },
    b = { v = true, g = true, h = true, n = true },
    n = { b = true, h = true, j = true, m = true },
    m = { n = true, j = true, k = true },
}

local TYPO_COMMENT = {
    swap = "〔换位〕",
    near = "〔近键〕",
    miss = "〔漏字〕",
    extra = "〔多字〕",
}

local function build_data()
    if WORDS then
        return
    end
    WORDS, CODE_MAP, BY2, LEN_FIRST = {}, {}, {}, {}
    local raw = require("en_words")
    for line in raw:gmatch("[^\r\n]+") do
        local code, text, weight = line:match("^(.-)\t(.-)\t(%d+)$")
        if code and code ~= "" then
            local idx = #WORDS + 1
            WORDS[idx] = { code = code, text = text, weight = tonumber(weight) or 0 }
            if not CODE_MAP[code] then
                CODE_MAP[code] = WORDS[idx]
            end
            local p2 = code:sub(1, 2)
            BY2[p2] = BY2[p2] or {}
            table.insert(BY2[p2], idx)
            local l = #code
            LEN_FIRST[l] = LEN_FIRST[l] or {}
            local c = code:sub(1, 1)
            LEN_FIRST[l][c] = LEN_FIRST[l][c] or {}
            table.insert(LEN_FIRST[l][c], idx)
        end
    end
    SYL = {}
    for s in require("pinyin_syllables"):gmatch("%a+") do
        SYL[s] = true
    end
end

-- 输入能不能完整切成合法拼音音节；返回最少音节数（切不开则 nil）
local function pinyin_syllables(code)
    local n = #code
    if n == 0 then
        return nil
    end
    local dp = { [0] = 0 }
    for i = 1, n do
        local best = nil
        for j = 0, i - 1 do
            if dp[j] and SYL[code:sub(j + 1, i)] then
                local c = dp[j] + 1
                if best == nil or c < best then
                    best = c
                end
            end
        end
        dp[i] = best
    end
    return dp[n]
end

-- 相邻键用数字键查表，避免每次都 string.char + 哈希
local ADJSET = {}
for a, set in pairs(ADJ) do
    local ab = a:byte(1)
    for b in pairs(set) do
        ADJSET[ab * 256 + b:byte(1)] = true
    end
end

local function is_adjacent_byte(a, b)
    return ADJSET[a * 256 + b] == true
end

-- 判定键盘误打类型；返回 类型, 代价，或 nil
-- 全部用 string.byte 比较，不产生临时字符串（这是每次按键的热点）
local function typo_kind(code, word)
    local lc, lw = #code, #word
    if lc == lw then
        local i = 1
        while i <= lc and code:byte(i) == word:byte(i) do
            i = i + 1
        end
        if i > lc then
            return nil                                       -- 完全相同
        end
        local function tail_eq(from)
            local j = from
            while j <= lc do
                if code:byte(j) ~= word:byte(j) then
                    return false
                end
                j = j + 1
            end
            return true
        end
        -- 相邻两键打反：teh → the
        if i < lc and code:byte(i) == word:byte(i + 1)
            and code:byte(i + 1) == word:byte(i) and tail_eq(i + 2) then
            return "swap", 0.5
        end
        -- 打到旁边的键：womam → woman
        if tail_eq(i + 1) and is_adjacent_byte(code:byte(i), word:byte(i)) then
            return "near", 0.4
        end
        return nil
    elseif lw == lc + 1 then
        -- 少打一个键：thnaks → thanks
        local i = 1
        while i <= lc and code:byte(i) == word:byte(i) do
            i = i + 1
        end
        local j = i
        while j <= lc do
            if code:byte(j) ~= word:byte(j + 1) then
                return nil
            end
            j = j + 1
        end
        return "miss", 0.6
    elseif lw == lc - 1 then
        -- 多打一个键
        local i = 1
        while i <= lw and code:byte(i) == word:byte(i) do
            i = i + 1
        end
        if i > lw then
            return "extra", 0.6
        end
        local j = i
        while j <= lw do
            if code:byte(j + 1) ~= word:byte(j) then
                return nil
            end
            j = j + 1
        end
        return "extra", 0.6
    end
    return nil
end

local function prefix_matches(code, limit)
    -- 用「前两个字母」建桶：桶本身很小，不会因为词频截断而漏掉 py→python 这类词
    local idxs = BY2[code:sub(1, 2)]
    if not idxs then
        return {}
    end
    local out = {}
    for _, idx in ipairs(idxs) do
        local w = WORDS[idx]
        if w.code:sub(1, #code) == code then
            out[#out + 1] = w
        end
    end
    table.sort(out, function(a, b)
        if a.weight ~= b.weight then
            return a.weight > b.weight
        end
        return #a.code < #b.code
    end)
    local ret = {}
    for i = 1, math.min(limit, #out) do
        ret[i] = out[i]
    end
    return ret
end

local function typo_matches(code, limit, skip_code)
    local n = #code
    local first = code:sub(1, 1)
    -- 只有同长度（近键替换 / 相邻换位）才需要顺着相邻首键找；
    -- 长度差 1 的漏字/多字，首字母几乎总是一样，少扫一堆桶
    local wide = { [first] = true }
    for c in pairs(ADJ[first] or {}) do
        wide[c] = true
    end
    local found = {}
    for l = n - 1, n + 1 do
        local by_head = LEN_FIRST[l]
        if by_head then
            local heads = (l == n) and wide or { [first] = true }
            for head in pairs(heads) do
                local idxs = by_head[head]
                if idxs then
                    -- 每桶只扫最常用的若干条，控制每次按键的开销
                    local scan = math.min(#idxs, M.scan_limit or 120)
                    for i = 1, scan do
                        local w = WORDS[idxs[i]]
                        if w.code ~= skip_code then
                            local kind, cost = typo_kind(code, w.code)
                            if kind then
                                found[#found + 1] = { w = w, kind = kind, cost = cost }
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(found, function(a, b)
        if a.cost ~= b.cost then
            return a.cost < b.cost
        end
        return a.w.weight > b.w.weight
    end)
    local ret = {}
    for i = 1, math.min(limit, #found) do
        ret[i] = found[i]
    end
    return ret
end

-- ------------------------------------------------------------------
local function ns_of(env)
    local ns = env.name_space or "en_assist"
    ns = ns:gsub("^%*", "")
    if ns == "" then
        ns = "en_assist"
    end
    return ns
end

function M.init(env)
    local ok, err = pcall(function()
        build_data()
        local config = env.engine.schema.config
        local ns = ns_of(env)
        M.min_len = config:get_int(ns .. "/min_len") or 2
        M.max_cands = config:get_int(ns .. "/max_cands") or 6
        M.typo_min_len = config:get_int(ns .. "/typo_min_len") or 3
        M.short_limit = config:get_int(ns .. "/short_limit") or 3
        M.enable_typo = config:get_bool(ns .. "/enable_typo")
        if M.enable_typo == nil then
            M.enable_typo = true
        end
    end)
    if not ok then
        M.init_error = tostring(err)
    end
end

-- 计算要插入的候选描述；返回 {{text=, comment=}, ...}, 是否只能排第 2
function M.collect(env)
    local out, seen = {}, {}
    local ctx = env.engine.context
    local raw = ctx.input
    if not raw or not raw:match("^%a+$") then
        return out, false
    end
    local code = raw:lower()
    local n = #code
    if n < M.min_len or n > 24 then
        return out, false
    end

    local exact = CODE_MAP[code]
    -- 单个完整音节 = 基本可以断定在打中文（long/song/ping 这类），完全不插手；
    -- 两个音节以上（linu / women）才把英文补全放到第 2 位，兼顾中英混输。
    local syl = pinyin_syllables(code)
    if syl == 1 then
        return out, false
    end
    local secondary = syl ~= nil

    local seq = 0
    local function add(text, comment, bonus)
        if text == "" or seen[text] then
            return
        end
        seen[text] = true
        seq = seq + 1
        local entry = CODE_MAP[text:lower()]
        local weight = entry and entry.weight or 0
        out[#out + 1] = { text = text, comment = comment,
                          score = weight / 100 + (bonus or 0), seq = seq }
    end

    -- 1) 英文补全
    for _, w in ipairs(prefix_matches(code, M.max_cands * 3)) do
        add(w.text, "", 0)
    end

    -- 2) 键盘误打纠正：近键/换位比漏字/多字更可能是手误，扣分更少
    if M.enable_typo and n >= M.typo_min_len then
        for _, t in ipairs(typo_matches(code, M.max_cands * 2, exact and exact.code or nil)) do
            add(t.w.text, TYPO_COMMENT[t.kind], (t.cost <= 0.5) and -10 or -25)
        end
    end

    -- 统一按分数排序：常用词优先，误打纠正略加权
    table.sort(out, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.seq < b.seq
    end)
    while #out > M.max_cands do
        table.remove(out)
    end
    return out, secondary
end


function M.func(input, env)
    local ctx = env.engine.context
    local raw = ctx.input or ""


    -- 收集原有候选项，并建索引（用于把埋在后面的英文词提到前面来）
    local option_on = ctx:get_option("en_assist")
    local rest, by_text = {}, {}
    for cand in input:iter() do
        -- 「英·关」时，连中英混排切出来的英文片段也一起藏起来
        local is_en_fragment = (cand._end or 0) < #raw and CODE_MAP[cand.text:lower()] ~= nil
        if option_on or not is_en_fragment then
            rest[#rest + 1] = cand
            by_text[cand.text] = by_text[cand.text] or cand
            local lower = cand.text:lower()
            by_text[lower] = by_text[lower] or cand
        end
    end

    local adds, moved, secondary = {}, {}, false
    if M.init_error then
        local seg = ctx.composition and ctx.composition:back()
        if seg then
            adds[1] = Candidate("en_assist", seg.start, seg._end, "ERR " .. M.init_error, "")
        end
    elseif ctx:get_option("en_assist") then
        local seg = ctx.composition and ctx.composition:back()
        if seg and seg._end == #raw then
            local descs
            descs, secondary = M.collect(env)
            for _, d in ipairs(descs) do
                local existing = by_text[d.text] or by_text[d.text:lower()]
                if existing then
                    -- 已经在候选里，只是位置靠后 → 提上来
                    if not moved[existing] then
                        adds[#adds + 1] = existing
                        moved[existing] = true
                    end
                else
                    adds[#adds + 1] = Candidate("en_assist", seg.start, seg._end, d.text, d.comment)
                end
            end
        end
    end

    if #adds == 0 then
        for _, cand in ipairs(rest) do
            yield(cand)
        end
        return
    end

    -- 短输入（≤ short_limit）或「多音节拼音但可能想要英文」时插到第 2 位，别抢首选
    local insert_at = 1
    if secondary or #raw <= (M.short_limit or 3) then
        insert_at = 2
    end

    local i, done = 0, false
    for _, cand in ipairs(rest) do
        if not done and i + 1 >= insert_at then
            for _, a in ipairs(adds) do
                yield(a)
            end
            done = true
        end
        if not moved[cand] then
            yield(cand)
        end
        i = i + 1
    end
    if not done then
        for _, a in ipairs(adds) do
            yield(a)
        end
    end
end

return M






