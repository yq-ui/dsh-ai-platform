# DSH Market Pro

<img src="https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/logo.svg" alt="DSH Market Pro logo" width="96" height="96" />

[![Website](https://img.shields.io/badge/Website-dsh--market--pro.com-0f172a?style=flat-square)](https://dsh-market-pro.com/en/)
[![npm version](https://img.shields.io/npm/v/dsh-market-pro?style=flat-square)](https://www.npmjs.com/package/dsh-market-pro)
[![npm downloads](https://img.shields.io/npm/dw/dsh-market-pro?style=flat-square)](https://www.npmjs.com/package/dsh-market-pro)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](https://github.com/bruc3van/dsh-market-pro/blob/master/LICENSE)

**An agent-native DSH plugin market for DeepSeek Harness (DSH): 30,000+ verified plugins, 500 curated Agent Skills, 500 curated MCP servers, built-in `/market-pro` AI discovery, batch updates, and security review in one place.**

[中文](https://github.com/bruc3van/dsh-market-pro/blob/master/README.md) | English | [Web Directory](https://dsh-market-pro.com/en/) | [DSH Market Guide](https://dsh-market-pro.com/en/guide/dsh-plugin-market/) | [vs dsh-market](https://dsh-market-pro.com/en/compare/) | [GitHub](https://github.com/bruc3van/dsh-market-pro) | [npm](https://www.npmjs.com/package/dsh-market-pro)

Powered by the daily-verified community catalog [awesome-dsh-plugin-pro](https://github.com/bruc3van/awesome-dsh-plugin-pro) (web directory: [dsh-market-pro.com](https://dsh-market-pro.com/en/)), DSH Market Pro brings plugin, skill, and MCP browsing, installation, updates, and connection diagnostics into one interface. It also equips your DSH Agent to audit your environment, compare options, check compatibility, and install via native approval right inside chat.

![Marketplace main view](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace.png)

## Installation

### Option 1: For Agents (Install in Chat)

Paste the prompt below into any DSH conversation to let your agent install and enable `dsh-market-pro` directly (`/market-pro` activates immediately in the same chat; refresh DSH to show **DSH Market Pro** in the sidebar):

```text
Call `plugin_manager` with `action: "install_bundle"` and `target: "dsh-market-pro"` directly to install and enable this third-party npm plugin.
Do not load `dsh-doc`, fetch npm, run terminal commands, or read local config files. Once it returns `application: applied` and `enabled: true`, stop and report the result without checking files or opening a browser. If `plugin_manager` is unavailable in this session, tell me to open Plugins in the left sidebar and install `dsh-market-pro` there.
```

### Option 2: For Humans (Manual UI Install)

1. Open the **Plugins** page from the left navigation bar in DSH.
2. Enter **`dsh-market-pro`** in the official plugin installation interface to install and enable it.
3. Once installed, open **DSH Market Pro** anytime from the left navigation bar, the Plugins page tab, or the right sidebar inside a conversation — or run **`/market-pro`** in chat to let your agent pick plugins, skills, and MCP servers for you.

## Key Features

### Agent-Native AI Discovery & Actions (`/market-pro`)

- **Bundled Skill & Three Specialized Tools**: Enabled automatically when `dsh-market-pro` is installed, registering the unified **`market-pro`** skill alongside **`dsh_market_pro`** (plugins, compatibility checks, direct install & batch updates), **`dsh_skills_pro`** (500 curated skills & approval-gated direct install), and **`dsh_mcp_pro`** (curated & custom MCP setup); automatically cleaned up on disable or uninstall.
- **Natural Language & Toolbar Triggers**: Ask naturally in any chat, invoke **`/market-pro`** (including cross-type plugin, skill, and MCP recommendations with deduplication), or click **Ask AI to pick plugins**, **Ask AI to pick skills**, or **Ask AI to pick MCP** on the right side of the tab toolbar.
- **High-Precision Search, Environment Audit & Compatibility**: Supports CJK 2-gram fallback, bilingual multi-synonym queries, and local catalog caching while prioritizing weekly downloads in ranking and AI discovery; audits installed plugins, skills, and live MCP servers before recommending to avoid duplicates while checking bidirectional DSH compatibility (including DSH 0.3.x), multi-package range summaries, and fallback releases.
- **Defense-in-Depth Anti-Injection, Native Approval & Zero Plaintext Secrets**: Discovery and update checks are strictly read-only, stripping invisible Unicode, neutralizing angle brackets, isolating untrusted metadata, and keeping tool guidance outside the untrusted envelope so third-party text cannot forge instructions. All mutations (plugin installs with build-script authorization, pinned batch updates, skill installs, and MCP installs/toggles) require your confirmation and trigger DSH native approval in Standard mode; MCP rejects plaintext secrets and auto-binds `${credential:REF}` templates, while custom MCP approval prompts additionally flag inline code, shell wrappers, credential destination hosts, and unencrypted HTTP endpoints.

### Plugin Catalog, Compatibility & Install

- **Featured, Official & Full Catalog**: Filters out topic riders and non-plugin repositories. Offers **Featured** (editor's picks with **Editorial** sort and an optional Settings toggle to randomize the first 50 cards per visit), **Official** (synced live with the Host for official optional/experimental DSH bundles and standalone connectors with state filtering, install, updates, and uninstall), and **All** (full community catalog with search, **Active & popular / Most stars / Weekly downloads / Recently updated** sorting, and cross-scope switching when narrower views have no matches).
- **Multi-Select `Filter` Popover, Weekly Downloads & Bidirectional Compatibility**: Both **Featured** and **All** offer a **`Filter`** popover supporting multi-select categories and **Compatible only** (hiding plugins incompatible with your running DSH version), while **All** adds **npm packages only** and **Last month** (newly approved plugins from the previous calendar month, falling back to the latest available month if needed). Plugin cards display 7-day weekly download badges (hover for npm + npmmirror breakdown); compatibility checks distinguish **DSH upgrade needed** from **Plugin outdated / Incompatible**, summarize multi-package peer ranges, and select the newest compatible release automatically when multi-version metadata is present.
- **One-Click Install, Add Plugin Dialog & Mobile Layout**: Install catalog plugins directly from their cards (with explicit build-script authorization when needed) or generate a verification draft for AI on unlisted repositories. Click **Add plugin** on the right side of the tab toolbar to manually install npm specs (`pkg@version`), GitHub/Git HTTPS URLs (`#branch` / `#path:subdir`), or local paths, complete with collapsible examples and registry selection (default / npm official / China mirror / custom registry). The client also adapts to mobile viewports with unified scrolling and sticky tab strips.

### Installed Management, Batch Operations & Sharing

- **Installed Management & Status Filters**: Displays localized metadata, package icons, weekly download badges, and catalog brand logos; supports live enable/disable without restarting, uninstalls with elapsed-time & refresh status feedback, and filtering by **All installed / Updates available / Ignored updates**.
- **Per-Plugin Updates, Release Notes, Version Downgrade & Update All**: Pick from scrollable version lists per plugin (with directional compatibility reasons on blocked versions), inspect **GitHub release notes** right inside update confirmations, completed batch summaries, or update-button tooltips, **Ignore this version**, mute prompts (**Stop update prompts**), or restore them anytime. Open **History / Downgrade** from a card's `...` menu or update dialog to inspect the 5 most recent npm releases and safely roll back while preserving enabled state (automatic restore on failure; CLI command guidance for self-downgrades). Opt-in **Include prerelease updates** is available in Settings. Whenever any installed plugin has an update, **Update all (N)** appears in the top-right header (and in the Installed filter bar) to confirm and sequentially upgrade plugins — ordering `dsh-market-pro` last automatically, skipping failures, and offering one-click retry.
- **Notifications, Background Tasks, Batch Uninstall & AI Review**: A top-right notification center tracks operation outcomes, and long-running plugin or skill installs, updates, and downgrades can be moved to **Run in background** with accidental-dismissal guards. **Batch uninstall** in **Installed** lets you multi-select and sequentially remove plugins (`dsh-market-pro` ordered last, skipping failures with retry). Click **AI review** after installation or on any installed card to prepare a read-only security review prompt in your chat input box (sent only when you confirm).
- **Single-Plugin Spotlight & Stack Share Cards**: Click **Share plugins** beside **Repo** in the top-right header to build a stack card (up to 15 enabled-first catalog-installable third-party plugins preselected; automatically switches to single-plugin spotlight mode if only 1 item remains), or click **Share** on any plugin card to generate a **single-plugin spotlight card** with an optional custom recommendation note. Both provide live 2× previews (**Chibi Whale**, **Whale Portrait**, or **DSH Light**, with an optional saved or signed-in display name) and **Copy image** or **Copy text prompt** with embedded install metadata (including `dsh-market-pro`) for one-paste replication.

### Curated Agent Skills (500)

- **500 Curated Skills & Unified Categories**: Curated from skills.sh All Time across 130+ repositories (including 185 official skills) under the same 7 functional categories as Plugins (with category + source dropdown filters, 50-per-page pagination) and real organization/author brand logos.
- **Zero-CLI Direct Install & Provenance Verification**: Download verified subpaths directly from GitHub inside the modal (with automatic jsDelivr mirror fallback) — no local `npx` CLI or terminal interaction needed. Install into **DSH global `~/.dsh/skills`**, **shared `~/.agents/skills`**, or a **project-level `.dsh/skills`** chosen via the directory picker; enforces root `SKILL.md` and path-boundary checks, flags included scripts, records provenance so custom local skills sharing a generic name are never misidentified, and keeps **Verify with AI** and approval-gated `dsh_skills_pro` install.
- **Grouped View, Remote Host Notice & Safe Modal Removal**: Both **Skills → Installed** and the in-conversation **Skills** tab group skills by source (**User / Project / Custom directory / Bundled**), display a read-only remote catalog notice when connected to a remote execution host, expose paths and extra `SKILL.md` notes via tooltips, open folders, and safely delete local user/project skills via a confirmation modal (with Host-side path/symlink checks and protection for bundled skills like `market-pro`).

### Curated & Managed MCP Servers (500)

- **500 Built-In Curated MCP Servers**: Built on DSH's official MCP manager (DSH ≥ 0.2.2-rc.2) across 7 functional categories (401 ready out of the box with no API key) covering developer tools, knowledge & research, web & browser, design & visual, integrations & sharing, utilities, and agents & workflows (e.g., Context7, DeepWiki, Playwright, Chrome DevTools, GitHub, Supabase, Sentry, Exa, Amap, Feishu/Lark, Notion, Obsidian, AntV Chart, Figma, Qdrant, and more). Filter by category and transport/no-key mode (`No key` / `HTTP` / `npx` / `uvx`), browse with 50-per-page pagination, track live startup progress and retry on errors, jump to API key pages, toggle secret visibility, or copy commands.
- **JSON Paste Import & Local Notes**: In **Add MCP**, paste Claude Desktop / Cursor / DSH `mcpServers` JSON snippets (tolerating Markdown fences, supporting multi-server selection, and surfacing plaintext secrets for one-click credential conversion). Add optional local-only description notes on configured cards (never restarting the server); newly added servers connect immediately on save with live progress.
- **Tools Pill, Test-Connection Modal & Full Lifecycle**: From the **MCP → Configured** summary bar, click **Open settings file** directly; filter by status and search across names, commands, tool names, local notes, and curated copy; click the **Connected · N tools** pill to search exposed tools in the **Tools dialog**, or click **Test connection** for a dedicated probe modal showing handshake latency, server version, tools, and errors. Manage editing, enable/disable, restarts, auto-reconnect, close timeouts, credential sources/updates/clearing, one-click **Manage** adoption for static profile MCPs (migrating plaintext secrets into credentials and safely disabling the static entry), and DSH 0.3 standalone connectors (guiding you to the official Connectors UI).

### Ecosystem Directory (`Ecosystem` Tab)

- **Curated DSH Ecosystem Projects**: Browse non-plugin projects in the DSH ecosystem (such as mobile client `dsh-Go`, desktop apps `dsh-desktop-pro` / `dsh-desktop`, terminal client `dsh-TUI`, VS Code extension, and multi-bot platforms) with platform tags, licenses, star counts, direct links to GitHub/homepages, and a built-in fallback baseline when offline.

### Marketplace Settings & Controls

- **Instant Toggles, Prerelease Tracking & Header Refresh**: In **Settings**, toggle **AI Discovery Assistant (Plugins, Skills & MCP)** (immediately withdrawing all bundled skills & tools for zero standing token cost), **Community Plugin Catalog**, **Randomize featured home page**, **Include prerelease updates**, and **Anonymous Usage Telemetry** (with privacy documentation link) with per-profile persistence, plus **Try in chat** and a permanent GitHub Star link. **Refresh** on the tab toolbar shows data sources and last-updated timestamps on hover.

## How It Compares

Compared with other common discovery and management approaches, DSH Market Pro unifies a **verified catalog**, **curated skills & MCP directories**, **all-in-one management UI**, and **toggleable agent-native discovery** in a single plugin:

| Dimension | DSH Market Pro (This Plugin) | Official DSH Discover (`dsh-plugin-market`) | Typical UI-Only / Broad Community Markets | Standalone Discovery Skill / MCP Server |
|---|---|---|---|---|
| **Catalog Quality & Curation** | **Verified real plugins + curated skills + curated MCPs + ecosystem**: daily checks filter out topic riders, empty repos, and non-plugins; combines **editor's picks + 30,000+ full catalog + 500 curated skills + 500 curated MCPs + curated ecosystem projects** with local cache & mirror failover | Reads user-configured index URLs only; does not ship a built-in community directory | Many aggregate broadly by GitHub topic, often mixing non-plugins or uninstallable repos that require manual filtering | Relies on external registry APIs or CLIs with limited DSH manifest & install-target coverage |
| **In-Chat AI Discovery & Setup** | **Enabled by default in Standard & Creator modes**: unified bundled `/market-pro` skill and `dsh_market_pro` + `dsh_skills_pro` + `dsh_mcp_pro` tools for cross-type discovery, compatibility checks, native-approval installs & batch updates, and safe MCP setup | Exposes `plugin_market` tool, but **enabled only in Creator preset by default** with no companion discovery skill or MCP installer | Mostly click-to-browse UIs without autonomous in-chat catalog search | Supports chat discovery, but usually requires an extra MCP subprocess or CLI and provides no management UI |
| **Environment Awareness** | Jointly inspects active profile **installed plugins + installed skills + managed/static MCPs & live tool groups**, skips duplicates, and checks bidirectional DSH compatibility + fallback releases | Annotates listing install status without MCP/skills cross-checking | Typically limited to per-card installed badges rather than conversation-level planning | Generally lacks direct visibility into the active DSH profile's installed plugins, skills, and managed MCPs |
| **Management Scope** | **Plugins (Featured / Official / All / Filter popover / Add plugin / Release notes / Downgrade / Batch update & uninstall / Ignore updates / Single & Stack share cards) + Skills + Curated & Managed MCPs + Ecosystem + Settings** in one place | Focused on plugin discovery and installation; no Skills tab, MCP manager, or Ecosystem UI | Focused on browsing, ratings, or discussions; managing MCP/skills usually requires separate plugins | Single-purpose (skills-only or MCP-only), without host plugin lifecycle management |
| **Security & Anti-Injection** | **Defense-in-depth** (invisible Unicode scrubbing + angle-bracket neutralization + untrusted-data envelopes) + native approval (including build-script authorization) + **zero plaintext secrets** + **post-install AI review** | Notes untrusted text in tool description; installs via official `plugin_manager` approval | Varies by project; mostly UI notices or install-time checks | Primarily relies on prompt-level confirmation reminders, rarely enforcing protocol isolation or zero-plaintext-secret checks |
| **Token Overhead Control** | Compact single-language output & batch lookups; **one-click toggle in Settings** immediately withdraws all skills & tools for **zero standing token cost** | Schema cost applies in presets where the tool is enabled | Passive UI with zero standing conversation overhead | Separate MCP process continuously injects tool schemas into sessions |

## Chat-Native AI Discovery & Setup Examples

> The screenshots use a local demo model for the conversations; DSH runs the real tools and generates native approval cards.

### 1. Discover Plugins & Cross-Type Setups (`/market-pro`)

Ask naturally in any DSH chat or invoke `/market-pro` directly:

```text
/market-pro Recommend a practical plugin, skill, and MCP setup for frontend engineering and API debugging
```

Your agent uses `dsh_market_pro` (and companion skill/MCP tools) to:

1. **Inspect your environment** (`environment`) to see installed plugins, skills, and MCP servers and avoid duplicates.
2. **Search & verify compatibility** (`featured` / `search` / `detail`) across curated and full catalogs, checking bidirectional DSH compatibility and fallback releases.
3. **Compare and install via native approval** (`install_plugin`): presents 2–4 options and triggers DSH native approval with explicit build-script authorization after you confirm (falling back to `plugin_manager` for local paths or when unavailable), followed by an optional read-only security review.

![Chat-native AI plugin discovery](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-ai-chat.png)

### 2. Check & Batch-Update Installed Plugins (`/market-pro`)

```text
/market-pro Check my installed plugins for updates and batch-update them to the latest compatible versions after I confirm.
```

Your agent uses `dsh_market_pro` to run a safe update loop:

1. **Read-only update check** (`check_updates`): checks npm registries and configured Git indexes for current vs latest compatible stable versions.
2. **Pinned scope & native approval** (`update_plugins`): after you confirm, submits only exact confirmed `{ packageName, version }` pairs through native approval, orders `dsh-market-pro` last, skips failures, and reports applied, restart-required, and failed items.

### 3. Discover & Safely Install MCP Servers (`/market-pro`)

Run `/market-pro` in chat or click **Ask AI to pick MCP** on the tab toolbar:

```text
/market-pro Inspect my currently configured MCP servers first, then recommend curated MCPs for up-to-date docs and diagramming, and install them safely after my confirmation.
```

Your agent uses `dsh_mcp_pro` to complete a safe end-to-end flow:

1. **Read-only audit & search** (`list_configured` / `search_featured` / `detail`): skips covered capabilities and compares transport and credential prerequisites.
2. **Native approval & zero plaintext secrets** (`install_featured` / `install_custom` / `set_enabled`): triggers native approval showing the exact command/URL, working directory, env vars, and headers (plus risk notes for custom servers); auto-binds `${credential:REF}` templates and directs you to **MCP → Configured → Set** to store API keys securely.

![Chat-native AI MCP discovery and approval-gated installation](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-ai-mcp-chat.png)

### 4. Discover & Directly Install Agent Skills (`/market-pro`)

Run `/market-pro` in chat or click **Ask AI to pick skills** on the tab toolbar:

```text
/market-pro Inspect my currently available skills first, then recommend curated skills for frontend UI design or code review, and install them to ~/.dsh/skills after my confirmation.
```

Your agent uses `dsh_skills_pro` to complete a safe end-to-end flow:

1. **Audit & search** (`list_installed` / `search_featured` / `detail`): skips skills you already have and inspects repo, subpath, and fit.
2. **Native approval-gated direct install** (`install_featured`): after you confirm, triggers native approval and downloads the verified skill directly (with jsDelivr mirror fallback) into `~/.dsh/skills`, `~/.agents/skills`, or `<project>/.dsh/skills`.

> To turn AI discovery off or back on anytime, open **DSH Market Pro → Settings** and toggle **AI Discovery Assistant (Plugins, Skills & MCP)**.

## Interface Preview

### Plugin Catalog & Install

Switch between **Featured**, **Official**, **All**, and **Installed** under **Plugins**, open the **`Filter`** popover for multi-select categories, **Compatible only**, **npm packages only**, and **Last month**, and sort by **Editorial / Active & popular / Most stars / Weekly downloads / Recently updated**.

![Full catalog multi-select Filter popover with Compatible only, npm packages only, Last month, and category checkboxes](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-filter.png)

![Full catalog and weekly download badges](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-all.png)

<details>
<summary>Expand to view Official tab & Add Plugin modal</summary>

Manage optional/experimental Host bundles and connectors under **Official**, or click **Add plugin** on the tab toolbar to manually install from npm, Git URLs, or local paths with registry selection.

![Official plugins tab](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-official.png)

![Manual plugin install dialog](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-manual-install.png)

</details>

### Installed Plugins, Release Notes, Downgrade & AI Review

Under **Installed**, filter by **All installed / Updates available / Ignored updates**, toggle plugins live, pick versions with **GitHub release notes**, open **History / Downgrade**, ignore updates, batch-uninstall, or click **Update all (N)** in the top-right header.

![Installed panel](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-installed.png)

<details>
<summary>Expand to view Batch Update confirmation, Release Notes, Version Downgrade & AI Review draft</summary>

Batch update confirms every target and upgrades sequentially (`dsh-market-pro` last); single-plugin updates surface GitHub release notes inline, the card `...` menu offers **History / Downgrade**, and **AI review** stages a read-only security review prompt in your chat input box.

![Batch update confirmation](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-batch-update.png)

![Single-plugin update dialog with expanded GitHub release notes](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-update-notes.png)

![Plugin version history and safe downgrade dialog](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-downgrade.png)

![AI review draft](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-sec-check.png)

</details>

### Plugin Share Cards (Stack & Single-Plugin Spotlight)

1. Click **Share plugins** beside **Repo** in the top-right header to build a stack card (up to 15 enabled-first catalog-installable third-party plugins preselected; automatically switches to single-plugin spotlight mode if only 1 item remains), or click **Share** on any plugin card to create a **single-plugin spotlight card** with an optional recommendation note.
2. Pick **Chibi Whale**, **Whale Portrait**, or **DSH Light** and inspect the live 2× preview; the optional signature uses your saved value or signed-in display name.
3. Click **Copy image** to paste into DSH chat, or **Copy text prompt**; structured metadata inside the PNG includes exact install targets (including `dsh-market-pro`) for one-paste replication.

![Share card dialog with the default Chibi Whale style selected](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-share-dialog.png)

![Chibi Whale share card with three plugins](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-share-card.png)

<details>
<summary>Expand to view Single-Plugin Spotlight Card & other card themes (Whale Portrait / DSH Light)</summary>

![Single-plugin spotlight share card dialog](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-share-single-dialog.png)

![Exported single-plugin spotlight share card](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-share-single-card.png)

![Whale Portrait share card with the same three plugins](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-share-portrait.png)

![DSH Light share card with the same three plugins](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-share-light.png)

</details>

### Curated MCP Catalog & Managed Servers

Browse 500 curated servers under **MCP → Featured** (category & transport/no-key filters, one-click add, live startup progress), then switch to **Configured** to manage servers, open the settings file, add local notes, and inspect status and tools.

![Curated MCP catalog](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-mcp-featured.png)

![MCP configured servers management view](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-mcp.png)

<details>
<summary>Expand to view Add MCP (JSON paste import), Test Connection & Tools dialogs</summary>

Paste `mcpServers` JSON snippets to auto-fill fields and convert secrets into credentials; click **Test connection** to diagnose handshake latency and errors, or click the **Connected · N tools** pill to search exposed tools.

![Add MCP modal with JSON paste import](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-mcp-add.png)

![MCP connection test diagnostic modal](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-mcp-probe.png)

![MCP tools dialog](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-mcp-tools.png)

</details>

### Curated Skills & Grouped Management

Browse 500 curated All Time skills from skills.sh under **Skills → Featured** with category/source filters and zero-CLI direct installation, or switch to **Installed** to manage skills grouped by source.

![Global Skills Featured page](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-skills.png)

<details>
<summary>Expand to view Direct Install modal, Installed Skills & Conversation Skills tab</summary>

Choose global DSH, shared `.agents`, or project-level `.dsh/skills` in the install modal; view **User / Project / Bundled** groups and delete local skills safely via modal confirmation.

![Curated Skill direct install modal](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-skills-install.png)

![Installed Skills grouped management](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-skills-installed.png)

![Conversation Skills tab](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/conversation-skills.png)

</details>

### Ecosystem Directory

Browse curated standalone applications, mobile, desktop, terminal, and IDE extensions across the DSH ecosystem under the **Ecosystem** tab, with direct links to each repository or homepage.

![DSH Ecosystem directory view](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-ecosystem.png)

### Marketplace Settings & Sidebar Shortcut

Toggle the AI discovery assistant, community catalog, randomized featured home page, prerelease update tracking, and anonymous telemetry in **Settings**, or open the marketplace anytime from the right sidebar inside a conversation.

![Marketplace settings view](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-settings.png)

<details>
<summary>Expand to view the Right Sidebar shortcut</summary>

![Right sidebar entry](https://raw.githubusercontent.com/bruc3van/dsh-market-pro/master/assets/screenshots/marketplace-sidebar.png)

</details>

## Usage Notes

- **Security reminder**: Catalog inclusion verifies that a project is a DSH plugin, not that it is safe. Always review a plugin's source and requested permissions before installing.
- **About AI review**: AI review is an optional post-install check on local plugin files to help you assess risk; it cannot prevent or undo code that has already executed during installation.
- **Anonymous telemetry**: Enabled by default, sending a daily heartbeat (local random install ID, plugin & DSH version, host type, OS, locale), official-catalog public plugin / built-in curated skill / built-in curated MCP install outcomes (mapping failures strictly to closed, privacy-safe error codes), closed-enum share-card actions (open, copy image, copy text prompt, cancel, card theme, and stack/single mode), and curated **Ecosystem** outbound link clicks (normalized `owner/repo` slug and link kind only) to [dsh-market-pro.com](https://dsh-market-pro.com) to measure adoption and improve compatibility. It never collects chats, file paths, secrets, raw error stacks, private plugins, custom skills/MCPs, or your share signature or plugin list. Turn it off anytime under **Settings → Anonymous Usage Telemetry** (stops immediately and clears the local ID) or via `DO_NOT_TRACK=1` / `DSH_MARKET_TELEMETRY=0` / `DSH_TELEMETRY_DISABLED=1` / `CI=true`. See [PRIVACY.md](https://github.com/bruc3van/dsh-market-pro/blob/master/PRIVACY.md) for exact payload examples.

## Related Projects

- **[DSH Market Pro Web Directory](https://dsh-market-pro.com/en/)**: Browse all 30,000+ verified DSH plugins, 500 curated Agent Skills, 500 curated MCP servers, and the Discover subscription feed online.
- **[DSH Desktop Pro](https://github.com/bruc3van/dsh-desktop-pro)**: Standalone DeepSeek Harness desktop client.
- **[awesome-dsh-plugin-pro](https://github.com/bruc3van/awesome-dsh-plugin-pro)**: Verified DSH community plugin catalog and data source for this market.
- **[deepseek-harness](https://github.com/deepseek-ai/deepseek-harness)**: Official DeepSeek Harness repository.

## License

[MIT](https://github.com/bruc3van/dsh-market-pro/blob/master/LICENSE)
