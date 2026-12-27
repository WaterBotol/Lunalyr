// Lunalyr's listen-along relay. Made from relay/src by relay/scripts/bundle.mjs: change those, not this.

// 45cc02be1eda434b0143465a241f7b3c75bfb76803c46d95c235428e09bf750a

import { DurableObject } from "cloudflare:workers";

const listenPage = "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width, initial-scale=1, viewport-fit=cover\">\n<meta name=\"robots\" content=\"noindex\">\n<meta name=\"color-scheme\" content=\"light dark\">\n<title>Lunalyr Listen Along</title>\n<link rel=\"icon\" href=\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Crect width='32' height='32' rx='8' fill='%23231f3d'/%3E%3Cpath d='M19 6a11 11 0 1 0 7 19.5A9 9 0 0 1 19 6z' fill='%23c9c2ff'/%3E%3Crect x='9' y='19' width='12' height='2.4' rx='1.2' fill='%23ffd58a'/%3E%3C/svg%3E\">\n<style>\n:root {\n  --bg: #f6f4fb;\n  --surface: rgba(255, 255, 255, 0.78);\n  --surface-solid: #ffffff;\n  --border: rgba(35, 31, 61, 0.10);\n  --text: #1c1930;\n  --muted: #6a6585;\n  --faint: #a7a2bf;\n  --accent: #6c5ce7;\n  --accent-text: #ffffff;\n  --glow: #b4730b;\n  --line-on: #1c1930;\n  --warn-bg: #fff4dc;\n  --warn-text: #7a4b00;\n  --shadow: 0 10px 30px rgba(35, 31, 61, 0.10);\n  --backdrop-opacity: 0.30;\n}\n@media (prefers-color-scheme: dark) {\n  :root:not([data-theme=\"light\"]) {\n    --bg: #0f0d1a;\n    --surface: rgba(28, 25, 46, 0.72);\n    --surface-solid: #1c192e;\n    --border: rgba(255, 255, 255, 0.08);\n    --text: #f2f0fa;\n    --muted: #a39fbd;\n    --faint: #5d5878;\n    --accent: #a99dff;\n    --accent-text: #120f22;\n    --glow: #ffd58a;\n    --line-on: #ffffff;\n    --warn-bg: #3a2d12;\n    --warn-text: #ffd58a;\n    --shadow: 0 10px 30px rgba(0, 0, 0, 0.35);\n    --backdrop-opacity: 0.45;\n  }\n}\n:root[data-theme=\"dark\"] {\n  --bg: #0f0d1a;\n  --surface: rgba(28, 25, 46, 0.72);\n  --surface-solid: #1c192e;\n  --border: rgba(255, 255, 255, 0.08);\n  --text: #f2f0fa;\n  --muted: #a39fbd;\n  --faint: #5d5878;\n  --accent: #a99dff;\n  --accent-text: #120f22;\n  --glow: #ffd58a;\n  --line-on: #ffffff;\n  --warn-bg: #3a2d12;\n  --warn-text: #ffd58a;\n  --shadow: 0 10px 30px rgba(0, 0, 0, 0.35);\n  --backdrop-opacity: 0.45;\n}\n* { box-sizing: border-box; }\nhtml { -webkit-text-size-adjust: 100%; }\nbody {\n  margin: 0;\n  min-height: 100vh;\n  background: var(--bg);\n  color: var(--text);\n  font: 16px/1.45 -apple-system, BlinkMacSystemFont, \"SF Pro Text\", \"Segoe UI\", Roboto, \"Helvetica Neue\", Arial, sans-serif;\n  overflow-x: hidden;\n}\na { color: var(--accent); }\n[hidden] { display: none !important; }\n.pill.app-link { text-decoration: none; color: var(--text); }\n@media (max-width: 599px) { .app-link { display: none; } }\n.backdrop {\n  position: fixed; inset: -60px;\n  background-size: cover; background-position: center;\n  filter: blur(60px) saturate(1.4);\n  opacity: 0; transition: opacity 0.8s ease;\n  pointer-events: none; z-index: 0;\n}\n.backdrop.on { opacity: var(--backdrop-opacity); }\n.wrap {\n  position: relative; z-index: 1;\n  max-width: 1040px; margin: 0 auto;\n  padding: max(16px, env(safe-area-inset-top)) max(16px, env(safe-area-inset-right)) max(24px, env(safe-area-inset-bottom)) max(16px, env(safe-area-inset-left));\n}\n.top { display: flex; align-items: center; gap: 12px; margin-bottom: 16px; }\n.brand { display: flex; align-items: center; gap: 8px; font-weight: 650; letter-spacing: 0.01em; margin-right: auto; min-width: 0; }\n.brand svg { flex: none; }\n.pill {\n  display: inline-flex; align-items: center; gap: 6px;\n  font-size: 13px; font-weight: 600; color: var(--muted);\n  background: var(--surface); border: 1px solid var(--border);\n  padding: 4px 10px; border-radius: 999px; white-space: nowrap;\n}\n.pill i { width: 8px; height: 8px; border-radius: 50%; background: var(--faint); }\n.pill[data-s=\"live\"] i { background: #2fbf71; box-shadow: 0 0 0 3px rgba(47, 191, 113, 0.25); }\n.pill[data-s=\"paused\"] i { background: var(--glow); }\n.pill[data-s=\"reconnecting\"] i, .pill[data-s=\"connecting\"] i { background: var(--glow); animation: blink 1.2s infinite; }\n@keyframes blink { 50% { opacity: 0.3; } }\n.icon-btn {\n  flex: none; width: 36px; height: 36px; border-radius: 50%;\n  border: 1px solid var(--border); background: var(--surface); color: var(--text);\n  display: grid; place-items: center; cursor: pointer; font: inherit;\n}\n.grid { display: grid; gap: 16px; }\n@media (min-width: 880px) {\n  .grid { grid-template-columns: minmax(0, 380px) minmax(0, 1fr); align-items: start; }\n  .lyrics-card { position: sticky; top: 16px; }\n  .grid.no-lyrics { grid-template-columns: minmax(0, 480px); justify-content: center; }\n}\n/* A song without lyrics (none found, or the host doesn't share them): just the song. */\n.grid.no-lyrics .lyrics-card { display: none; }\n.card {\n  background: var(--surface); border: 1px solid var(--border); border-radius: 20px;\n  box-shadow: var(--shadow); padding: 16px;\n  -webkit-backdrop-filter: blur(20px); backdrop-filter: blur(20px);\n  min-width: 0;\n}\n.eyebrow { margin: 0 0 12px; font-size: 13px; font-weight: 600; color: var(--muted); text-transform: uppercase; letter-spacing: 0.06em; }\n.now { display: grid; grid-template-columns: 96px minmax(0, 1fr); gap: 14px; align-items: center; }\n@media (min-width: 880px) { .now { grid-template-columns: 1fr; } }\n.cover {\n  width: 100%; aspect-ratio: 1; border-radius: 14px; overflow: hidden;\n  background: linear-gradient(135deg, #6c5ce7, #231f3d 70%);\n  display: grid; place-items: center;\n}\n.cover img { width: 100%; height: 100%; object-fit: cover; display: block; }\n.meta { min-width: 0; }\n.meta h1 { margin: 0; font-size: 20px; line-height: 1.25; overflow-wrap: anywhere; }\n.meta p { margin: 2px 0 0; color: var(--muted); overflow-wrap: anywhere; }\n.meta .album { font-size: 14px; color: var(--faint); }\n.progress { margin-top: 14px; }\n.bar { height: 4px; border-radius: 2px; background: var(--border); overflow: hidden; }\n.bar span { display: block; height: 100%; width: 0; background: var(--accent); }\n.times { display: flex; justify-content: space-between; font-size: 12px; color: var(--muted); margin-top: 4px; font-variant-numeric: tabular-nums; }\n.listen { margin-top: 16px; }\n.primary {\n  width: 100%; min-height: 48px; border: 0; border-radius: 14px; cursor: pointer;\n  background: var(--accent); color: var(--accent-text);\n  font-family: inherit; font-size: 16px; font-weight: 650; line-height: 1;\n  display: flex; align-items: center; justify-content: center; gap: 8px;\n}\n.primary:disabled { opacity: 0.6; cursor: default; }\n.primary.on { opacity: 1; background: transparent; color: var(--accent); border: 1px solid var(--border); }\n.primary.on svg { display: none; }\n.embed { margin-top: 12px; border-radius: 12px; overflow: hidden; min-height: 152px; }\n.embed iframe { display: block; width: 100%; border: 0; }\n.embed.apple { min-height: 175px; }\n.note { margin: 10px 0 0; font-size: 13px; color: var(--muted); }\n.warn { background: var(--warn-bg); color: var(--warn-text); padding: 8px 10px; border-radius: 10px; }\n.alt { margin-top: 12px; display: flex; flex-wrap: wrap; gap: 8px; align-items: center; font-size: 13px; color: var(--muted); }\n.alt a {\n  text-decoration: none; font-weight: 600; font-size: 13px;\n  padding: 6px 10px; border-radius: 999px; border: 1px solid var(--border); background: var(--surface-solid);\n}\n.lyrics-card { padding: 0; overflow: hidden; }\n.lyrics-head { display: flex; justify-content: space-between; align-items: baseline; padding: 16px 16px 0; }\n.lyrics-head .eyebrow { margin: 0; }\n.lyrics-box {\n  position: relative; height: 56vh; min-height: 280px; overflow-y: auto; padding: 24px 16px 40vh;\n  -webkit-mask-image: linear-gradient(to bottom, transparent 0, #000 40px, #000 calc(100% - 60px), transparent 100%);\n  mask-image: linear-gradient(to bottom, transparent 0, #000 40px, #000 calc(100% - 60px), transparent 100%);\n  scrollbar-width: none;\n}\n@media (min-width: 880px) { .lyrics-box { height: calc(100vh - 140px); } }\n.lyrics-box::-webkit-scrollbar { display: none; }\n.lyrics { list-style: none; margin: 0; padding: 0; }\n.lyrics li {\n  font-size: 22px; line-height: 1.3; font-weight: 700; color: var(--faint);\n  padding: 7px 0; overflow-wrap: anywhere;\n  transition: color 0.25s ease, transform 0.25s ease, opacity 0.25s ease;\n  transform-origin: left center;\n}\n.lyrics li.past { opacity: 0.55; }\n.lyrics li.on { color: var(--line-on); transform: scale(1.04); }\n.lyrics li.on::before { content: \"\"; display: inline-block; width: 6px; height: 6px; border-radius: 50%; background: var(--glow); margin: 0 10px 0.2em 0; vertical-align: middle; }\n@media (min-width: 880px) { .lyrics li { font-size: 28px; } }\n.empty { padding: 32px 16px; color: var(--muted); text-align: center; }\n.notice { text-align: center; padding: 28px 16px; margin-bottom: 16px; }\n.notice h2 { margin: 0 0 6px; font-size: 20px; }\n.notice p { margin: 0; color: var(--muted); }\nfooter { margin-top: 20px; text-align: center; font-size: 12px; color: var(--faint); }\n</style>\n</head>\n<body>\n<div class=\"backdrop\" id=\"backdrop\"></div>\n<div class=\"wrap\">\n  <header class=\"top\">\n    <div class=\"brand\">\n      <svg width=\"28\" height=\"28\" viewBox=\"0 0 32 32\" aria-hidden=\"true\"><rect width=\"32\" height=\"32\" rx=\"8\" fill=\"#231f3d\"/><path d=\"M19 6a11 11 0 1 0 7 19.5A9 9 0 0 1 19 6z\" fill=\"#c9c2ff\"/><rect x=\"9\" y=\"19\" width=\"12\" height=\"2.4\" rx=\"1.2\" fill=\"#ffd58a\"/></svg>\n      <span>Lunalyr</span>\n    </div>\n    <span class=\"pill\" id=\"pill\" data-s=\"connecting\" role=\"status\"><i></i><span id=\"pillText\">Connecting</span></span>\n    <a class=\"pill app-link\" id=\"appLink\" hidden title=\"Listen along in the Lunalyr Mac app\">Open in Lunalyr</a>\n    <button class=\"icon-btn\" id=\"themeBtn\" type=\"button\" aria-label=\"Theme: automatic\" title=\"Theme: automatic\">\n      <svg width=\"18\" height=\"18\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"/><path d=\"M12 4a8 8 0 0 1 0 16z\" fill=\"currentColor\"/></svg>\n    </button>\n  </header>\n\n  <section class=\"card notice\" id=\"notice\" hidden>\n    <h2 id=\"noticeTitle\"></h2>\n    <p id=\"noticeText\"></p>\n  </section>\n\n  <div class=\"grid\" id=\"main\">\n    <section class=\"card\">\n      <p class=\"eyebrow\" id=\"hostLine\">Listen along</p>\n      <div class=\"now\">\n        <div class=\"cover\" id=\"cover\">\n          <svg width=\"40%\" viewBox=\"0 0 32 32\" aria-hidden=\"true\"><path d=\"M19 6a11 11 0 1 0 7 19.5A9 9 0 0 1 19 6z\" fill=\"rgba(255,255,255,0.55)\"/></svg>\n        </div>\n        <div class=\"meta\">\n          <h1 id=\"title\">Connecting…</h1>\n          <p id=\"artist\"></p>\n          <p class=\"album\" id=\"album\"></p>\n        </div>\n      </div>\n      <div class=\"progress\" id=\"progress\" hidden>\n        <div class=\"bar\"><span id=\"barFill\"></span></div>\n        <div class=\"times\"><span id=\"tNow\">0:00</span><span id=\"tDur\">0:00</span></div>\n      </div>\n\n      <div class=\"listen\" id=\"listen\">\n        <button class=\"primary\" id=\"startBtn\" type=\"button\">\n          <svg width=\"18\" height=\"18\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M8 5v14l11-7z\" fill=\"currentColor\"/></svg>\n          <span id=\"startText\">Start listening</span>\n        </button>\n        <div class=\"embed\" id=\"embedWrap\" hidden><div id=\"embed\"></div></div>\n        <div class=\"embed apple\" id=\"appleWrap\" hidden></div>\n        <p class=\"note warn\" id=\"embedMsg\" hidden></p>\n        <p class=\"note\">Music plays through Spotify’s player. Full songs need you to be logged in to Spotify in this browser; otherwise you’ll hear 30-second previews.</p>\n        <div class=\"alt\" id=\"alt\" hidden>\n          <span>Or open it in</span>\n          <a id=\"spLink\" target=\"_blank\" rel=\"noopener noreferrer\" hidden>Spotify</a>\n          <a id=\"amLink\" target=\"_blank\" rel=\"noopener noreferrer\" hidden>Apple Music</a>\n          <a id=\"ytLink\" target=\"_blank\" rel=\"noopener noreferrer\" hidden>YouTube Music</a>\n          <a id=\"slLink\" target=\"_blank\" rel=\"noopener noreferrer\" hidden>Other apps (song.link)</a>\n        </div>\n      </div>\n    </section>\n\n    <section class=\"card lyrics-card\">\n      <div class=\"lyrics-head\"><p class=\"eyebrow\">Lyrics</p></div>\n      <div class=\"lyrics-box\" id=\"lyricsBox\">\n        <ol class=\"lyrics\" id=\"lyrics\"></ol>\n        <p class=\"empty\" id=\"noLyrics\">Lyrics appear here when the host’s song has synced lyrics.</p>\n      </div>\n    </section>\n  </div>\n\n  <footer>Shared from Lunalyr. Nothing is stored about you; the room disappears when the host stops sharing.</footer>\n</div>\n\n<script>\n(() => {\n  \"use strict\";\n  const $ = (id) => document.getElementById(id);\n  const match = location.pathname.match(/^\\/listen\\/([a-z0-9]{10})\\/?$/);\n  const room = match ? match[1] : null;\n  if (room) { $(\"appLink\").href = \"lunalyr://join/\" + room; $(\"appLink\").hidden = false; }\n\n  // ---- theme ---------------------------------------------------------------\n  const themes = [\"auto\", \"light\", \"dark\"];\n  let theme = \"auto\";\n  try { theme = localStorage.getItem(\"lunalyr-theme\") || \"auto\"; } catch (e) {}\n  function applyTheme() {\n    if (theme === \"auto\") delete document.documentElement.dataset.theme;\n    else document.documentElement.dataset.theme = theme;\n    const label = \"Theme: \" + (theme === \"auto\" ? \"automatic\" : theme);\n    $(\"themeBtn\").setAttribute(\"aria-label\", label);\n    $(\"themeBtn\").title = label;\n  }\n  $(\"themeBtn\").addEventListener(\"click\", () => {\n    theme = themes[(themes.indexOf(theme) + 1) % themes.length];\n    try { localStorage.setItem(\"lunalyr-theme\", theme); } catch (e) {}\n    applyTheme();\n  });\n  applyTheme();\n\n  // ---- state ---------------------------------------------------------------\n  let state = null;          // last state message\n  let base = null;           // { pos, at, playing }: host position at local time `at`\n  let trackKey = null;       // title + artist of the current track\n  let lyrics = [];\n  let info = {};             // per track: spotifyId, appleId, links\n  let ws = null;\n  let retry = 0;\n  let retryTimer = null;\n  let finished = false;\n  let gotState = false;\n\n  const clock = () => performance.now() / 1000;\n  function hostPos() {\n    if (!base) return 0;\n    let p = base.pos + (base.playing ? clock() - base.at : 0);\n    const d = state && state.track && Number(state.track.duration);\n    if (d > 0) p = Math.min(p, d);\n    return Math.max(0, p);\n  }\n  function fmt(s) {\n    s = Math.max(0, Math.floor(s || 0));\n    return Math.floor(s / 60) + \":\" + String(s % 60).padStart(2, \"0\");\n  }\n  function setStatus(s) {\n    const labels = { connecting: \"Connecting\", reconnecting: \"Reconnecting\", waiting: \"Waiting for host\", live: \"Live\", paused: \"Paused\", idle: \"Nothing playing\", full: \"Room full\", ended: \"Ended\" };\n    $(\"pill\").dataset.s = s;\n    $(\"pillText\").textContent = labels[s] || s;\n  }\n  function liveStatus() {\n    if (!state) return \"waiting\";\n    if (!state.track) return \"idle\";\n    return state.playing ? \"live\" : \"paused\";\n  }\n  function showNotice(title, text) {\n    $(\"noticeTitle\").textContent = title;\n    $(\"noticeText\").textContent = text;\n    $(\"notice\").hidden = false;\n  }\n\n  // ---- connection ----------------------------------------------------------\n  function connect() {\n    if (finished || !room) return;\n    clearTimeout(retryTimer);\n    setStatus(retry === 0 && !gotState ? \"connecting\" : \"reconnecting\");\n    const proto = location.protocol === \"https:\" ? \"wss:\" : \"ws:\";\n    const socket = new WebSocket(proto + \"//\" + location.host + \"/rooms/\" + room + \"/listen\");\n    ws = socket;\n    socket.onopen = () => {\n      retry = 0;\n      $(\"notice\").hidden = true;\n      setStatus(liveStatus());\n      if (!state) $(\"title\").textContent = \"Waiting for the host…\";\n    };\n    socket.onmessage = (ev) => {\n      let msg;\n      try { msg = JSON.parse(ev.data); } catch (e) { return; }\n      if (!msg || typeof msg !== \"object\") return;\n      if (msg.type === \"state\") applyState(msg);\n      else if (msg.type === \"ended\") finish(\"ended\");\n    };\n    socket.onclose = (ev) => {\n      if (ws !== socket || finished) return;\n      ws = null;\n      if (ev.code === 4404) return finish(gotState ? \"ended\" : \"unknown\");\n      if (ev.code === 1000 && ev.reason === \"ended\") return finish(\"ended\");\n      if (ev.code === 4429) {\n        setStatus(\"full\");\n        showNotice(\"This room is full\", \"Up to 50 people can listen along at once. Trying again shortly…\");\n        retryTimer = setTimeout(connect, 30000);\n        return;\n      }\n      setStatus(\"reconnecting\");\n      const delay = Math.min(15000, 1000 * Math.pow(2, retry++));\n      retryTimer = setTimeout(connect, delay);\n    };\n  }\n  function reconnectNow() {\n    if (!finished && !ws && document.visibilityState === \"visible\") { retry = 0; connect(); }\n  }\n  window.addEventListener(\"online\", reconnectNow);\n  document.addEventListener(\"visibilitychange\", reconnectNow);\n\n  function finish(kind) {\n    finished = true;\n    clearTimeout(retryTimer);\n    if (ws) { try { ws.close(); } catch (e) {} ws = null; }\n    setStatus(\"ended\");\n    if (kind === \"unknown\") {\n      showNotice(\"This listen-along isn’t active\", \"The link may be incomplete, or the host stopped sharing a while ago.\");\n      $(\"main\").hidden = true;\n    } else {\n      showNotice(\"The listen-along has ended\", \"The host stopped sharing. Thanks for listening!\");\n    }\n    if (base) base.playing = false;\n    pauseEmbed();\n  }\n\n  // ---- state handling ------------------------------------------------------\n  function keyOf(t) { return t ? JSON.stringify([t.title || \"\", t.artist || \"\"]) : null; }\n\n  function applyState(msg) {\n    gotState = true;\n    const t = msg.track && typeof msg.track === \"object\" ? msg.track : null;\n    const key = keyOf(t);\n    const changed = key !== trackKey;\n    state = msg;\n    const playing = !!msg.playing && !!t;\n    // The relay's age counts only while the host plays: a paused state\n    // held for minutes is still at its position.\n    base = { pos: (Number(msg.position) || 0) + (playing ? (Number(msg.age) || 0) / 1000 : 0), at: clock(), playing: playing };\n\n    if (Array.isArray(msg.lyrics)) setLyrics(msg.lyrics);\n    else if (changed) setLyrics([]);\n\n    if (changed) { trackKey = key; showTrack(t); }\n    else if (t && validSpotifyId(t.spotifyId) && !info.spotifyId) { info.spotifyId = t.spotifyId; resolveLinks(t, key); }\n\n    const name = msg.host && typeof msg.host.name === \"string\" ? msg.host.name.trim() : \"\";\n    $(\"hostLine\").textContent = name ? \"Listening along with \" + name : \"Listen along\";\n    setStatus(liveStatus());\n    render();\n    syncEmbed();\n  }\n\n  function showTrack(t) {\n    $(\"progress\").hidden = !t;\n    setCover(null);\n    $(\"alt\").hidden = true;\n    for (const id of [\"spLink\", \"amLink\", \"ytLink\", \"slLink\"]) $(id).hidden = true;\n    $(\"embedMsg\").hidden = true;\n    if (!t) {\n      info = {};\n      $(\"title\").textContent = \"Nothing playing right now\";\n      $(\"artist\").textContent = \"The music will appear here when the host plays something.\";\n      $(\"album\").textContent = \"\";\n      document.title = \"Lunalyr Listen Along\";\n      return;\n    }\n    info = {\n      spotifyId: validSpotifyId(t.spotifyId) ? t.spotifyId : null,\n      appleId: validAppleId(t.appleId),\n    };\n    $(\"title\").textContent = t.title || \"Unknown title\";\n    $(\"artist\").textContent = t.artist || \"\";\n    $(\"album\").textContent = t.album || \"\";\n    document.title = (t.title || \"Listen along\") + (t.artist ? \" · \" + t.artist : \"\") + \" · Lunalyr\";\n    resolveTrack(t, trackKey);\n  }\n\n  function setCover(url) {\n    const box = $(\"cover\");\n    const bd = $(\"backdrop\");\n    if (!url) {\n      box.querySelectorAll(\"img\").forEach((n) => n.remove());\n      box.firstElementChild && (box.firstElementChild.style.display = \"\");\n      bd.classList.remove(\"on\");\n      return;\n    }\n    const img = new Image();\n    img.alt = \"\";\n    img.referrerPolicy = \"no-referrer\";\n    img.onload = () => {\n      box.querySelectorAll(\"img\").forEach((n) => n.remove());\n      const ph = box.querySelector(\"svg\");\n      if (ph) ph.style.display = \"none\";\n      box.appendChild(img);\n      bd.style.backgroundImage = \"url(\\\"\" + url.replace(/[\"\\\\]/g, \"\") + \"\\\")\";\n      bd.classList.add(\"on\");\n    };\n    img.src = url;\n  }\n\n  async function getJSON(url) {\n    const res = await fetch(url, { referrerPolicy: \"no-referrer\" });\n    if (!res.ok) throw new Error(\"HTTP \" + res.status);\n    return res.json();\n  }\n  const httpsURL = (u) => (typeof u === \"string\" && /^https:\\/\\//.test(u) ? u : null);\n  const validSpotifyId = (id) => typeof id === \"string\" && /^[A-Za-z0-9]{22}$/.test(id);\n  const validAppleId = (id) => {\n    const n = Number(id);\n    return Number.isSafeInteger(n) && n > 0 ? n : null;\n  };\n  // The visitor's Apple storefront, from their browser's region (\"en-AU\" -> \"au\").\n  const storefront = (() => {\n    const m = String(navigator.language || \"\").match(/-([A-Za-z]{2})\\b/);\n    return m ? m[1].toLowerCase() : \"us\";\n  })();\n  const norm = (s) => String(s || \"\").toLowerCase().replace(/\\s*[\\(\\[].*?[\\)\\]]\\s*/g, \" \").replace(/[^\\p{L}\\p{N}]+/gu, \" \").trim();\n\n  // Cover and Apple ID from iTunes (lookup by ID, else search), then links.\n  async function resolveTrack(t, key) {\n    let art = null;\n    try {\n      const url = info.appleId\n        ? \"https://itunes.apple.com/lookup?country=\" + storefront + \"&id=\" + encodeURIComponent(info.appleId)\n        : \"https://itunes.apple.com/search?country=\" + storefront + \"&entity=song&limit=10&term=\" + encodeURIComponent((t.artist || \"\") + \" \" + (t.title || \"\"));\n      const data = await getJSON(url);\n      const results = (data.results || []).filter((r) => r.kind === \"song\" || r.wrapperType === \"track\");\n      const want = norm(t.title), wantArtist = norm(t.artist);\n      const hit = info.appleId ? results[0]\n        : results.find((r) => norm(r.trackName) === want && norm(r.artistName).includes(wantArtist.split(\" \")[0] || \"\"))\n          || results.find((r) => norm(r.trackName) === want) || null;\n      if (hit) {\n        if (!info.appleId) info.appleId = validAppleId(hit.trackId);\n        info.appleURL = httpsURL(hit.trackViewUrl);\n        if (httpsURL(hit.artworkUrl100)) art = hit.artworkUrl100.replace(/\\/\\d+x\\d+(bb)?\\.(jpg|png|webp)$/, \"/600x600bb.jpg\");\n      }\n    } catch (e) { /* offline or blocked; keep the placeholder */ }\n    if (key !== trackKey) return;\n    if (art) setCover(art);\n    await resolveLinks(t, key);\n  }\n\n  // Links to other services. song.link's API no longer answers keyless\n  // requests, so it is not asked; its web pages (built from an ID) still work.\n  async function resolveLinks(t, key) {\n    if (key !== trackKey) return;\n    info.linksTried = true;\n    showLinks(t);\n    syncEmbed();\n  }\n\n  function showLinks(t) {\n    const q = encodeURIComponent(((t.artist || \"\") + \" \" + (t.title || \"\")).trim());\n    const sp = info.spotifyId ? \"https://open.spotify.com/track/\" + info.spotifyId : \"https://open.spotify.com/search/\" + q;\n    const am = info.appleURL || (info.appleId ? \"https://music.apple.com/\" + storefront + \"/song/\" + info.appleId\n                                              : \"https://music.apple.com/\" + storefront + \"/search?term=\" + q);\n    const yt = \"https://music.youtube.com/search?q=\" + q;\n    const sl = info.spotifyId ? \"https://song.link/s/\" + info.spotifyId : info.appleId ? \"https://song.link/i/\" + info.appleId : null;\n    const set = (id, url) => { const a = $(id); if (url) { a.href = url; a.hidden = false; } else a.hidden = true; };\n    set(\"spLink\", sp); set(\"amLink\", am); set(\"ytLink\", yt); set(\"slLink\", sl);\n    $(\"alt\").hidden = false;\n    if (started) noteMissingSpotify();\n  }\n\n  // Without a Spotify ID the Spotify player can't follow: Apple Music's\n  // own embed (a preview without sign-in) when the song has an Apple ID.\n  function noteMissingSpotify() {\n    if (!(state && state.track) || info.spotifyId) return;\n    if (info.appleId) {\n      embedMessage(\"This song is playing from Apple Music. Apple’s player below can’t follow the host’s position; open the song in Apple Music to hear all of it.\");\n    } else if (info.linksTried) {\n      embedMessage(\"This song couldn’t be found on Spotify from here. Try one of the links below.\");\n    }\n  }\n\n  let appleShown = null;\n  function syncAppleEmbed() {\n    const t = state && state.track;\n    const id = started && !finished && t && !info.spotifyId ? info.appleId : null;\n    if (id === appleShown) return;\n    appleShown = id;\n    const wrap = $(\"appleWrap\");\n    wrap.textContent = \"\";\n    wrap.hidden = !id;\n    // One player at a time: Spotify's box (empty or paused) steps aside.\n    if (started) $(\"embedWrap\").hidden = !!id;\n    if (!id) return;\n    $(\"startText\").textContent = \"Listening along\";\n    $(\"startBtn\").classList.add(\"on\");\n    const frame = document.createElement(\"iframe\");\n    frame.title = \"Apple Music\";\n    frame.height = \"175\";\n    frame.allow = \"encrypted-media; clipboard-write\";\n    frame.setAttribute(\"sandbox\", \"allow-forms allow-popups allow-same-origin allow-scripts allow-storage-access-by-user-activation allow-top-navigation-by-user-activation\");\n    frame.referrerPolicy = \"no-referrer\";\n    frame.src = \"https://embed.music.apple.com/\" + storefront + \"/song/\" + encodeURIComponent(String(id));\n    wrap.appendChild(frame);\n  }\n\n  // ---- lyrics --------------------------------------------------------------\n  let currentLine = -2;\n  let userScrollUntil = 0;\n  function setLyrics(list) {\n    lyrics = list\n      .filter((l) => l && Number.isFinite(Number(l.start)))\n      .map((l) => ({ start: Number(l.start), end: Number.isFinite(Number(l.end)) ? Number(l.end) : null, text: String(l.text || \"\") }))\n      .sort((a, b) => a.start - b.start);\n    // Timing without any words (lyric sharing off) has nothing to show.\n    if (!lyrics.some((l) => l.text.trim())) lyrics = [];\n    const ol = $(\"lyrics\");\n    ol.textContent = \"\";\n    lyrics.forEach((l, i) => {\n      const li = document.createElement(\"li\");\n      li.textContent = l.text.trim() || \"♪\";\n      if (!l.end) l.end = i + 1 < lyrics.length ? lyrics[i + 1].start : l.start + 6;\n      ol.appendChild(li);\n    });\n    $(\"noLyrics\").hidden = lyrics.length > 0;\n    $(\"main\").classList.toggle(\"no-lyrics\", lyrics.length === 0 && !!(state && state.track));\n    $(\"noLyrics\").textContent = state && state.track ? \"No synced lyrics for this song.\" : \"Lyrics appear here when the host plays a song with synced lyrics.\";\n    currentLine = -2;\n    $(\"lyricsBox\").scrollTop = 0;\n  }\n  [\"wheel\", \"touchmove\"].forEach((ev) => $(\"lyricsBox\").addEventListener(ev, () => { userScrollUntil = clock() + 4; }, { passive: true }));\n\n  function render() {\n    const t = state && state.track;\n    const pos = hostPos();\n    if (t) {\n      const d = Number(t.duration) || 0;\n      $(\"tNow\").textContent = fmt(pos);\n      $(\"tDur\").textContent = d ? fmt(d) : \"–:––\";\n      $(\"barFill\").style.width = d ? Math.min(100, (pos / d) * 100) + \"%\" : \"0%\";\n    }\n    // The current line: the last one that has started; between lines, none.\n    let idx = -1, upcoming = 0;\n    for (let i = 0; i < lyrics.length; i++) {\n      if (lyrics[i].start <= pos) { upcoming = i + 1; if (pos < lyrics[i].end) idx = i; } else break;\n    }\n    if (idx === currentLine) return;\n    currentLine = idx;\n    const items = $(\"lyrics\").children;\n    for (let i = 0; i < items.length; i++) {\n      items[i].classList.toggle(\"on\", i === idx);\n      items[i].classList.toggle(\"past\", i < upcoming && i !== idx);\n    }\n    const focus = items[idx >= 0 ? idx : Math.min(upcoming, items.length - 1)];\n    if (focus && clock() > userScrollUntil) {\n      const box = $(\"lyricsBox\");\n      box.scrollTo({ top: focus.offsetTop - box.clientHeight * 0.35, behavior: \"smooth\" });\n    }\n  }\n  setInterval(render, 200);\n\n  // ---- Spotify embed -------------------------------------------------------\n  let started = false;\n  let api = null;\n  let controller = null;\n  let embedReady = false;\n  let loadedUri = null;\n  let pb = null;             // last playback_update: { pos, dur, paused, buffering, at }\n  let lastToggle = -99, lastSeek = -99, lastKick = -99;\n  let previewNoted = false;\n  let previewEnded = false;  // a 30 s preview played out; don't restart it over and over\n\n  function embedMessage(text) {\n    $(\"embedMsg\").textContent = text;\n    $(\"embedMsg\").hidden = !text;\n  }\n\n  $(\"startBtn\").addEventListener(\"click\", () => {\n    started = true;\n    $(\"startBtn\").disabled = true;\n    $(\"startText\").textContent = \"Loading Spotify…\";\n    $(\"embedWrap\").hidden = false;\n    noteMissingSpotify();\n    syncAppleEmbed();\n    if (document.getElementById(\"spotify-iframe-api\")) return;\n    window.onSpotifyIframeApiReady = (IFrameAPI) => { api = IFrameAPI; syncEmbed(); };\n    const s = document.createElement(\"script\");\n    s.id = \"spotify-iframe-api\";\n    s.src = \"https://open.spotify.com/embed/iframe-api/v1\";\n    s.async = true;\n    s.onerror = () => {\n      $(\"startText\").textContent = \"Spotify unavailable\";\n      embedMessage(\"Spotify’s player couldn’t load. A content blocker or network filter may be stopping it.\");\n    };\n    document.body.appendChild(s);\n    setTimeout(() => {\n      if (!embedReady && !(state && state.track && !info.spotifyId)) {\n        embedMessage(\"Spotify’s player is taking a while. A content blocker may be stopping it; the links below still work.\");\n        $(\"alt\").hidden = false;\n      }\n    }, 15000);\n  });\n\n  function createController(id) {\n    const uri = \"spotify:track:\" + id;\n    loadedUri = uri;\n    api.createController($(\"embed\"), { uri: uri, width: \"100%\", height: 152 }, (c) => {\n      controller = c;\n      c.addListener(\"ready\", () => {\n        embedReady = true;\n        $(\"startText\").textContent = \"Listening along\";\n        $(\"startBtn\").classList.add(\"on\");\n        syncEmbed();\n      });\n      c.addListener(\"playback_update\", (e) => {\n        const d = (e && e.data) || {};\n        pb = {\n          pos: (Number(d.position) || 0) / 1000,\n          dur: (Number(d.duration) || 0) / 1000,\n          paused: !!d.isPaused,\n          buffering: !!d.isBuffering,\n          at: clock(),\n        };\n        syncEmbed();\n      });\n    });\n  }\n\n  function pauseEmbed() {\n    if (controller && embedReady && pb && !pb.paused) { try { controller.togglePlay(); } catch (e) {} lastToggle = clock(); }\n  }\n\n  // Keep the embed on the host's track, playing state and position.\n  function syncEmbed() {\n    syncAppleEmbed();\n    if (!started || !api) return;\n    const t = state && state.track;\n    const id = info.spotifyId;\n    if (!controller) { if (t && id && !finished) createController(id); return; }\n    if (!embedReady) return;\n    const now = clock();\n    const want = !!(base && base.playing) && !finished;\n    if (!t || !id) { if (pb && !pb.paused && now - lastToggle > 2) pauseEmbed(); return; }\n\n    const uri = \"spotify:track:\" + id;\n    if (uri !== loadedUri) {\n      loadedUri = uri;\n      pb = null;\n      previewNoted = false;\n      previewEnded = false;\n      lastKick = now;\n      controller.loadUri(uri, false, Math.floor(hostPos()));\n      if (want) controller.play();\n      return;\n    }\n    if (!pb) {\n      // Nothing heard from the player since loading: give it a nudge.\n      if (want && now - lastKick > 4) { lastKick = now; controller.play(); }\n      return;\n    }\n\n    const hostDur = Number(t.duration) || 0;\n    const preview = pb.dur > 0 && pb.dur < 31 && hostDur > 45;\n    if (preview && !previewNoted) {\n      previewNoted = true;\n      embedMessage(\"You’re hearing a 30-second preview. Log in at open.spotify.com in this browser, then reload this page, for the full song in time with the host.\");\n    } else if (!preview && previewNoted) {\n      previewNoted = false;\n      embedMessage(\"\");\n    }\n\n    if (preview && pb.pos >= pb.dur - 1) previewEnded = true;\n    if (want === pb.paused) {\n      if (want && preview && previewEnded) return;\n      if (now - lastToggle > 2.5) { lastToggle = now; controller.togglePlay(); }\n      return;\n    }\n    if (preview || pb.buffering) return;\n    const embedPos = pb.pos + (pb.paused ? 0 : now - pb.at);\n    const target = hostPos();\n    if (Math.abs(embedPos - target) > 2 && now - lastSeek > 3) {\n      lastSeek = now;\n      controller.seek(Math.max(0, target));\n    }\n  }\n  setInterval(syncEmbed, 1000);\n\n  // ---- start ---------------------------------------------------------------\n  if (!room) {\n    finish(\"unknown\");\n  } else {\n    connect();\n  }\n})();\n</script>\n</body>\n</html>\n";

// One Durable Object per listen-along room, using the WebSocket Hibernation
// API so an idle room costs no duration. See PROTOCOL.md.
//
// Storage holds only what a room needs while it lives: the host key and the
// latest state (so a listener who joins after the object was evicted from
// memory still gets it at once). Everything is deleted when the room ends.
// Nothing is logged.



const MAX_LISTENERS = 50;
const MAX_MESSAGE_BYTES = 64 * 1024;
const HOST_MESSAGES_PER_SECOND = 5;
const ROOM_EXPIRY_MS = 10 * 60 * 1000;
/** A seek smaller than this is not worth a storage write (matches the host's own 1.5 s rule). */
const PERSIST_POSITION_SLACK_S = 1.5;

const HOST_TAG = "host";
const LISTENER_TAG = "listener";
const OPEN = 1; // WebSocket.READY_STATE_OPEN

const CLOSE_UNKNOWN_ROOM = 4404;
const CLOSE_BAD_KEY = 4403;
const CLOSE_ROOM_FULL = 4429;
const CLOSE_REPLACED = 4000;
const CLOSE_LISTENER_SENT = 4400;

/** Accepts a WebSocket only to close it at once with an application close code. */
function rejectSocket(code , reason ) {
  const pair = new WebSocketPair();
  const server = pair[1];
  server.accept();
  server.close(code, reason);
  return new Response(null, { status: 101, webSocket: pair[0] });
}

const encoder = new TextEncoder();

function byteLength(message ) {
  if (typeof message !== "string") return message.byteLength;
  // Every UTF-16 unit is at most 3 UTF-8 bytes, and at least 1.
  if (message.length > MAX_MESSAGE_BYTES) return message.length;
  if (message.length * 3 <= MAX_MESSAGE_BYTES) return message.length;
  return encoder.encode(message).byteLength;
}

/** Constant-time string comparison (for the host key). */
function keysMatch(given , expected ) {
  const a = encoder.encode(given);
  const b = encoder.encode(expected);
  if (a.byteLength !== b.byteLength) {
    // Still do a comparison of equal cost so length mismatches take the same time.
    crypto.subtle.timingSafeEqual(b, b);
    return false;
  }
  return crypto.subtle.timingSafeEqual(a, b);
}

function trackIdentity(track ) {
  if (!track || typeof track !== "object") return null;
  const t = track ;
  return JSON.stringify([t.title ?? null, t.artist ?? null]);
}

function withAge(state , ageMs ) {
  return JSON.stringify({ ...state, age: Math.max(0, Math.round(ageMs)) });
}

function safeSend(ws , data ) {
  try {
    ws.send(data);
  } catch {
    // The socket is already closing; its close handler cleans up.
  }
}

function safeClose(ws , code , reason ) {
  try {
    ws.close(code, reason);
  } catch {
    // Already closed.
  }
}

class Room extends DurableObject {
  // `undefined` means "not loaded from storage yet" (fresh or after hibernation).
          meta ;
          cached ;
  /** The copy last written to storage; heartbeats that change nothing else are not written. */
          persisted ;
  /** Receive times of the host's recent messages, for the 5-per-second limit. */
          hostMessageTimes = [];

          async loadMeta() {
    if (this.meta === undefined) this.meta = (await this.ctx.storage.get      ("meta")) ?? null;
    return this.meta;
  }

          async loadCached() {
    if (this.cached === undefined) {
      this.cached = (await this.ctx.storage.get        ("cached")) ?? null;
      this.persisted = this.cached;
    }
    return this.cached;
  }

          openSockets(tag , except ) {
    return this.ctx.getWebSockets(tag).filter((ws) => ws !== except && ws.readyState === OPEN);
  }

          notifyListenerCount(except ) {
    const count = this.openSockets(LISTENER_TAG, except).length;
    const message = JSON.stringify({ type: "listeners", count });
    for (const host of this.openSockets(HOST_TAG, except)) safeSend(host, message);
  }

  async fetch(request ) {
    const url = new URL(request.url);
    switch (url.pathname) {
      case "/init":
        return this.init(request);
      case "/state":
        return this.getState();
      case "/host":
        return this.connectHost(url.searchParams.get("key") ?? "");
      case "/listen":
        return this.connectListener();
      default:
        return new Response("not found", { status: 404 });
    }
  }

          async init(request ) {
    if (await this.loadMeta()) return new Response("exists", { status: 409 });
    const { hostKey } = await request.json ();
    this.meta = { hostKey, createdAt: Date.now() };
    this.cached = null;
    this.persisted = null;
    await this.ctx.storage.put("meta", this.meta);
    // A room whose host never connects expires like one whose host left.
    await this.ctx.storage.setAlarm(Date.now() + ROOM_EXPIRY_MS);
    return new Response("created", { status: 201 });
  }

          async getState() {
    const headers = { "Content-Type": "application/json", "Cache-Control": "no-store" };
    if (!(await this.loadMeta())) {
      return new Response(JSON.stringify({ error: "unknown_room" }), { status: 404, headers });
    }
    const cached = await this.loadCached();
    if (!cached) return new Response(JSON.stringify({ error: "no_state" }), { status: 404, headers });
    return new Response(withAge(cached.state, Date.now() - cached.receivedAt), { headers });
  }

          async connectHost(key ) {
    const meta = await this.loadMeta();
    if (!meta) return rejectSocket(CLOSE_UNKNOWN_ROOM, "unknown room");
    if (!keysMatch(key, meta.hostKey)) return rejectSocket(CLOSE_BAD_KEY, "bad host key");

    const previous = this.openSockets(HOST_TAG);
    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1], [HOST_TAG]);
    for (const old of previous) safeClose(old, CLOSE_REPLACED, "replaced by a newer host connection");

    await this.ctx.storage.deleteAlarm();
    this.hostMessageTimes = [];
    safeSend(pair[1], JSON.stringify({ type: "listeners", count: this.openSockets(LISTENER_TAG).length }));
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

          async connectListener() {
    if (!(await this.loadMeta())) return rejectSocket(CLOSE_UNKNOWN_ROOM, "unknown room");
    if (this.openSockets(LISTENER_TAG).length >= MAX_LISTENERS) return rejectSocket(CLOSE_ROOM_FULL, "room full");

    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1], [LISTENER_TAG]);
    const cached = await this.loadCached();
    if (cached) safeSend(pair[1], withAge(cached.state, Date.now() - cached.receivedAt));
    this.notifyListenerCount();
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws , message ) {
    // Listeners have nothing to say. Each message would wake (and bill) this
    // object, so a listener that sends anything is disconnected at once.
    if (!this.ctx.getTags(ws).includes(HOST_TAG)) {
      safeClose(ws, CLOSE_LISTENER_SENT, "listeners may not send");
      this.notifyListenerCount(ws);
      return;
    }
    if (byteLength(message) > MAX_MESSAGE_BYTES) return;

    let parsed ;
    try {
      parsed = JSON.parse(typeof message === "string" ? message : new TextDecoder().decode(message));
    } catch {
      return;
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return;
    const type = (parsed ).type;

    if (type === "end") {
      await this.endRoom();
      return;
    }

    // At most 5 messages in any one-second window; the excess is dropped.
    const now = Date.now();
    this.hostMessageTimes = this.hostMessageTimes.filter((t) => now - t < 1000);
    if (this.hostMessageTimes.length >= HOST_MESSAGES_PER_SECOND) return;
    this.hostMessageTimes.push(now);

    if (type !== "state") return;
    if (!(await this.loadMeta())) return;
    await this.acceptState(parsed , now);
  }

          async acceptState(incoming , now ) {
    const live = { ...incoming };
    delete live.age;

    // Lyrics come only with a track's first state. Keep them for listeners who
    // join later, who only ever get the cached state.
    const previous = await this.loadCached();
    const merged = { ...live };
    if (
      !Array.isArray(merged.lyrics) &&
      previous &&
      Array.isArray(previous.state.lyrics) &&
      trackIdentity(merged.track) !== null &&
      trackIdentity(merged.track) === trackIdentity(previous.state.track)
    ) {
      merged.lyrics = previous.state.lyrics;
    }

    const next = { state: merged, receivedAt: now };
    this.cached = next;
    if (this.needsPersist(next)) {
      this.persisted = next;
      await this.ctx.storage.put("cached", next);
    }

    const forward = withAge(live, 0);
    for (const listener of this.openSockets(LISTENER_TAG)) safeSend(listener, forward);
  }

  /**
   * Writes are kept to real changes (track, play/pause, lyrics, a seek) so a
   * room's 10-second heartbeats don't spend the free plan's daily write quota.
   * A heartbeat is fully described by the last written state plus elapsed time.
   */
          needsPersist(next ) {
    const last = this.persisted;
    if (!last) return true;
    const strip = (s ) => JSON.stringify({ ...s, seq: null, position: null });
    if (strip(last.state) !== strip(next.state)) return true;
    const lastPos = Number(last.state.position) || 0;
    const nextPos = Number(next.state.position) || 0;
    const elapsed = last.state.playing === true ? (next.receivedAt - last.receivedAt) / 1000 : 0;
    return Math.abs(lastPos + elapsed - nextPos) > PERSIST_POSITION_SLACK_S;
  }

  async webSocketClose(ws , code , reason ) {
    // Complete the closing handshake (codes 1005/1006 can't be sent back).
    safeClose(ws, code === 1005 || code === 1006 ? 1000 : code, reason);
    await this.socketGone(ws);
  }

  async webSocketError(ws ) {
    await this.socketGone(ws);
  }

          async socketGone(ws ) {
    const tags = this.ctx.getTags(ws);
    if (tags.includes(LISTENER_TAG)) {
      this.notifyListenerCount(ws);
      return;
    }
    if (tags.includes(HOST_TAG)) {
      if (!(await this.loadMeta())) return;
      if (this.openSockets(HOST_TAG, ws).length === 0) {
        await this.ctx.storage.setAlarm(Date.now() + ROOM_EXPIRY_MS);
      }
    }
  }

  async alarm() {
    if (!(await this.loadMeta())) return;
    // The host came back in time; its connect cancelled the alarm, but be safe.
    if (this.openSockets(HOST_TAG).length > 0) return;
    await this.endRoom();
  }

          async endRoom() {
    const ended = JSON.stringify({ type: "ended" });
    for (const ws of this.ctx.getWebSockets()) {
      safeSend(ws, ended);
      safeClose(ws, 1000, "ended");
    }
    this.meta = null;
    this.cached = null;
    this.persisted = null;
    this.hostMessageTimes = [];
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
  }
}

// Lunalyr listen-along relay: HTTP routing in front of one Durable Object per
// room. The wire format is in PROTOCOL.md. Nothing here logs song data.






/** Room creations allowed per client per minute; must match wrangler.toml. */
const ROOMS_PER_MINUTE = 5;

/**
 * The rate-limit key for a client: its IPv4 address, or the /64 prefix of its
 * IPv6 address (one home or phone usually gets a whole /64, so keying on the
 * full address would be trivially sidestepped). The key is hashed so the
 * address itself never leaves this function; nothing is stored or logged.
 */
async function clientKey(request ) {
  const ip = (request.headers.get("CF-Connecting-IP") ?? "").trim().toLowerCase();
  const data = new TextEncoder().encode(`lunalyr-rooms:${ipPrefix(ip)}`);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
  return Array.from(digest.subarray(0, 16), (b) => b.toString(16).padStart(2, "0")).join("");
}

function ipPrefix(ip ) {
  if (!ip.includes(":")) return ip || "unknown";
  const halves = ip.split("::");
  if (halves.length > 2) return ip;
  const head = halves[0] ? halves[0].split(":") : [];
  const tail = halves.length === 2 && halves[1] ? halves[1].split(":") : [];
  // An embedded IPv4 tail (::ffff:1.2.3.4) takes two groups; it is past /64 anyway.
  const tailGroups = tail.reduce((n, g) => n + (g.includes(".") ? 2 : 1), 0);
  const zeros = halves.length === 2 ? Math.max(0, 8 - head.length - tailGroups) : 0;
  const groups = [...head, ...Array        (zeros).fill("0"), ...tail];
  return groups
    .slice(0, 4)
    .map((g) => g.replace(/^0+(?=.)/, ""))
    .join(":");
}

const ROOM_ID_PATTERN = /^[a-z0-9]{10}$/;
const ROOM_ALPHABET = "abcdefghijklmnopqrstuvwxyz0123456789";

/** 10 characters from [a-z0-9], uniformly distributed (rejection sampling). */
function newRoomId() {
  let id = "";
  while (id.length < 10) {
    const bytes = crypto.getRandomValues(new Uint8Array(16));
    for (const b of bytes) {
      // 252 = 36 * 7, so bytes below it map evenly onto the alphabet.
      if (b < 252 && id.length < 10) id += ROOM_ALPHABET[b % 36];
    }
  }
  return id;
}

/** 32 lowercase hex characters (128 random bits). */
function newHostKey() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, HEAD, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Access-Control-Max-Age": "86400",
};

function json(body , status = 200, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...extra },
  });
}

function isWebSocketUpgrade(request ) {
  return request.headers.get("Upgrade")?.toLowerCase() === "websocket";
}

// Content-Security-Policy for the listen page. Scripts and frames are not
// pinned to hosts: Spotify's iFrame API loads code from its CDN and uses eval,
// and pinning would break the player whenever Spotify changes that. The page
// itself never inserts song data as HTML.
const PAGE_CSP = ["base-uri 'none'", "form-action 'none'", "object-src 'none'"].join("; ");

async function createRoom(request , env ) {
  // Each room is a Durable Object write plus an alarm, so an unthrottled loop
  // could spend the free plan's daily quota and take the relay down for
  // everyone. The binding is approximate and per Cloudflare location, which is
  // enough to stop one client hammering it. If the binding itself fails, let
  // the request through rather than refusing every host.
  let allowed = true;
  try {
    allowed = (await env.ROOM_CREATE_LIMIT.limit({ key: await clientKey(request) })).success;
  } catch {
    allowed = true;
  }
  if (!allowed) return json({ error: "rate_limited" }, 429, { "Retry-After": "60" });

  // A collision among 36^10 ids is vanishingly unlikely, but retry anyway.
  for (let attempt = 0; attempt < 5; attempt++) {
    const room = newRoomId();
    const hostKey = newHostKey();
    const stub = env.ROOMS.get(env.ROOMS.idFromName(room));
    const res = await stub.fetch("https://room/init", {
      method: "POST",
      body: JSON.stringify({ hostKey }),
    });
    if (res.ok) return json({ room, hostKey });
    if (res.status !== 409) return json({ error: "create_failed" }, 500);
  }
  return json({ error: "create_failed" }, 500);
}

export default {
  async fetch(request , env ) {
    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method;

    if (path === "/health") return new Response("ok", { headers: { "Content-Type": "text/plain" } });

    if (path === "/rooms" || path === "/rooms/") {
      if (method !== "POST") return json({ error: "method_not_allowed" }, 405, { Allow: "POST" });
      return createRoom(request, env);
    }

    const roomMatch = path.match(/^\/rooms\/([^/]+)\/(host|listen|state)$/);
    if (roomMatch) {
      const [, room, kind] = roomMatch;
      const isState = kind === "state";
      const extra = isState ? CORS_HEADERS : {};

      if (isState && method === "OPTIONS") return new Response(null, { status: 204, headers: CORS_HEADERS });
      if (method !== "GET" && !(isState && method === "HEAD")) {
        return json({ error: "method_not_allowed" }, 405, { Allow: isState ? "GET, HEAD, OPTIONS" : "GET", ...extra });
      }
      if (!isState && !isWebSocketUpgrade(request)) {
        return json({ error: "websocket_required" }, 426, { Upgrade: "websocket" });
      }
      if (!ROOM_ID_PATTERN.test(room)) {
        return isState ? json({ error: "unknown_room" }, 404, extra) : rejectSocket(4404, "unknown room");
      }

      const stub = env.ROOMS.get(env.ROOMS.idFromName(room));
      const inner = new URL(`https://room/${kind}`);
      const key = url.searchParams.get("key");
      if (key !== null) inner.searchParams.set("key", key);
      const res = await stub.fetch(new Request(inner.toString(), request));
      if (!isState) return res;
      const headers = new Headers(res.headers);
      for (const [k, v] of Object.entries(CORS_HEADERS)) headers.set(k, v);
      return new Response(method === "HEAD" ? null : res.body, { status: res.status, headers });
    }

    const pageMatch = path.match(/^\/listen\/([^/]+)\/?$/);
    if (pageMatch && (method === "GET" || method === "HEAD")) {
      // The page reads the room id from its own URL and reports an unknown
      // room itself, so the same HTML is served for every id.
      return new Response(method === "HEAD" ? null : listenPage, {
        headers: {
          "Content-Type": "text/html; charset=utf-8",
          "Cache-Control": "no-cache",
          "Content-Security-Policy": PAGE_CSP,
          "Referrer-Policy": "no-referrer",
          "X-Content-Type-Options": "nosniff",
        },
      });
    }

    if (path === "/" && method === "GET") {
      return new Response("Lunalyr listen-along relay.\n", {
        headers: { "Content-Type": "text/plain; charset=utf-8" },
      });
    }

    return json({ error: "not_found" }, 404);
  },
} ;

export { Room };

