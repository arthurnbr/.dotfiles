#!/bin/sh
# Notion MCP (official @notionhq/notion-mcp-server, stdio) for headless/token use.
# Token: internal integration `ntn_…` in ~/.secrets/notion.env (NOTION_TOKEN) — never in mcp.json.
# The integration only sees pages explicitly shared with it (Notion: ••• → Connections).
set -a
. "$HOME/.secrets/notion.env"
set +a
exec npx -y @notionhq/notion-mcp-server@2.6.1
