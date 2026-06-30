# Novel Agent Token Compression Visibility Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 修复 Astra/Novel Agent 中 token 统计错乱、压缩提示和新会话分割混乱、同场景角色上下文隔离突兀、记忆重复冲突治理弱的问题。

**Architecture:** 先做一轮止血修复，把 token 口径、压缩 UI 状态、上下文窗口设置和错误提示恢复可信；再升级数据模型，引入场景可见性、消息 audience、结构化事实记忆和压缩分段。所有改动必须以真实 controller/prompt/compiler 测试驱动，不能只靠截图手测。

**Tech Stack:** Flutter, Dart, ChangeNotifier controller, OpenAI-compatible Chat Completions, existing local repository persistence.

---

## 0. 调研结论

### A. Token 统计问题

当前 UI 同时显示多种 token 口径，但都叫 tokens。

- `lib/core/novel_agent_controller.dart`: `tokenDisplayCount` 等于 `_estimatedContextTokens`，表示当前 prompt 的本地估算上下文，不是累计用量。
- `lib/app/novel_agent_app.dart`: 输入框旁的小数字显示 `tokenDisplayCount`，tooltip 同时写“上下文估算”和“累计 API 用量”。
- `ChatMessage.totalTokens` 来自单条 assistant 的 API usage 或 fallback 估算。
- `apiUsageTokens` 直接累加所有 `message.totalTokens`，但 `ChatMessage` 没保存 usage 是否为估算，所以估算值会被当成真实 API 用量。
- `ProviderConfig.contextMessageLimit` 在设置页保存了，但 `PromptCompiler` 使用构造时固定 `recentMessageLimit`，没有按当前设置动态生效。

因此“对话后反而更少”有两种来源：当前上下文窗口被过滤/滑动后变小；以及 UI 把当前上下文、累计真实 usage、估算 fallback usage 混在一起显示。

### B. 压缩和记忆问题

当前压缩不是稳定的“分段继续”，而是“全量压缩后创建续会话，再在顶部显示提示”。

- `prepareCompressionDraft()` 把 `_messages` 全量作为 `compressedMessages`，`keptMessages` 固定为空。
- `afterTokens` 因为 `keptMessages=[]` 经常显示为 0，用户会看到压缩数字不可信。
- `applyCompressionDraft()` 新建 `nextConversation`，当前消息只剩一条压缩说明 assistant message。
- UI 同时显示 `_CompressionProgressBanner`、`_CompressionBoundaryBanner` 和 continuation message，造成“上面一直弹”和重复占屏。
- `_buildCompressionDigest()` 的 prompt 要求模型广泛提取实体、贵族、敌人、士兵队长等；JSON 失败时又用正则兜底抽 2-6 个中文名，所以会乱建角色卡。
- `MemoryDeduper` 只按归一化全文精确去重；`WorldStateLedger.merge` 只做字符串集合合并，不能处理“资产数量变化”“状态覆盖”“同一人别名”等冲突。

### C. 角色可见性和上下文问题

当前模型实现的是单角色私聊过滤，不支持同一场景群戏可见。

- `PromptCompiler` 有 active 角色时，只显示 active 角色和 public 角色卡；同场景的 limited 角色不会进入上下文。
- `_isMessageVisibleToActiveCharacter()` 只允许 active 自己说的话、显式授权消息、无定向 user 消息。其他在场角色说的话默认不可见。
- `sendMessage()` 把用户消息 `visibleToCharacterIds` 设为当前 active 角色单人；assistant 只写 `speakerId`，没有 scene/audience。
- `_formatForSummary()` 只输出 `role: content`，压缩时丢失 speakerId、visibleToCharacterIds 和场景可见性。

这会导致林雅、马库斯、阿来明明在同一场景，却切到林雅后看不到马库斯刚说的话，也看不到马库斯/阿来的 limited 角色简表。

---

## 1. 优先级划分

### P0: 先恢复可用和可信

目标：当天可以打包验证，不引入大迁移。

- Token UI 口径统一，明确区分“当前上下文估算”和“累计真实 API usage”。
- 流式无 usage 时，不再计入真实 API 累计，只计入估算 fallback。
- `contextMessageLimit` 真正影响 prompt 编译和 token 估算。
- 压缩中禁止输入和发送已有逻辑保留，并把压缩预览从完成状态清掉。
- 压缩完成后只保留一个轻量分界提示，不再顶部重复弹 raw JSON/长摘要。
- 角色切换继续保证 prompt 里明确“你现在扮演角色 X，正在与用户 Y 对话”。

### P1: 修复真实体验缺陷

目标：解决用户看到的核心错乱。

- 引入同场景可见的最小模型：`sceneId`、`audienceCharacterIds`、`visibilityScope`。
- 当前场景在场角色能看到同场景公开消息和角色简表。
- 私聊/定向/不可沟通角色仍不泄露私密记忆。
- 压缩保留最近 N 条原文，压缩旧段，不再 `afterTokens=0`。
- 压缩摘要落入长期记忆时保留 source message ids 和 scope。

### P2: 做完整记忆治理

目标：减少后续“越修越乱”。

- 新增结构化事实记忆：`kind/key/value/scope/source/confidence/version/supersedes/conflictGroup`。
- 新人物先进入候选或压缩草稿，不再低置信直接创建角色。
- 角色合并支持 canonicalName、aliases、source evidence。
- 冲突治理支持替换、合并、待确认，而不是简单追加。

---

## 2. 文件边界

### 数据模型

- Modify: `lib/core/domain.dart`
  - `ChatMessage`: 增加 usage 来源、scene/audience/scope 字段。
  - `MemoryItem`: 增加结构化事实字段和来源字段，保持旧 text 兼容。
  - `Conversation`: 增加 compression segments 或 folded segments。
  - 可选新增 `SceneState`，记录当前场景和在场角色。

### Prompt 编译

- Modify: `lib/core/prompt_compiler.dart`
  - 支持按调用传入上下文窗口限制。
  - 按 active 角色、当前场景、audience、memory scope 组合上下文。
  - 输出顺序固定为：active 角色身份、当前场景、在场角色简表、角色私有记忆、同场景公共消息、公共世界/剧情记忆、latest user message。

### Controller

- Modify: `lib/core/novel_agent_controller.dart`
  - 拆分真实 API usage 和估算 usage。
  - 发送消息时写入 scene/audience/scope。
  - 压缩时保留最近 N 条，压缩旧段，并保存分段记录。
  - 压缩 prompt 带 speaker/audience/scene/source ids。
  - 新人物从 `newCharacters` 进入候选或草稿验证，不要正则兜底直接落正式角色。

### 记忆治理

- Modify: `lib/core/memory_deduper.dart`
  - 从精确文本去重升级为事实 key 合并。
  - 同 scope、同 kind/key 的新事实如果 value 冲突，创建 conflictGroup 或 supersedes。

- Modify: `lib/core/memory_extractor.dart`
  - 保留显式“记住/设定”提取。
  - 普通对话中的事实提取由压缩 digest 统一处理，避免两套模型重复乱抽。

### API client

- Modify: `lib/core/openai_chat_client.dart`
  - 保留 usage 解析。
  - 返回 usage source，controller 不再靠 null/非 null 隐式判断。

### UI

- Modify: `lib/app/novel_agent_app.dart`
  - token 展示文案分离：当前上下文、累计真实 API、本地估算。
  - 压缩 UI 分离：生成中预览、草稿编辑、完成分界线。
  - 分界线默认短小，可折叠查看摘要和统计。
  - 角色/场景可见性设置隐藏到二级入口，不占用主对话页面。

### 测试

- Modify/Add:
  - `test/token_context_test.dart`
  - `test/novel_agent_controller_test.dart`
  - `test/prompt_compiler_test.dart`
  - `test/role_visibility_test.dart`
  - `test/compression_test.dart`
  - `test/cloud_city_role_memory_isolation_test.dart`
  - `test/widget_test.dart`

---

## 3. 执行任务

### Task 1: Token 口径统一

**Files:**
- Modify: `lib/core/domain.dart`
- Modify: `lib/core/novel_agent_controller.dart`
- Modify: `lib/core/openai_chat_client.dart`
- Modify: `lib/app/novel_agent_app.dart`
- Test: `test/openai_stream_test.dart`
- Test: `test/token_context_test.dart`
- Test: `test/novel_agent_controller_test.dart`

- [ ] Step 1: 给 `ChatMessage` 增加 `usageEstimated` 或 `usageSource`，并在 `toJson/fromJson/copyWith` 持久化。
- [ ] Step 2: 非流式有 API usage 时写 `usageEstimated=false`；fallback 估算时写 `usageEstimated=true`。
- [ ] Step 3: 流式占位消息可以临时显示估算，但最终没有 SSE usage 时只能计入估算累计，不计入真实 API 累计。
- [ ] Step 4: controller 增加 `realApiUsageTokens`、`estimatedUsageTokens`、`currentContextEstimateTokens` 三个 getter。
- [ ] Step 5: `tokenDisplayCount` 改为当前上下文估算，并在 UI 明确标识，tooltip 不再把它叫累计。
- [ ] Step 6: 写测试：无 usage 的流式响应不增加真实 API 累计；有 usage 的 SSE 会覆盖占位估算。
- [ ] Step 7: 写测试：保存 `contextMessageLimit=2/6/unlimited` 后，prompt 编译消息数和 token 估算同步变化。
- [ ] Step 8: 运行 `flutter test test/openai_stream_test.dart test/token_context_test.dart test/novel_agent_controller_test.dart`。

### Task 2: ContextWindow 真正按设置生效

**Files:**
- Modify: `lib/core/prompt_compiler.dart`
- Modify: `lib/core/novel_agent_controller.dart`
- Test: `test/prompt_compiler_test.dart`
- Test: `test/token_context_test.dart`

- [ ] Step 1: 在 `PromptCompiler.compile()` 增加可选参数 `recentMessageLimitOverride`。
- [ ] Step 2: controller 调用 compile 时传入 `_config.contextMessageLimit`。
- [ ] Step 3: unlimited 使用 `ContextWindowPolicy.unlimited()`，2/6/其他数使用 fixed。
- [ ] Step 4: `_recalculateEstimatedContextTokens()` 使用同一套 compile 参数，避免显示和实际请求不一致。
- [ ] Step 5: 写测试：设置 2 条上下文时，prompt 不包含第 3 条以前的旧消息；unlimited 时包含全部可见消息。
- [ ] Step 6: 运行 `flutter test test/prompt_compiler_test.dart test/token_context_test.dart`。

### Task 3: 压缩 UI 状态止血

**Files:**
- Modify: `lib/core/novel_agent_controller.dart`
- Modify: `lib/app/novel_agent_app.dart`
- Test: `test/compression_test.dart`
- Test: `test/widget_test.dart`

- [ ] Step 1: `prepareCompressionDraft()` 完成后，不再让 `_compressionPreview` 作为顶部常驻状态；草稿编辑页内部显示 digest。
- [ ] Step 2: `_CompressionProgressBanner` 只在 `isCompressing=true` 且压缩 API 未结束时显示。
- [ ] Step 3: `_CompressionBoundaryBanner` 改成短分界线，默认只显示“已压缩 N 条 / 当前上下文估算减少 X”，摘要折叠查看。
- [ ] Step 4: continuation message 和顶部 boundary 二选一：主对话只保留一个压缩分界，不重复显示长摘要。
- [ ] Step 5: 写 widget 测试：压缩完成后顶部不出现 raw JSON，不重复显示两份摘要。
- [ ] Step 6: 运行 `flutter test test/compression_test.dart test/widget_test.dart`。

### Task 4: 压缩分段和保留最近消息

**Files:**
- Modify: `lib/core/domain.dart`
- Modify: `lib/core/novel_agent_controller.dart`
- Modify: `lib/app/novel_agent_app.dart`
- Test: `test/compression_test.dart`

- [ ] Step 1: 给 `Conversation` 增加 `compressionSegments`，每段记录 `id/sourceMessageIds/summary/beforeTokens/afterTokens/createdAt`。
- [ ] Step 2: `prepareCompressionDraft()` 改为压缩旧消息，保留最近 N 条可见原文，N 默认取 `min(6, contextMessageLimit)`。
- [ ] Step 3: `afterTokens` 计算保留消息和压缩摘要后的 prompt 估算，不再显示 0。
- [ ] Step 4: `applyCompressionDraft()` 在当前 conversation 中折叠旧段并保留 continuation，而不是只靠另建新会话表达分割。
- [ ] Step 5: 写测试：压缩后当前对话仍有最近几条原文；旧段进入 `compressionSegments`；reload 后分段仍存在。
- [ ] Step 6: 运行 `flutter test test/compression_test.dart`。

### Task 5: 同场景角色可见性

**Files:**
- Modify: `lib/core/domain.dart`
- Modify: `lib/core/prompt_compiler.dart`
- Modify: `lib/core/novel_agent_controller.dart`
- Test: `test/prompt_compiler_test.dart`
- Test: `test/role_visibility_test.dart`
- Test: `test/cloud_city_role_memory_isolation_test.dart`

- [ ] Step 1: 给 `ChatMessage` 增加 `sceneId`、`audienceCharacterIds`、`visibilityScope`，旧数据默认按现有 `visibleToCharacterIds` 兼容。
- [ ] Step 2: 增加当前场景在场角色来源，最小实现可以先用 `WorldBible.currentScene` 对应一个默认 scene，并由 controller 保存 `presentCharacterIds`。
- [ ] Step 3: `sendMessage()` 默认将用户公开发言写给当前 scene 的在场角色；如果是定向私聊，才只写 active 角色。
- [ ] Step 4: assistant 回复写 `speakerId=activeCharacterId`，并写入当前 scene audience，表示同场景公开可听见。
- [ ] Step 5: `PromptCompiler` 显示 active 角色、public 角色、当前场景在场角色简表；但 private 角色不在场时仍隐藏。
- [ ] Step 6: 写测试：林雅、马库斯、阿来同场景，切到林雅时包含马库斯和阿来的公开发言与简表。
- [ ] Step 7: 写反向测试：马库斯私下对用户/阿来说的话，不出现在林雅 prompt 中。
- [ ] Step 8: 运行 `flutter test test/prompt_compiler_test.dart test/role_visibility_test.dart test/cloud_city_role_memory_isolation_test.dart`。

### Task 6: 压缩摘要保留 speaker/audience/scene

**Files:**
- Modify: `lib/core/novel_agent_controller.dart`
- Test: `test/compression_test.dart`
- Test: `test/cloud_city_role_memory_isolation_test.dart`

- [ ] Step 1: `_formatForSummary()` 输出 message id、role、speakerId、sceneId、audienceCharacterIds、visibilityScope、content。
- [ ] Step 2: `_buildCompressionDigest()` prompt 要求区分 `worldFacts`、`sceneFacts`、`characterUpdates`、`sharedMemories`、`privateMemories`。
- [ ] Step 3: 旧字段继续兼容，但新字段优先。
- [ ] Step 4: 写测试：群戏公开事件压缩为 scene/shared memory；私聊事件压缩为角色私有 memory。
- [ ] Step 5: 写测试：压缩后切换角色，不泄露私聊内容，但同场景公开内容可见。
- [ ] Step 6: 运行 `flutter test test/compression_test.dart test/cloud_city_role_memory_isolation_test.dart`。

### Task 7: 人物提取准入和合并

**Files:**
- Modify: `lib/core/domain.dart`
- Modify: `lib/core/novel_agent_controller.dart`
- Test: `test/compression_test.dart`

- [ ] Step 1: 给角色候选增加 `evidence/sourceMessageIds/confidence/candidateType`，低置信候选不直接进入正式角色卡。
- [ ] Step 2: `_extractCharacterCandidatesFromText()` 不再直接创建正式角色，只作为候选兜底，并过滤组织、地点、泛称、普通名词。
- [ ] Step 3: `_mergeCharacters()` 支持同名、别名、称谓映射，模型返回同一人物时走更新而不是新增。
- [ ] Step 4: `newCharacters` 必须满足 name、role/status、evidence 至少两项，否则进入候选不显示在主角色列表。
- [ ] Step 5: 写测试：库伯特叔叔有明确人物证据时创建不可直接对话角色；“边境士兵/贵族关系/公司成员”这种泛称不直接建卡。
- [ ] Step 6: 写测试：陆沉/Lu Chen/陆医生合并到同一角色。
- [ ] Step 7: 运行 `flutter test test/compression_test.dart`。

### Task 8: 结构化事实记忆和冲突治理

**Files:**
- Modify: `lib/core/domain.dart`
- Modify: `lib/core/memory_deduper.dart`
- Modify: `lib/core/novel_agent_controller.dart`
- Test: `test/memory_deduper_test.dart`
- Test: `test/compression_test.dart`

- [ ] Step 1: `MemoryItem` 增加 `kind/key/value/scope/sourceMessageIds/version/supersedes/conflictGroup`，旧 `text` 继续作为展示兜底。
- [ ] Step 2: `MemoryDeduper.merge()` 按 `scope + targetId + kind + key` 合并，而不是只按全文。
- [ ] Step 3: 新 value 与旧 value 冲突时，根据来源优先级处理：用户显式设定 > 压缩高置信 > 普通模型推断。
- [ ] Step 4: 自动替换时写 `supersedes`，不自动替换时进入同一 `conflictGroup` 待确认。
- [ ] Step 5: 世界事实、用户资产、角色状态分别使用不同 kind，避免资产进入世界背景。
- [ ] Step 6: 写测试：银币 3 枚更新为 5 枚时替换旧资产事实，不追加两条冲突事实。
- [ ] Step 7: 写测试：两个互斥世界规则进入 conflictGroup，不直接覆盖。
- [ ] Step 8: 运行 `flutter test test/memory_deduper_test.dart test/compression_test.dart`。

### Task 9: 回归和打包

**Files:**
- Modify only if tests reveal breakage.
- Output: `dist/novel-agent-release.apk`

- [ ] Step 1: 运行 `flutter test`。
- [ ] Step 2: 运行 `flutter analyze`。
- [ ] Step 3: 如 Windows 中文路径构建失败，复制到 ASCII 临时目录构建 release APK，再复制回 `dist/novel-agent-release.apk`。
- [ ] Step 4: 安装 APK 做真实手测：
  - 发送多轮消息后，上下 token 口径不冲突。
  - 切换同场景角色时，身份正确，不再自言自语，也能看到同场景公开消息。
  - 压缩时不能发送消息。
  - 压缩后出现短分界线，最近消息仍保留，长期记忆更新。
  - 新人物不过度乱建，明确人物能进入角色卡，不可沟通人物有原因。
- [ ] Step 5: 记录 APK 路径、测试命令和剩余风险。

---

## 4. 实施顺序

1. Task 1 + Task 2：先修 token 和上下文窗口，解决最容易被用户马上看见的不可信数字。
2. Task 3：止血压缩 UI，让压缩过程不再顶部长时间乱弹。
3. Task 5：先加同场景可见的最小能力，修复角色切换突兀。
4. Task 4 + Task 6：补上真实压缩分段和带 speaker/audience 的摘要。
5. Task 7 + Task 8：再做人物准入、实体合并和结构化事实治理。
6. Task 9：全量测试和 APK。

---

## 5. 验收标准

- Token 显示不再出现同一个数字一会儿代表上下文、一会儿代表累计 API 的情况。
- 用户把上下文设置成 2/6/unlimited 后，请求 prompt 和显示估算同步变化。
- 压缩完成后没有顶部 raw JSON/长摘要常驻；只有短分界线或折叠摘要。
- 压缩后不是空白新对话，最近剧情原文仍保留，旧段被折叠并有统计。
- 同场景中的林雅、马库斯、阿来公开对话可被在场角色看到；私聊和私密记忆不泄露。
- 压缩摘要能更新已有角色，不把已有角色重复创建。
- 低置信人物/泛称不直接进入正式角色卡。
- 资产、状态、世界事实不会简单追加冲突文本，而是合并、覆盖或进入冲突组。
- `flutter test` 和 `flutter analyze` 通过，并产出可安装 release APK。

---

## 6. 2026-06-04 执行记录

- Token 口径已拆分为当前上下文估算、真实 API 累计、本地估算；流式无 usage 不再混入真实累计。
- 上下文窗口设置已接入 prompt 编译和估算，2/6/unlimited 使用同一套编译参数。
- 压缩现在保留最近消息、折叠旧段，并持久化 `compressionSegments`。
- 压缩摘要输入保留 message id、speaker、scene、audience、visibility，便于后续角色/场景记忆治理。
- 同场景公开消息和在场 limited 角色可被当前角色看到；direct/private 仍按可见性隔离。
- 角色合并支持 aliases，陆沉/Lu Chen/陆医生等别名不会重复建卡。
- 结构化事实记忆支持 kind/key/value/scope/source/version/supersedes/conflictGroup。
- 修复压缩后重新进入对话会反复弹顶部压缩结果的问题：顶部只保留压缩中的实时预览，完成结果保存为对话内分界消息和 `compressionSegments` 记录。

验证命令：

- `flutter test test/widget_test.dart --plain-name "compressed conversations keep records without reopening a banner"`
- `flutter test test/compression_test.dart test/widget_test.dart`
- `flutter test`
- `flutter analyze`
- `flutter build apk --release`，中文路径构建失败后复制到 `C:\tmp\novel_agent_app_build_20260604_133505` 构建成功。

产物：

- `C:\Users\doob\Desktop\个人资料\项目收集和调研\调研Java_Harness\novel_agent_app\dist\novel-agent-release.apk`
- APK size: 53,497,115 bytes
