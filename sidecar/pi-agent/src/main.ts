import { createHash } from "node:crypto";
import { createInterface } from "node:readline";
import type { AssistantMessage, Model } from "@earendil-works/pi-ai";
import {
  createAgentSession,
  createExtensionRuntime,
  ModelRuntime,
  type AgentSession,
  type ResourceLoader,
  SessionManager,
  SettingsManager,
} from "@earendil-works/pi-coding-agent";
import {
  composeEditorialSystemPrompt,
  loadActiveSkills,
  readLearnedRules,
  writeLearnedRules,
} from "./skills";
import {
  containsTextToolCallMarkup,
  parseTextToolCalls,
  stripTextToolCallMarkup,
  textBeforeToolCallMarkup,
} from "./text_tool_calls";
import { createWebResearchTools, runFetchWebpage, runWebSearch } from "./web_tools";

interface RpcRequest {
  id: string;
  method:
    | "health"
    | "chat"
    | "cancel_chat"
    | "batch_revise"
    | "co_create_work"
    | "learn_loop"
    | "rules_get"
    | "rules_set"
    | "reset_session"
    | "web_search";
  params?: Record<string, unknown>;
}

interface ProviderParams {
  provider?: string;
  model?: string;
  apiKey?: string;
  baseUrl?: string;
  usePiAuth?: boolean;
}

interface LearningSample {
  quoted: string;
  suggested: string;
  finalText: string;
  outcome: "accepted" | "edited" | "rejected";
  note?: string;
}

interface ActiveChatTurn {
  requestId: string;
  session: AgentSession;
  originLeafId: string | null;
  cancelled: boolean;
  settled: Promise<void>;
  markSettled: () => void;
}

interface CompletedChatTurn {
  requestId: string;
  session: AgentSession;
  originLeafId: string | null;
}

const sessions = new Map<string, { session: AgentSession; signature: string }>();
const activeChatTurns = new Map<string, ActiveChatTurn>();
const completedChatTurns = new Map<string, CompletedChatTurn>();
const pendingChatRequestIds = new Map<string, Set<string>>();
const cancelledPendingRequestIds = new Set<string>();
const chatQueues = new Map<string, Promise<void>>();
const CANCEL_SETTLE_TIMEOUT_MS = 5000;
let cachedRuntime: ModelRuntime | null = null;

async function waitWithTimeout<T>(
  promise: Promise<T>,
  ms: number,
): Promise<T | undefined> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      promise,
      new Promise<undefined>((resolve) => {
        timer = setTimeout(() => resolve(undefined), ms);
      }),
    ]);
  } finally {
    if (timer !== undefined) clearTimeout(timer);
  }
}

async function withChatLock<T>(
  sessionKey: string,
  task: () => Promise<T>,
): Promise<T> {
  const previous = chatQueues.get(sessionKey) ?? Promise.resolve();
  let release!: () => void;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  const tail = previous.then(() => gate);
  chatQueues.set(sessionKey, tail);
  await previous;
  try {
    return await task();
  } finally {
    release();
    if (chatQueues.get(sessionKey) === tail) {
      chatQueues.delete(sessionKey);
    }
  }
}

function rollbackChatTurn(
  sessionKey: string,
  session: AgentSession,
  originLeafId: string | null,
): void {
  if (sessions.get(sessionKey)?.session !== session) return;
  if (originLeafId === null) {
    session.sessionManager.resetLeaf();
  } else {
    session.sessionManager.branch(originLeafId);
  }
  session.refreshContext();
}

function emit(payload: Record<string, unknown>): void {
  process.stdout.write(`${JSON.stringify(payload)}\n`);
}

async function getModelRuntime(): Promise<ModelRuntime> {
  if (!cachedRuntime) {
    cachedRuntime = await ModelRuntime.create();
  }
  return cachedRuntime;
}

function isLoopbackHost(hostname: string): boolean {
  const normalized = hostname.toLowerCase();
  return (
    normalized === "localhost" ||
    normalized === "127.0.0.1" ||
    normalized === "::1" ||
    normalized === "[::1]"
  );
}

function validateBaseUrl(rawUrl: string): URL {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new Error(`无效的模型服务地址：${rawUrl}`);
  }
  if (parsed.protocol === "https:") {
    return parsed;
  }
  if (parsed.protocol === "http:" && isLoopbackHost(parsed.hostname)) {
    return parsed;
  }
  throw new Error(`远程模型服务必须使用 HTTPS：${rawUrl}`);
}

function normalizeAnthropicBaseUrl(rawUrl: string): string {
  const cleaned = rawUrl.replace(/\/+$/, "");
  if (cleaned.endsWith("/v1/messages")) {
    return cleaned.slice(0, -"/v1/messages".length);
  }
  if (cleaned.endsWith("/v1")) {
    return cleaned.slice(0, -"/v1".length);
  }
  return cleaned;
}

function isAnthropicProvider(provider: string, baseUrl: string): boolean {
  const p = provider.toLowerCase();
  const u = baseUrl.toLowerCase();
  return p.includes("anthropic") || p.includes("claude") || u.includes("anthropic.com");
}

function buildExplicitModel(params: ProviderParams): Model<any> | null {
  const modelId = params.model?.trim();
  const rawBaseUrl = params.baseUrl?.trim();
  if (!modelId || !rawBaseUrl) return null;

  const parsed = validateBaseUrl(rawBaseUrl);
  const provider = params.provider?.trim() || "openai-compatible";
  const anthropic = isAnthropicProvider(provider, rawBaseUrl);
  const baseUrl = anthropic
    ? normalizeAnthropicBaseUrl(rawBaseUrl)
    : rawBaseUrl.replace(/\/+$/, "");

  return {
    id: modelId,
    name: modelId,
    api: anthropic ? "anthropic-messages" : "openai-completions",
    provider: anthropic ? "anthropic" : provider,
    baseUrl,
    reasoning: false,
    input: ["text"],
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
    contextWindow: 128000,
    maxTokens: 8192,
    ...(isLoopbackHost(parsed.hostname) ? {} : {}),
  };
}

async function resolveModel(
  runtime: ModelRuntime,
  params: ProviderParams,
): Promise<Model<any>> {
  const provider = params.provider?.trim() ?? "";
  const modelId = params.model?.trim() ?? "";
  const apiKey = params.apiKey?.trim() ?? "";
  const rawBaseUrl = params.baseUrl?.trim() ?? "";

  if (rawBaseUrl) {
    const explicit = buildExplicitModel(params);
    if (!explicit) {
      throw new Error("使用自定义服务地址时必须同时提供模型名称。");
    }
    const parsed = validateBaseUrl(rawBaseUrl);
    const effectiveKey =
      apiKey || (isLoopbackHost(parsed.hostname) ? "local-keyless" : "");
    if (!effectiveKey) {
      throw new Error("远程自定义模型服务需要提供 API Key。");
    }
    runtime.registerProvider(explicit.provider, {
      baseUrl: explicit.baseUrl,
      apiKey: effectiveKey,
      api: explicit.api,
      models: [
        {
          id: explicit.id,
          name: explicit.name,
          reasoning: explicit.reasoning,
          input: explicit.input,
          cost: explicit.cost,
          contextWindow: explicit.contextWindow,
          maxTokens: explicit.maxTokens,
        },
      ],
    });
    const registered = runtime.getModel(explicit.provider, explicit.id);
    if (!registered) {
      throw new Error(`无法注册自定义模型：${explicit.provider}/${explicit.id}`);
    }
    return registered;
  }

  if (provider && apiKey) {
    await runtime.setRuntimeApiKey(provider, apiKey);
  }

  if (provider && modelId) {
    const known = runtime.getModel(provider, modelId);
    if (known) return known;
  }

  if (params.usePiAuth) {
    const available = await runtime.getAvailable();
    if (available.length > 0) {
      return available[0];
    }
  }

  throw new Error("未配置可用的模型连接，请先在设置中配置模型或登录 Pi。");
}

function buildResourceLoader(systemPrompt: string): ResourceLoader {
  return {
    getExtensions: () => ({
      extensions: [],
      errors: [],
      runtime: createExtensionRuntime(),
    }),
    getSkills: () => ({ skills: [], diagnostics: [] }),
    getPrompts: () => ({ prompts: [], diagnostics: [] }),
    getThemes: () => ({ themes: [], diagnostics: [] }),
    getAgentsFiles: () => ({ agentsFiles: [] }),
    getSystemPrompt: () => systemPrompt,
    getSystemPromptSource: () => undefined,
    getAppendSystemPrompt: () => [],
    getAppendSystemPromptSources: () => [],
    extendResources: () => {},
    reload: async () => {},
  };
}

function hashText(text: string): string {
  return createHash("sha256").update(text).digest("hex");
}

async function getOrCreateSession(
  sessionKey: string,
  systemPrompt: string,
  providerParams: ProviderParams,
  options: { enableWebTools?: boolean } = {},
): Promise<AgentSession> {
  const runtime = await getModelRuntime();
  const model = await resolveModel(runtime, providerParams);
  const promptHash = hashText(systemPrompt);
  const toolsFlag = options.enableWebTools ? "web" : "none";
  const signature = `${model.provider}:${model.id}:${model.baseUrl || ""}:${toolsFlag}:${promptHash}`;
  const existing = sessions.get(sessionKey);
  if (existing && existing.signature === signature) {
    return existing.session;
  }
  if (existing) {
    completedChatTurns.delete(sessionKey);
    existing.session.dispose();
    sessions.delete(sessionKey);
  }
  const cwd = process.cwd();
  const settingsManager = SettingsManager.inMemory({
    compaction: { enabled: true },
    retry: { enabled: false },
  });
  const { session } = await createAgentSession({
    cwd,
    model,
    thinkingLevel: "off",
    modelRuntime: runtime,
    resourceLoader: buildResourceLoader(systemPrompt),
    noTools: options.enableWebTools ? "builtin" : "all",
    customTools: options.enableWebTools ? createWebResearchTools() : undefined,
    sessionManager: SessionManager.inMemory(cwd),
    settingsManager,
  });
  sessions.set(sessionKey, { session, signature });
  return session;
}

function extractAssistantText(message: AssistantMessage): string {
  return message.content
    .filter((block): block is { type: "text"; text: string } => block.type === "text")
    .map((block) => block.text)
    .join("")
    .trim();
}

function emitToolStatus(requestId: string, toolName: string): void {
  const label =
    toolName === "web_search"
      ? "正在联网搜索资料…"
      : toolName === "fetch_webpage"
        ? "正在读取网页内容…"
        : `正在调用 ${toolName}…`;
  emit({ event: "status", id: requestId, stage: "tool", tool: toolName, label });
}

function emitResearchSummaryStatus(requestId: string): void {
  emit({
    event: "status",
    id: requestId,
    stage: "thinking",
    label: "正在整理资料…",
  });
}

async function runPromptTurn(
  session: AgentSession,
  prompt: string,
  requestId: string,
  enableWebTools: boolean,
): Promise<string> {
  let turnAssistant: AssistantMessage | null = null;
  let pendingDelta = "";
  let suppressDeltas = false;
  const unsubscribe = session.subscribe((event) => {
    if (event.type === "agent_start" || event.type === "turn_start") {
      pendingDelta = "";
      suppressDeltas = false;
      emit({
        event: "status",
        id: requestId,
        stage: "thinking",
        label: "正在思考…",
      });
    } else if (event.type === "tool_execution_start") {
      emitToolStatus(requestId, String(event.toolName ?? ""));
    } else if (event.type === "tool_execution_end") {
      emitResearchSummaryStatus(requestId);
    } else if (
      event.type === "message_update" &&
      event.assistantMessageEvent.type === "text_delta"
    ) {
      if (suppressDeltas) return;
      let { delta } = event.assistantMessageEvent;
      if (enableWebTools) {
        pendingDelta += delta;
        delta = textBeforeToolCallMarkup(pendingDelta);
        pendingDelta = pendingDelta.slice(delta.length);
        suppressDeltas = containsTextToolCallMarkup(pendingDelta);
      }
      if (delta) emit({ event: "delta", id: requestId, text: delta });
    } else if (
      event.type === "message_end" &&
      event.message.role === "assistant"
    ) {
      turnAssistant = event.message as AssistantMessage;
    }
  });
  try {
    await session.prompt(prompt);
  } finally {
    unsubscribe();
  }

  if (!turnAssistant) {
    throw new Error("模型未返回本轮回复，请检查模型连接与鉴权状态。");
  }
  const finalMsg = turnAssistant as AssistantMessage;
  if (finalMsg.stopReason === "error" || finalMsg.stopReason === "aborted") {
    throw new Error(
      finalMsg.errorMessage?.trim() ||
        `模型请求未完成（${finalMsg.stopReason}）。`,
    );
  }
  const text = extractAssistantText(finalMsg);
  if (!text) {
    throw new Error("模型返回了空内容，请检查模型配置或稍后重试。");
  }
  return text;
}

async function runPrompt(
  session: AgentSession,
  prompt: string,
  requestId: string,
  enableWebTools = false,
): Promise<string> {
  let text = await runPromptTurn(session, prompt, requestId, enableWebTools);
  if (!enableWebTools || !containsTextToolCallMarkup(text)) return text;

  for (let round = 0; round < 2; round++) {
    const calls = parseTextToolCalls(text);
    if (!calls.length) break;

    const results = [];
    for (const call of calls) {
      emitToolStatus(requestId, call.name);
      if (call.name === "web_search") {
        results.push({ ...call, results: await runWebSearch(call.query, call.limit) });
      } else {
        results.push({ ...call, content: await runFetchWebpage(call.url) });
      }
      emitResearchSummaryStatus(requestId);
    }
    text = await runPromptTurn(
      session,
      [
        "以下是已执行的联网工具返回的资料。请根据资料直接用自然中文回答作者原来的问题，并附上实际来源链接。",
        "请勿重复调用已执行的工具。回复中不要输出工具调用标记或 XML 标签。",
        JSON.stringify(results),
      ].join("\n\n"),
      requestId,
      enableWebTools,
    );
    if (!containsTextToolCallMarkup(text)) return text;
  }

  const answer = stripTextToolCallMarkup(text);
  if (!answer) {
    throw new Error("模型只返回了联网工具调用，未给出可显示的回答。请重试或切换模型。");
  }
  return answer;
}

function providerParamsFrom(params: Record<string, unknown>): ProviderParams {
  return {
    provider: typeof params.provider === "string" ? params.provider : undefined,
    model: typeof params.model === "string" ? params.model : undefined,
    apiKey: typeof params.apiKey === "string" ? params.apiKey : undefined,
    baseUrl: typeof params.baseUrl === "string" ? params.baseUrl : undefined,
    usePiAuth: params.usePiAuth === true,
  };
}

async function handleRequest(req: RpcRequest): Promise<void> {
  const params = req.params ?? {};
  try {
    switch (req.method) {
      case "health": {
        const skills = loadActiveSkills();
        const projectId =
          typeof params.projectId === "string" ? params.projectId : undefined;
        const learned = readLearnedRules(projectId);
        const runtime = await getModelRuntime();
        const available = await runtime.getAvailable();
        const availableModels = available.map((m) => `${m.provider}/${m.id}`);
        emit({
          id: req.id,
          ok: true,
          result: {
            engine: "pi-sdk",
            pid: process.pid,
            skills: skills.map((s) => ({ name: s.name, label: s.label })),
            learnedRules: learned,
            availableModels,
          },
        });
        return;
      }

      case "web_search": {
        const query = String(params.query ?? "").trim();
        if (!query) throw new Error("搜索关键词不能为空。");
        const limit = Number(params.limit ?? 5);
        const results = await runWebSearch(query, limit);
        emit({
          id: req.id,
          ok: true,
          result: { results },
        });
        return;
      }

      case "rules_get": {
        const projectId =
          typeof params.projectId === "string" ? params.projectId : undefined;
        emit({
          id: req.id,
          ok: true,
          result: { rules: readLearnedRules(projectId) },
        });
        return;
      }

      case "rules_set": {
        const projectId =
          typeof params.projectId === "string" ? params.projectId : undefined;
        if (!Array.isArray(params.rules)) {
          throw new Error("rules 必须为字符串数组。");
        }
        const saved = writeLearnedRules(params.rules.map(String), projectId);
        emit({
          id: req.id,
          ok: true,
          result: { rules: saved },
        });
        return;
      }

      case "reset_session": {
        const sessionKey = String(params.sessionKey ?? "");
        const pendingIds = pendingChatRequestIds.get(sessionKey);
        if (pendingIds) {
          for (const id of pendingIds) cancelledPendingRequestIds.add(id);
        }
        const active = activeChatTurns.get(sessionKey);
        let abortPromise: Promise<void> | undefined;
        if (active) {
          active.cancelled = true;
          abortPromise = Promise.resolve(active.session.abort()).catch(() => {});
        }
        await withChatLock(sessionKey, async () => {
          if (abortPromise) {
            await waitWithTimeout(abortPromise, CANCEL_SETTLE_TIMEOUT_MS);
          }
          completedChatTurns.delete(sessionKey);
          const existing = sessions.get(sessionKey);
          if (existing) {
            existing.session.dispose();
            sessions.delete(sessionKey);
          }
        });
        emit({ id: req.id, ok: true, result: { reset: true } });
        return;
      }

      case "cancel_chat": {
        const sessionKey = String(params.sessionKey ?? "");
        const requestId = String(params.requestId ?? "");
        let cancelled = false;
        const active = activeChatTurns.get(sessionKey);
        if (active && active.requestId === requestId) {
          active.cancelled = true;
          cancelled = true;
          await waitWithTimeout(
            Promise.resolve(active.session.abort())
              .catch(() => {})
              .then(() => active.settled),
            CANCEL_SETTLE_TIMEOUT_MS,
          );
        } else {
          const completed = completedChatTurns.get(sessionKey);
          if (completed && completed.requestId === requestId) {
            completedChatTurns.delete(sessionKey);
            rollbackChatTurn(
              sessionKey,
              completed.session,
              completed.originLeafId,
            );
            cancelled = true;
          } else if (
            pendingChatRequestIds.get(sessionKey)?.has(requestId)
          ) {
            cancelledPendingRequestIds.add(requestId);
            cancelled = true;
          }
        }
        emit({ id: req.id, ok: true, result: { cancelled } });
        return;
      }

      case "chat": {
        const sessionKey = String(params.sessionKey ?? "default");
        const projectId =
          typeof params.projectId === "string" ? params.projectId : undefined;
        const message = String(params.message ?? "").trim();
        if (!message) throw new Error("消息不能为空。");
        const storyContext = String(params.storyContext ?? "").trim();
        const draftExcerpt = String(params.draftExcerpt ?? "").trim();
        const openMarkCount = Number(params.openMarkCount ?? 0);
        const learnedRules =
          params.learnedRules !== undefined && Array.isArray(params.learnedRules)
            ? params.learnedRules.map(String)
            : readLearnedRules(projectId);

        const skills = loadActiveSkills();
        const systemPrompt = composeEditorialSystemPrompt(
          skills,
          learnedRules,
          "chat",
        );
        const enableWebTools = params.enableWebSearch === true;
        const userTurn = [
          storyContext ? `【作品与场景设定】\n${storyContext}` : "",
          draftExcerpt ? `【当前正文摘录】\n${draftExcerpt}` : "",
          openMarkCount > 0 ? `【当前待处理标注】${openMarkCount} 条` : "",
          `【作者消息】\n${message}`,
        ]
          .filter(Boolean)
          .join("\n\n");

        const pendingIds =
          pendingChatRequestIds.get(sessionKey) ?? new Set<string>();
        pendingIds.add(req.id);
        pendingChatRequestIds.set(sessionKey, pendingIds);
        const text = await withChatLock(sessionKey, async () => {
          const clearPending = () => {
            pendingIds.delete(req.id);
            if (
              pendingIds.size === 0 &&
              pendingChatRequestIds.get(sessionKey) === pendingIds
            ) {
              pendingChatRequestIds.delete(sessionKey);
            }
          };
          try {
            if (cancelledPendingRequestIds.delete(req.id)) {
              return null;
            }
            const session = await getOrCreateSession(
              sessionKey,
              systemPrompt,
              providerParamsFrom(params),
              { enableWebTools },
            );
            if (cancelledPendingRequestIds.delete(req.id)) {
              return null;
            }
            clearPending();
            const originLeafId = session.sessionManager.getLeafId();
            let markSettled!: () => void;
            const settled = new Promise<void>((resolve) => {
              markSettled = resolve;
            });
            const turn: ActiveChatTurn = {
              requestId: req.id,
              session,
              originLeafId,
              cancelled: false,
              settled,
              markSettled,
            };
            activeChatTurns.set(sessionKey, turn);
            let succeeded = false;
            try {
              const reply = await runPrompt(
                session,
                userTurn,
                req.id,
                enableWebTools,
              );
              if (turn.cancelled) {
                return null;
              }
              succeeded = true;
              completedChatTurns.set(sessionKey, {
                requestId: req.id,
                session,
                originLeafId,
              });
              return reply;
            } finally {
              if (activeChatTurns.get(sessionKey) === turn) {
                activeChatTurns.delete(sessionKey);
              }
              try {
                if (!succeeded) {
                  rollbackChatTurn(sessionKey, session, originLeafId);
                }
              } finally {
                turn.markSettled();
              }
            }
          } finally {
            clearPending();
            cancelledPendingRequestIds.delete(req.id);
          }
        });
        if (text === null) {
          emit({ id: req.id, ok: false, error: "请求已取消" });
        } else {
          emit({ id: req.id, ok: true, result: { text } });
        }
        return;
      }

      case "co_create_work": {
        const title = String(params.title ?? "").trim();
        const genre = String(params.genre ?? "").trim();
        const premise = String(params.premise ?? "").trim();
        const feedback = String(params.feedback ?? "").trim();
        const previousPlan = params.previousPlan;
        if (!title && !premise) {
          throw new Error("请先提供书名或一句核心灵感。");
        }
        const skills = loadActiveSkills();
        const systemPrompt = [
          composeEditorialSystemPrompt(skills, [], "chat"),
          '你现在处于「新作品共创向导」阶段。请根据作者的书名、题材、灵感、上一版企划（如有）和补充意见，返回严格 JSON：{"summary":"作品一句话简介","scenes":[{"chapterLabel":"第 1 章","title":"章节名","summary":"本章推进要点"}],"characters":[{"name":"角色名","role":"身份定位","summary":"性格与动机"}],"worldNodes":[{"title":"设定名称","type":"规则/地点/组织","summary":"设定说明"}]}。返回 3 章初始大纲、2-3 个核心角色、2-3 条关键世界观设定，只输出 JSON。',
        ].join("\n\n");
        const sessionKey = `cocreate::${Date.now()}`;
        const session = await getOrCreateSession(
          sessionKey,
          systemPrompt,
          providerParamsFrom(params),
          { enableWebTools: true },
        );
        try {
          const prompt = [
            title ? `书名：${title}` : "",
            genre ? `题材：${genre}` : "",
            premise ? `核心灵感：${premise}` : "",
            previousPlan && typeof previousPlan === "object"
              ? `上一版企划（请在其基础上按要求调整）：\n${JSON.stringify(previousPlan)}`
              : "",
            feedback ? `作者调整要求：${feedback}` : "",
          ]
            .filter(Boolean)
            .join("\n");
          const raw = await runPrompt(session, prompt, req.id);
          const fenced = raw.match(/```(?:json)?\s*([\s\S]*?)```/i);
          const candidate = fenced ? fenced[1].trim() : raw.trim();
          const start = candidate.indexOf("{");
          const end = candidate.lastIndexOf("}");
          if (start === -1 || end <= start) {
            throw new Error("AI 共创返回格式无效：未找到 JSON 对象。");
          }
          const parsed = JSON.parse(
            candidate.slice(start, end + 1),
          ) as Record<string, unknown>;
          const hasContent =
            (typeof parsed.summary === "string" &&
              parsed.summary.trim().length > 0) ||
            (Array.isArray(parsed.scenes) && parsed.scenes.length > 0) ||
            (Array.isArray(parsed.characters) &&
              parsed.characters.length > 0) ||
            (Array.isArray(parsed.worldNodes) && parsed.worldNodes.length > 0);
          if (!hasContent) {
            throw new Error("AI 返回了空企划，请补充灵感后重试。");
          }
          emit({ id: req.id, ok: true, result: parsed });
        } finally {
          session.dispose();
          sessions.delete(sessionKey);
        }
        return;
      }

      case "batch_revise": {
        const projectId =
          typeof params.projectId === "string" ? params.projectId : undefined;
        const draftText = String(params.draftText ?? "");
        const marks = Array.isArray(params.marks) ? params.marks : [];
        if (marks.length === 0) {
          throw new Error("批量修订需要至少一条标注。");
        }
        const storyContext = String(params.storyContext ?? "").trim();
        const learnedRules =
          params.learnedRules !== undefined && Array.isArray(params.learnedRules)
            ? params.learnedRules.map(String)
            : readLearnedRules(projectId);
        const skills = loadActiveSkills();
        const systemPrompt = composeEditorialSystemPrompt(
          skills,
          learnedRules,
          "batch_revise",
        );
        const sessionKey = `batch::${projectId || "default"}::${Date.now()}`;
        const session = await getOrCreateSession(
          sessionKey,
          systemPrompt,
          providerParamsFrom(params),
        );
        try {
          const prompt = [
            storyContext ? `【作品设定】\n${storyContext}` : "",
            `【当前正文】\n${draftText}`,
            `【待修订标注列表（JSON）】\n${JSON.stringify(marks, null, 2)}`,
            '请严格按 JSON 返回：{"revisions": [{"id": "标注id", "replacement": "替换后的片段"}]}，不要输出其他解释。',
          ]
            .filter(Boolean)
            .join("\n\n");
          const raw = await runPrompt(session, prompt, req.id);
          const jsonMatch = raw.match(/\{[\s\S]*\}/);
          if (!jsonMatch) {
            throw new Error("批量修订返回格式无效：未找到 JSON 对象。");
          }
          const parsed = JSON.parse(jsonMatch[0]) as { revisions?: unknown };
          if (!Array.isArray(parsed.revisions)) {
            throw new Error("批量修订返回格式无效：缺少 revisions 数组。");
          }
          emit({
            id: req.id,
            ok: true,
            result: { revisions: parsed.revisions },
          });
        } finally {
          session.dispose();
          sessions.delete(sessionKey);
        }
        return;
      }

      case "learn_loop": {
        const projectId =
          typeof params.projectId === "string" ? params.projectId : undefined;
        const samples = (
          Array.isArray(params.samples) ? params.samples : []
        ) as LearningSample[];
        const existingRules =
          params.existingRules !== undefined &&
          Array.isArray(params.existingRules)
            ? params.existingRules.map(String)
            : readLearnedRules(projectId);

        if (samples.length === 0) {
          throw new Error("没有可用于复盘学习的批改样本。");
        }

        const skills = loadActiveSkills();
        const systemPrompt = composeEditorialSystemPrompt(
          skills,
          existingRules,
          "learn_loop",
        );
        const sessionKey = `learn::${projectId || "default"}::${Date.now()}`;
        const session = await getOrCreateSession(
          sessionKey,
          systemPrompt,
          providerParamsFrom(params),
        );
        try {
          const prompt = [
            `【已有偏好】\n${existingRules.length ? existingRules.map((r) => `- ${r}`).join("\n") : "（暂无）"}`,
            `【本轮批改反馈样本】\n${JSON.stringify(samples, null, 2)}`,
            '请提炼并合并输出 JSON：{"rules": ["规则1", "规则2"]}',
          ].join("\n\n");
          const raw = await runPrompt(session, prompt, req.id);
          const jsonMatch = raw.match(/\{[\s\S]*\}/);
          if (!jsonMatch) {
            throw new Error("复盘学习返回格式无效：未找到 JSON 对象。");
          }
          const parsed = JSON.parse(jsonMatch[0]) as { rules?: unknown };
          if (!Array.isArray(parsed.rules)) {
            throw new Error("复盘学习返回格式无效：缺少 rules 数组。");
          }
          const nextRules = writeLearnedRules(
            parsed.rules.map(String),
            projectId,
          );
          emit({ id: req.id, ok: true, result: { rules: nextRules } });
        } finally {
          session.dispose();
          sessions.delete(sessionKey);
        }
        return;
      }

      default:
        emit({ id: req.id, ok: false, error: `Unknown method: ${req.method}` });
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    emit({ id: req.id, ok: false, error: message });
  }
}

let inFlight = 0;
let stdinClosed = false;

function maybeExit(): void {
  if (stdinClosed && inFlight === 0) {
    for (const { session } of sessions.values()) {
      session.dispose();
    }
    sessions.clear();
    process.exit(0);
  }
}

const rl = createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on("line", (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  let req: RpcRequest;
  try {
    req = JSON.parse(trimmed) as RpcRequest;
  } catch (error) {
    emit({ id: "", ok: false, error: `Invalid JSON: ${String(error)}` });
    return;
  }
  inFlight++;
  void handleRequest(req).finally(() => {
    inFlight--;
    maybeExit();
  });
});

rl.on("close", () => {
  stdinClosed = true;
  maybeExit();
});
