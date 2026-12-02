#!/usr/bin/env node
// Discord MCP server — zero-dependency stdio JSON-RPC (Model Context Protocol).
//
// WHAT: read-only access to the Discord servers where the bot « 2bot » is
//       installed, for Arthur's agents (OMP, OpenClaw/Connor, Claude Code...).
// RUN:  node server.mjs   (also works with: bun server.mjs)
// WIRE (stdio), ABSOLUTE path — see mcp.example.json:
//       { "command": "node", "args": ["/home/arthur/.claude/mcp-servers/discord/server.mjs"] }
// SECRET: ~/.secrets/discord.env  (DISCORD_BOT_TOKEN), synced via Seafile.
// SAFETY: REST GET only. No gateway connection: the bot stays offline and never
//         answers, posts, reacts or creates webhooks. Reads happen only when an
//         agent calls a tool.
//
// Deps: none. Node >= 20 (global fetch, AbortController).

import { readFileSync, appendFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const NAME = "discord";
const VERSION = "0.1.0";
const BASE = "https://discord.com/api/v10";
const TIMEOUT_MS = 30_000;
const TZ = "Europe/Paris";

// ── secret + HTTP ──────────────────────────────────────────────────────────
let _token = null;
function token() {
  if (_token) return _token;
  let raw;
  try {
    raw = readFileSync(join(homedir(), ".secrets", "discord.env"), "utf8");
  } catch {
    throw new Error(
      "~/.secrets/discord.env introuvable. Synchronise la library des secrets (Seafile) " +
        "ou crée le fichier avec DISCORD_BOT_TOKEN.",
    );
  }
  const m = raw.match(/^\s*DISCORD_BOT_TOKEN\s*=\s*["']?([^"'\s]+)/m);
  if (!m) throw new Error("DISCORD_BOT_TOKEN absent de ~/.secrets/discord.env");
  _token = m[1];
  return _token;
}

async function get(path, query) {
  const qs = query
    ? "?" +
      new URLSearchParams(Object.entries(query).filter(([, v]) => v !== undefined && v !== null && v !== "")).toString()
    : "";
  for (let attempt = 0; ; attempt++) {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), TIMEOUT_MS);
    let res;
    try {
      res = await fetch(BASE + path + qs, {
        headers: { Authorization: `Bot ${token()}`, "User-Agent": `DiscordBot (agents, ${VERSION})` },
        signal: ctrl.signal,
      });
    } catch (e) {
      if (e.name === "AbortError") throw new Error(`Timeout ${TIMEOUT_MS}ms sur GET ${path}`);
      throw new Error(`Réseau (GET ${path}): ${e.message}`);
    } finally {
      clearTimeout(timer);
    }
    if (res.status === 429 && attempt < 5) {
      const body = await res.json().catch(() => ({}));
      await new Promise((r) => setTimeout(r, Math.ceil((body.retry_after ?? 1) * 1000)));
      continue;
    }
    const text = await res.text();
    if (!res.ok) throw new Error(`Discord ${res.status} GET ${path}: ${text.slice(0, 500)}`);
    return text ? JSON.parse(text) : null;
  }
}

const text = (s) => ({ content: [{ type: "text", text: s }] });
const json = (summary, data) => text(`${summary}\n\n${JSON.stringify(data, null, 2)}`);

// ── resolution of guilds and channels by id or name ─────────────────────────
const isId = (s) => /^\d{17,20}$/.test(String(s));
const norm = (s) => String(s).toLowerCase().replace(/^#/, "");

async function guilds() {
  return get("/users/@me/guilds", { with_counts: true });
}

async function resolveGuild(guild) {
  const all = await guilds();
  if (!guild) {
    if (all.length === 1) return all[0];
    throw new Error(`Précise le serveur parmi : ${all.map((g) => `${g.name} (${g.id})`).join(", ")}`);
  }
  const found = isId(guild) ? all.find((g) => g.id === guild) : all.find((g) => norm(g.name).includes(norm(guild)));
  if (!found) throw new Error(`Serveur « ${guild} » introuvable ou bot absent. Serveurs : ${all.map((g) => g.name).join(", ")}`);
  return found;
}

const CHANNEL_TYPES = {
  0: "texte", 2: "vocal", 4: "catégorie", 5: "annonces", 10: "fil", 11: "fil", 12: "fil privé", 13: "scène", 15: "forum", 16: "média",
};

async function guildChannels(guildId) {
  const [channels, threads] = await Promise.all([
    get(`/guilds/${guildId}/channels`),
    get(`/guilds/${guildId}/threads/active`).then((r) => r.threads).catch(() => []),
  ]);
  return [...channels, ...threads];
}

async function resolveChannel(channel, guild) {
  if (isId(channel)) return get(`/channels/${channel}`);
  const g = await resolveGuild(guild);
  const all = await guildChannels(g.id);
  const exact = all.find((c) => norm(c.name) === norm(channel));
  const found = exact ?? all.find((c) => norm(c.name).includes(norm(channel)));
  if (!found) throw new Error(`Salon « ${channel} » introuvable sur ${g.name}.`);
  return found;
}

// ── message formatting ──────────────────────────────────────────────────────
const when = (iso) =>
  new Date(iso).toLocaleString("sv-SE", { timeZone: TZ }).slice(0, 16);
const who = (u) => (u.global_name && u.global_name !== u.username ? `${u.global_name} (@${u.username})` : `@${u.username}`);

function messageText(m) {
  let content = m.content ?? "";
  for (const u of m.mentions ?? []) content = content.replaceAll(new RegExp(`<@!?${u.id}>`, "g"), `@${u.global_name ?? u.username}`);
  const parts = [content];
  for (const a of m.attachments ?? []) parts.push(`[📎 ${a.filename} ${a.url}]`);
  for (const e of m.embeds ?? []) {
    const bits = [e.title, e.description, ...(e.fields ?? []).map((f) => `${f.name}: ${f.value}`)].filter(Boolean);
    if (bits.length) parts.push(`[embed: ${bits.join(" — ")}${e.url ? ` ${e.url}` : ""}]`);
  }
  for (const s of m.sticker_items ?? []) parts.push(`[sticker ${s.name}]`);
  if (m.poll) parts.push(`[sondage: ${m.poll.question?.text}]`);
  return parts.filter(Boolean).join(" ").trim();
}

function formatMessage(m) {
  const reply = m.message_reference?.message_id ? ` ↩${m.message_reference.message_id}` : "";
  const edited = m.edited_timestamp ? " (modifié)" : "";
  const thread = m.thread ? ` [fil: ${m.thread.name} ${m.thread.id}]` : "";
  return `[${when(m.timestamp)}] ${who(m.author)}${reply}${edited} #${m.id}: ${messageText(m) || "(vide)"}${thread}`;
}

/** Walks a channel's history newest → oldest (or oldest → newest with `after`). */
async function history(channelId, { max, before, after, filter }) {
  const out = [];
  let cursor = { before, after };
  let scanned = 0;
  while (scanned < max) {
    const limit = Math.min(100, max - scanned);
    const page = await get(`/channels/${channelId}/messages`, { limit, ...cursor });
    if (!page.length) break;
    scanned += page.length;
    for (const m of page) if (!filter || filter(m)) out.push(m);
    if (page.length < limit) break;
    // Discord returns newest first in both directions.
    cursor = after ? { after: page[0].id } : { before: page.at(-1).id };
  }
  out.sort((a, b) => (BigInt(a.id) < BigInt(b.id) ? -1 : 1));
  return { messages: out, scanned };
}

function textFilter({ query, author }) {
  const q = query ? query.toLowerCase() : null;
  const a = author ? norm(author).replace(/^@/, "") : null;
  if (!q && !a) return undefined;
  return (m) =>
    (!q || messageText(m).toLowerCase().includes(q)) &&
    (!a || [m.author.username, m.author.global_name].filter(Boolean).some((n) => norm(n).includes(a)));
}

const READABLE = new Set([0, 2, 5, 10, 11, 12, 13]);

// ── tools ──────────────────────────────────────────────────────────────────
const TOOLS = [
  {
    name: "discord_guilds",
    description: "Liste les serveurs Discord où le bot de lecture est installé (id, nom, membres).",
    inputSchema: { type: "object", properties: {} },
    async run() {
      const all = await guilds();
      return text(
        all.map((g) => `${g.name} (${g.id}) — ${g.approximate_member_count ?? "?"} membres`).join("\n") ||
          "Le bot n'est sur aucun serveur.",
      );
    },
  },
  {
    name: "discord_channels",
    description:
      "Salons d'un serveur, rangés par catégorie, avec les fils actifs. `guild` = id ou nom (facultatif s'il n'y a qu'un serveur).",
    inputSchema: { type: "object", properties: { guild: { type: "string" } } },
    async run({ guild }) {
      const g = await resolveGuild(guild);
      const all = await guildChannels(g.id);
      const byParent = new Map();
      for (const c of all) {
        if (c.type === 4) continue;
        const key = c.parent_id ?? "";
        if (!byParent.has(key)) byParent.set(key, []);
        byParent.get(key).push(c);
      }
      const name = (id) => all.find((c) => c.id === id)?.name;
      const lines = [`Serveur ${g.name} (${g.id})`];
      const categories = [""].concat(all.filter((c) => c.type === 4).sort((a, b) => a.position - b.position).map((c) => c.id));
      for (const cat of categories) {
        const children = (byParent.get(cat) ?? []).sort((a, b) => (a.position ?? 0) - (b.position ?? 0));
        if (!children.length) continue;
        lines.push(cat ? `\n## ${name(cat)}` : "\n## (sans catégorie)");
        for (const c of children) {
          const parent = [10, 11, 12].includes(c.type) ? ` dans #${name(c.parent_id) ?? c.parent_id}` : "";
          lines.push(`- ${CHANNEL_TYPES[c.type] ?? `type ${c.type}`} #${c.name} (${c.id})${parent}${c.topic ? ` — ${c.topic}` : ""}`);
        }
      }
      return text(lines.join("\n"));
    },
  },
  {
    name: "discord_messages",
    description:
      "Lit l'historique d'un salon ou d'un fil, du plus ancien au plus récent. `channel` = id ou nom (avec `guild` si besoin). " +
      "`limit` = messages parcourus (défaut 50, max 2000). `before`/`after` = id de message pour paginer. " +
      "`query` / `author` filtrent les messages parcourus (texte insensible à la casse, pseudo).",
    inputSchema: {
      type: "object",
      properties: {
        channel: { type: "string" },
        guild: { type: "string" },
        limit: { type: "number" },
        before: { type: "string" },
        after: { type: "string" },
        query: { type: "string" },
        author: { type: "string" },
      },
      required: ["channel"],
    },
    async run({ channel, guild, limit = 50, before, after, query, author }) {
      const c = await resolveChannel(channel, guild);
      const max = Math.max(1, Math.min(2000, limit));
      const { messages, scanned } = await history(c.id, { max, before, after, filter: textFilter({ query, author }) });
      const head = `#${c.name} (${c.id}) — ${messages.length} message(s)${query || author ? ` retenus sur ${scanned} parcourus` : ""}`;
      const more = scanned >= max && messages.length ? `\n(plus ancien : before=${messages[0].id})` : "";
      return text([head, ...messages.map(formatMessage)].join("\n") + more);
    },
  },
  {
    name: "discord_search",
    description:
      "Cherche un texte dans les messages récents de tous les salons lisibles d'un serveur (l'API bot n'a pas de recherche : " +
      "parcourt `per_channel` messages par salon, défaut 300, max 1000). `author` filtre par pseudo.",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string" },
        guild: { type: "string" },
        author: { type: "string" },
        per_channel: { type: "number" },
      },
      required: ["query"],
    },
    async run({ query, guild, author, per_channel = 300 }) {
      const g = await resolveGuild(guild);
      const channels = (await guildChannels(g.id)).filter((c) => READABLE.has(c.type));
      const max = Math.max(1, Math.min(1000, per_channel));
      const filter = textFilter({ query, author });
      const lines = [];
      let skipped = 0;
      for (const c of channels) {
        try {
          const { messages } = await history(c.id, { max, filter });
          if (messages.length) lines.push(`\n## #${c.name} (${c.id})`, ...messages.map(formatMessage));
        } catch {
          skipped++; // no access (permissions) or no text chat
        }
      }
      const head = `Recherche « ${query} » sur ${g.name} : ${channels.length - skipped} salon(s) parcouru(s), ${skipped} inaccessible(s).`;
      return text(lines.length ? [head, ...lines].join("\n") : `${head}\nAucun résultat.`);
    },
  },
  {
    name: "discord_members",
    description: "Membres d'un serveur (pseudo, nom affiché, rôles). `query` = début du pseudo ; sans query, les 1000 premiers.",
    inputSchema: { type: "object", properties: { guild: { type: "string" }, query: { type: "string" } } },
    async run({ guild, query }) {
      const g = await resolveGuild(guild);
      const [members, roles] = await Promise.all([
        query ? get(`/guilds/${g.id}/members/search`, { query, limit: 1000 }) : get(`/guilds/${g.id}/members`, { limit: 1000 }),
        get(`/guilds/${g.id}/roles`),
      ]);
      const roleName = new Map(roles.map((r) => [r.id, r.name]));
      return text(
        members
          .map((m) => {
            const r = m.roles.map((id) => roleName.get(id)).filter(Boolean);
            return `- ${m.nick ?? m.user.global_name ?? m.user.username} (@${m.user.username}, ${m.user.id})${m.user.bot ? " [bot]" : ""}${r.length ? ` — ${r.join(", ")}` : ""}`;
          })
          .join("\n") || "Aucun membre trouvé.",
      );
    },
  },
  {
    name: "discord_get",
    description:
      "GET lecture seule sur n'importe quel endpoint de l'API Discord v10 (échappatoire). Ex: /channels/{id}/messages/{id}, " +
      "/channels/{id}/pins, /guilds/{id}/scheduled-events, /channels/{id}/threads/archived/public.",
    inputSchema: {
      type: "object",
      properties: { path: { type: "string", description: "Chemin commençant par / (query string incluse)." } },
      required: ["path"],
    },
    async run({ path }) {
      if (typeof path !== "string" || !path) throw new Error("path requis");
      if (!path.startsWith("/")) path = "/" + path;
      return json(`GET ${path}`, await get(path));
    },
  },
];

// ── MCP stdio protocol (newline-delimited JSON-RPC 2.0) ─────────────────────
const byName = new Map(TOOLS.map((t) => [t.name, t]));
const send = (msg) => process.stdout.write(JSON.stringify(msg) + "\n");
const reply = (id, res) => send({ jsonrpc: "2.0", id, result: res });
const fail = (id, code, message) => send({ jsonrpc: "2.0", id, error: { code, message } });

async function handle(msg) {
  const { id, method, params } = msg;
  const isRequest = id !== undefined && id !== null;
  switch (method) {
    case "initialize":
      return reply(id, {
        protocolVersion: params?.protocolVersion || "2024-11-05",
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: NAME, version: VERSION },
      });
    case "tools/list":
      return reply(id, {
        tools: TOOLS.map((t) => ({
          name: t.name,
          description: t.description,
          inputSchema: t.inputSchema,
          annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: true },
        })),
      });
    case "tools/call": {
      const tool = byName.get(params?.name);
      if (!tool)
        return reply(id, { content: [{ type: "text", text: `Outil inconnu: ${params?.name}` }], isError: true });
      try {
        return reply(id, await tool.run(params?.arguments || {}));
      } catch (e) {
        return reply(id, { content: [{ type: "text", text: `Erreur: ${e.message}` }], isError: true });
      }
    }
    case "ping":
      return isRequest ? reply(id, {}) : undefined;
    default:
      if (isRequest) return fail(id, -32601, `Méthode inconnue: ${method}`);
  }
}

let secretState = "ok";
try {
  token();
} catch {
  secretState = "absent";
}
const startupLine = `discord-mcp start pid=${process.pid} node=${process.version} cwd=${process.cwd()} secret=${secretState}`;
process.stderr.write(startupLine + "\n");
try {
  appendFileSync(join(homedir(), ".omp", "logs", "discord-mcp.log"), `${new Date().toISOString()} ${startupLine}\n`);
} catch {}

let buf = "";
process.stdin.setEncoding("utf8");
process.stdin.on("data", (chunk) => {
  buf += chunk;
  let i;
  while ((i = buf.indexOf("\n")) >= 0) {
    const line = buf.slice(0, i).trim();
    buf = buf.slice(i + 1);
    if (!line) continue;
    let msg;
    try {
      msg = JSON.parse(line);
    } catch {
      fail(null, -32700, "Parse error");
      continue;
    }
    handle(msg).catch((e) => {
      if (msg?.id != null) fail(msg.id, -32603, e?.message || "Internal error");
    });
  }
});
process.stdin.on("end", () => process.exit(0));
