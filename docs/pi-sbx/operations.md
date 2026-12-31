# 生命周期、持久化、更新与备份

本页说明沙箱的创建、启停、删除/重建、卷与持久化边界、文件复制、更新、备份迁移、安全注意事项与验证环境清理。步骤模板与审批门标记见 `README.md`；所有写操作列出作用/影响/撤销与审批门。

- 验证环境：`sbx` v0.57.0、kit `pi-env` 0.3.0、macOS。
- 已验证（2026-12-28，kit 0.1.0）：`sbx rm --force` 后同名重建挂回 `/home/agent/.pi/agent` 卷（`.persist-marker`、Pi 会话、状态栏配置保留）；`sbx stop` 后 `sbx exec` 自动启动；`sbx` v0.57.0 **没有 `sbx start` 子命令**。
- 验证状态（2026-12-31，kit 0.2.0）：macOS 实机完成同名重建（卷保留并重新挂接）、uv/herdr-core 验证；`cleanup --name pi-verify-20261231 --volume --ssh-config --yes` 实机清理演练通过（沙箱、Herdr machine、保留卷、SSH 配置均移除）。kit 0.3.0 新增 pstack-claude、mattpocock 27 技能、Bun 1.5.0、commander 缓存与 pstack 模型表，已于 2027-01-01 在 macOS sbx 沙箱实机验证（doctor 全 PASS、Pi 启动无冲突、`cleanup --volume --ssh-config` 清理通过），详见 `README.md`「验证状态」。

## 1. 创建与检查

### 创建（含参数完整示例）

```bash
# macOS/Linux 脚本方式（推荐；--dry-run 可先预览）
bash scripts/sbx/pi-sbx.sh create \
  --name <name> --workspace /path/to/workspace \
  --gateway-host <gateway-host> --gateway-url https://<gateway-host>/v1 \
  --model-id <model-id> --api-key-env <apiKeyEnv> \
  --kit-arg contextWindow=1048576 --kit-arg maxTokens=393216 \
  --kit-arg reasoning=true --kit-arg input=text+image \
  --kit-arg defaultThinkingLevel=high \
  --yes
```

等价原生命令（Windows/Linux/macOS 通用）：

```bash
sbx run -d --name <name> \
  --kit ./sbx/pi-env \
  --kit-arg pi-env.gatewayHost=<gateway-host> \
  --kit-arg pi-env.gatewayBaseUrl=https://<gateway-host>/v1 \
  --kit-arg pi-env.modelId=<model-id> \
  --kit-arg pi-env.apiKeyEnv=<apiKeyEnv> \
  sbx/pi:latest /path/to/workspace
```

- 前置条件：宿主机准备完成（`setup.md`）；网关 secret 已设置（`models.md`）；buildx builder 支持 OCI exporter。
- 预期输出：`✓ Created sandbox <name>`；`sbx ls` 显示运行中；install hooks 成功（uv 0.14.0、Python 3.15.3、herdr-core 0.1.23 等）。
- 作用：构建/加载 kit，创建并启动沙箱，挂载 workspace，创建/挂回卷，应用网络策略，运行 install/startup hooks。
- 影响：首次构建创建 buildx 构建缓存（若使用 `sbx-kit-builder` 则创建该沙箱）；拉取 `docker.io/sbx/pi` 镜像；占用磁盘/内存；workspace 读写挂载；`/home/agent/.pi/agent` 卷保留。
- 撤销：`sbx rm --force <name>`（卷保留）；`sbx kit builder rm`（清 kit 构建缓存）；`sbx volume rm <volume>`（删卷，数据不可恢复）。
- 资源限制：可加 `--cpus <n>`、`--memory <size>`（默认自动：按宿主机资源分配）。
- 非密钥参数可放 `--kit-args-file <file>`（每行 `name=value`；不要把 key 写入文件）。
- 审批门：`需人工确认`（脚本非 TTY 需 `--yes`；`--dry-run` 预览为 `Agent 可直接执行`）。

### 只读检查

```bash
sbx ls
sbx inspect <name>
sbx exec <name> -- cat /home/agent/.pi/agent/.pi-env.json
bash scripts/sbx/pi-sbx.sh doctor --name <name>
```

- 预期输出：`sbx ls` 显示运行状态；`sbx inspect` 的 `Kits` 含 pi 与 pi-env，`Configured host mounts` 含 workspace 与共享技能库，`Secrets` 可能不列自定义 secret（以 `sbx secret ls` 与 `doctor` 为准）；`doctor` 全 PASS（含 uv 0.14.0、`uv python find 3.15.3`、herdr-core 0.1.23、`persistent-env (true 3.15.3)`）。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

## 2. 启停与执行

```bash
sbx exec <name> -- sh -lc 'echo hello'    # 只影响沙箱；若沙箱已停止会自动启动
sbx stop <name>                            # 停止容器；文件与卷保留
sbx run --name <name>                      # 重新附加/启动（交互 TUI）
```

- **没有 `sbx start`**：`sbx start` 在 v0.57.0 不存在；用 `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动已停止的沙箱。
- 停止后 Orca 终端会断开/消失，需要重新启动 Orca 终端（详见 `orca.md`）。

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx exec <name> -- <cmd>` | 在沙箱内执行命令 | 只影响沙箱文件系统与卷；可能启动已停止沙箱 | 沙箱内状态可重建；`sbx rm` 清除非卷数据 | `Agent 可直接执行`（只读命令）/ `需人工确认`（写沙箱） |
| `sbx stop <name>` | 停止沙箱 | 停止容器；文件/卷保留；Orca/Herdr 终端断开 | `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动 | `需人工确认` |
| `sbx run --name <name>` | 重新附加/启动并打开 Pi TUI | 启动容器（如已停止）；不改变 kit 配置 | 退出 TUI 即可（`Ctrl+C`/退出） | `需人工确认` |

## 3. 删除与同名重建

```bash
sbx rm --force <name>
sbx volume ls --sandbox <name>
# 同名重建（使用相同 --name 与相同/兼容的 kit 参数与 workspace）
sbx run -d --name <name> --kit ./sbx/pi-env ... sbx/pi:latest /path/to/workspace
```

- 作用：删除沙箱容器与其中非卷文件；保留 `/home/agent/.pi/agent` 卷。
- 影响：删除沙箱根文件系统（系统包、`~/.local`、fnm、Rust 工具链、`/etc/sandbox-persistent.sh`、Orca worktree/relay 等不保留）；保留卷内 Pi 会话、扩展、状态栏配置、Pi 包、记忆；同名重建时 `sbx` 输出 `warning: existing data is retained ... and is reattached`。
- 撤销/清理：同名重建挂回卷；彻底删除用 `sbx volume rm <volume-name>`（不可恢复）；审批门：`需人工确认`（或使用 `cleanup --name <name> --yes` 一并移除 Herdr machine 注册）。

已验证重建流程：
1. 在沙箱写 `/home/agent/.pi/agent/.persist-marker`；
2. `sbx rm --force pi-env-test` → `sbx volume ls --sandbox pi-env-test` 显示卷 `MOUNTED=no`；
3. 同名重建 → `.persist-marker` 仍存在，`settings.json`/`models.json` 按参数重写，`extensions/pi-statusline/config.json` 保留，启动钩子刷新模型元数据；
4. 重建后 `doctor` 全 PASS。

注意：
- **不同名重建不共享卷**（卷按 owner scope + sandbox name + path 标识）。
- **Orca worktree 不在卷内**：`sbx rm` 后沙箱内 `/home/agent/orca/workspaces/...` 丢失；会话文件仍在卷内，但恢复需要 worktree 路径存在（见 `orca.md`）。
- 重建会重新执行 install/startup hooks（总耗时约 3–4 分钟，视网络与宿主机性能）；startup hook 刷新模型元数据时只更新 `models.json`/`.pi-env.json` 与 `compaction.modelOverrides`，不会覆盖用户 `packages` 或其他设置。

## 4. 持久化矩阵

| 路径/状态 | 跨 `stop/start` | 跨 `sbx rm` + 同名重建 | 说明 |
|---|---|---|---|
| `/home/agent/.pi/agent`（卷，2g） | 保留 | 保留（挂回） | 会话 `sessions/`、`extensions/`（含 Orca 扩展与状态栏配置）、`npm/`/`git/` Pi 包（含 pstack-claude）、`memory/`、`settings.json`/`models.json`/`.pi-env.json`/`pstack-models.md`、`AGENTS.md`、`skills/`（含 27 个 mattpocock 技能）、`prompts/`、`mcp.json` |
| 宿主 workspace（`--workspace` 挂载） | 保留 | 保留（宿主文件） | 项目代码、`.venv`、`node_modules`、`Cargo.toml` 等 |
| 沙箱根文件系统（apt 包、`/etc/sandbox-persistent.sh`、`/tmp`） | 保留 | **丢失**（hooks 重建部分） | 动态 `apt/npm/pipx` 安装不跨重建 |
| `~/.local`（pipx 工具 `uv`/`ruff`、uv Python 解释器、herdr-core/hc 软链） | 保留 | **丢失**（install hook 重装） | `uv 0.14.0`、Python 3.15.3、`ruff 0.17.8`、`herdr-core 0.1.23` 由 hook 重装；来自 kit 版本锁定 |
| `/usr/local/bin`（herdr-core/hc 软链） | 保留 | **丢失**（install hook 重装） | passwordless sudo 可用时由 hook 创建 |
| `~/.local/share/fnm`（Node 版本） | 保留 | **丢失**（install hook 重装） | Node 26.15.1 由 hook 重装 |
| `~/.cargo`/`~/.rustup` | 保留 | **丢失**（install hook 重装） | Rust 1.100.1 由 hook 重装 |
| `/usr/local/share/npm-global`（镜像 pi + npm 全局） | 保留 | 镜像层重建；npm 工具由 hook 重装 | `ocr`/`tsc`/`typescript-language-server`/`pyright` 与 Bun 1.5.0 由 hook 重装 |
| `~/.cache/pstack`（commander 缓存） | 保留 | **丢失**（install hook 重新预热） | pstack 脚本运行时依赖，按 `package.json`+`bun.lock` 安装键缓存 |
| Orca worktree（`/home/agent/orca/workspaces/...`） | 保留 | **丢失** | 不在卷内；见 `orca.md` |
| Orca 托管扩展（`~/.pi/agent/extensions/orca-*.ts`） | 保留 | 保留（卷内） | 首次 Orca 连接时写入 |
| 共享技能库（宿主） | 保留 | 保留（宿主只读挂载） | `sbx skills add` 管理 |
| 宿主机 secret store | 保留 | 保留 | 不在沙箱内 |

## 5. 文件复制（`sbx cp`）

```bash
# 从沙箱导出会话/配置到宿主备份目录
mkdir -p ~/pi-sbx-backup/<name>
sbx cp <name>:/home/agent/.pi/agent/sessions ~/pi-sbx-backup/<name>/sessions
sbx cp <name>:/home/agent/.pi/agent/settings.json ~/pi-sbx-backup/<name>/settings.json
sbx cp <name>:/home/agent/.pi/agent/models.json ~/pi-sbx-backup/<name>/models.json

# 从宿主导入到沙箱（示例）
sbx cp ~/pi-sbx-backup/<name>/settings.json <name>:/home/agent/.pi/agent/settings.json
```

- 作用：宿主与沙箱间复制文件/目录（本地沙箱保留源 UID/GID/权限；Windows 上传归 root 并可执行）。
- 影响：可能覆盖目标路径文件；不改变 kit 参数或 secret。
- 前置条件：已确定源/目标路径，且目标已备份（覆盖前）。
- 预期输出：`sbx cp` 成功；目标文件/目录与源一致。
- 撤销：从备份/版本控制恢复；注意不要用旧配置覆盖正在使用的 `models.json`/`settings.json`。
- 审批门：`需人工确认`（覆盖目标时尤其需要确认）。
- 沙箱路径必须是绝对路径；`sbx cp` 不支持沙箱到沙箱；`--follow-link` 行为见 `sbx cp --help`。

## 6. 更新 kit、镜像与工具版本

- **更新 kit（`sbx/pi-env` 代码/参数/技能）**：
  1. 修改仓库文件（如 `config-lib.mjs` 的 `BASELINE_PACKAGES`、`install-agent.sh` 版本、`pi-env.yaml` 参数/规则/技能）；
  2. 本地测试：`node --test sbx/pi-env/tests/`、`bash -n ...`、`bash scripts/sbx/tests/pi-sbx.test.sh`；
  3. 校验：确保 `sbx-builder` 为当前 builder（或已配置可用 builder）且代理环境正确，执行 `sbx kit validate ./sbx/pi-env ...`；
  4. 现有沙箱保留创建时的 kit 配置；要应用更新，创建新沙箱或 `sbx rm` 后同名重建。
- **更新 `sbx/pi` 镜像**：`sbx run` 使用 `sbx/pi:latest`，新沙箱按当时解析的镜像摘要创建；已有沙箱不自动更新；重建可拉取新镜像。镜像版本固定/审计时记录 `sbx inspect` 的 image digest。
- **更新沙箱内工具**：`pi update --extensions`（Pi 包）、`pipx upgrade uv`/`pipx upgrade ruff`、`npm update -g`、`rustup update` 等只影响当前沙箱（`sbx rm` 后丢失，除非写入 kit 钩子）。kit 固定版本：`uv==0.14.0`、`ruff==0.17.8`、`herdr-core 0.1.23`、Python `3.15.3`、`bun@1.5.0`、`pstack-claude@v1.0.4`、mattpocock 稳定 27 技能（提交 `558baad`）；升级需修改 `sbx/pi-env/hooks/install-agent.sh` / `config-lib.mjs` / `pi-env.yaml` / `pi-sbx.sh` doctor / 文档版本表并重建沙箱。Herdr 升级需与宿主机 `hc` 同步（见 `herdr.md` 第 6 节）。
- **清理构建缓存**：`sbx kit builder rm`（删除 `sbx-kit-builder` 沙箱与构建缓存；下一次 source-form 构建会重建）；`docker buildx rm sbx-builder`（删除专用 buildx builder，需重新创建才能再构建）。
- **升级/降级 kit 版本**：修改 `pi-env.yaml` 的 `version`、`BASELINE_PACKAGES` 与工具版本；重建验证；记录到文档。

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx kit validate ./sbx/pi-env ...` | 校验 kit（写操作，需审批） | 构建并使用 buildx 缓存；首次 source-form 构建可能创建 `sbx-kit-builder` 沙箱；需要 builder 与（如需要）代理环境 | `sbx kit builder rm`；`docker buildx rm sbx-builder` | `需人工确认` |
| `sbx kit builder rm` | 删除 kit builder 沙箱与缓存 | 删除 `sbx-kit-builder` 沙箱；下次构建重建 | 重新创建沙箱时自动重建 | `需人工确认` |
| `docker buildx rm sbx-builder` | 删除专用 buildx builder | 删除 builder 配置/BuildKit 容器 | 重新 `docker buildx create ...` | `需人工确认` |
| `pi update --extensions`（沙箱内） | 更新/安装 Pi 包 | 修改 `~/.pi/agent` 卷内容 | `pi install/remove` 或恢复 `settings.json` | `需人工确认` |
| `sbx rm --force <name>` + 同名重建 | 应用新 kit/镜像 | 删除非卷状态；卷挂回；重跑 hooks | 再次重建；卷用 `sbx volume rm` 删除 | `需人工确认` |

## 7. 备份与跨主机迁移

需要迁移/复现到另一台 macOS/Windows/Linux 时：

1. 复制本仓库的 `sbx/pi-env/`、`scripts/sbx/`、`docs/pi-sbx/`（或按 `ai-agent-runbook.md` 复现）。
2. 目标机安装 `sbx`、登录、`sbx setup ssh`、安装共享技能（`sbx skills add cloudflare/security-audit-skill --force`）。
3. 由操作者在目标机重新设置 secret（`sbx secret set-custom`）；secret 不随仓库/沙箱迁移。
4. 用相同 kit 参数创建同名或新沙箱；如需迁移会话/配置：
   - 在源机 `sbx cp <src>:/home/agent/.pi/agent/sessions <backup>`（以及 `extensions/pi-statusline/config.json`、`memory/` 等）；
   - 在目标机 `sbx cp <backup> <dst>:/home/agent/.pi/agent/...`（或创建后复制）；
   - 注意 `models.json`/`settings.json` 会按目标参数重写，不要盲目覆盖。
5. 目标机按 `doctor` 验证；Orca 目标与 worktree 需在目标机重新添加/创建（GUI 人工步骤）。
6. 备份内容可能含会话敏感信息，妥善保管；不要提交到仓库。

## 8. 安全说明

- 真实 API key 只在宿主机 secret store；沙箱内只有占位符。不要在命令、脚本、日志、kit 参数、`--kit-args-file`、仓库中写入 key。
- 不挂载宿主 `~/.pi` 或其他 agent 配置目录；共享技能库以只读挂载。
- 不 `--network "**"`；额外主机用 `sbx policy allow network --sandbox <name> <host>`，并在不需要时 `sbx policy rm network --sandbox <name> --resource <host>`。
- 第三方 Pi 包/技能会执行代码：版本已锁定；新增前审查来源。`defaultProjectTrust: always` 在沙箱内可接受，但不要把此配置直接用于宿主环境。
- 持久卷含会话与配置，可能含敏感信息：`sbx volume ls` 查看，`sbx volume rm` 彻底删除前确认已备份。
- 删除/覆盖类命令（`sbx rm`、`sbx volume rm`、`sbx secret rm`、`sbx skills rm`、`sbx policy rm`、`sbx cp` 覆盖）执行前确认目标与撤销方式。

## 9. 宿主机写操作速查表

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx run -d --name <name> --kit ./sbx/pi-env ... sbx/pi:latest <ws>` | 创建/重建沙箱 | 创建容器、挂载 workspace、创建/挂回卷、构建缓存、拉镜像 | `sbx rm --force <name>`（卷保留）；`sbx kit builder rm`；`sbx volume rm` | `需人工确认` |
| `sbx exec <name> -- <cmd>` | 沙箱内执行/启动 | 只影响沙箱/卷 | `sbx rm` 清非卷数据 | `Agent 可直接执行`（只读）/ `需人工确认`（写沙箱） |
| `sbx stop <name>` | 停止 | 停止容器；卷保留 | `sbx exec <name> -- true` / `sbx run --name <name>` | `需人工确认` |
| `sbx rm --force <name>` | 删除沙箱 | 删除容器与非卷文件；卷保留；不可撤销 | 同名重建挂回卷 | `需人工确认` |
| `sbx volume rm <volume>` | 删除保留卷 | 永久删除卷数据 | 不可恢复（先备份） | `需人工确认` |
| `sbx cp <src> <dst>` | 文件复制 | 可覆盖目标路径 | 从备份恢复 | `需人工确认`（覆盖目标时） |
| `sbx policy allow network --sandbox <name> <host>` | 放行主机 | 写沙箱级规则 | `sbx policy rm network --sandbox <name> --resource <host>` | `需人工确认` |
| `sbx secret set-custom ...` | 存密钥 | 写宿主机 secret store；沙箱只见占位符 | `sbx secret rm --placeholder <PLACEHOLDER>` | `需人工输入密钥` |
| `sbx skills add ...` | 加共享技能 | 写宿主共享技能库 | `sbx skills rm --force <skill>` | `需人工确认` |
| `sbx setup ssh` | 写 SSH 配置 | 写 `~/.ssh/config` 托管块 | `sbx setup ssh remove` | `需人工确认` |
| `sbx kit validate` | 校验 kit | 构建缓存；需 builder/代理 | `sbx kit builder rm`；`docker buildx rm sbx-builder` | `需人工确认` |
| `sbx kit builder rm` | 清 kit 构建缓存 | 删除 `sbx-kit-builder` | 下次构建重建 | `需人工确认` |
| `bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes` | 清理验证环境（沙箱 + Herdr machine；可选 `--volume`/`--ssh-config`） | 删除沙箱与 Herdr 注册；默认保留卷；`--volume` 永久删除卷；`--ssh-config` 移除 SSH 托管块 | 同名重建/重新 `hc machine add`；卷/SSH 配置无法由脚本恢复 | `需人工确认`（`--dry-run` 为 `Agent 可直接执行`） |

## 10. 验证环境清理（可复现）

前置条件：已完成验证，并确认 `herdr-app ls`、`hc ls`、`sbx ls` 中哪些项属于本次验证。

清理顺序（与 `herdr.md` 第 9 节、`troubleshooting.md` 第 9 节、`ai-agent-runbook.md` 第 6 节一致）：

1. **GUI 项（`需人工 GUI`）**：关闭 Herdr App 中为验证创建的 space（GUI 或经确认的 `herdr-app do space.close`）；在 Orca 中移除验证用 SSH target、worktree 与终端。
2. **只读预览（`Agent 可直接执行`）**：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --dry-run
```

- 预期输出：打印 `+ sbx rm --force <name>`、`+ hc machine rm <name>`；带 `--volume` 时打印 `PERMANENTLY deletes the retained /home/agent/.pi/agent volume...`；带 `--ssh-config` 时打印 `+ sbx setup ssh remove`；不调用 `sbx`/`hc`。
- 作用/影响/撤销：只读预览，无影响。
- 审批门：`Agent 可直接执行`。

3. **执行清理（`需人工确认`）**：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes [--machine <alias>] [--volume] [--ssh-config]
```

- 前置条件：第 1 步完成；已审阅 dry-run 输出；操作者已批准（`--volume` 会永久删除数据）。
- 预期输出：`sbx rm --force <name>`；Herdr machine 已注册时 `hc machine rm <machine>`，未注册时打印 `Herdr machine '<machine>' is not registered; skipping hc machine rm`；`--volume` 时 `sbx volume ls -q --sandbox <name>` 与 `sbx volume rm --force <volume>`；`--ssh-config` 时 `sbx setup ssh remove`；最后打印仍需人工处理项（Herdr App space、Orca SSH 目标与 worktree）及保留卷提示（未加 `--volume` 时）。
- 作用/影响/撤销：见下表。
- 审批门：`需人工确认`（非 TTY 必须 `--yes`；`--volume` 提示会明确"PERMANENTLY DELETE"）。

4. **收尾核对（`Agent 可直接执行`）**：

```bash
sbx ls --json
hc machine ls --json
sbx volume ls --sandbox <name>
herdr-app ls
```

- 预期输出：沙箱不存在；`hc machine ls --json` 不含 `<machine>`；未加 `--volume` 时卷仍存在，加 `--volume` 时卷不存在；Herdr App 不含验证 space。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

| 清理对象 | 命令/位置 | 作用 | 影响 | 撤销 | 审批门 |
|---|---|---|---|---|---|
| 验证沙箱 | `sbx rm --force <name>`（`cleanup` 内置） | 删除沙箱及非卷文件（含沙箱内 herdr-core、Orca worktree/relay） | Pi 卷保留；沙箱内状态丢失 | 同名重建 | `需人工确认` |
| Herdr machine 注册 | `hc machine rm <machine>`（默认 `<name>`，`cleanup` 内置；未注册则跳过并提示） | 从宿主机 Herdr 核心移除 machine 注册 | 不影响沙箱/远端终端进程 | `hc machine add <name>.sbx --temp` | `需人工确认` |
| 保留卷 | `cleanup --volume` → `sbx volume ls -q --sandbox <name>` + `sbx volume rm --force <volume>` | 删除保留的 `/home/agent/.pi/agent` 卷 | 会话/配置/Pi 包/记忆永久丢失 | 不可恢复，需事先 `sbx cp` 备份 | `需人工确认` |
| SSH 托管配置 | `cleanup --ssh-config` → `sbx setup ssh remove` | 移除 `~/.ssh/config` 的 `*.sbx` 托管块 | 所有 `*.sbx` SSH 别名不可用（不影响沙箱） | `sbx setup ssh` | `需人工确认` |
| kit 构建缓存（可选） | `sbx kit builder rm`；`docker buildx rm sbx-builder` | 删除 `sbx-kit-builder` 沙箱/缓存与专用 builder | 下次构建重新创建 | 自动/重新创建 | `需人工确认` |
| Herdr App space | Herdr GUI 或 `herdr-app do space.close`（参数按 `herdr-app commands`） | 关闭验证 space 并结束其终端 | 仅验证 space | 重新创建 | `需人工 GUI` 或 `需人工确认` |
| Orca 目标/worktree | Orca GUI 移除 target/worktree/终端 | 移除验证用 Orca 配置 | 仅验证配置 | 重新 Add Target / 创建 worktree | `需人工 GUI` |
