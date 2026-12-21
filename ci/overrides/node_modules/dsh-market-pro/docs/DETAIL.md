All-in-one **plugin, Agent Skills & MCP marketplace** for DeepSeek Harness (DSH) — go beyond single-file subscription feed limits to search **30,000+ verified plugins**, manage **500 curated & custom MCP servers**, install **500 curated Agent Skills**, and run `/market-pro` AI discovery directly inside DSH.

### DSH Market Pro vs. Discover Subscription Feed

| Capability | Discover subscription feed (`index.json`) | With **DSH Market Pro** installed |
| --- | --- | --- |
| **Plugin catalog size** | **Top-star direct-install subset** (kept within a 5 MiB feed gateway budget for fast loading) | Full **30,000+ verified community catalog** + Editor's Picks / Official / Ecosystem |
| **MCP management** | Not supported | **500 built-in curated MCPs** + `mcpServers` JSON paste import + encrypted credentials + live connection probe & tool browser |
| **Agent Skills** | Not supported | **500 curated skills** with zero-`npx` direct install (global or project scope), grouped view & safe removal |
| **In-chat AI discovery** | Read-only in Creator mode only | **`/market-pro` available in Standard mode** — audits installed items, checks compatibility, installs via native approval |
| **Maintenance & safety** | Manual one-by-one updates | **One-click batch update**, GitHub release notes, **version downgrade**, ignore rules, batch uninstall, **AI review**, single & stack share cards |

![DSH Market Pro workspace: 30,000+ plugin catalog and editor's picks](./preview-market.webp)

### Highlights

- **30,000+ Full Plugin Catalog & Compatibility Checks**: Daily verified catalog excluding non-plugin repos; includes a multi-select Filter popover (Compatible only / npm packages only / Last month / categories), weekly download badges & sorting, multi-mirror fallback, manual install (npm / Git / local path), release notes preview, safe version downgrade, and one-click batch updates.
- **500 Curated & Managed MCPs + Ecosystem Directory**: Built on DSH's official MCP manager with category and transport/auth filters (No-Key / HTTP / npx / uvx), Claude/Cursor/DSH `mcpServers` JSON import, automatic secret-to-credential conversion, live handshake diagnostics, and tool search, plus an **Ecosystem** tab highlighting standalone DSH apps.
- **500 Curated Agent Skills (No `npx` Required)**: Fetches verified skill subpaths directly with `SKILL.md` and path-boundary validation, installing into `~/.dsh/skills`, `~/.agents/skills`, or any project workspace.
- **On-Demand `/market-pro` AI Assistant**: Ask `/market-pro` in any chat to recommend plugins, skills, and MCPs without duplicating what is already installed; every write uses DSH native approval, and you can toggle AI tools off anytime in Settings for zero resident token overhead.

![Curated and managed MCP servers view](./preview-mcp.webp)

### Getting Started

1. Open **DSH Market Pro** from the left sidebar, the Plugins page tab, or the right conversation sidebar.
2. Type **`/market-pro`** with your goal in any chat for compatibility-checked recommendations and approval-gated installation.
3. Online directory & guide: [dsh-market-pro.com/en/](https://dsh-market-pro.com/en/) · Source & issues: [GitHub](https://github.com/bruc3van/dsh-market-pro)
