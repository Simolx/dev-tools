# 自定义模型网关、凭据与网络策略

本页说明如何把 Pi 接到自定义 OpenAI 兼容网关（默认 `/v1`），以及如何配置 API 形态、模型 ID、上下文元数据、密钥注入与网络放行。已验证 `openai-completions` + `/v1` + 无括号模型 ID 的真实调用（2026-12-28，kit 0.1.0）；其他 API 形态按参数支持但未逐一实机验证。步骤模板与审批门标记见 `README.md`。

- 规格基线：`docs/superpowers/specs/2026-12-31-pi-sbx-herdr-uv-spec.md`；kit 0.2.0 对模型配置逻辑无破坏性变更（仅 install 阶段新增 `releases.herdr.dev:443` 放行与工具链切换为 uv）。2026-12-31 实机中 `models.json`/`settings.json` 与 `doctor` 模型检查通过，但宿主机现有 secret 被网关返回 `401 unknown_api_key`，live 调用需操作者更新 secret（见 `README.md`「验证状态」）。kit 0.3.0 新增 pstack 默认模型表 `~/.pi/agent/pstack-models.md`（第 6.1 节），已于 2027-01-01 在 macOS sbx 沙箱实机验证 `pi models:` 四个别名映射到当前网关模型（doctor `pstack-models` PASS），详见 README「验证状态」。

## 1. 配置分层

| 层 | 内容 | 是否密钥 | 位置 |
|---|---|---|---|
| kit 参数 | 网关 host/port、base URL、API 形态、provider/model ID、元数据覆盖、额外模型、thinking 映射 | 否 | `sbx run --kit-arg pi-env.*` 或 `--kit-args-file` |
| 宿主机 secret | 真实 API key | **是** | 宿主机 secret store（`sbx secret set-custom`） |
| 沙箱内 `models.json` | provider、baseUrl、api、`apiKey: "$<apiKeyEnv>"`、模型元数据 | 否（仅引用占位符变量） | `/home/agent/.pi/agent/models.json`（持久卷） |
| 沙箱内 `settings.json` | 默认 provider/model/thinking、工具、压缩、包 | 否 | `/home/agent/.pi/agent/settings.json`（持久卷） |
| `.pi-env.json` | 最终元数据与来源（`arg` / `probe` / `default`） | 否 | `/home/agent/.pi/agent/.pi-env.json`（持久卷） |

真实密钥永不进入 kit 参数、命令行参数、仓库、日志或沙箱文件；沙箱环境变量 `<apiKeyEnv>` 中是代理生成的占位符，代理只在发往 `<gatewayHost>:<gatewayPort>` 的绑定请求头中替换为真实值。

## 2. kit 参数表

所有参数通过 `--kit-arg pi-env.<name>=<value>` 传入（脚本 `pi-sbx.sh create` 也可用 `--kit-arg key=value`，会自动加 `pi-env.` 前缀）。也可以用 `--kit-args-file <file>`（每行 `pi-env.<name>=<value>`；文件只放非密钥参数，不要放 key）。

| 参数 | 必填/默认 | 约束/取值 | 说明 |
|---|---|---|---|
| `gatewayHost` | 必填 | 裸主机名，无 scheme/端口/路径；正则 `^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$` | 网络放行与凭据注入匹配的 host |
| `gatewayPort` | `443` | 1–65535 | 网关端口；网络放行 `host:port` |
| `gatewayBaseUrl` | 必填 | `https://...` 或（显式允许时）`http://...`；完整 base URL | 默认路径 `/v1`，也支持其他路径/端口；不要只写 host |
| `api` | `openai-completions` | `openai-completions`、`openai-responses`、`anthropic-messages`、`google-generative-ai`、`mistral-conversations` | Pi provider 的 API 形态；仅前两种支持自动 `/models` 探测 |
| `allowInsecureHttp` | `false` | `"false"` / `"true"` | 允许 `http://` baseUrl；为 true 时宿主机还需设置 `secret.allowPlaintextHTTP`，不推荐 |
| `providerId` | `gateway` | `^[a-z][a-z0-9_-]*$` | Pi provider ID；Orca 模型 ID 为 `<providerId>/<modelId>` |
| `modelId` | 必填 | 非空，不含空白/引号/反斜杠；允许 `/`、`:`、`[`、`]` | 发送给网关的精确模型 ID |
| `defaultModelId` | `""` | 同上（可空） | 默认模型；空则用 `modelId`；必须在模型列表中 |
| `apiKeyEnv` | `PI_GATEWAY_API_KEY` | `^[A-Z][A-Z0-9_]*$` | 沙箱内占位符环境变量名，必须与 `sbx secret set-custom --env` 一致 |
| `authHeader` | `auto` | `auto` / `"true"` / `"false"` | `auto` 不写 provider 字段；`true/false` 写入 `authHeader` 布尔值（非 OpenAI 兼容 API 的 Bearer 认证时用） |
| `extraModelsJson` | `""` | 单行 JSON 数组；元素为模型对象（至少 `id`） | 同一 provider 下追加模型；非法 JSON/非数组使创建失败 |
| `thinkingLevelMapJson` | `""` | 单行 JSON 对象 | 主模型的 `thinkingLevelMap`，如 `{"minimal":null,"low":"low","medium":"medium","high":"high"}`；空则省略 |
| `contextWindow` | `""`（自动） | 空或正整数 | 非空强制使用；空则探测，最后回退 128000 |
| `maxTokens` | `""`（自动） | 空或正整数 | 非空强制使用；空则探测，最后回退 16384 |
| `reasoning` | `auto` | `auto` / `"true"` / `"false"` | 非 auto 强制；auto 用探测，最后回退 `false` |
| `input` | `text` | `text` / `text+image` | `text+image` 写 `["text","image"]` |
| `defaultThinkingLevel` | `medium` | `off, minimal, low, medium, high, xhigh, max` | 写入 `settings.json` |
| `compactionReserveTokens` | `""`（自动） | 空或非负整数 | 空则按最终 `contextWindow` 的 25% 计算 |
| `packageProfile` | `baseline` | `baseline` / `minimal` | `minimal` 跳过基线 Pi 包、技能/prompt/状态栏复制与 `pi update --extensions`，仅保留模型/规则/工具链 |

## 3. 已验证示例（占位符形式）

```bash
--kit-arg pi-env.gatewayHost=<gateway-host>
--kit-arg pi-env.gatewayPort=443
--kit-arg pi-env.gatewayBaseUrl=https://<gateway-host>/v1
--kit-arg pi-env.api=openai-completions
--kit-arg pi-env.providerId=gateway
--kit-arg pi-env.modelId=example/model-a
--kit-arg pi-env.apiKeyEnv=CUSTOM_GATEWAY_API_KEY
--kit-arg pi-env.contextWindow=1048576
--kit-arg pi-env.maxTokens=393216
--kit-arg pi-env.reasoning=true
--kit-arg pi-env.input=text+image
--kit-arg pi-env.defaultThinkingLevel=high
--kit-arg 'pi-env.thinkingLevelMapJson={"minimal":null,"low":"low","medium":"medium","high":"high"}'
--kit-arg 'pi-env.extraModelsJson=[{"id":"example/model-b","contextWindow":1048576,"maxTokens":131072,"input":["text","image"]}]'
```

- 实测：上述值（主模型 `1048576` / `393216`、`text+image`、thinking `low/medium/high`）生成的 `models.json` 与 `settings.json` 正确；`pi -p "Reply with the word hello."` 返回 `hello`。
- `compactionReserveTokens` 自动 = `floor(1048576 * 0.25) = 262144`，压缩触发阈值约 `786432`，与 Claude Code 的 `CLAUDE_CODE_AUTO_COMPACT_WINDOW=786432` 对齐。
- 额外模型 `example/model-b` 实测：显式给 `contextWindow`/`maxTokens` 或省略元数据均可；省略时启动钩子探测得到 `1048576` / `131072` 并写入。
- 如果只给 `extraModelsJson` 的 `id`（不写 `contextWindow`/`maxTokens`），install 阶段先写默认值，启动钩子探测成功后自动更新；探测失败则保留默认值。

## 4. `/v1` 与 `/compatible`、`[1m]` 模型 ID

- **Pi 默认使用 OpenAI 兼容端点**：`gatewayBaseUrl=https://<gateway-host>/v1`，模型 ID 使用无括号的 `example/model-a`（已验证）。
- Claude Code 使用的 `https://<gateway-host>/compatible` 是 Anthropic 兼容端点，模型别名常带 `[1m]`（如 `example/model-a[1m]`）。若要让 Pi 走该端点，可尝试 `api: anthropic-messages`，但需要确认认证头（`authHeader` / `--header`）与模型 ID；本方案默认不采用，避免 `[1m]` 被 Pi 的 `--model` glob 当作字符类。
- 若某部署只有带 `[` `]` 的模型 ID：kit 参数允许（正则不禁止），但 Orca `--model` 与 Pi 的 `--model` 选择需按 `models.md`/`orca.md` 的排错验证；优先使用无括号 ID。
- 不要依赖官方 pi kit 的 `--kit-arg model=`：其参数正则不接受 `[` `]`，本 kit 通过 `settings.json` 的 `defaultProvider`/`defaultModel` 设置默认模型。

## 5. 模型元数据探测（自动发现）

流程：

1. **install hook**（创建沙箱时）：`write-config.mjs` 用显式 kit 参数/默认值写基线 `models.json`、合并 `settings.json`、写 `.pi-env.json`。此时不依赖网络，创建不会被网关不可达阻塞。
2. **startup hook**（每次启动）：`refresh-config.mjs` 调用 `probe-models.mjs`，对 `openai-completions`/`openai-responses` 请求：

```text
GET <gatewayBaseUrl 去掉尾斜杠>/models
Authorization: Bearer $<apiKeyEnv>
```

   - 8 秒超时；任何失败（无密钥、401/403、超时、非 2xx、非 JSON）都不覆盖安装期配置（保持上次可用配置）。
   - 解析字段别名：上下文 `context_length` / `context_window` / `max_context_length` / `contextWindow` / `max_input_tokens` / `top_provider.context_length`；输出 `max_output_tokens` / `max_completion_tokens` / `maxTokens` / `max_tokens` / `top_provider.max_completion_tokens`；推理 `supports_reasoning` / `reasoning` / `capabilities.reasoning`。
   - 合并已有 `models.json` 中未被网关报告的模型元数据，避免丢失额外模型。
   - 写入 `models.json`/`.pi-env.json`；启动日志在 `/var/log/sbx-kit-startup.log`。

**为什么不在 install 阶段探测？** 实测：install hook 中自定义 secret 占位符已存在但代理尚未替换真实 key，`/models` 返回 401（日志 `pi-env: warning: model probe ... returned HTTP 401`）；运行时（`sbx exec`/startup hook）占位符可被代理替换，探测成功。因此元数据自动发现放在 startup hook。

**优先级**：显式 kit 参数（非空/非 `auto`）> 探测值 > 回退默认（`contextWindow=128000`、`maxTokens=16384`、`reasoning=false`、`input=text`）。最终来源记录在 `.pi-env.json` 的 `metadata.sources`（`arg` / `probe` / `default`）；`doctor` 与排错可据此判断。

## 6. `models.json` 示例

```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "gateway": {
      "name": "Custom Gateway",
      "baseUrl": "https://<gateway-host>/v1",
      "api": "openai-completions",
      "apiKey": "$CUSTOM_GATEWAY_API_KEY",
      "models": [
        {
          "id": "example/model-a",
          "name": "example/model-a",
          "contextWindow": 1048576,
          "maxTokens": 393216,
          "reasoning": true,
          "input": ["text", "image"],
          "cost": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0},
          "thinkingLevelMap": {"minimal": null, "low": "low", "medium": "medium", "high": "high"}
        }
      ]
    }
  }
}
```

- `apiKey` 是 `$<apiKeyEnv>` 引用，不是字面密钥。
- `authHeader` 仅在 `authHeader=true/false` 时写入 provider。
- `compat` 默认不写，Pi 按 URL 自动探测；未验证的 `compat` 字段不要手写进模板。
- `cost` 固定为 0（本方案不计算费用；如需成本统计可手工修改，但每次 recreate 会被 install hook 重写）。
- 手工修改 `~/.pi/agent/models.json` 只在当前沙箱有效；`sbx rm` 后同名重建时 install hook 会按 kit 参数重写（额外 provider 需通过 `extraModelsJson` 或扩展 kit 持久化）。

### 6.1 pstack 模型表（`~/.pi/agent/pstack-models.md`）

pstack 的子代理模型别名默认解析到 `anthropic/*`，在只配置自定义网关的沙箱中不可用。kit 0.3.0 在 baseline 下由 `write-config.mjs`（install hook）生成并覆盖 `/home/agent/.pi/agent/pstack-models.md`：

```markdown
# pstack model configuration (generated by pi-env)

feature, refactoring: sonnet
bug-fix: opus
...
pi models: opus=<providerId>/<defaultModelId>, fable=<providerId>/<defaultModelId>, sonnet=<providerId>/<defaultModelId>, haiku=<providerId>/<defaultModelId>

default effort: session
session hook: on
```

- `<defaultModelId>` 为空时使用 `modelId`；四个别名都指向当前配置的网关默认模型，保留 pstack 默认角色表与 `session hook: on`。
- 项目内 `.claude/pstack-models.md` 按 pstack 规则优先于该用户表。
- `packageProfile=minimal` 不生成该文件。
- 修改网关模型参数后重建沙箱会按新参数覆盖该表；直接编辑沙箱内文件只对当前沙箱有效且重建后丢失。
- 文件只含模型别名映射，不含任何密钥；真实 API key 仍只在宿主机 secret store。
- 排错：若 pstack 子代理报 `Unknown model` 或 `No Pi model mapped`，检查 `~/.pi/agent/pstack-models.md` 的 `pi models:` 行是否包含对应别名与 `<providerId>/<defaultModelId>`，并确认 `pi --list-models` 含该模型。

## 7. 设置与检查网关密钥

### 推荐方式（仅操作者本人执行，密钥不进入 argv）

- 前置条件：已确定 `<gateway-host>` 与 `<apiKeyEnv>`；操作者在宿主机终端准备真实 key（Agent 不接触明文）。
- 命令：

```bash
# 交互式读取（不回显）后经 stdin 传给 sbx；不要把值放进 argv
read -rs YOUR_KEY && printf '%s' "$YOUR_KEY" | sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin; unset YOUR_KEY

# 或从宿主机环境变量/管道经 stdin 传入
printf '%s' "$YOUR_KEY" | sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin

# 或使用脚本（内部 read -rs / stdin）
bash scripts/sbx/pi-sbx.sh set-secret --gateway-host <gateway-host> --api-key-env <apiKeyEnv>
```

> 说明：`sbx secret set-custom --help` 明确列出 `--value-stdin`（推荐）与 `--value`；不带值参数的交互式提示未验证，因此文档统一使用 `read -rs` + `--value-stdin` 或脚本。

- 预期输出：`pi-sbx: stored secret for <gateway-host> (<apiKeyEnv>)`；`sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>` 可见占位符与脱敏值。
- 作用：在宿主机 secret store 写入自定义 secret；沙箱环境变量 `<apiKeyEnv>` 得到占位符。
- 影响：仅写入宿主机 secret store（默认全局）；代理只向 `--host` 指定的 host 注入；本地自定义 secret 值至少 8 个字符；不会把明文写入仓库或沙箱。
- 撤销：`sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>` 查占位符，再 `sbx secret rm --placeholder <PLACEHOLDER>`（审批门：`需人工确认`）。
- 审批门：`需人工输入密钥`（仅操作者本人隐藏输入；AI Agent 不读取、不打印、不传参）。
- 沙箱级覆盖：同一 host 不同环境可用 `--sandbox <name>` 限定 secret；在创建沙箱前或后按 CLI 行为使用。

### 检查存在性（AI Agent 只做这一步）

```bash
sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>
```

- 前置条件：已确定 `<gateway-host>` 与 `<apiKeyEnv>`。
- 预期输出：有 secret 时输出表含 `(global)`（或 `(sandbox)`）、host、`ENV`、占位符、脱敏 secret；无 secret 时输出 `No custom secrets found`（注意不是 `No secrets found`；脚本/doctor 已兼容两种文案并加测试）。
- 作用/影响/撤销：只读，无影响。
- 审批门：`Agent 可直接执行`。
- **不要打印** `--json` 中的值或占位符以外的敏感内容；不要在日志中输出 key。

### 请求头与 HTTP

- 默认绑定头列表包含 `Authorization`、`X-Api-Key`、`Api-Key`、`X-Auth-Token`、`Private-Token`、`X-Goog-Api-Key`、`DD-API-KEY`；OpenAI 兼容网关通常用 `Authorization: Bearer <placeholder>`。
- 如果网关要求非默认头（例如只认 `X-Custom-Key`），在宿主机设置 secret 时加 `--header X-Custom-Key`（可重复），并让 Pi 发送该头（可在 `models.json` provider 手工加 `headers` 或通过自定义 API 配置；本 kit 默认只写 `apiKey` 引用，不自动加 headers）。
- HTTPS 为默认。若网关只能用 `http://`：kit 参数设 `allowInsecureHttp=true`，宿主机设置 `sbx settings set secret.allowPlaintextHTTP true`（仅本地沙箱；明文传输风险自担）；默认配置下 `http://` 会被 `write-config.mjs` 拒绝并使创建失败。

## 8. 网络策略

kit 的 `network-policy@1`：

- `install.allow`：`deb.debian.org:80`、`dhi.io:80`、`registry.npmjs.org:443`、`pypi.org:443`、`files.pythonhosted.org:443`、`nodejs.org:443`、`github.com:443`、`codeload.github.com:443`、`objects.githubusercontent.com:443`、`release-assets.githubusercontent.com:443`、`sh.rustup.rs:443`、`static.rust-lang.org:443`、`releases.herdr.dev:443`（仅 install 阶段用于预装 herdr-core 0.1.23）、`${{ kit.args.gatewayHost }}:${{ kit.args.gatewayPort }}`。
- `runtime.allow`：`${{ kit.args.gatewayHost }}:${{ kit.args.gatewayPort }}`、`registry.npmjs.org:443`、`pi.dev:443`（与官方 pi kit 的 `deb.debian.org:80`、`dhi.io:80`、`api.anthropic.com:443` 等叠加；全局策略另放行常见包仓库）。**不含** `releases.herdr.dev`：`hc machine` 走 SSH，不需要沙箱运行时出网；运行期补装 herdr-core 见 `herdr.md` 第 5.2 节。
- 不放行 `**`。

检查与扩展：

```bash
# 只读检查
sbx policy check network --sandbox <name> <gateway-host>:443
sbx policy check network --sandbox <name> duckduckgo.com:443
sbx policy log <name>             # 查看该沙箱被拒绝/放行的请求

# 按需放行额外主机（例如 web 搜索服务商、Maven/NuGet/Swift 等）
sbx policy allow network --sandbox <name> <extra-host>
```

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx policy allow network --sandbox <name> <host>` | 为沙箱增加网络放行规则 | 写入沙箱级本地策略；允许该沙箱访问该 host | `sbx policy ls --wide <name>` 查规则，`sbx policy rm network --sandbox <name> --resource <host>` 删除 | `需人工确认` |
| `sbx settings set secret.allowPlaintextHTTP true` | 允许本地代理向 HTTP 注入凭据 | 全局设置变更；降低传输安全 | `sbx settings unset secret.allowPlaintextHTTP`（按 CLI） | `需人工确认` |

实测：网关 host:443 为 `Allowed`（规则来源 `kit:pi-env`），`duckduckgo.com:443` 为 `Denied`（无匹配 allow）。

## 9. 多模型与多 provider

- **同 provider 多模型**：用 `extraModelsJson` 追加，`defaultModelId` 选默认；例如：

```bash
--kit-arg 'pi-env.extraModelsJson=[{"id":"example/model-b","contextWindow":1048576,"maxTokens":131072,"input":["text","image"]},{"id":"example/model-c","contextWindow":1048576,"maxTokens":393216}]'
--kit-arg pi-env.defaultModelId=example/model-b
```

- **多 provider**：本 kit 生成一个 provider（`providerId`）。需要第二个 provider 时：
  1. 在沙箱内手工编辑 `/home/agent/.pi/agent/models.json` 增加 `providers.<other>`（临时，重建会被覆盖；审批门：`需人工确认`，仅写沙箱卷）；
  2. 或扩展 kit 参数/`config-lib.mjs`（长期方案；改仓库后运行 `node --test sbx/pi-env/tests/` 并重建；重建审批门：`需人工确认`），并确保该 provider 的 host 被网络策略放行、对应 secret 已设置；
  3. 或使用另一个 companion mixin/扩展。
- **Anthropic 兼容端点**：若必须使用 `/compatible` + `[1m]`，可设置 `api=anthropic-messages`、`gatewayBaseUrl=https://<gateway-host>/compatible`、`modelId=...`；需确认 `authHeader`/`x-api-key` 头与模型 ID 是否被 Pi 接受，未实机验证此路径。

## 10. 排错（401 / 403 / 超时）

| 现象 | 检查 | 处理 |
|---|---|---|
| `pi --list-models` 没有 `gateway/...` | `sbx exec <name> -- sh -lc 'echo ${#<apiKeyEnv>}'` 是否为 0；`sbx secret ls --host ... --env-name ...` | 设置 secret；已有沙箱需重建（`sbx rm` + 同名创建）以注入占位符；或用 `--sandbox` 作用域 secret |
| 401 | 网关 URL 是否 `/v1`；模型 ID 是否精确；secret 的 `--env` 是否与 `apiKeyEnv` 一致；host 是否与 `gatewayHost` 一致；请求头是否被网关接受；响应头 `X-Auth-Failure`：`missing_api_key` 表示未带 key，`unknown_api_key` 表示代理已转发但网关拒绝该 secret 值 | 修正参数/secret；若 `sbx secret ls` 显示 secret 存在但持续 `unknown_api_key`，请操作者隐藏输入更新 secret（过期/失效）；`sbx policy check network` 确认放行；用 `pi -p "Reply with the word hello."` 复测 |
| 403 | 代理可能拒绝未绑定头的占位符；或网关权限/额度 | 检查 `--header` 绑定；查看网关侧权限；`sbx policy log` 看是否策略拒绝 |
| 超时/DNS | `sbx policy check network --sandbox <name> <gateway-host>:443`；`sbx policy log` | 确认 host/port 正确并在 kit 参数中传入；必要时 `sbx policy allow network`（避免 `**`） |
| 探测失败但调用可用 | `/var/log/sbx-kit-startup.log` 中 `model probe` 警告；`.pi-env.json` `metadata.sources` | 显式传 `contextWindow`/`maxTokens`/`reasoning`；或确认启动时 secret 已存在、网关 `/models` 可访问 |
| 启动钩子覆盖了手工修改 | 查看 `.pi-env.json` 与 `models.json` | 修改 kit 参数并重建；不要把手工修改当作持久配置 |
| pstack 子代理报 `Unknown model` / `No Pi model mapped` | `~/.pi/agent/pstack-models.md` 是否存在且含 `pi models:` 映射到当前网关模型；项目 `.claude/pstack-models.md` 是否覆盖 | 重建沙箱生成默认表，或编辑该表补充别名映射；检查 `pi --list-models` |
