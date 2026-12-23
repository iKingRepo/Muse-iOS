import { GeckoViewActorChild } from "resource://gre/modules/GeckoViewActorChild.sys.mjs";

const BAD_NAME_RE = /^(muse|meta|meta\s*ai|meta\s*账户|meta\s*account|通用|设置|settings|general|chat|聊天|免费版|free|pro|plus|upgrade|升级|登录|sign\s*in|log\s*in|you|你)$/i;
const STATUS_RE = /(?:空闲中?|正在预热|预热中|思考中|努力工作中|工作中|生成中|连接中|已连接|在线|离线|\bidle\b|warming\s*up|\bthinking\b|\bworking\b|\bgenerating\b|\bconnecting\b|\bonline\b|\boffline\b)/gi;

function cleanName(raw) {
  if (!raw) {
    return "";
  }
  return String(raw)
    .replace(STATUS_RE, " ")
    .replace(/[\u2600-\u27BF\u2B00-\u2BFF\uFE0F•●·⚡☀]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function isBadName(name) {
  const s = cleanName(name);
  if (s.length < 1 || s.length > 24) {
    return true;
  }
  if (/^\d+[:：]\d+$/.test(s)) {
    return true;
  }
  return BAD_NAME_RE.test(s);
}

function isBadImg(url) {
  if (!url) {
    return true;
  }
  const s = String(url);
  return s.indexOf("data:image/svg") === 0 || s.indexOf("favicon") !== -1;
}

function isSquareLike(w, h) {
  if (!w || !h) {
    return false;
  }
  const r = Math.max(w / h, h / w);
  return r <= 1.5;
}

const AUTH_PATH_RE = /\/(login|signin|sign-in|auth|oauth|register|signup|onboarding)(\/|$)/i;

function isProbePage(win) {
  try {
    const loc = win.location || {};
    const search = loc.search || "";
    const hash = loc.hash || "";
    return /(?:^|[?&])muse_probe=1(?:&|$)/.test(search) || /muse_probe=1/.test(hash);
  } catch (e) {
    return false;
  }
}

function isAuthPage(win, doc) {
  try {
    const path = (win.location && win.location.pathname) || "";
    if (AUTH_PATH_RE.test(path)) {
      return true;
    }
    const inputs = doc.querySelectorAll('input[type="password"]');
    for (const el of inputs) {
      const rect = el.getBoundingClientRect();
      if (rect && rect.width > 0 && rect.height > 0) {
        return true;
      }
    }
  } catch (e) {
  }
  return false;
}

function findAvatar(win) {
  const doc = win.document;
  const vw = win.innerWidth || 390;
  const els = doc.querySelectorAll("img,video,canvas");
  let best = null;
  let bestScore = -1;
  let hiddenBlob = null;
  for (const el of els) {
    const tag = el.tagName;
    const src = tag === "IMG" ? el.currentSrc || el.src || "" : "";
    if (tag === "IMG" && (!src || isBadImg(src))) {
      continue;
    }
    if (tag === "VIDEO" && (el.readyState < 2 || el.videoWidth < 24 || el.videoHeight < 24)) {
      continue;
    }
    if (tag === "CANVAS" && (el.width < 24 || el.height < 24)) {
      continue;
    }
    const rect = el.getBoundingClientRect();
    if (tag === "IMG" && src.indexOf("blob:") === 0 && el.naturalWidth >= 24 &&
        el.naturalHeight >= 24 && isSquareLike(el.naturalWidth, el.naturalHeight) && !hiddenBlob) {
      hiddenBlob = el;
    }
    if (!rect || rect.width < 24 || rect.height < 24 || rect.width > 200 || rect.height > 200) {
      continue;
    }
    if (!isSquareLike(rect.width, rect.height)) {
      continue;
    }
    if (el.closest && el.closest('[data-message-item="true"]')) {
      continue;
    }
    const cx = rect.left + rect.width / 2;
    const nearTop = rect.top >= -10 && rect.top < 260;
    const nearCenter = Math.abs(cx - vw / 2) < vw * 0.32;
    const isBlob = tag === "IMG" && src.indexOf("blob:") === 0;
    let score = (nearTop ? 40 : 0) + (nearCenter ? 40 : 0) + (isBlob ? 25 : tag === "IMG" ? 10 : 5);
    if (rect.width >= 36 && rect.width <= 130) {
      score += 15;
    }
    if (score > bestScore) {
      bestScore = score;
      best = el;
    }
  }
  return bestScore >= 55 ? best : hiddenBlob;
}

function findNameNear(win, el) {
  if (!el) {
    return "";
  }
  const doc = win.document;
  const alt = cleanName(el.getAttribute && el.getAttribute("alt"));
  if (alt && !isBadName(alt) && !/avatar|profile|头像/i.test(alt)) {
    return alt;
  }
  const ar = el.getBoundingClientRect();
  let cur = el.parentElement;
  for (let depth = 0; depth < 5 && cur && cur !== doc.body; depth++) {
    const cr = cur.getBoundingClientRect();
    if (cr && cr.width > 0 && cr.width <= 280 && cr.height <= 240) {
      const leaves = cur.querySelectorAll("span,div,p,strong,b,h1,h2,h3");
      for (const leaf of leaves) {
        if (leaf.children && leaf.children.length > 0) {
          continue;
        }
        const candidate = cleanName(leaf.textContent || "");
        if (candidate && !isBadName(candidate)) {
          return candidate;
        }
      }
      const lines = String(cur.innerText || "").split(/\r?\n+/);
      for (const line of lines) {
        const candidate = cleanName(line);
        if (candidate && !isBadName(candidate)) {
          return candidate;
        }
      }
    }
    cur = cur.parentElement;
  }
  if (ar && ar.width > 0) {
    const acx = ar.left + ar.width / 2;
    const nodes = doc.querySelectorAll("span,div,p,button,h1,h2,h3");
    for (const node of nodes) {
      if (node.children && node.children.length > 2) {
        continue;
      }
      if (node.closest && node.closest('[data-message-item="true"]')) {
        continue;
      }
      const nr = node.getBoundingClientRect();
      if (!nr || nr.width < 8 || nr.height < 8 || nr.height > 44 || nr.width > 220) {
        continue;
      }
      if (Math.abs(nr.left + nr.width / 2 - acx) > 90) {
        continue;
      }
      if (nr.top < ar.top || nr.top > ar.bottom + 54) {
        continue;
      }
      const lines = String(node.innerText || "").split(/\r?\n+/);
      for (const line of lines) {
        const candidate = cleanName(line);
        if (candidate && !isBadName(candidate)) {
          return candidate;
        }
      }
    }
  }
  return "";
}

function avatarDataUrl(win, el) {
  try {
    const doc = win.document;
    const tag = el.tagName;
    const w = tag === "IMG" ? el.naturalWidth || el.width || 0 :
      tag === "VIDEO" ? el.videoWidth : el.width;
    const h = tag === "IMG" ? el.naturalHeight || el.height || 0 :
      tag === "VIDEO" ? el.videoHeight : el.height;
    if (w < 16 || h < 16) {
      return "";
    }
    const side = Math.min(w, h);
    const size = Math.min(64, side);
    const canvas = doc.createElement("canvas");
    canvas.width = size;
    canvas.height = size;
    const ctx = canvas.getContext("2d");
    if (!ctx) {
      return "";
    }
    ctx.drawImage(el, Math.floor((w - side) / 2), Math.floor((h - side) / 4), side, side, 0, 0, size, size);
    return canvas.toDataURL("image/jpeg", 0.66);
  } catch (e) {
    return "";
  }
}

function findSubscription(obj, depth) {
  if (!obj || typeof obj !== "object" || depth > 6) {
    return null;
  }
  if (obj.subscription && typeof obj.subscription === "object") {
    return obj.subscription;
  }
  if ("usageRowValueLabel" in obj || "topupRowValueLabel" in obj || "topupBalance" in obj) {
    return obj;
  }
  if (Array.isArray(obj)) {
    for (const item of obj) {
      const found = findSubscription(item, depth + 1);
      if (found) {
        return found;
      }
    }
    return null;
  }
  for (const key of Object.keys(obj)) {
    const found = findSubscription(obj[key], depth + 1);
    if (found) {
      return found;
    }
  }
  return null;
}

function parsePct(raw, label) {
  const lm = String(label || "").match(/(\d+(?:\.\d+)?)\s*%/);
  const labelPct = lm ? Math.max(0, Math.min(100, Math.round(parseFloat(lm[1])))) : -1;
  let rawPct = -1;
  if (typeof raw === "number" && isFinite(raw) && raw >= 0) {
    rawPct = raw > 0 && raw < 1 ? Math.round(raw * 100) : Math.round(raw);
    rawPct = Math.max(0, Math.min(100, rawPct));
  }
  return labelPct >= 0 ? labelPct : rawPct;
}

function formatResetText(text) {
  const s = String(text || "").trim();
  if (!s) {
    return "";
  }
  if (/重置/.test(s)) {
    return s;
  }
  return s + "重置";
}

function resetTextFromValue(value) {
  if (typeof value === "number" && isFinite(value) && value > 0) {
    const ms = value < 100000000000 ? value * 1000 : value;
    const date = new Date(ms);
    if (!isNaN(date.getTime())) {
      return `${date.getMonth() + 1}月${date.getDate()}日重置`;
    }
  }
  if (typeof value === "string" && value.trim()) {
    const s = value.trim();
    if (/^\d{10,13}$/.test(s)) {
      return resetTextFromValue(parseInt(s, 10));
    }
    if (/\d{1,2}\s*月\s*\d{1,2}\s*日/.test(s)) {
      return formatResetText(s);
    }
  }
  return "";
}

function resetFromSubscription(sub, usage) {
  const candidates = [
    usage.resetsAt, usage.resetAt, usage.nextResetAt, usage.periodEnd, usage.windowEndsAt,
    usage.resetTime, sub.resetsAt, sub.resetAt, sub.usageResetAt, sub.weeklyResetAt,
    sub.usageRowSubtitle, sub.usageRowSubLabel,
  ];
  for (const candidate of candidates) {
    const text = resetTextFromValue(candidate);
    if (text) {
      return text;
    }
  }
  return "";
}

function normalizeExtra(text) {
  const match = String(text || "").match(/剩余\s*([\d.,]+\s*(?:亿|万|B|M))/i);
  if (match) {
    return match[1].replace(/\s+/g, " ").trim();
  }
  const tokenMatch = String(text || "").match(/([\d.,]+\s*(?:B|M))\s*tokens?/i);
  return tokenMatch ? tokenMatch[1].replace(/\s+/g, " ").trim() : "";
}

function quotaFromSubscription(sub) {
  if (!sub || typeof sub !== "object") {
    return null;
  }
  const usage = sub.usage || sub.weeklyUsage || sub.weekly || {};
  const state = String(usage.state || sub.state || "");
  const usageLabel = String(sub.usageRowValueLabel || usage.rowValueLabel || usage.label || "");
  const topupLabel = String(sub.topupRowValueLabel || sub.extraUsageRowValueLabel || "");
  const raw = usage.percentUsed ?? usage.usedPercent ?? usage.percentage ?? usage.percent ??
    sub.percentUsed ?? sub.weeklyPercentUsed;
  let pct = state === "UNLIMITED" ? 0 : parsePct(raw, usageLabel);
  const extra = normalizeExtra(topupLabel);
  const extraPctMatch = topupLabel.match(/已使用\s*(\d+(?:\.\d+)?)\s*%/);
  const topupBalance = typeof sub.topupBalance === "number" ? sub.topupBalance : -1;
  let extraB = extra;
  if (!extraB && topupBalance > 0) {
    extraB = `${Math.round(topupBalance / 1000000000)}B`;
  }
  if (pct < 0 && !extraB) {
    return null;
  }
  return {
    pct,
    reset: resetFromSubscription(sub, usage),
    extra: extraB,
    extraPct: extraPctMatch ? parseInt(extraPctMatch[1], 10) : 0,
  };
}

function quotaFromText(text) {
  if (!text || (text.indexOf("subscription") === -1 && text.indexOf("usageRowValueLabel") === -1 &&
      text.indexOf("topupBalance") === -1)) {
    return null;
  }
  let direct = null;
  try {
    direct = JSON.parse(text);
  } catch (e) {
  }
  if (direct) {
    const sub = findSubscription(direct, 0);
    const quota = quotaFromSubscription(sub);
    if (quota) {
      return quota;
    }
  }
  for (const line of String(text).split("\n")) {
    const idx = line.indexOf("{");
    if (idx < 0) {
      continue;
    }
    try {
      const sub = findSubscription(JSON.parse(line.slice(idx)), 0);
      const quota = quotaFromSubscription(sub);
      if (quota) {
        return quota;
      }
    } catch (e) {
    }
  }
  return null;
}

function installQuotaHook(win) {
  try {
    const raw = win.wrappedJSObject;
    if (!raw || raw.__museProfileHooked) {
      return;
    }
    const original = raw.fetch;
    if (typeof original !== "function") {
      return;
    }
    const hook = function (...args) {
      const result = original.apply(this, args);
      try {
        result.then((response) => {
          try {
            const contentType = (response.headers && response.headers.get &&
              response.headers.get("content-type")) || "";
            if (contentType.indexOf("text/x-component") !== -1 ||
                contentType.indexOf("application/json") !== -1) {
              response.clone().text().then((text) => {
                try {
                  const list = raw.__museQuotaTexts || (raw.__museQuotaTexts = []);
                  list.push(String(text));
                  if (list.length > 6) {
                    list.shift();
                  }
                } catch (e) {
                }
              }).catch(() => {});
            }
          } catch (e) {
          }
          return response;
        });
      } catch (e) {
      }
      return result;
    };
    if (typeof Cu !== "undefined" && Cu.exportFunction) {
      raw.fetch = Cu.exportFunction(hook, raw, { defineAs: "fetch" });
    } else {
      raw.fetch = hook;
    }
    raw.__museProfileHooked = true;
  } catch (e) {
  }
}

function scanCaptured(win) {
  try {
    const raw = win.wrappedJSObject;
    const texts = raw && raw.__museQuotaTexts;
    if (!Array.isArray(texts)) {
      return null;
    }
    for (let i = texts.length - 1; i >= 0; i--) {
      const quota = quotaFromText(texts[i]);
      if (quota) {
        return quota;
      }
    }
  } catch (e) {
  }
  return null;
}

function scanNextData(win) {
  try {
    const raw = (win.wrappedJSObject && win.wrappedJSObject.__next_f) || win.__next_f;
    if (!Array.isArray(raw)) {
      return null;
    }
    for (const item of raw) {
      const text = Array.isArray(item) && typeof item[1] === "string" ? item[1] :
        typeof item === "string" ? item : "";
      const quota = quotaFromText(text);
      if (quota) {
        return quota;
      }
    }
  } catch (e) {
  }
  return null;
}

function scanDom(win) {
  try {
    const doc = win.document;
    if (!doc || !doc.body) {
      return null;
    }
    if (doc.hidden && !isProbePage(win)) {
      return null;
    }
    let text = doc.body.innerText || "";
    const hasUsage = /(使用情况|周限额|额外的使用额度|Extra\s+usage|Weekly\s+limit)/i.test(text);
    const hasValue = /(已使用\s*\d+(?:\.\d+)?%|剩余\s*[\d.,]+\s*(?:亿|万|B|M))/i.test(text);
    if (!hasUsage || !hasValue) {
      const raw = doc.body.textContent || "";
      if (raw) {
        text = text ? (text + "\n" + raw) : raw;
      }
    }
    if (!/(使用情况|周限额|额外的使用额度|Extra\s+usage|Weekly\s+limit)/i.test(text)) {
      return null;
    }
    const pctMatch = text.match(/(?:免费版|Pro|Plus|周限额|Weekly\s+limit)[\s\S]{0,120}?(已使用\s*\d+(?:\.\d+)?%|\d+(?:\.\d+)?%\s*used)/i) ||
      text.match(/(已使用\s*\d+(?:\.\d+)?%|\d+(?:\.\d+)?%\s*used)/i);
    const pctNumber = pctMatch ? (pctMatch[1].match(/(\d+(?:\.\d+)?)/) || [])[1] : null;
    const resetMatch = text.match(/(?:周限额重置时间|重置时间|Resets?|Refreshes?)[：:\s]{0,8}([^\n]{2,24})/i);
    const extraMatch = text.match(/(?:额外的使用额度|Extra\s+usage)[\s\S]{0,160}?(剩余\s*[\d.,]+\s*(?:亿|万|B|M)[^\n]{0,12})/i);
    const extraPctMatch = text.match(/(?:额外的使用额度|Extra\s+usage)[\s\S]{0,120}?已使用\s*(\d+(?:\.\d+)?)\s*%/i);
    const pct = pctNumber ? parseInt(pctNumber, 10) : -1;
    const extra = extraMatch ? normalizeExtra(extraMatch[1]) : "";
    if (pct < 0 && !extra) {
      return null;
    }
    return {
      pct,
      reset: resetMatch ? formatResetText(resetMatch[1]) : "",
      extra,
      extraPct: extraPctMatch ? parseInt(extraPctMatch[1], 10) : 0,
    };
  } catch (e) {
    return null;
  }
}

function isBlobLike(v) {
  return !!(v && typeof v === "object" && typeof v.size === "number" &&
    typeof v.type === "string" && typeof v.arrayBuffer === "function");
}

function findIdentityObject(obj, depth) {
  if (!obj || typeof obj !== "object" || depth > 5) {
    return null;
  }
  if (typeof obj.name === "string" && obj.name.trim() && (obj.avatar || obj.avatarInfo)) {
    return obj;
  }
  if (Array.isArray(obj)) {
    for (const item of obj) {
      const found = findIdentityObject(item, depth + 1);
      if (found) {
        return found;
      }
    }
    return null;
  }
  for (const key of Object.keys(obj)) {
    const found = findIdentityObject(obj[key], depth + 1);
    if (found) {
      return found;
    }
  }
  return null;
}

function findImagePath(obj, depth) {
  if (!obj || typeof obj !== "object" || depth > 6) {
    return "";
  }
  if (Array.isArray(obj)) {
    for (const item of obj) {
      const found = findImagePath(item, depth + 1);
      if (found) {
        return found;
      }
    }
    return "";
  }
  for (const key of Object.keys(obj)) {
    const val = obj[key];
    if (key === "image_path" && typeof val === "string" && val) {
      return val;
    }
    if (typeof val === "string" && /workspace\/avatars\/.+\.(webp|png|jpe?g)$/i.test(val)) {
      return val;
    }
    const found = findImagePath(val, depth + 1);
    if (found) {
      return found;
    }
  }
  return "";
}

function findImageBlob(obj, depth) {
  if (!obj || typeof obj !== "object" || depth > 5) {
    return null;
  }
  if (isBlobLike(obj)) {
    return (obj.type || "").indexOf("image/") === 0 ? obj : null;
  }
  if (Array.isArray(obj)) {
    for (const item of obj) {
      const found = findImageBlob(item, depth + 1);
      if (found) {
        return found;
      }
    }
    return null;
  }
  for (const key of Object.keys(obj)) {
    const found = findImageBlob(obj[key], depth + 1);
    if (found) {
      return found;
    }
  }
  return null;
}

function idbOpen(win, name) {
  return new Promise((resolve) => {
    try {
      const raw = win.wrappedJSObject || win;
      const idb = raw.indexedDB || win.indexedDB;
      if (!idb) {
        return resolve(null);
      }
      const req = idb.open(name);
      req.onupgradeneeded = () => {
        try {
          req.transaction.abort();
        } catch (e) {
        }
        resolve(null);
      };
      req.onerror = () => resolve(null);
      req.onsuccess = () => resolve(req.result);
    } catch (e) {
      resolve(null);
    }
  });
}

function idbManifests(db) {
  return new Promise((resolve) => {
    try {
      const tx = db.transaction("manifests", "readonly");
      const req = tx.objectStore("manifests").getAll();
      req.onerror = () => resolve([]);
      req.onsuccess = () => resolve(req.result || []);
    } catch (e) {
      resolve([]);
    }
  });
}

function assetToBlob(win, value) {
  if (!value || typeof value !== "object") {
    return null;
  }
  try {
    const mime = String(value.mimeType || value.type || "");
    let buf = value.buffer || value.data || value.bytes;
    if (!buf) {
      return null;
    }
    if (ArrayBuffer.isView(buf)) {
      buf = buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength);
    }
    if (Object.prototype.toString.call(buf) !== "[object ArrayBuffer]") {
      return null;
    }
    return new win.Blob([buf], { type: mime || "application/octet-stream" });
  } catch (e) {
    return null;
  }
}

function idbAvatarBlob(win, db, imagePath) {
  return new Promise((resolve) => {
    try {
      const tx = db.transaction("assets", "readonly");
      const req = tx.objectStore("assets").openCursor();
      let fallback = null;
      req.onerror = () => resolve(null);
      req.onsuccess = () => {
        const cur = req.result;
        if (!cur) {
          return resolve(fallback);
        }
        try {
          const value = cur.value;
          const mime = String(value && (value.mimeType || value.type) || "");
          const path = String(value && (value.path || value.key) || "");
          const blob = assetToBlob(win, value);
          if (blob && mime.indexOf("image/") === 0) {
            if (!imagePath || path.indexOf(imagePath) >= 0) {
              return resolve(blob);
            }
            if (!fallback) {
              fallback = blob;
            }
          }
          cur.continue();
        } catch (e) {
          resolve(fallback);
        }
      };
    } catch (e) {
      resolve(null);
    }
  });
}

function blobToDataUrl(win, blob) {
  return new Promise((resolve) => {
    try {
      const fr = new win.FileReader();
      fr.onload = () => resolve(String(fr.result || ""));
      fr.onerror = () => resolve("");
      fr.readAsDataURL(blob);
    } catch (e) {
      resolve("");
    }
  });
}

async function blobToAvatar(win, blob) {
  let bitmap = null;
  if (typeof win.createImageBitmap === "function") {
    bitmap = await win.createImageBitmap(blob);
  } else {
    bitmap = await new Promise((resolve) => {
      try {
        const url = win.URL.createObjectURL(blob);
        const img = new win.Image();
        img.onload = () => { win.URL.revokeObjectURL(url); resolve(img); };
        img.onerror = () => { win.URL.revokeObjectURL(url); resolve(null); };
        img.src = url;
      } catch (e) { resolve(null); }
    });
  }
  if (!bitmap) return "";
  const w = bitmap.width || bitmap.naturalWidth || 0;
  const h = bitmap.height || bitmap.naturalHeight || 0;
  if (w < 16 || h < 16) return "";
  const scale = Math.min(1, 256 / Math.max(w, h));
  const tw = Math.max(1, Math.round(w * scale));
  const th = Math.max(1, Math.round(h * scale));
  let canvas;
  let ctx;
  try {
    if (typeof win.OffscreenCanvas === "function") {
      canvas = new win.OffscreenCanvas(tw, th);
      ctx = canvas.getContext("2d");
    } else {
      canvas = win.document.createElement("canvas");
      canvas.width = tw;
      canvas.height = th;
      ctx = canvas.getContext("2d");
    }
  } catch (e) { return ""; }
  if (!ctx) return "";
  ctx.drawImage(bitmap, 0, 0, w, h, 0, 0, tw, th);
  if (bitmap.close) { try { bitmap.close(); } catch (e) {} }
  if (typeof canvas.convertToBlob === "function") {
    try {
      const out = await canvas.convertToBlob({ type: "image/jpeg", quality: 0.7 });
      return await blobToDataUrl(win, out);
    } catch (e) {}
  }
  try { return canvas.toDataURL("image/jpeg", 0.7); } catch (e) { return ""; }
}

async function readIdentityCache(win) {
  const db = await idbOpen(win, "hatch-avatar-cache-v2");
  if (!db) {
    return null;
  }
  try {
    const rows = await idbManifests(db);
    let identity = null;
    let payload = null;
    for (const row of rows) {
      const candidate = findIdentityObject((row && row.payload) || row, 0) ||
        findIdentityObject(row, 0);
      if (candidate) {
        identity = candidate;
        payload = (row && row.payload) || row;
        break;
      }
    }
    if (!identity) {
      return null;
    }
    const name = cleanName(identity.name) || String(identity.name || "").trim();
    if (!name || isBadName(name)) {
      return null;
    }
    const imagePath = findImagePath(payload, 0) || findImagePath(identity, 0);
    let avatar = "";
    let blobInfo = "0";
    try {
      const blob = await idbAvatarBlob(win, db, imagePath);
      if (blob) {
        blobInfo = blob.size + ":" + (blob.type || "none").slice(0, 12);
        avatar = await blobToAvatar(win, blob);
      }
    } catch (e) {
      blobInfo = "err:" + String(e).slice(0, 16);
    }
        return { name, avatar };
  } finally {
    try {
      db.close();
    } catch (e) {
    }
  }
}


const MUSE_USAGE_ACTION = "40c985ea28ddf1a46e03882544f090568fddef8571";
const MUSE_USAGE_TREE = '["",{"children":["(shell)",{"children":["settings",{"children":["usage",{"children":["__PAGE__",{}]}]}]}]}]';

async function fetchQuotaDirect(win) {
  try {
    const raw = win.wrappedJSObject || win;
    const X = raw.XMLHttpRequest || win.XMLHttpRequest;
    if (typeof X !== "function") {
      return null;
    }
    const xhr = new X();
    const done = new Promise((resolve) => {
      xhr.onload = () => resolve(xhr.status);
      xhr.onerror = () => resolve(0);
      xhr.ontimeout = () => resolve(0);
    });
    xhr.open("POST", "https://muse.ai/settings/usage", true);
    xhr.timeout = 12000;
    xhr.setRequestHeader("Accept", "text/x-component");
    xhr.setRequestHeader("Content-Type", "text/plain;charset=UTF-8");
    xhr.setRequestHeader("Next-Action", MUSE_USAGE_ACTION);
    xhr.setRequestHeader("Next-Router-State-Tree", MUSE_USAGE_TREE);
    xhr.setRequestHeader("Next-Url", "/settings/usage");
    xhr.send('[{"includeAgreement":true}]');
    const status = await done;
    if (status !== 200) {
      return null;
    }
    return quotaFromText(String(xhr.responseText || ""));
  } catch (e) {
    return null;
  }
}

export class MuseProfileChild extends GeckoViewActorChild {
  handleEvent(event) {
    if (event.type === "pageshow" || event.type === "DOMContentLoaded") {
      try {
        // A1 isolation test: second installQuotaHook entry disabled.
        // installQuotaHook(this.contentWindow);
      } catch (e) {
      }
      this._identityAt = 0;
      this._identityLastAttempt = 0;
      this._identityPending = false;
      this._quotaAt = 0;
      this._quotaPending = false;
      this.scheduleScan(500);
    }
  }

  didDestroy() {
    if (this._timer) {
      try {
        this.contentWindow.clearTimeout(this._timer);
      } catch (e) {
      }
      this._timer = null;
    }
  }

  scheduleScan(delay) {
    if (this._timer) {
      try {
        this.contentWindow.clearTimeout(this._timer);
      } catch (e) {
      }
    }
    try {
      this._timer = this.contentWindow.setTimeout(() => this.scan(), delay || 800);
    } catch (e) {
    }
  }

  refreshIdentityCache(win, probe) {
    if (this._identityPending) {
      return;
    }
    if (this._identity && Date.now() - (this._identityAt || 0) < 10000) {
      return;
    }
    if (this._identityLastAttempt && Date.now() - this._identityLastAttempt < 2000) {
      return;
    }
    this._identityPending = true;
    this._identityLastAttempt = Date.now();
    readIdentityCache(win).then((identity) => {
      this._identityPending = false;
      if (identity && identity.name) {
        this._identity = identity;
        this._identityAt = Date.now();
        this.scheduleScan(200);
      } else {
        this.scheduleScan(2500);
      }
    }).catch(() => {
      this._identityPending = false;
      this.scheduleScan(2500);
    });
  }

  refreshQuotaCache(win, probe) {
    if (this._quotaPending) {
      return;
    }
    if (this._directQuota && Date.now() - (this._quotaAt || 0) < 15000) {
      return;
    }
    this._quotaPending = true;
    this._quotaAt = Date.now();
    fetchQuotaDirect(win).then((quota) => {
      this._quotaPending = false;
      if (quota) {
        this._directQuota = quota;
        this.scheduleScan(200);
      } else {
        this.scheduleScan(2500);
      }
    }).catch(() => {
      this._quotaPending = false;
      this.scheduleScan(2500);
    });
  }

  scan() {
    this._timer = null;
    let win;
    try {
      win = this.contentWindow;
    } catch (e) {
      return;
    }
    if (!win || !win.document) {
      return;
    }
    const host = (win.location && win.location.hostname) || "";
    if (!/(^|\.)muse\.ai$/i.test(host)) {
      return;
    }
    const doc = win.document;
    if (!doc.body) {
      this.scheduleScan(700);
      return;
    }
    const probe = isProbePage(win);
    if (isAuthPage(win, doc)) {
      this.scheduleScan(probe ? 2500 : 8000);
      return;
    }
    if (doc.readyState === "loading") {
      this.scheduleScan(2000);
      return;
    }
    if (doc.hidden && !probe) {
      this.scheduleScan(2000);
      return;
    }
    // A1 isolation test: fetch hook disabled to rule it out of login failures.
    // installQuotaHook(win);

    let name = "";
    let avatar = "";
    this.refreshIdentityCache(win, probe);
    this.refreshQuotaCache(win, probe);
    const cached = this._identity || {};
    const quota = this._directQuota || null;
    name = cached.name || "";
    avatar = cached.avatar || "";

    const payload = {
      v: 1,
      name: name || "",
      avatar: avatar || "",
      pct: quota && quota.pct >= 0 ? quota.pct : null,
      reset: quota ? quota.reset : "",
      extra: quota ? quota.extra : "",
      extraPct: quota && quota.extraPct >= 0 ? quota.extraPct : 0,
    };
    if (!payload.name && !payload.avatar && payload.pct === null && !payload.extra) {
      this.scheduleScan(probe ? 2500 : 4000);
      return;
    }

    const json = JSON.stringify(payload);
    const now = Date.now();
    if (json !== this._lastJson || !this._lastTitleAt || now - this._lastTitleAt > 12000) {
      this._lastJson = json;
      this._lastTitleAt = now;
      try {
        const encoded = win.btoa(unescape(encodeURIComponent(json)));
        const marker = "MUSESYNC:" + encoded;
        const oldTitle = doc.title || "";
        doc.title = marker;
        win.setTimeout(() => {
          try {
            if (win.document && win.document.title === marker) {
              win.document.title = oldTitle;
            }
          } catch (e) {
          }
        }, 150);
      } catch (e) {
      }
    }
    this.scheduleScan(probe ? 2500 : 8000);
  }
}
