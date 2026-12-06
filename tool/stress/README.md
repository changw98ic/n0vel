# n0vel 静默失败压测

压测使用临时 SQLite 库、合成稿件和本地 HTTP 服务。保存和检索调用项目自身的实现。模型回复使用确定的测试文本。并发用例控制操作的开始和结束顺序，并在操作后重新从 SQLite 读取数据。

复现环境为 macOS arm64、Flutter 3.41.9 和 Dart 3.11.5。修复前的对照基于 `18b8fc1` 及当时工作区已有的改动。

## 运行

在项目根目录运行。每个用例断言操作应有的结果。当前版本出现问题时，对应断言会失败，命令返回非零。

```sh
flutter test --no-pub --reporter expanded --concurrency=1 tool/stress
flutter test --no-pub --reporter expanded --concurrency=4 --test-randomize-ordering-seed=20261205 tool/stress
flutter test --no-pub --reporter expanded --name SEARCH-02 tool/stress/search_test.dart
```

将带 `--name` 的命令中的文件和编号替换为要复现的用例。单独运行的用例与 `flutter test` 默认发现的测试分开。

## 本次修复

- 作品删除把同一 SQLite 库内的数据清理和书架写入放进同一个事务。存储错误传给发起操作的调用方。草稿的延迟读取保留较新的编辑，试写采纳后更新已提交正文的内存副本。[作品事务](../../lib/app/state/app_workspace_storage_io.dart#L257) · [草稿保存](../../lib/app/state/app_draft_store.dart#L109)
- 备份先检查支持的数据库版本和业务表。版本过高、空文件和没有业务表的 SQLite 文件会被拒绝，原库保留。设置文件读取失败时显示诊断，并保留损坏文件供用户处理。正常首次启动仍可进行自动探测。[备份恢复](../../lib/app/state/app_auto_backup_io.dart#L96) · [设置恢复](../../lib/app/state/app_settings_store.dart#L621)
- 试写按启动时的作品和场景结算。切章取消写回原场景。初始化写入失败会释放运行状态，用户可重试。评分失败状态遇到 SQLite 写锁时，界面显示保存失败并允许手动重评，原始原因写入诊断日志。[试写入口](../../lib/app/state/story_generation_run_store.dart#L286) · [评分写入](../../lib/features/workbench/data/chapter_quality_engine.dart#L450)
- 导入预览列出未能读取的文件，并注明部分结果。已识别的本应用导出包按正文文件处理，普通 Markdown 文档仍按其章节和资料分段。导入与导出的数据归属固定在操作开始时的作品。[导入解析](../../lib/features/import_export/data/external_document_importer.dart) · [导出](../../lib/features/import_export/data/markdown_zip_exporter.dart#L236)
- 工作台「更多」菜单提供全文搜索。搜索使用已保存的正文，统一合并、去重和分页。索引重建失败会保留旧索引。切换作品或清空输入后，旧请求不能替换当前结果。资料检索在同一连接的事务完成后读取一致的索引。[全文搜索](../../lib/app/state/fulltext_search_storage.dart) · [资料检索](../../lib/app/rag/hybrid_retriever.dart#L602)
- 网络客户端对有流式事件的回复核对合法结束信号，明确的服务错误和损坏的 UTF-8 会返回失败。允许有效分包和合法结束后的用量信息。日志留存逐条检查时间戳并保留截止时刻起的记录，遇到无法读取的日志行时返回错误并保留原文件。[流式读取](../../lib/app/llm/app_llm_client_io.dart#L735) · [日志留存](../../lib/app/logging/app_event_log_storage_io.dart#L115)

修复后的 35 个压测用例在串行和固定顺序种子的四路并发运行中均通过。最新工作区与 49 个相关回归测试文件一起跑了 677 项，其中相关测试 642 项，全部通过。全项目静态分析通过。本机默认时区下，按当地日期命名的日志用例通过。原有试写、工作区和批量审阅用例显式准备示例数据或只启用被测的模型任务。

以下问题表保留修复前的观测结果。位置列记录当时定位的代码。

## 保存、删除和恢复

| 用例 | 触发路径 | 实际结果 | 代码位置 |
| --- | --- | --- | --- |
| STORE-01 | 删除作品 A，在等待清理时新建并保存作品 B。确认 B 已写入 SQLite，再让 A 的最终保存及重试失败。 | A 的删除报告失败。回滚把整个作品列表还原到删除前，B 同时从书架和数据库消失。 | [保存旧工作区](../../lib/app/state/workspace_project_scene_ops.dart#L154) · [恢复整个旧工作区](../../lib/app/state/workspace_project_scene_ops.dart#L197) · [书架新建入口](../../lib/features/projects/presentation/project_list_page.dart#L692) |
| STORE-02 | 删除书架上的最后一本作品时，让 SQLite 拒绝写入变更。 | 删除返回 `deleted`，作品从书架消失，数据库里的原记录仍在。通用“数据保存失败”通知也发了出来。 | [吞掉 SQLite 错误](../../lib/app/state/persist_guard.dart#L29) · [返回删除成功](../../lib/app/state/workspace_project_scene_ops.dart#L191) |
| STORE-03 | 删除作品时，手工标注清理先成功，说话人记录清理随后失败。 | 删除失败，作品和说话人记录仍在，作品内的手工标注已从当前数据库删除。 | [并行清理](../../lib/app/state/workspace_project_scene_ops.dart#L170) · [注册清理操作](../../lib/app/di/core_registrations.dart#L52) |
| STORE-04 | 章节首次读取尚未交回结果时发起编辑，保存后切走，再回到该章。用存储接口固定这两个操作在同一轮执行。 | SQLite 是新正文，编辑器状态却读取旧正文并标为已保存。延迟交回的旧读覆盖了较新的内存值。 | [读入覆盖](../../lib/app/state/cached_project_storage.dart#L94) · [采信读取结果](../../lib/app/state/app_draft_store.dart#L191) |
| STORE-05 | 显式保存遇到 SQLite 写入失败。在等待重试时，通过工作区接口切换章节。 | 刷新待写数据的调用返回错误，原来那次显式保存正常返回。SQLite 仍是旧稿。测试覆盖保存状态层的竞争。 | [切场景后提前返回](../../lib/app/state/app_draft_store.dart#L233) |
| STORE-06 | 把采纳后的正文写入 SQLite，并调用生产用的采纳后编辑器更新入口。切走后再打开该章。 | 当前编辑器先显示采纳稿。回到章节后，编辑器又显示采纳前的正文并标为已保存。SQLite 中的采纳稿仍在。 | [事务后更新](../../lib/app/state/app_draft_store.dart#L148) · [从旧缓存读取](../../lib/app/state/cached_project_storage.dart#L94) |
| STORE-07 | 启动时读取一个中途截断的设置文件。空目录里的首次启动为对照。 | 文件层识别读取失败。设置层返回后，错误状态和诊断都为空。 | [加载后提前返回](../../lib/app/state/app_settings_store.dart#L620) · [已有相关记录 #99](https://github.com/changw98ic/n0vel/issues/99) |
| STORE-08 | 应用支持到 v32，备份文件可读，但标记为 v33。选择从该备份恢复。 | 恢复接口报告成功，原库被替换。用应用的数据库入口重开时，因版本不兼容而失败。 | [恢复替换文件](../../lib/app/state/app_auto_backup_io.dart#L110) · [备份验证](../../lib/app/state/app_auto_backup_io.dart#L403) · [启动时校验版本](../../lib/app/state/db_schema_manager.dart#L46) |

## 生成和评分

| 用例 | 触发路径 | 实际结果 | 代码位置 |
| --- | --- | --- | --- |
| WF-01 | 场景 A 的试写已收到模型结果。程序等待最后一次场景状态写入时切到 B。 | B 显示“AI 试写完成”，B 的运行记录存入了 A 的场景 ID 和候选正文。 | [最后一次写入等待](../../lib/app/state/story_generation_run_store.dart#L523) · [按当前场景保存运行记录](../../lib/app/state/story_generation_run/story_generation_run_snapshot_persistence.dart#L78) |
| WF-02 | A 还在等模型回复时切到 B，触发取消。 | A 的运行记录已取消，但 A 的场景状态仍运行中。未启动试写的 B 被存为已取消。取消旧任务时重读了已经切换的当前场景。 | [切换时序](../../lib/app/state/workspace_project_scene_ops.dart#L329) · [取消时读取当前场景](../../lib/app/state/story_generation_run/story_generation_run_scene_state.dart#L92) |
| WF-03 | 评分中模型断连，写入失败状态时另一个连接正占用 SQLite 写锁。 | 评分队列已经空闲，数据库和抽屉仍显示“后台评分中”，重评按钮禁用。同样断连且数据库可写时，抽屉会显示失败并允许重评。 | [更新失败状态](../../lib/features/workbench/data/chapter_quality_engine.dart#L450) · [重评按钮](../../lib/features/workbench/presentation/workbench_revision_studio_drawer.dart#L455) |
| WF-04 | 首次启动试写时让初始快照保存失败。撤销故障后，在同一场景再次点试写。 | 第一次报出 SQLite 错误。第二次正常返回，状态仍为空闲，模型未启动。初次写失败留下的运行标记使第二次提前返回。 | [开始前检查](../../lib/app/state/story_generation_run_store.dart#L294) · [设置运行标记](../../lib/app/state/story_generation_run_store.dart#L319) · [异常处理前首次写入](../../lib/app/state/story_generation_run_store.dart#L350) |

## 导入和导出

| 用例 | 触发路径 | 实际结果 | 代码位置 |
| --- | --- | --- | --- |
| IMPORT-01 | 在导入页同时选中一个可读 Markdown 和一个中途截断的 ZIP，确认导入。 | 页面显示已导入 1 章。预览和完成消息都没有指出 ZIP 未被读取。收集文件时遇到解压失败，只清理临时目录。 | [丢弃解压失败](../../lib/features/import_export/data/local_file_picker.dart#L175) · [导入成功消息](../../lib/features/import_export/presentation/project_import_export_page.dart#L162) |
| IMPORT-02 | 一章正文包含开头一段以及普通的 `## 人物` 和 `## 正文` 小标题。导出成 Markdown ZIP，再导入。 | 开头一段消失，中段变为 1 个人物，正文只剩最后一段。导入先按小标题拆分，再判断文件是否在正文目录。 | [按标题拆分](../../lib/features/import_export/data/external_document_importer.dart#L160) · [先拆分后推断文件类别](../../lib/features/import_export/data/external_document_importer.dart#L265) |
| IMPORT-03 | 导入两章。第一章保存等待期间，通过工作区接口打开另一部已有作品。 | 导入结果报告 2 章，新作品仅有第 1 章。已有作品获得第 2 章，并出现来自首章的错误场景记录。导入继续对当前作品创建场景和写正文。 | [逐章使用当前作品](../../lib/features/import_export/data/external_document_importer.dart#L423) · [结果计数](../../lib/features/import_export/data/external_document_importer.dart#L489) |
| IMPORT-04 | 将作品 A 的完整项目导出成单个 JSON 文件。等待返回正文期间，通过工作区接口切到 B。 | 文件的作品 ID 和正文属于 A，人物列表却来自 B。导出先保存作品与章节，等正文读取完再从当前作品取人物和设定。 | [保存原作品](../../lib/features/import_export/data/markdown_zip_exporter.dart#L228) · [等待读取后再取人物和设定](../../lib/features/import_export/data/markdown_zip_exporter.dart#L236) |

导入导出的通过项覆盖 64 个同名章节，包括空章、组合字符和重复 30,000 次的 `回潮🌊` 正文。压测重新从数据库读取并核对每章正文。

## 全文搜索、资料检索和诊断日志

| 用例 | 触发路径 | 实际结果 | 代码位置 |
| --- | --- | --- | --- |
| SEARCH-01 | 新建作品并保存一段含 `lantern` 的正文。用全文搜索页面的状态管理器搜索该词。 | 从 SQLite 已能读回正文，搜索却返回 0 条且无错误。在同一库中手动补上索引，立即得到 1 条。正文保存发布更新事件，没有相应的全文索引写入；搜索只查全文索引。 | [发布正文更新](../../lib/app/state/app_draft_store.dart#L209) · [全文索引查询](../../lib/app/state/fulltext_search_storage.dart#L270) |
| SEARCH-02 | 索引 45 个含“窗边”的场景，以每页 20 条查前三页。 | 总数显示 45，三页都显示同一批 20 个场景。中文补查没有接收页偏移。 | [调用补查](../../lib/app/state/fulltext_search_storage.dart#L312) · [补查分页查询](../../lib/app/state/fulltext_search_storage.dart#L466) |
| SEARCH-03 | 2 个场景匹配分词索引，另 9 个连续中文场景匹配补查，页大小设为 5。 | 第一页给出 7 条，总数报 9。补查使用整页额度，补查的计数覆盖了分词索引的计数。 | [合并与计数](../../lib/app/state/fulltext_search_storage.dart#L312) |
| SEARCH-04 | 搜出一个场景，清空输入，再执行搜索。 | 搜索区仍保留先前的命中。空查询尝试把结果设为空，状态复制把它解释为沿用旧值。 | [状态复制](../../lib/features/search/presentation/fulltext_search_page.dart#L72) · [空查询](../../lib/features/search/presentation/fulltext_search_page.dart#L96) |
| SEARCH-05 | 连续提交 17 个搜索词，唯一能匹配正文的词放在最后。再把同一个词移到开头做对照。 | 在最后时命中 0 条，在开头时命中 1 条。搜索表达式静默丢掉第 17 个词。 | [截取搜索词](../../lib/app/state/fulltext_search_storage.dart#L393) |
| SEARCH-06 | 24 章都能命中，按章号倒序，每页 4 条。前 20 章的搜索相关度更高。 | 首屏给出第 4、3、2、1 章，正确的首屏是第 24、23、22、21 章。服务先按相关度切出一页，再只对这一页按章号排序。 | [相关度分页](../../lib/app/state/fulltext_search_storage.dart#L294) · [页内排序](../../lib/app/state/fulltext_search_service.dart#L67) |
| SEARCH-07 | 32 个场景重建全文索引，同时查询每个场景都有的词。 | 重建前后各命中 32，重建中返回 0 条且无错误。清空和重新写入之间可以插入一个查询。这一项验证了服务接口。 | [先清空后重建](../../lib/app/state/fulltext_search_service.dart#L98) |
| RAG-01 | 生成的资料准备阶段替换 32 条材料时，用同一数据库连接连续发起 64 次资料检索。两版材料各有一条匹配事实。 | 替换前后均能命中，替换中 55 次检索返回空结果。写入事务尚未完成时，同一连接已经允许读到中途的索引。 | [开始事务](../../lib/features/story_generation/data/steps/context_enrichment_step.dart#L199) · [删除与重写](../../lib/app/rag/hybrid_retriever.dart#L459) · [读索引](../../lib/app/rag/local_rag_storage.dart#L435) |
| LOG-01 | 三条诊断日志分别写在截止日 11:00、13:00 和次日。保留截止时间设为当天 12:00。 | SQLite 保留两条，逐行 JSON 文件只保留次日一条。文件清理按当天零点比较，并删除整个截止日文件。这一项验证了日志保留接口。 | [逐条清理 SQLite 与整天删除文件](../../lib/app/logging/app_event_log_storage_io.dart#L114) |

## 网络抖动和流式回复

| 用例 | 触发路径 | 实际结果 | 代码位置 |
| --- | --- | --- | --- |
| NET-01 | 编辑搭档收到一段正常文本后，测试服务提早结束 HTTP 响应。清空对话后，用相同输入和上下文再发一次。 | 第一次返回半截正文。服务恢复后重复请求仍收到半截，服务端没有收到第二次调用。两次记录均为成功。解码器把流读完当成回复完整，缓存留存了成功结果。 | [流解码器](../../lib/app/llm/app_llm_response_decoding.dart#L96) · [默认网络客户端](../../lib/app/llm/app_llm_client_io.dart#L641) · [写缓存](../../lib/app/llm/app_llm_response_cache.dart#L239) |
| NET-02 | Anthropic 格式的流先发一段正文，随后发明确的 `error` 事件。 | 客户端忽略错误事件，把先前的正文作为成功结果交回。 | [Anthropic 流处理](../../lib/app/llm/app_llm_response_decoding.dart#L221) |
| NET-03 | 测试服务返回完整 HTTP 响应和流终止消息，中间只少了一个中文字符编码的一个字节。 | 文本被替换为“�光。”，客户端仍返回成功。普通解码与带接收回调的解码都允许用替换字符盖过非法编码。 | [普通解码](../../lib/app/llm/app_llm_client_io.dart#L723) · [带回调解码](../../lib/app/llm/app_llm_client_io.dart#L739) |

网络通过项覆盖同一中文字符正常分包的 12 路并发请求、首段后 TCP 断开、连接空闲超时和 503 后恢复。

## 修复前验证

串行和四路并发运行覆盖了相同的 35 个用例。两次均复现 28 个异常，7 个独立对照用例通过。两次运行所有用例的结果一致。故障用例中的断言仍然要求正确行为，修复后应通过。

`flutter analyze --no-pub` 和 7 个压测文件的格式检查通过。12 个已有相关测试文件在 UTC 环境下共通过 200 项。本机默认时区的同一批测试有 199 项通过，原有日志日期用例失败。用例期待 UTC 日期，日志文件按当地日期命名。[原有日期用例](../../test/app_event_log_storage_io_test.dart#L303) · [按当地日期命名](../../lib/app/logging/app_event_log_storage_io.dart#L305)

切换时机通过工作区和存储接口复现的用例，在表中标出了所用入口。搜索重建和日志保留用例验证的是服务接口。各结果对应本次实际执行的输入、故障和时序。
