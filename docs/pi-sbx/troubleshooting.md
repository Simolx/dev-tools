# 故障排查

按现象定位；先使用只读诊断命令，确认原因后再执行写操作。涉及宿主机写操作时附上作用/影响/撤销方式。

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

| 命令 | 作用 | 影响 | 撤销 |
|---|---|---|---|
| `docker buildx create --name sbx-builder --driver docker-container` | 创建支持 OCI 的 builder | 写 `~/.docker/buildx`；首次构建拉取 `moby/buildkit:buildx-stable-1` 并启动 BuildKit 容器 | `docker buildx rm sbx-builder` |
| `docker buildx use sbx-builder` / `docker buildx use desktop-linux` | 切换当前 builder | 修改当前默认 builder | 切回原 builder |

### 构建超时：`resolve image config for docker-image://docker.io/docker/sandbox-kit:3: DeadlineExceeded`

- 原因：宿主机直连 Docker Hub 超时（常见于需要本地代理的网络），`docker pull` 走 Docker Desktop 代理但 `docker buildx` 客户端解析前端镜像时未走代理。
- 处理：给执行 `sbx` 的进程设置宿主机代理（`HTTPS_PROXY`/`HTTP_PROXY`/小写变量，值为宿主机代理地址，如 `http://127.0.0.1:<proxy-port>`）；或确认 `sbx-builder` 可访问 registry。也可先 `docker pull docker.io/docker/sandbox-kit:3` 验证 Docker daemon 访问正常。
- 影响：仅本次命令环境变量；不写入持久配置。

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

- 常见历史问题：Poetry 2.5.3 的 `poetry config` 不支持 `--global`（已修复为 `poetry config virtualenvs.in-project true`）；如果本地旧版 hook 仍有该行，重建/更新 kit。

### 安装期网络请求被拒绝

- 现象：创建输出末尾提示 `Network requests were blocked during this operation: ...`；apt/npm/pipx/rustup 失败。
- 检查：`sbx policy log <name>`（按沙箱名位置参数）查看拒绝主机；核对 `sbx/pi-env/pi-env.yaml` 的 `install.allow` 是否包含所需主机；常见需放行：`deb.debian.org:80`、`dhi.io:80`、`registry.npmjs.org:443`、`pypi.org:443`、`files.pythonhosted.org:443`、`nodejs.org:443`、`github.com:443`、`codeload.github.com:443`、`objects.githubusercontent.com:443`、`release-assets.githubusercontent.com:443`、`sh.rustup.rs:443`、`static.rust-lang.org:443`、`<gatewayHost>:<gatewayPort>`。
- 注意：`_http._tcp.gateway.docker.internal` 类警告可能来自沙箱内部探测，通常不影响创建；若后续步骤失败再排查。

## 2. 模型网关与密钥

| 现象 | 检查 | 处理 |
|---|---|---|
| `pi --list-models` 没有 `gateway/...` | `sbx exec <name> -- sh -lc 'echo ${#<apiKeyEnv>}'` 为 0；`sbx secret ls --host <host> --env-name <apiKeyEnv>` | 设置 secret（`models.md` 第 7 节）；已有沙箱需 `sbx rm` + 同名重建以注入占位符；`--sandbox` secret 需作用域正确 |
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

| 命令 | 作用 | 影响 | 撤销 |
|---|---|---|---|
| `sbx policy allow network --sandbox <name> <host>` | 允许该沙箱访问 host | 写沙箱级本地策略 | `sbx policy rm network --sandbox <name> --resource <host>` |
| `sbx policy rm network --sandbox <name> --resource <host>` | 删除规则 | 移除放行/拒绝规则 | 按需重新添加 |

- 默认拒绝的常见仓库：Maven Central `repo1.maven.org:443`、NuGet `api.nuget.org:443`、Swift `download.swift.org:443`；需要时按上表放行（可指定端口 `host:443`）。
- 已放行（全局策略/pi kit）：PyPI、npm、crates.io/index.crates.io/static.crates.io、Go proxy/sum、RubyGems、Packagist、pub.dev、Hex、rustup/static.rust-lang.org、Docker Hub、GitHub 等；`deb.debian.org:80`/`dhi.io:80` 由 pi kit 放行。
- 不要使用 `**` 通配放行。

## 4. Python / Poetry / pip

| 现象 | 原因/检查 | 处理 |
|---|---|---|
| `pip install requests` 失败：`Could not find an activated virtualenv (required)` | `PIP_REQUIRE_VIRTUALENV=true`（预期行为） | 使用 `poetry add` / `poetry run pip`；或先 `poetry env use 3.15.3` |
| `poetry env use 3.15.3` 找不到 Python | `poetry python list` 是否含 3.15.3；`poetry python install 3.15.3` 是否成功 | 重新 `poetry python install 3.15.3`；失败则 `uv python install 3.15.3` + `poetry env use "$(uv python find 3.15.3)"` |
| `poetry python install` 网络失败 | 代理/策略阻止 GitHub release assets | 检查 `sbx policy log <name>`；确认 install.allow 含 github/objects/release-assets；重试或使用 uv 回退 |
| 源码构建缺少 `Python.h`/`libpq`/`lxml` | 缺少系统开发库 | `sudo apt-get install -y python3-dev libpq-dev libxml2-dev libxslt1-dev libjpeg-dev zlib1g-dev cmake` |
| 镜像源不可达 | 自定义 `PIP_INDEX_URL`/`UV_INDEX_URL`/Poetry source 主机未放行 | `sbx policy allow network --sandbox <name> <mirror-host>`；不要写镜像凭据到仓库 |
| 系统 Python 是 3.13 | 预期：Debian 13 系统 Python 保留；项目用 Poetry 管理 3.15.3 | 项目内 `poetry env use 3.15.3`；检查 `poetry env info --path` |
| 虚拟环境不在项目内 | `POETRY_VIRTUALENVS_IN_PROJECT` 未生效 | `bash -lc 'echo $POETRY_VIRTUALENVS_IN_PROJECT'` 应为 `true`；`poetry config virtualenvs.in-project true`；检查 `/etc/sandbox-persistent.sh` |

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

## 8. 诊断命令速查

| 命令 | 作用 | 影响/撤销 |
|---|---|---|
| `sbx ls` / `sbx inspect <name>` | 查看沙箱状态/配置 | 只读 |
| `sbx exec <name> -- <cmd>` | 沙箱内检查 | 只影响沙箱；可能自动启动已停止沙箱 |
| `sbx policy check network --sandbox <name> <host>:443` | 检查网络策略 | 只读 |
| `sbx policy log <name>` | 查看代理放行/拒绝日志 | 只读 |
| `sbx secret ls --host <host> --env-name <env>` | 检查 secret 存在性 | 只读；不要打印值 |
| `sbx volume ls --sandbox <name>` | 查看保留卷 | 只读 |
| `sbx kit validate ./sbx/pi-env ...` | 校验 kit（写操作，需审批） | 构建并使用缓存；可能创建 `sbx-kit-builder`；需 builder；缓存清理 `sbx kit builder rm` |
| `node --test sbx/pi-env/tests/` / `bash scripts/sbx/tests/pi-sbx.test.sh` | 本地测试 | 只读/写临时目录 |
| `sbx -D run ...` | 调试创建/安装输出 | 创建沙箱；清理 `sbx rm` |
| `sbx diagnose` | 宿主机诊断 | 只读（按 CLI 行为） |
| `cat /var/log/sbx-kits/.../install-*.log`（沙箱内） | 安装日志 | 只读 |
| `cat /var/log/sbx-kit-startup.log`（沙箱内） | 启动日志（含元数据刷新） | 只读 |
