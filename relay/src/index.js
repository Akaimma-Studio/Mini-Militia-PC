// Jetbrawl relay: passes game packets between a host and the players who join it,
// for the pairs of internet connections that cannot be linked directly.
//
// It runs on Cloudflare Workers. Each game is a "room" (a Durable Object) named by a key
// derived from the game code. Everyone connects OUT to the relay over a WebSocket, which
// every network allows, and the relay forwards bytes; it never looks inside them.
//
//   wss://<this worker>/room/<key>?role=host     the game's host (one per room)
//   wss://<this worker>/room/<key>?role=join     a player joining
//
// Frames are binary.
//   joiner -> relay:  the game packet, as is
//   relay  -> host:   [1, id_hi, id_lo, ...packet]   a packet from joiner `id`
//                     [2, id_hi, id_lo]              joiner `id` arrived
//                     [3, id_hi, id_lo]              joiner `id` left
//   host   -> relay:  [id_hi, id_lo, ...packet]      a packet for joiner `id`
//                     [id_hi, id_lo]                 hang up on joiner `id`
//   relay  -> joiner: [4]                            the host is here, go ahead (sent once)
//                     then game packets, as is
//
// The WebSocket Hibernation API is used throughout, so a room with nobody talking costs
// nothing, and nothing is stored.

import { DurableObject } from "cloudflare:workers";

const MAX_JOINERS = 8;
const MAX_PACKET_BYTES = 64 * 1024;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const match = url.pathname.match(/^\/room\/([A-Za-z0-9_-]{8,64})$/);
    if (!match) {
      return new Response("Jetbrawl relay is running.\n", { status: 200 });
    }
    if (request.headers.get("Upgrade") !== "websocket") {
      return new Response("This address is for the game, not for a browser.\n", { status: 426 });
    }
    const room = env.ROOMS.get(env.ROOMS.idFromName(match[1]));
    return room.fetch(request);
  },
};

function control(kind, id) {
  return new Uint8Array([kind, (id >> 8) & 255, id & 255]);
}

export class Room extends DurableObject {
  async fetch(request) {
    const role = new URL(request.url).searchParams.get("role");
    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    if (role === "host") {
      // A host that reconnects takes over from its old connection.
      for (const old of this.ctx.getWebSockets("host")) {
        try { old.close(4000, "replaced by a newer connection"); } catch (e) {}
      }
      this.ctx.acceptWebSocket(server, ["host"]);
      server.serializeAttachment({ role: "host" });
      for (const joiner of this.ctx.getWebSockets("join")) {
        const who = joiner.deserializeAttachment();
        if (who) server.send(control(2, who.id));
      }
      return new Response(null, { status: 101, webSocket: client });
    }

    if (role === "join") {
      const hosts = this.ctx.getWebSockets("host");
      const joiners = this.ctx.getWebSockets("join");
      if (hosts.length === 0 || joiners.length >= MAX_JOINERS) {
        // Open and close at once, so the game is told why rather than left guessing.
        server.accept();
        if (hosts.length === 0) server.close(4404, "no game is being hosted with that code");
        else server.close(4429, "that game is full");
        return new Response(null, { status: 101, webSocket: client });
      }
      const taken = new Set();
      for (const joiner of joiners) {
        const who = joiner.deserializeAttachment();
        if (who) taken.add(who.id);
      }
      let id = 1;
      while (taken.has(id)) id++;
      this.ctx.acceptWebSocket(server, ["join", "j" + id]);
      server.serializeAttachment({ role: "join", id });
      for (const host of hosts) host.send(control(2, id));
      server.send(new Uint8Array([4]));
      return new Response(null, { status: 101, webSocket: client });
    }

    return new Response("role must be host or join\n", { status: 400 });
  }

  webSocketMessage(ws, message) {
    if (typeof message === "string" || message.byteLength > MAX_PACKET_BYTES) return;
    const who = ws.deserializeAttachment();
    if (!who) return;
    const bytes = new Uint8Array(message);

    if (who.role === "host") {
      if (bytes.length < 2) return;
      const id = (bytes[0] << 8) | bytes[1];
      for (const joiner of this.ctx.getWebSockets("j" + id)) {
        if (bytes.length === 2) {
          try { joiner.close(4403, "the host removed you"); } catch (e) {}
        } else {
          try { joiner.send(bytes.subarray(2)); } catch (e) {}
        }
      }
      return;
    }

    const framed = new Uint8Array(bytes.length + 3);
    framed[0] = 1;
    framed[1] = (who.id >> 8) & 255;
    framed[2] = who.id & 255;
    framed.set(bytes, 3);
    for (const host of this.ctx.getWebSockets("host")) {
      try { host.send(framed); } catch (e) {}
    }
  }

  webSocketClose(ws, code, reason, wasClean) {
    this.gone(ws);
    try { ws.close(1000, "closed"); } catch (e) {}
  }

  webSocketError(ws, error) {
    this.gone(ws);
  }

  gone(ws) {
    const who = ws.deserializeAttachment();
    if (!who) return;
    if (who.role === "host") {
      // If that was the only host connection, the game is over for everyone in the room.
      const others = this.ctx.getWebSockets("host").filter((other) => other !== ws);
      if (others.length === 0) {
        for (const joiner of this.ctx.getWebSockets("join")) {
          try { joiner.close(4410, "the host left"); } catch (e) {}
        }
      }
    } else {
      for (const host of this.ctx.getWebSockets("host")) {
        try { host.send(control(3, who.id)); } catch (e) {}
      }
    }
  }
}
