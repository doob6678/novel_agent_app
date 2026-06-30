# Novel Agent App

一个面向长篇小说创作和角色扮演对话的 Flutter AI 客户端。项目形态参考 Chatbox 的多模型聊天体验，但在“小说连续创作”场景上做了升级：支持沙盒隔离、角色卡、世界设定、分层记忆、上下文压缩、token 统计、多提供商配置和移动端使用。

## 功能亮点

- 多提供商模型配置：内置 OpenAI 兼容接口、DeepSeek、Grok、Gemini 等 preset，可在 UI 中快速切换 provider/profile。
- 小说创作沙盒：每个沙盒独立保存世界观、用户设定、角色卡、对话、章节和记忆，避免不同作品互相污染。
- 角色扮演上下文：支持 active character、角色可见性、speaker、audience、scene、公开/定向/私密消息边界，让模型按当前角色视角回复。
- 分层长期记忆：区分世界记忆、角色记忆、用户状态、剧情事实，并支持 working / episodic / semantic / pinned 等记忆层。
- 记忆隔离与授权：私有角色记忆默认不泄露给其他角色；可通过 visibleMemoryIds 授权共享特定记忆。
- 长上下文压缩：对旧消息生成压缩摘要，保留最近原文，写入 compressionSegments，并记录 before/after tokens、source message ids。
- token 统计治理：区分当前上下文估算、真实 API usage、本地估算 usage 和累计追踪 token，避免 UI 中多个 token 口径混用。
- 流式响应与推理展示：支持 OpenAI-compatible streaming，解析 reasoning content、usage、增量内容，并在 UI 中折叠展示推理信息。
- 小说章节生成：支持基于当前世界/角色/记忆生成章节、回滚章节，并与对话上下文联动。
- Flutter 跨端：当前主要面向 Android 使用，同时保留 Web、Windows、iOS 工程结构。

## 技术栈

- Flutter / Dart
- Hive / Hive Flutter 本地持久化
- flutter_secure_storage 本地密钥存储
- http OpenAI-compatible API 调用
- flutter_markdown 富文本展示
- Flutter Test 单元测试与 Widget 测试

## 核心设计

### 沙盒隔离

`Sandbox` 是作品级边界，内部包含 provider 配置、用户画像、世界设定、角色卡、记忆和多个 conversation。切换沙盒时，当前世界、角色、记忆、对话和 provider profile 会一起切换，避免不同小说项目的上下文串线。

### 角色记忆可见性

`PromptCompiler` 会根据 active character 过滤消息与记忆：

- world/user/plot 记忆可进入公共上下文；
- character memory 仅对所属角色可见；
- 通过 `visibleMemoryIds` 授权后，其他角色才能读取特定角色记忆；
- scoped message 通过 `MessageVisibilityScope`、`speakerId`、`audienceCharacterIds` 和 `visibleToCharacterIds` 判断可见性。

### 压缩与长期记忆

当对话过长时，控制器会压缩旧消息并保留最近消息：

- `prepareCompressionDraft()` 生成可编辑压缩草稿；
- `applyCompressionDraft()` 将摘要写入长期记忆、世界状态、用户状态和角色状态；
- `CompressionSegment` 记录消息数量、sourceMessageIds、beforeTokens、afterTokens 和创建时间；
- 压缩后当前对话继续使用，旧段可追溯，不再把上下文直接清空为 0。

### Provider 与 token 管理

项目支持全局 provider config，并针对不同 provider 保存 profile。API Key 由用户本地配置，不应提交到仓库。UI 中将 token 拆成：

- 当前上下文估算；
- 真实 API 返回 usage；
- 本地估算 usage；
- 累计追踪 token。

## 关键测试

项目包含围绕核心工程能力的测试：

- `test/cloud_city_role_memory_isolation_test.dart`：角色记忆隔离、压缩后角色切换不泄露私密记忆。
- `test/compression_test.dart`：压缩草稿、分段压缩、世界/用户/角色状态写入。
- `test/prompt_compiler_test.dart`：prompt 组装、角色可见性、上下文窗口。
- `test/memory_deduper_test.dart`：记忆去重、冲突与合并策略。
- `test/openai_chat_client_test.dart` / `test/openai_stream_test.dart`：OpenAI-compatible API、streaming、usage、reasoning 解析。
- `test/widget_test.dart`：主 UI、provider 设置、记忆面板、章节生成、token 展示。

## 本地运行

```bash
flutter pub get
flutter test
flutter run
```

运行时通过 UI 设置模型服务地址、模型名和 API Key。也可以使用编译期变量注入默认 Key：

```bash
flutter run --dart-define=OPENAI_API_KEY=your_key
```

请不要提交本地 API Key、私有 endpoint 或个人配置文件。

## Android 产物

本地开发目录中曾生成过 Android APK（`dist/novel-agent-debug.apk`、`dist/novel-agent-release.apk`），但 `dist/` 已被 `.gitignore` 忽略，不会随源码提交。需要发布时请重新执行 Flutter Android 构建命令。
