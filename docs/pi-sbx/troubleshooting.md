# 故障排查

按现象定位；先使用只读诊断命令（`Agent 可直接执行`），确认原因后再执行写操作。步骤模板与审批门标记见 `README.md`；涉及写操作时附上作用/影响/撤销与审批门。

- 平台验证状态：macOS 为主要验证平台（kit 0.2.0 于 2026-12-31 完成沙箱创建、doctor、uv、Herdr TUI/App 与 cleanup 实机验证；真实模型调用因宿主 secret 被网关 401 拒绝未通过；Orca 回归本轮跳过。kit 0.3.0 新增 pstack-claude、mattpocock 27 技能、Bun 1.5.0、commander 缓存与 pstack 模型表，已于 2027-01-01 在 macOS sbx 沙箱实机通过 doctor、`pi list`、技能与 pstack 脚本冒烟，详见 `README.md`「验证状态」）；Linux 按文档推导未实测；Windows 未纳入支持矩阵（保留 `pi-sbx.ps1` 说明）。
- 验证环境清理清单见本页第 9 节（与 `operations.md` 第 10 节、`herdr.md` 第 9 节、`ai-agent-runbook.md` 第 6 节一致）。

## 1. kit 构建与创建失败

### `OCI exporter is not supported for the docker driver`

- 原因：Docker Desktop/Engine 当前 buildx builder 是 `docker` driver（未启用 containerd image store），不支持 `sbx` source-form kit 的 `--output type=oci`。
- 处理：

```bash
docker buildx ls
docker buildx create --name sbx-builder --driver docker-container
docker buildx use sbx-builder
# 重试 sbx run/validate
docker buildx use desktop-linux   # 完成后恢复默认 builder
```

| 命令 | 作用 | 影响 | 撤销 | 审批门 |
|---|---|---|---|---|
| `docker buildx create --name sbx-builder --driver docker-container` | 创建支持 OCI 的 builder | 写 `~/.docker/buildx`；首次构建拉取 `moby/buildkit:buildx-stable-1` 并启动 BuildKit 容器 | `docker buildx rm sbx-builder` | `需人工确认` |
| `docker buildx use sbx-builder` / `docker buildx use desktop-linux` | 切换当前 builder | 修改当前默认 builder | 切回原 builder | `需人工确认` |

### 构建超时：`resolve image config for docker-image://docker.io/docker/sandbox-kit:3: DeadlineExceeded`

- 原因：宿主机直连 Docker Hub 超时（常见于需要本地代理的网络），`docker pull` 走 Docker Desktop 代理但 `docker buildx` 客户端解析前端镜像时未走代理。
- 处理：给执行 `sbx` 的进程设置宿主机代理（`HTTPS_PROXY`/`HTTP_PROXY`/小写变量，值为宿主机代理地址，如 `http://127.0.0.1:<proxy-port>`）；或确认 `sbx-builder` 可访问 registry。也可先 `docker pull docker.io/docker/sandbox-kit:3` 验证 Docker daemon 访问正常。
- 影响：仅本次命令环境变量；不写入持久配置。

### `sbx setup ssh` 报 `the sandboxd SSH endpoint is disabled or unavailable`

- 原因：宿主 `feature.ssh` 未启用（macOS 实测 `sbx` v0.57.0 默认可能为禁用）。
- 处理（审批门：`需人工确认`）：

```bash
sbx settings set feature.ssh true
sbx daemon restart
sbx setup ssh
```

- 作用/影响/撤销：开启 sandboxd SSH 端点并重启 daemon（运行中沙箱终端短暂中断；无沙箱时无影响）；撤销：`sbx settings unset feature.ssh && sbx daemon restart`。预期 `sbx setup ssh` 输出 `SSH Status: enabled`，`ssh <name>.sbx -- 'echo ok'` 返回 `ok`。

### `sbx kit validate --offline` 报 `this load path has no kit builder configured` / `spec.yaml is required`

- 原因：`--offline` 在 v0.57.0 对 v3 source kit 仍需要 kit builder；`spec.yaml` 报错通常是描述符 YAML 解析失败（例如 `description` 含未加引号的 `: `）导致被误判为 v2 artifact。
- 处理：检查 YAML 语法（如 `ruby -ryaml -e 'YAML.load_file("sbx/pi-env/pi-env.yaml")'`），使用非 `--offline` 的 `sbx kit validate ./sbx/pi-env ...`（需要 builder 与代理）。

### install hook 失败

- 查看创建输出中的 `✗` 行与捕获输出；完整日志在沙箱内：
  - `/var/log/sbx-kits/<kit>/install-<n>.log`（`<n>` 从 0 开始；`kit=pi-env` 的 install-system 通常是 `install-0.log`，install-agent 是 `install-1.log`）
  - `/var/log/sbx-kit-startup.log`（startup hook）
- 复现命令示例（创建输出会给出）：

```bash
sbx exec <name> -- cat /var/log/sbx-kits/pi-env/install-1.log
sbx -D run -d --name <test-name> --kit ./sbx/pi-env ... sbx/pi:latest /tmp/ws
```

- 常见历史问题：0.1.0 旧版 hook 使用 Poetry；0.2.0 已完全切换为 uv，如仍看到 `poetry` 报错请确认使用的是 kit 0.2.0 并重建沙箱（`sbx rm` + 同名创建，审批门：`需人工确认`）。
- herdr-core 安装失败：查看 install 日志中的 `releases.herdr.dev` 请求；确认 `pi-env.yaml` `install.allow` 含 `releases.herdr.dev:443`。运行时不放行该域，不要在沙箱内直接运行安装脚本；见 `herdr.md` 第 5.2、7 节。

### 安装期网络请求被拒绝

- 现象：创建输出末尾提示 `Network requests were blocked during this operation: ...`；apt/npm/pipx/rustup 失败。
- 检查：`sbx policy log <name>`（按沙箱名位置参数）查看拒绝主机；核对 `sbx/pi-env/pi-env.yaml` 的 `install.allow` 是否包含所需主机；常见需放行：`deb.debian.org:80`、`dhi.io:80`、`registry.npmjs.org:443`、`pypi.org:443`、`files.pythonhosted.org:443`、`nodejs.org:443`、`github.com:443`、`codeload.github.com:443`、`objects.githubusercontent.com:443`、`release-assets.githubusercontent.com:443`、`sh.rustup.rs:443`、`static.rust-lang.org:443`、`releases.herdr.dev:443`（仅 install 阶段）、`<gatewayHost>:<gatewayPort>`。
- 注意：`_http._tcp.gateway.docker.internal` 类警告可能来自沙箱内部探测，通常不影响创建；若后续步骤失败再排查。

## 2. 模型网关与密钥

| 现象 | 检查 | 处理 |
|---|---|---|
| `pi --list-models` 没有 `gateway/...` | `sbx exec <name> -- sh -lc 'echo ${#<apiKeyEnv>}'` 为 0；`sbx secret ls --host <host> --env-name <apiKeyEnv>` | 设置 secret（`models.md` 第 7 节）；已有沙箱需 `sbx rm` + 同名重建以注入占位符；`--sandbox` secret 需作用域正确 |
| `pi -p` 或网关返回 `401 Consumer authentication failed.`，响应头 `X-Auth-Failure: key_auth:unknown_api_key` | `sbx secret ls` 中该 host 的 secret 存在但值被网关拒绝（过期/错误/与当前网关不匹配）；无 auth 时为 `missing_api_key` | 请操作者用隐藏输入重新设置/轮换 secret（用 `sbx secret set-custom --value-stdin` 对同 host/env 重新设置会更新现有 secret），然后重试；Agent 不读取或写入密钥 |
| 误判 secret 存在 | `sbx secret ls` 无 secret 时输出 `No custom secrets found`（不是 `No secrets found`） | 以 `sbx secret ls --host ... --env-name ...` 实际输出为准；脚本/doctor 已兼容两种文案 |
| 401 | URL 是否 `/v1`、模型 ID 精确、`apiKeyEnv` 与 `--env` 一致、host 与 `gatewayHost` 一致、header 是否匹配 | 修正参数/secret；`pi -p "Reply with the word hello."` 复测 |
| 403 | 代理拒绝未绑定头的占位符；网关权限/额度 | 检查 `sbx secret set-custom --header ...` 绑定；查看网关权限；`sbx policy log <name>` |
| 超时/DNS | `sbx policy check network --sandbox <name> <gateway-host>:<gatewayPort>`；`sbx policy log <name>` | 修正 `gatewayHost`/`gatewayPort`/`gatewayBaseUrl`；必要时 `sbx policy allow network --sandbox <name> <host>`（避免 `**`） |
| 启动探测失败但手动可用 | `/var/log/sbx-kit-startup.log` 的 `model probe` 警告；`.pi-env.json` `metadata.sources` | 显式传 `contextWindow`/`maxTokens`/`reasoning`；确认启动时 secret 已存在；检查网关 `/models` |
| `pi --list-models` 输出是表格 | 表格列为 `provider model context max-out thinking images`，不是 `provider/model` | 用 `grep gateway` 或按列匹配；`doctor` 已用 awk 匹配前两列 |
| `[1m]` 模型 ID 选不中 | `[` `]` 被 Pi `--model` 当 glob | 使用无括号模型 ID；或确认精确 ID 行为（见 `models.md`） |
| `/compatible` 端点 401/404 | `/compatible` 是 Anthropic 兼容端点；Pi 默认 `openai-completions` 走 `/v1` | 使用 `/v1` + 无括号模型；或按 `api: anthropic-messages` 配置并验证认证头 |
| 探测日志出现 401（install 阶段） | 实测 install hook 中自定义 secret 代理注入尚未生效；install 阶段探测会 401 | 已改为 startup hook 探测（`refresh-config.mjs`）；install 阶段仅写基线配置，启动后刷新；检查启动日志是否 `ok` |
| 需要 HTTP 明文网关 | `allowInsecureHttp` 与 `secret.allowPlaintextHTTP` | 默认拒绝 `http://`；如必须使用：kit 设 `allowInsecureHttp=true`，宿主机 `sbx settings set secret.allowPlaintextHTTP true`（风险自担，撤销 `sbx settings unset secret.allowPlaintextHTTP`） |

## 3. 网络策略与其他语言仓库

- 只读检查：

```bash
sbx policy check network --sandbox <name> <host>:443
sbx policy log <name>
```

- 放行/撤销：

| 命令 | 作用 | 影响 | 撤销 | 审批门 |
|---|---|---|---|---|
| `sbx policy allow network --sandbox <name> <host>` | 允许该沙箱访问 host | 写沙箱级本地策略 | `sbx policy rm network --sandbox <name> --resource <host>` | `需人工确认` |
| `sbx policy rm network --sandbox <name> --resource <host>` | 删除规则 | 移除放行/拒绝规则 | 按需重新添加 | `需人工确认` |

- 默认拒绝的常见仓库：Maven Central `repo1.maven.org:443`、NuGet `api.nuget.org:443`、Swift `download.swift.org:443`；需要时按上表放行（可指定端口 `host:443`）。
- 已放行（全局策略/pi kit）：PyPI、npm、crates.io/index.crates.io/static.crates.io、Go proxy/sum、RubyGems、Packagist、pub.dev、Hex、rustup/static.rust-lang.org、Docker Hub、GitHub 等；`deb.debian.org:80`/`dhi.io:80` 由 pi kit 放行。
- 不要使用 `**` 通配放行。

## 4. Python / uv / pip

| 现象 | 原因/检查 | 处理 |
|---|---|---|
| `pip install requests` 失败：`Could not find an activated virtualenv (required)` | `PIP_REQUIRE_VIRTUALENV=true`（预期行为） | 用 `uv add <package>` + `uv sync`，或用 `uv run pip ...`/venv 内 pip |
| `uv --version` 不是 0.14.0 或命令缺失 | pipx 安装失败或 PATH 未包含 `~/.local/bin` | `bash -lc 'command -v uv; uv --version'`；检查 `/var/log/sbx-kits/pi-env/install-1.log`；重建沙箱（审批门：`需人工确认`） |
| `uv python find 3.15.3` 失败 | install hook 的 `uv python install 3.15.3` 未成功或网络被拒 | `bash -lc 'uv python install 3.15.3'` 重试；检查 `sbx policy log <name>`；确认 `github.com:443`/`objects.githubusercontent.com:443`/`release-assets.githubusercontent.com:443` 放行 |
| `UV_PYTHON` 未生效（`bash -lc 'echo $UV_PYTHON'` 为空） | `/etc/sandbox-persistent.sh` 未写入或使用非登录 shell | 检查 `/etc/sandbox-persistent.sh` 的 `# pi-env: env` 片段应含 `export UV_PYTHON=3.15.3`；用 `bash -lc`；重建沙箱 |
| 项目虚拟环境不在项目内 | 使用了其他工具或手动指定了外部 venv | uv 默认在项目目录创建 `.venv`；删除旧 venv 后 `uv sync`/`uv venv`；`ls -la .venv` 核对 |
| Poetry 格式项目无法直接 `uv sync` | `pyproject.toml` 仍是 `[tool.poetry]` | 优先 `uvx migrate-to-uv` 后 `uv sync`；不转换时 `uv venv && uv pip install -e .` |
| `uvx migrate-to-uv` 失败 | 网络/项目写法差异 | 检查 PyPI 放行与错误；回退 `uv venv && uv pip install -e .`；需要时手工转 PEP 621 |
| 源码构建缺少 `Python.h`/`libpq`/`lxml` | 缺少系统开发库 | `sudo apt-get install -y python3-dev libpq-dev libxml2-dev libxslt1-dev libjpeg-dev zlib1g-dev cmake`（审批门：`需人工确认`） |
| 镜像源不可达 | 自定义 `PIP_INDEX_URL`/`UV_INDEX_URL` 主机未放行 | `sbx policy allow network --sandbox <name> <mirror-host>`（审批门：`需人工确认`）；不要写镜像凭据到仓库 |
| 系统 Python 是 3.13 | 预期：Debian 13 系统 Python 保留；项目默认解释器由 uv 提供 3.15.3 | 用 `uv run python -c "import sys; print(sys.version)"`；检查 `uv python find 3.15.3` 与 `UV_PYTHON` |
| 旧版提示 `poetry: command not found` | kit 0.2.0 已移除 Poetry | 不要安装 Poetry；按 `global-config.md` 第 2 节使用 uv；旧沙箱需重建 |

## 5. Node / fnm / Rust

| 现象 | 原因/检查 | 处理 |
|---|---|---|
| `fnm use` 报 `We can't find the necessary environment variables to replace the Node version` | 缺少 `FNM_MULTISHELL_PATH` | 持久化 env 已设置 `FNM_MULTISHELL_PATH=$FNM_DIR/multishell` 并创建符号链接；重建沙箱；检查 `/etc/sandbox-persistent.sh` 与 `readlink "$FNM_MULTISHELL_PATH"` |
| `fnm install` 下载失败 | `nodejs.org:443` 被策略拒绝或网络超时 | 检查 `sbx policy log <name>`；确认 install.allow 含 `nodejs.org:443` |
| `pi` 在 Node 26 下启动失败 | 兼容性问题 | install hook 会回退 `fnm default 24.24.0` 并暴露 `node26`；检查 `node --version`、`fnm list`；查看安装日志；必要时在 `install-agent.sh` 调整回退策略 |
| `node` 仍是 v24.24.0 | 非登录 shell PATH 未包含 fnm（`sh -c` 可能走 `/usr/bin/node`） | 用 `bash -lc`（持久化 env 生效）或 `fnm use 26.15.1`；`doctor` 接受回退（`node26`） |
| Rust 工具链/组件缺失 | rustup 安装失败或网络被拒 | 检查 `rustc --version`；`rustup component add rust-analyzer clippy rustfmt --toolchain 1.100.1`；确认 `static.rust-lang.org`/`sh.rustup.rs` 放行 |
| `cargo install` 工具重建后丢失 | `~/.cargo/bin` 不在卷内 | 写入 kit 钩子或 companion mixin；或每次重建后重装 |

## 6. Pi 包、MCP、状态栏

| 现象 | 检查/处理 |
|---|---|
| `pi list` 缺少包 | 查看 `/var/log/sbx-kits/pi-env/install-1.log` 中 `pi update --extensions` 警告；在沙箱内运行 `pi update --extensions`；检查 `settings.json` 的 `packages` 是否被覆盖；确认 `registry.npmjs.org:443` 与 `github.com:443` 可达 |
| Superpowers git 包拉取失败 | 确认 `github.com:443` 放行；重试 `pi update --extensions`；备选 `npm:@tsubus/pi-superpowers@7.0.2`（需改 kit 后重建） |
| `pi mcp list` 失败/未连接 | 确认 pi kit 的 mcp-gateway 已注册；`pi mcp list` 应显示 `mcp-gateway: connected, 5 tools`；查看 `~/.pi/agent/mcp.json`；重建沙箱 |
| 状态栏不显示 | 仅 TUI（terminal surface）显示；在 Pi TUI 执行 `/statusline on`；检查 `extensions/pi-statusline/config.json`；确认没有其他 footer 扩展同时启用（`pi config`） |
| 状态栏配置丢失 | 配置在卷 `~/.pi/agent/extensions/pi-statusline/config.json`，跨 `sbx rm` 保留；若被覆盖，检查 install hook 的 `if [ ! -f ... ]` 条件 |
| 语言服务器未被 `pi-lens` 发现 | 确认可执行文件在 PATH（`command -v rust-analyzer pyright-langserver typescript-language-server`）；`pi-lens` 会按项目语言查找；其他语言服务器（如 `gopls`、`clangd`、`jdtls`）需安装并放入 PATH；在 Pi 中用 `/lens-toggle` 或 `--no-lens` 检查 |
| `pi --list-models` 为空/只有 anthropic | 见第 2 节 secret/模型配置；`pi --list-models` 依赖 `<apiKeyEnv>` 非空才列出 gateway 模型 |

### 6.1 pstack-claude、mattpocock 技能与 Bun

| 现象 | 原因/检查 | 处理 |
|---|---|---|
| `doctor` 报 `FAIL: bun (missing: 1.5.0)` / `bun: command not found` | `npm install -g bun@1.5.0` 失败或 PATH 未包含 npm 全局 bin | 读取 `/var/log/sbx-kits/pi-env/install-1.log`；确认 `registry.npmjs.org:443` 放行；重建沙箱；`bash -lc 'command -v bun; bun --version'` 应为 `1.5.0` |
| `doctor` 报 `FAIL: package:pstack-claude` 或 `pstack-skill` 缺失 | `pi update --extensions` 未成功安装 git 包 | 检查 `settings.json` 是否含 `git:github.com/michael-denyer/pstack-claude@v1.0.4`；在沙箱内运行 `pi update --extensions`（审批门：`需人工确认`）；确认 `github.com:443` 可达；必要时重建 |
| `doctor` 报 `FAIL: mattpocock-skills` | `~/.pi/agent/skills/` 缺少 27 个内置技能之一 | 确认使用的是 kit 0.3.0 且 `packageProfile=baseline`；检查 `sbx/pi-env/skills/` 是否包含对应技能；重建沙箱 |
| `doctor` 报 `FAIL: commander-cache` | install hook 未找到 pstack 脚本目录或 `bun install --frozen-lockfile --production` 失败 | 确认 `pi update --extensions` 已安装 pstack 包（路径 `~/.pi/agent/git/github.com/michael-denyer/pstack-claude/plugins/pstack/skills/poteto-mode/scripts/`）；在沙箱内检查 `~/.cache/pstack/poteto-mode-tools/*/ready-*/node_modules/commander/package.json`；重建沙箱 |
| pstack 技能调用 `watch-pr`/`ship-pr` 报需要 bun | 使用了 minimal profile 或 Bun 安装失败 | `bash -lc 'bun --version'` 应为 `1.5.0`；baseline 才安装 Bun；重建或手动 `npm install -g bun@1.5.0`（审批门：`需人工确认`） |
| pstack 子代理报 `Unknown model` / `No Pi model mapped` | `~/.pi/agent/pstack-models.md` 缺失、被项目 `.claude/pstack-models.md` 覆盖，或 `pi models:` 未映射到网关模型 | 检查 `pi models: opus=<providerId>/<defaultModelId>` 等四个别名；重建沙箱生成默认表，或编辑该表；确认 `pi --list-models` 含目标模型（详见 `models.md` 6.1 节） |
| mattpocock 工程技能提示先运行 `/setup-matt-pocock-skills` | 当前项目尚未配置 `docs/agents/*`（上游要求的 per-repo 配置） | 在项目内运行 `/skill:setup-matt-pocock-skills`，按提示选择 issue tracker（GitHub 需 `gh`，GitLab 需按需安装 `glab`）、triage 标签与 domain 文档布局；沙箱不预写项目文件 |
| 技能名重复或 `/skill:tdd` 等歧义 | pstack 有 `tdd`/`teach`，kit 有 `code-review`；内置 mattpocock 已重命名 | 使用 `matt-code-review`、`matt-tdd`、`matt-teach` 调用内置 mattpocock 对应技能；pstack 的 `tdd`/`teach` 与 kit 的 `code-review` 保持原名；`pi` 启动日志若提示重名，检查是否手动复制了未重命名的上游技能 |
| 想使用上游 `in-progress`/`misc` 技能 | 默认只内置稳定 27 个 | 按需运行 `npx skills@latest add mattpocock/skills --skill=<name>` 或复制到用户/项目技能目录（审批门：`需人工确认`）；`misc/git-guardrails-claude-code` 仅面向 Claude Code |

## 7. Orca 与终端

| 现象 | 处理 |
|---|---|
| Orca 找不到 SSH 目标 | SSH 目标只能 GUI 添加（Settings → SSH → Add Target：`<name>.sbx` / `_default_user_`）；先 `sbx setup ssh` 与 `ssh <name>.sbx -- echo ok` |
| `orca agent installed` 无 `pi` | 确认沙箱运行、SSH 连通、Orca relay 已安装（重开 worktree/重新连接） |
| `orca agent models` 无 gateway 模型 | 设置 secret 并重建沙箱；`pi --list-models` 确认 |
| `agent_launch_surface_unavailable` | 使用 `--surface terminal` |
| 终端起不来/node-pty | 确认 `g++ --version`；install-system 已装 build-essential；重建沙箱 |
| `agent_no_transcript` / `agent send` 拒绝 | Orca 不支持读取 Pi 转录/发送到 terminal agent；读会话 JSONL 或 `orca terminal read --screen`；发送用 `orca orchestration send --to term_<handle>`（按 help） |
| `sbx stop` 后 Orca 连接失败 | 没有 `sbx start`；用 `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动；重新打开 Orca 终端 |
| 重建后 `Could not connect to the remote Orca runtime` | Orca worktree/relay 在沙箱根文件系统，随 `sbx rm` 删除；在 Orca GUI 重建 worktree/连接；会话文件仍在卷内；建议项目放宿主挂载路径 |
| 模型 ID 含 `[` `]` | 使用无括号 ID；见 `models.md` |

## 7.1 Herdr（`hc` / Herdr App）

详细排错见 `herdr.md` 第 7 节；常见项速查：

| 现象 | 检查/处理 |
|---|---|
| `herdr-core: command not found` / `hc: command not found` | `sbx exec <name> -- bash -lc 'herdr-core --version && hc --version'`；期望 `hc 0.1.23`；若无，确认 kit 0.2.0 与 install 日志，重建沙箱（审批门：`需人工确认`）或按 `herdr.md` 5.2 节 `sbx cp` 补装 |
| `hc run --on <name>.sbx` 报 `machine_unknown: unknown machine "<name>.sbx"` | `hc 0.1.23` 默认以短名 `<name>` 注册 machine | 用 `hc machine ls --json` 的 `name`（默认 `<name>`）作为 `--on`/`hc machine rm`/cleanup 的 machine 名 |
| `hc machine add` SSH 连接失败 | `ssh -o BatchMode=yes <name>.sbx -- echo ok`；`sbx setup ssh`（审批门：`需人工确认`）后重试 |
| machine 显示 `needs_login` | `hc machine login <machine>`（审批门：`需人工确认`） |
| 重建沙箱后 Herdr 显示旧 machine | `hc machine rm <name>` 后 `hc machine add <name>.sbx --temp`（或非 temp 以在 Herdr App 可见；审批门：`需人工确认`）；或运行 `cleanup` |
| 安装期访问 `releases.herdr.dev` 被拒绝 | 确认 `pi-env.yaml` `install.allow` 含 `releases.herdr.dev:443`；更新 kit 后重建；运行时不放行该域 |
| `herdr-app do space.new` 参数错误/machine 不存在 | `herdr-app commands` 查看参数；`hc machine ls --json` 确认 machine（短名 `<name>`）；`--temp` machine 不进入 Herdr App，需非 temp `hc machine add <name>.sbx` 或 Settings → Machines |
| Herdr 中 Pi 报 `No API key found for the selected model` | 检查 `/etc/sandbox-persistent.sh` 是否含 `export <apiKeyEnv>`（kit 0.2.0 install hook 写入占位符）；重建沙箱并用 `hc exec --on <name> bash -lc 'echo ${#<apiKeyEnv>}'` 核对 |

## 8. 诊断命令速查

| 命令 | 作用 | 影响/撤销 | 审批门 |
|---|---|---|---|
| `sbx ls` / `sbx inspect <name>` | 查看沙箱状态/配置 | 只读 | `Agent 可直接执行` |
| `sbx exec <name> -- <cmd>` | 沙箱内检查 | 只影响沙箱；可能自动启动已停止沙箱 | `Agent 可直接执行`（只读命令）/ `需人工确认`（写沙箱） |
| `sbx policy check network --sandbox <name> <host>:443` | 检查网络策略 | 只读 | `Agent 可直接执行` |
| `sbx policy log <name>` | 查看代理放行/拒绝日志 | 只读 | `Agent 可直接执行` |
| `sbx secret ls --host <host> --env-name <env>` | 检查 secret 存在性 | 只读；不要打印值 | `Agent 可直接执行` |
| `sbx volume ls --sandbox <name>` | 查看保留卷 | 只读 | `Agent 可直接执行` |
| `sbx kit validate ./sbx/pi-env ...` | 校验 kit（写操作，需审批） | 构建并使用缓存；可能创建 `sbx-kit-builder`；需 builder；缓存清理 `sbx kit builder rm` | `需人工确认` |
| `node --test sbx/pi-env/tests/` / `bash scripts/sbx/tests/pi-sbx.test.sh` | 本地测试 | 只读/写临时目录 | `Agent 可直接执行` |
| `sbx -D run ...` | 调试创建/安装输出 | 创建沙箱；清理 `sbx rm` | `需人工确认` |
| `sbx diagnose` | 宿主机诊断 | 只读（按 CLI 行为） | `Agent 可直接执行` |
| `cat /var/log/sbx-kits/.../install-*.log`（沙箱内） | 安装日志 | 只读 | `Agent 可直接执行` |
| `cat /var/log/sbx-kit-startup.log`（沙箱内） | 启动日志（含元数据刷新） | 只读 | `Agent 可直接执行` |

## 9. 验证环境清理

前置条件：已完成验证，并确认 `herdr-app ls`、`hc ls`、`sbx ls` 中哪些项属于本次验证。完整说明见 `operations.md` 第 10 节。

1. **GUI 项（`需人工 GUI`）**：关闭 Herdr App 验证 space（GUI 或经确认的 `herdr-app do space.close`）；在 Orca 移除验证用 target/worktree/终端。
2. **预览（`Agent 可直接执行`）**：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --dry-run
```

- 预期输出：打印 `+ sbx rm --force <name>`、`+ hc machine rm <name>`；可选 `--volume`/`--ssh-config` 预览；不调用 `sbx`/`hc`。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

3. **执行（`需人工确认`）**：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes [--machine <alias>] [--volume] [--ssh-config]
```

- 前置条件：第 1 步完成；dry-run 已审阅；操作者批准。
- 预期输出：`sbx rm --force <name>`；`hc machine rm <machine>`（未注册时打印 `Herdr machine '<machine>' is not registered; skipping hc machine rm`）；`--volume` 时删除保留卷；`--ssh-config` 时执行 `sbx setup ssh remove`；最后打印仍需人工处理项。
- 作用/影响/撤销：删除沙箱（含沙箱内 herdr-core、Orca worktree/relay）；移除 Herdr machine 注册；默认保留卷；`--volume` 永久删除 `/home/agent/.pi/agent`（会话/配置/Pi 包，不可恢复）；`--ssh-config` 移除 `~/.ssh/config` 托管块（撤销：`sbx setup ssh`）。撤销：同名重建并重新 `hc machine add`；卷/SSH 配置无法由脚本恢复。
- 审批门：`需人工确认`（非 TTY 需 `--yes`；`--volume` 有"永久删除"警告）。

4. **收尾核对（`Agent 可直接执行`）**：`sbx ls --json`、`hc machine ls --json`、`sbx volume ls --sandbox <name>`、`herdr-app ls`。

| 现象 | 处理 |
|---|---|
| `cleanup` 报 `hc not found` | 宿主机未安装 `hc`：脚本跳过 machine 移除并提示；按提示手动执行 `hc machine rm <machine>` 或安装 Herdr |
| `cleanup` 提示 machine 未注册 | 正常（本次未用 Herdr 或已移除）；继续 |
| `cleanup --volume` 提示没有保留卷 | 卷已被删除或从未创建；继续 |
| `cleanup` 后 Orca/Herdr App 仍显示验证项 | 这些是 GUI 项，需按第 1 步由人在应用内关闭/移除 |
