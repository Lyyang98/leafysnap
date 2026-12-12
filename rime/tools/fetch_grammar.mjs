// 断点续传下载语法模型（octagram .gram）
// 用法：node tools/fetch_grammar.mjs [URL] [输出路径]
//
// 默认下载万象 LTS 语法模型（CC BY 4.0, amzxyz/rime-wanxiang-data 的 LTS 发布）。
// 366MB，网速慢也能续传：每 8MB 一个 Range 请求，失败的块会重试。

import fs from "node:fs";
import path from "node:path";

const URL_DEFAULT = "https://github.com/amzxyz/rime-wanxiang-data/releases/download/LTS/wanxiang-lts-zh-hans.gram";
const url = process.argv[2] || URL_DEFAULT;
const out = process.argv[3] || path.join("data", "wanxiang-lts-zh-hans.gram");

const CHUNK = 8 * 1024 * 1024;
const MAX_TRIES = 40;

function size() {
  try { return fs.statSync(out).size; } catch { return 0; }
}

async function head() {
  const r = await fetch(url, { headers: { "User-Agent": "dsh" }, redirect: "follow" });
  // 这里故意取第一个字节，避免整文件传输
  const total = Number(r.headers.get("content-length") || 0);
  return total;
}

async function fetchRange(start, end, tries = 6) {
  for (let i = 0; i < tries; i++) {
    try {
      const r = await fetch(url, {
        headers: { "User-Agent": "dsh", Range: `bytes=${start}-${end}` },
        redirect: "follow",
      });
      if (r.status !== 206 && r.status !== 200) throw new Error("HTTP " + r.status);
      return Buffer.from(await r.arrayBuffer());
    } catch (e) {
      if (i === tries - 1) throw new Error(`chunk ${start}-${end}: ${e.message}`);
      await new Promise((s) => setTimeout(s, 2000 * (i + 1)));
    }
  }
}

const total = await head();
console.log(`目标 ${url}\n大小 ${(total / 1024 / 1024).toFixed(1)}MB → ${out}`);

// 续传：先补到 CHUNK 的整数倍边界，再从那里往后拉
let done = size();
if (done > CHUNK) done -= done % CHUNK;
fs.mkdirSync(path.dirname(out), { recursive: true });
if (done === 0) fs.writeFileSync(out, Buffer.alloc(0));
else fs.truncateSync(out, done);
console.log(`已有 ${(done / 1024 / 1024).toFixed(1)}MB，继续`);

let attempt = 0;
while (done < total) {
  if (++attempt > MAX_TRIES) {
    console.log(`重试次数用尽，停在 ${(done / 1024 / 1024).toFixed(1)}MB；重跑本命令可续传`);
    process.exit(1);
  }
  const end = Math.min(done + CHUNK - 1, total - 1);
  const t0 = Date.now();
  const buf = await fetchRange(done, end);
  fs.appendFileSync(out, buf);
  done += buf.length;
  const secs = Math.max((Date.now() - t0) / 1000, 0.001);
  console.log(`${(done / 1024 / 1024).toFixed(1)}MB / ${(total / 1024 / 1024).toFixed(1)}MB  ${(buf.length / 1024 / 1024 / secs).toFixed(2)}MB/s`);
}
console.log("完成");
