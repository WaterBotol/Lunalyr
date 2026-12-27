#!/usr/bin/env node
// Makes the relay Lunalyr can put on a Cloudflare account by itself (Settings,
// Set up listen along): the Worker as one plain JavaScript module with its web
// page inside, and what `wrangler.toml` says about it as JSON.
//
//   node relay/scripts/bundle.mjs           writes Sources/Resources/Relay
//   node relay/scripts/bundle.mjs --check   only says whether that is up to date
//
// Run it after any change to relay/src or wrangler.toml. It needs Node 22.13 or
// later and nothing else: the types are taken out by Node itself.

import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const relay = join(dirname(fileURLToPath(import.meta.url)), "..");
const out = join(relay, "..", "Sources", "Resources", "Relay");
const read = (path) => readFileSync(join(relay, path), "utf8");

const SOURCES = ["src/index.ts", "src/room.ts", "src/listen.html", "wrangler.toml"];

/** What the bundle was made from; Tests/Python/test_relay_bundle.py works it out the same way. */
const fingerprint = createHash("sha256")
  .update(SOURCES.map((path) => `${path}\n${read(path)}`).join("\n"))
  .digest("hex");

function fail(why) {
  console.error(why);
  process.exit(1);
}

/** Takes `line` out of `code`, where it must be exactly once. */
function without(code, line) {
  if (code.split(line).length !== 2) fail(`Expected once: ${line}`);
  return code.replace(line, "");
}

/** A module's JavaScript, its types and the space they left behind taken out. */
function plain(path) {
  return stripTypeScriptTypes(read(path), { mode: "strip" })
    .split("\n")
    .map((line) => line.replace(/(\S)[ \t]{2,}/g, (whole, last) => (/['"`]/.test(line) ? whole : `${last} `)).trimEnd())
    .join("\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

function worker() {
  let room = plain("src/room.ts");
  room = without(room, 'import { DurableObject } from "cloudflare:workers";');
  room = room.replace(/^export (const|function|class) /gm, "$1 ");

  let index = plain("src/index.ts");
  index = without(index, 'import { Room, rejectSocket } from "./room";');
  index = without(index, 'import listenPage from "./listen.html";');
  index = without(index, "export { Room };");
  index = index.replace(/^export (async function|const|function) /gm, "$1 ");

  const code = [
    "// Lunalyr's listen-along relay. Made from relay/src by relay/scripts/bundle.mjs: change those, not this.",
    `// ${fingerprint}`,
    'import { DurableObject } from "cloudflare:workers";',
    `const listenPage = ${JSON.stringify(read("src/listen.html"))};`,
    room,
    index,
    "export { Room };",
    "",
  ].join("\n\n");

  const imports = code.match(/^import .*$/gm) ?? [];
  if (imports.length !== 1) fail(`An import was left in: ${imports.join(" ")}`);
  if ((code.match(/^export default /gm) ?? []).length !== 1) fail("The Worker has no default export.");
  return code;
}

/** The few kinds of line wrangler.toml has: tables, lists of tables, and strings, numbers, booleans, lists of strings and one-line tables. */
function toml(text) {
  const root = {};
  let table = root;
  const value = (raw) => {
    const inline = raw.match(/^\{(.*)\}$/);
    if (inline) return Object.fromEntries(inline[1].split(",").map((pair) => pair.split("=").map((s) => s.trim())).map(([k, v]) => [k, value(v)]));
    return JSON.parse(raw);
  };
  for (const line of text.split("\n").map((l) => l.trim()).filter((l) => l && !l.startsWith("#"))) {
    const head = line.match(/^\[(\[)?([\w.]+)\]?\]$/);
    if (head) {
      const path = head[2].split(".");
      let at = root;
      for (const key of path.slice(0, -1)) at = at[key] ??= {};
      const last = path.at(-1);
      if (head[1]) (at[last] ??= []).push((table = {}));
      else table = at[last] ??= {};
      continue;
    }
    const pair = line.match(/^(\w+)\s*=\s*(.+)$/);
    if (!pair) fail(`wrangler.toml has a line this script does not know: ${line}`);
    table[pair[1]] = value(pair[2]);
  }
  return root;
}

function settings() {
  const config = toml(read("wrangler.toml"));
  const known = ["name", "main", "compatibility_date", "durable_objects", "migrations", "ratelimits", "observability"];
  const strange = Object.keys(config).filter((key) => !known.includes(key));
  if (strange.length) fail(`wrangler.toml has settings the app would leave out: ${strange.join(", ")}`);
  return {
    name: config.name,
    sources: fingerprint,
    // What goes with the upload as it is.
    metadata: {
      main_module: "ListenRelay.js",
      compatibility_date: config.compatibility_date,
      bindings: [
        ...config.durable_objects.bindings.map((b) => ({ type: "durable_object_namespace", name: b.name, class_name: b.class_name })),
        ...config.ratelimits.map((r) => ({ type: "ratelimit", name: r.name, namespace_id: r.namespace_id, simple: r.simple })),
      ],
      observability: config.observability,
    },
    // In order; the app sends the ones the account has not had yet.
    migrations: config.migrations.map(({ tag, ...step }) => ({ tag, step })),
  };
}

const files = { "ListenRelay.js": worker(), "ListenRelay.json": JSON.stringify(settings(), null, 2) + "\n" };
if (process.argv.includes("--check")) {
  for (const [name, text] of Object.entries(files)) {
    let there = "";
    try {
      there = readFileSync(join(out, name), "utf8");
    } catch {}
    if (there !== text) fail(`${name} is out of date: run node relay/scripts/bundle.mjs`);
  }
  console.log("The bundle matches relay/src.");
} else {
  mkdirSync(out, { recursive: true });
  for (const [name, text] of Object.entries(files)) writeFileSync(join(out, name), text);
  console.log(`Wrote ${Object.keys(files).join(" and ")}.`);
}
