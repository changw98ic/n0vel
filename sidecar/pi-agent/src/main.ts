import { createInterface } from "node:readline";
import type { Model } from "@earendil-works/pi-ai";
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

interface RpcRequest {
  id: string;
  method: "health" | "chat" | "batch_revise" | "learn_loop" | "reset_session";
  params?: Record<string, unknown>;
}

interface ProviderParams {
  provider?: string;
  model?: string;
  apiKey?: string;
  baseUrl?: string;
}

interface LearningSample {
  quoted: string;
  suggested: string;
  finalText: string;
  outcome: "accepted" | "edited" | "rejected";
  note?: string;
}

const sessions = new Map<string, { session: AgentSession; signature: string }>();
let cachedRuntime: ModelRuntime | null = null;

function emit(payload: Record<string, unknown>): void {
  process.stdout.write(`${JSON.stringify(payload)}\n`);
}

async function getModelRuntime(): Promise<ModelRuntime> {
  if (!cachedRuntime) {
    cachedRuntime = await ModelRuntime.create();
  }
  return cachedRuntime;
}

function buildCustomModel(params: ProviderParams): Model<"openai-completions"> | null {
  const modelId = params.model?.trim();
  const baseUrl = params.baseUrl?.trim();
  if (!modelId || !baseUrl) return null;
  const provider = params.provider?.trim() || "openai-compatible";
  return {
    id: modelId,
    name: modelId,
    api: "openai-completions",
    provider,
    baseUrl,
    reasoning: false,
    input: ["text"],
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
    contextWindow: 128000,
    maxTokens: 8192,
  };
}

async function resolveModel(
  runtime: ModelRuntime,
  params: ProviderParams,
): Promise<Model<any>> {
  const provider = params.provider?.trim();
  const modelId = params.model?.trim();
  const apiKey = params.apiKey?.trim();

  if (provider && apiKey) {
    await runtime.setRuntimeApiKey(provider, apiKey);
  }

  if (provider && modelId) {
    const known = runtime.getModel(provider, modelId);
    if (known) return known;
  }

  const custom = buildCustomModel(params);
  if (custom) {
    if (apiKey) {
      await runtime.setRuntimeApiKey(custom.provider, apiKey);
    }
    return custom;
  }

  const available = await runtime.getAvailable();
  if (available.length > 0) {
    return available[0];
  }
  throw new Error("未检测到可用的 Pi 模型或 API Key，请先配置模型连接或登录 Pi。");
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

async function getOrCreateSession(
  sessionKey: string,
  systemPrompt: string,
  providerParams: ProviderParams,
): Promise<AgentSession> {
  const runtime = await getModelRuntime();
  const model = await resolveModel(runtime, providerParams);
  const signature = `${model.provider}:${model.id}:${providerParams.baseUrl || ""}:${systemPrompt.length}`;
  const existing = sessions.get(sessionKey);
  if (existing && existing.signature === signature) {
    return existing.session;
  }
  if (existing) {
    existing.session.dispose();
    sessions.delete(sessionKey);
  }
  const cwd = process.cwd();
  const settingsManager = SettingsManager.inMemory({
    compaction: { enabled: true },
    retry: { enabled: true, maxRetries: 2 },
  });
  const { session } = await createAgentSession({
    cwd,
    model,
    thinkingLevel: "off",
    modelRuntime: runtime,
    resourceLoader: buildResourceLoader(systemPrompt),
    noTools: "all",
    sessionManager: SessionManager.inMemory(cwd),
    settingsManager,
  });
  sessions.set(sessionKey, { session, signature });
  return session;
}

async function runPrompt(
  session: AgentSession,
  prompt: string,
  requestId: string,
): Promise<string> {
  const unsubscribe = session.subscribe((event) => {
    if (
      event.type === "message_update" &&
      event.assistantMessageEvent.type === "text_delta"
    ) {
      emit({
        event: "delta",
        id: requestId,
        text: event.assistantMessageEvent.delta,
      });
    }
  });
  try {
    await session.prompt(prompt);
    return (session.getLastAssistantText() || "").trim();
  } finally {
    unsubscribe();
  }
}

async function handleRequest(req: RpcRequest): Promise<void> {
  const params = req.params ?? {};
  try {
    switch (req.method) {
      case "health": {
        const skills = loadActiveSkills();
        const projectId = typeof params.projectId === "string" ? params.projectId : undefined;
        const learned = readLearnedRules(projectId);
        let availableModels: string[] = [];
        try {
          const runtime = await getModelRuntime();
          const available = await runtime.getAvailable();
          availableModels = available.map((m) => `${m.provider}/${m.id}`);
        } catch {
          availableModels = [];
        }
        emit({
          id: req.id,
          ok: true,
          result: {
            engine: "pi-sdk",
            skills: skills.map((s) => ({ name: s.name, label: s.label })),
            learnedRules: learned,
            availableModels,
          },
        });
        return;
      }

      case "reset_session": {
        const sessionKey = String(params.sessionKey ?? "");
        const existing = sessions.get(sessionKey);
        if (existing) {
          existing.session.dispose();
          sessions.delete(sessionKey);
        }
        emit({ id: req.id, ok: true, result: { reset: true } });
        return;
      }

      case "chat": {
        const sessionKey = String(params.sessionKey ?? "default");
        const projectId = typeof params.projectId === "string" ? params.projectId : undefined;
        const message = String(params.message ?? "").trim();
        if (!message) throw new Error("消息不能为空。");
        const storyContext = String(params.storyContext ?? "").trim();
        const draftExcerpt = String(params.draftExcerpt ?? "").trim();
        const openMarkCount = Number(params.openMarkCount ?? 0);
        const passedRules = Array.isArray(params.learnedRules)
          ? params.learnedRules.map(String)
          : readLearnedRules(projectId);

        const skills = loadActiveSkills();
        const systemPrompt = composeEditorialSystemPrompt(skills, passedRules, "chat");
        const session = await getOrCreateSession(sessionKey, systemPrompt, {
          provider: params.provider as string | undefined,
          model: params.model as string | undefined,
          apiKey: params.apiKey as string | undefined,
          baseUrl: params.baseUrl as string | undefined,
        });

        const userTurn = [
          storyContext ? `【作品与场景设定】\n${storyContext}` : "",
          draftExcerpt ? `【当前正文摘录】\n${draftExcerpt}` : "",
          openMarkCount > 0 ? `【当前待处理标注】${openMarkCount} 条` : "",
          `【作者消息】\n${message}`,
        ]
          .filter(Boolean)
          .join("\n\n");

        const text = await runPrompt(session, userTurn, req.id);
        emit({ id: req.id, ok: true, result: { text } });
        return;
      }

      case "batch_revise": {
        const projectId = typeof params.projectId === "string" ? params.projectId : undefined;
        const draftText = String(params.draftText ?? "");
        const marks = Array.isArray(params.marks) ? params.marks : [];
        const storyContext = String(params.storyContext ?? "").trim();
        const passedRules = Array.isArray(params.learnedRules)
          ? params.learnedRules.map(String)
          : readLearnedRules(projectId);
        const skills = loadActiveSkills();
        const systemPrompt = composeEditorialSystemPrompt(skills, passedRules, "batch_revise");
        const sessionKey = `batch::${projectId || "default"}::${Date.now()}`;
        const session = await getOrCreateSession(sessionKey, systemPrompt, {
          provider: params.provider as string | undefined,
          model: params.model as string | undefined,
          apiKey: params.apiKey as string | undefined,
          baseUrl: params.baseUrl as string | undefined,
        });
        try {
          const prompt = [
            storyContext ? `【作品设定】\n${storyContext}` : "",
            `【当前正文】\n${draftText}`,
            `【待修订标注列表（JSON）】\n${JSON.stringify(marks, null, 2)}`,
            '请严格按 JSON 返回：{"revisions": [{"id": "标注id", "replacement": "替换后的片段"}]}，不要输出其他解释。',
          ]
            .filter(Boolean)
            .join("\n\n");
          const text = await runPrompt(session, prompt, req.id);
          emit({ id: req.id, ok: true, result: { text } });
        } finally {
          session.dispose();
          sessions.delete(sessionKey);
        }
        return;
      }

      case "learn_loop": {
        const projectId = typeof params.projectId === "string" ? params.projectId : undefined;
        const samples = (Array.isArray(params.samples) ? params.samples : []) as LearningSample[];
        const existingRules = Array.isArray(params.existingRules)
          ? params.existingRules.map(String)
          : readLearnedRules(projectId);

        if (samples.length === 0) {
          emit({ id: req.id, ok: true, result: { rules: existingRules } });
          return;
        }

        const skills = loadActiveSkills();
        const systemPrompt = composeEditorialSystemPrompt(skills, existingRules, "learn_loop");
        const sessionKey = `learn::${projectId || "default"}::${Date.now()}`;
        const session = await getOrCreateSession(sessionKey, systemPrompt, {
          provider: params.provider as string | undefined,
          model: params.model as string | undefined,
          apiKey: params.apiKey as string | undefined,
          baseUrl: params.baseUrl as string | undefined,
        });
        try {
          const prompt = [
            `【已有偏好】\n${existingRules.length ? existingRules.map((r) => `- ${r}`).join("\n") : "（暂无）"}`,
            `【本轮批改反馈样本】\n${JSON.stringify(samples, null, 2)}`,
            '请提炼并合并输出 JSON：{"rules": ["规则1", "规则2"]}',
          ].join("\n\n");
          const raw = await runPrompt(session, prompt, req.id);
          const jsonMatch = raw.match(/\{[\s\S]*\}/);
          let nextRules = existingRules;
          if (jsonMatch) {
            const parsed = JSON.parse(jsonMatch[0]) as { rules?: unknown };
            if (Array.isArray(parsed.rules)) {
              nextRules = writeLearnedRules(
                parsed.rules.map(String),
                projectId,
              );
            }
          }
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
