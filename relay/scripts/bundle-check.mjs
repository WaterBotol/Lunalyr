#!/usr/bin/env node
// Runs the bundled relay (Sources/Resources/Relay/ListenRelay.js) against small
// stand-ins for the parts of the Workers runtime it uses: a room is made, a host
// sends a song, a listener gets it. `npm test` runs the sources in the real
// runtime; this is for the bundle, and needs nothing installed.
//
//   node relay/scripts/bundle-check.mjs

import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { timingSafeEqual } from "node:crypto";

registerHooks({
  resolve: (name, context, next) =>
    name === "cloudflare:workers"
      ? { url: "data:text/javascript,export class DurableObject { constructor(ctx, env) { this.ctx = ctx; this.env = env; } }", shortCircuit: true }
      : next(name, context),
});
crypto.subtle.timingSafeEqual = (a, b) => timingSafeEqual(a, b);

/** One end of a socket: what the other end sent it, and how it was closed. */
class Socket {
  readyState = 1;
  got = [];
  closed = null;
  accept() {}
  send(data) {
    this.other.got.push(JSON.parse(data));
  }
  close(code, reason) {
    this.readyState = this.other.readyState = 3;
    this.other.closed ??= { code, reason };
  }
}
globalThis.WebSocketPair = class {
  constructor() {
    [this[0], this[1]] = [new Socket(), new Socket()];
    this[0].other = this[1];
    this[1].other = this[0];
  }
};
// Node's Response refuses 101; the runtime's carries the client's end.
globalThis.Response = class extends Response {
  constructor(body, init = {}) {
    super(body, init.status === 101 ? { ...init, status: 200 } : init);
    if (init.status === 101) Object.defineProperties(this, { status: { value: 101 }, webSocket: { value: init.webSocket } });
  }
};

class Context {
  kept = new Map();
  sockets = [];
  alarm = null;
  storage = {
    get: async (key) => structuredClone(this.kept.get(key)),
    put: async (key, value) => void this.kept.set(key, structuredClone(value)),
    deleteAll: async () => this.kept.clear(),
    setAlarm: async (at) => void (this.alarm = at),
    deleteAlarm: async () => void (this.alarm = null),
  };
  acceptWebSocket(ws, tags) {
    this.sockets.push({ ws, tags });
  }
  getWebSockets(tag) {
    return this.sockets.filter((s) => !tag || s.tags.includes(tag)).map((s) => s.ws);
  }
  getTags(ws) {
    return this.sockets.find((s) => s.ws === ws).tags;
  }
}

const bundle = join(dirname(fileURLToPath(import.meta.url)), "../../Sources/Resources/Relay/ListenRelay.js");
const { default: worker, Room } = await import(pathToFileURL(bundle).href);

const rooms = new Map();
const env = {
  ROOMS: {
    idFromName: (name) => name,
    get: (name) => {
      if (!rooms.has(name)) rooms.set(name, new Room(new Context()));
      return { fetch: (input, init) => rooms.get(name).fetch(new Request(input, init)) };
    },
  },
  ROOM_CREATE_LIMIT: { limit: async () => ({ success: true }) },
};
const call = (path, init) => worker.fetch(new Request(`https://relay.test${path}`, init), env);
const socket = { headers: { Upgrade: "websocket" } };

assert.equal(await (await call("/health")).text(), "ok");
const page = await (await call("/listen/abcdefghij")).text();
assert.match(page, /^<!doctype html>/i);
assert.ok(page.includes("Start listening"));

const { room, hostKey } = await (await call("/rooms", { method: "POST" })).json();
assert.match(room, /^[a-z0-9]{10}$/);
assert.match(hostKey, /^[0-9a-f]{32}$/);

const bad = (await call(`/rooms/${room}/host?key=${"0".repeat(32)}`, socket)).webSocket;
assert.equal(bad.closed.code, 4403);
const host = (await call(`/rooms/${room}/host?key=${hostKey}`, socket)).webSocket;
const early = (await call(`/rooms/${room}/listen`, socket)).webSocket;
const object = rooms.get(room);
await object.webSocketMessage(host.other, JSON.stringify({ type: "state", seq: 1, playing: true, position: 3, track: { title: "Paper Lanterns", artist: "Fen & Fable" } }));
assert.equal(early.got.at(-1).track.title, "Paper Lanterns");
const late = (await call(`/rooms/${room}/listen`, socket)).webSocket;
assert.equal(late.got.at(-1).track.title, "Paper Lanterns");
assert.equal(host.got.at(-1).count, 2);
assert.equal((await (await call(`/rooms/${room}/state`)).json()).position, 3);
await object.webSocketMessage(host.other, JSON.stringify({ type: "end" }));
assert.equal(late.got.at(-1).type, "ended");
assert.equal((await call(`/rooms/${room}/state`)).status, 404);
assert.equal((await call("/nothing")).status, 404);

console.log("The bundled relay works.");
