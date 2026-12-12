// 下载领域词库的原始数据（可重复执行）
// 用法：node tools/fetch_oss_data.mjs
//
// 抓取内容：
//   data/thuocl/*.txt          THUOCL 清华大学开放中文词库（MIT）
//   data/web_slang.dict.yaml   网络流行语词表（上游维基/CC BY-SA）
//   data/ai_glossary_raw.txt   人工智能术语中文列（CC BY-SA 4.0）
//   data/lol/*.json            Riot Data Dragon 英雄/装备（官方数据）
//
// 说明：本机网络对 github.com / raw.githubusercontent.com 时通时断，
// 所以每个请求都带退避重试；失败会明确报出是哪个文件。

import fs from "node:fs";
import path from "node:path";

const ROOT = process.cwd();
const DATA = path.join(ROOT, "data");

async function get(url, { asBuffer = false, tries = 6 } = {}) {
  for (let i = 0; i < tries; i++) {
    try {
      const r = await fetch(url, { headers: { "User-Agent": "rime-domain-dicts/1.0" }, redirect: "follow" });
      if (r.status !== 200) throw new Error("HTTP " + r.status);
      return asBuffer ? Buffer.from(await r.arrayBuffer()) : await r.text();
    } catch (e) {
      if (i === tries - 1) throw new Error(`${url}\n  ${e.message}`);
      await new Promise((s) => setTimeout(s, 1500 * (i + 1)));
    }
  }
}

function save(rel, content) {
  const p = path.join(DATA, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, content);
  const kb = (Buffer.byteLength(content) / 1024).toFixed(0);
  console.log(`  ${rel}  ${kb}KB`);
}

// ---------- 1. THUOCL（MIT）----------
console.log("THUOCL（MIT, thunlp/THUOCL）");
const THUOCL_CATS = ["IT", "medical", "caijing", "law", "car", "chengyu",
                     "food", "animal", "lishimingren", "poem"];
for (const cat of THUOCL_CATS) {
  const t = await get(`https://raw.githubusercontent.com/thunlp/THUOCL/master/data/THUOCL_${cat}.txt`);
  save(`thuocl/THUOCL_${cat}.txt`, t);
}

// ---------- 2. 网络流行语（上游维基, CC BY-SA）----------
console.log("网络流行语（rime-qwen-freq release, 上游 fcitx5-pinyin-zhwiki）");
{
  const tags = ["v0.2.0", "v0.3.0", "v0.4.0"];
  let ok = false;
  for (const tag of tags) {
    try {
      const b = await get(`https://github.com/mizorewww/rime-qwen-freq/releases/download/${tag}/web_slang.dict.yaml`, { asBuffer: true });
      save("web_slang.dict.yaml", b);
      ok = true;
      break;
    } catch (e) {
      console.log(`  ${tag} 不可用`);
    }
  }
  if (!ok) console.log("  ! 全部 release 标签都取不到，请手动下载后放到 data/web_slang.dict.yaml");
}

// ---------- 3. AI 术语（CC BY-SA 4.0）----------
console.log("AI 术语（eugenesiow/ai-glossary-mandarin, CC BY-SA 4.0）");
{
  const t = await get("https://raw.githubusercontent.com/eugenesiow/ai-glossary-mandarin/master/README.md");
  const rows = [];
  for (const line of t.split("\n")) {
    if (!line.trim().startsWith("|")) continue;
    const cells = line.split("|").map((c) => c.trim());
    if (cells.length < 3) continue;
    const zh = cells[2].replace(/[*`\[\]]/g, "").trim();
    if (!zh || /^-+$/.test(zh) || /中文|术语|Mandarin/.test(zh)) continue;
    rows.push(zh);
  }
  save("ai_glossary_raw.txt", rows.join("\n"));
  console.log(`  解析出 ${rows.length} 行`);
}

// ---------- 4. Riot Data Dragon（官方数据，非开源许可）----------
console.log("英雄联盟（Riot Data Dragon）");
{
  const versions = await get("https://ddragon.leagueoflegends.com/api/versions.json");
  const ver = JSON.parse(versions)[0];
  console.log(`  版本 ${ver}`);
  const files = [
    ["zh_CN", "champion", "lol/champion_zh.json"],
    ["en_US", "champion", "lol/champion_en.json"],
    ["zh_CN", "item", "lol/item_zh.json"],
  ];
  for (const [lang, kind, rel] of files) {
    const t = await get(`https://ddragon.leagueoflegends.com/cdn/${ver}/data/${lang}/${kind}.json`);
    save(rel, t);
  }
  save("lol/VERSION.txt", ver + "\n");
}

console.log("\n完成。接着执行：");
console.log("  python tools/make_oss_dicts.py");
console.log("  python tools/make_lol_sources.py");
