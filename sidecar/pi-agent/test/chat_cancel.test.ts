import { afterEach, describe, expect, test } from "bun:test";
import { createServer, type Server, type ServerResponse } from "node:http";
import { resolve } from "node:path";

const mainEntry = resolve(import.meta.dir, "../src/main.ts");

interface ProviderMessage {
  role: string;
  content: unknown;
}

interface ProviderRequest {
  messages: ProviderMessage[];
}

function messageText(content: unknown): string {
  if (typeof content === "string") return content;
  if (Array.isArray(content)) {
    return content
      .map((part) => {
        if (typeof part === "string") return part;
        if (
          part &&
          typeof part === "object" &&
          "text" in part &&
          typeof part.text === "string"
        ) {
          return part.text;
        }
        return "";
      })
      .join("");
  }
  return "";
}

function sendSseReply(res: ServerResponse, text: string): void {
  if (res.writableEnded || res.destroyed) return;
  res.writeHead(200, {
    "content-type": "text/event-stream; charset=utf-8",
  });
  res.write(
    `data: ${JSON.stringify({
      id: "c1",
      object: "chat.completion.chunk",
      created: 1,
      model: "test-model",
      choices: [
        {
          index: 0,
          delta: { role: "assistant", content: text },
          finish_reason: null,
        },
      ],
    })}\n\n`,
  );
  res.write(
    `data: ${JSON.stringify({
      id: "c1",
      object: "chat.completion.chunk",
      created: 1,
      model: "test-model",
      choices: [{ index: 0, delta: {}, finish_reason: "stop" }],
    })}\n\n`,
  );
  res.write("data: [DONE]\n\n");
  res.end();
}

class SidecarProcess {
  private proc = Bun.spawn(["bun", "run", mainEntry], {
    stdin: "pipe",
    stdout: "pipe",
    stderr: "pipe",
  });
  private buffer = "";
  private frames: Array<Record<string, any>> = [];
  private waiters = new Set<() => void>();

  constructor() {
    void this.pump();
  }

  private async pump(): Promise<void> {
    const reader = this.proc.stdout.getReader();
    const decoder = new TextDecoder();
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      this.buffer += decoder.decode(value, { stream: true });
      let newline = this.buffer.indexOf("\n");
      while (newline >= 0) {
        const line = this.buffer.slice(0, newline).trim();
        this.buffer = this.buffer.slice(newline + 1);
        if (line) {
          this.frames.push(JSON.parse(line) as Record<string, any>);
          for (const wake of [...this.waiters]) wake();
        }
        newline = this.buffer.indexOf("\n");
      }
    }
  }

  send(frame: Record<string, unknown>): void {
    this.proc.stdin.write(`${JSON.stringify(frame)}\n`);
  }

  async request(
    id: string,
    method: string,
    params: Record<string, unknown>,
    timeoutMs = 5000,
  ): Promise<Record<string, any>> {
    this.send({ id, method, params });
    return this.waitFor((frame) => frame.id === id && !("event" in frame), timeoutMs);
  }

  async waitFor(
    predicate: (frame: Record<string, any>) => boolean,
    timeoutMs = 5000,
  ): Promise<Record<string, any>> {
    const deadline = Date.now() + timeoutMs;
    while (true) {
      const index = this.frames.findIndex(predicate);
      if (index >= 0) return this.frames.splice(index, 1)[0];
      if (Date.now() > deadline) {
        throw new Error(
          `等待协议帧超时：${JSON.stringify(this.frames)}`,
        );
      }
      await new Promise<void>((resolveWait) => {
        const wake = () => {
          clearTimeout(timer);
          this.waiters.delete(wake);
          resolveWait();
        };
        const timer = setTimeout(() => {
          this.waiters.delete(wake);
          resolveWait();
        }, 20);
        this.waiters.add(wake);
      });
    }
  }

  async close(): Promise<void> {
    try {
      await this.proc.stdin.end();
    } catch {}
    this.proc.kill();
    await this.proc.exited;
  }
}

interface ProviderFixture {
  requests: ProviderRequest[];
  server: Server;
  baseUrl: string;
}

const cleanups: Array<() => Promise<void> | void> = [];

afterEach(async () => {
  while (cleanups.length > 0) {
    const cleanup = cleanups.pop();
    if (cleanup) await cleanup();
  }
});

async function createProvider(
  respond: (index: number, res: ServerResponse) => void,
): Promise<ProviderFixture> {
  const requests: ProviderRequest[] = [];
  const server = createServer(async (req, res) => {
    const chunks: Buffer[] = [];
    for await (const chunk of req) {
      chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
    }
    const body = JSON.parse(Buffer.concat(chunks).toString("utf8")) as ProviderRequest;
    requests.push(body);
    respond(requests.length - 1, res);
  });
  await new Promise<void>((resolveListen) => {
    server.listen(0, "127.0.0.1", () => resolveListen());
  });
  cleanups.push(async () => {
    server.closeAllConnections?.();
    await new Promise<void>((resolveClose) => {
      server.close(() => resolveClose());
    });
  });
  const address = server.address();
  const port =
    address && typeof address === "object" ? address.port : 0;
  return {
    requests,
    server,
    baseUrl: `http://127.0.0.1:${port}/v1`,
  };
}

function startSidecar(): SidecarProcess {
  const sidecar = new SidecarProcess();
  cleanups.push(() => sidecar.close());
  return sidecar;
}

function chatParams(
  sessionKey: string,
  message: string,
  baseUrl: string,
): Record<string, unknown> {
  return {
    sessionKey,
    message,
    storyContext: "",
    draftExcerpt: "",
    openMarkCount: 0,
    enableWebSearch: false,
    provider: "openai-compatible",
    model: "test-model",
    apiKey: "sk-test",
    baseUrl,
  };
}

function messageSummaries(
  request: ProviderRequest,
): Array<{ role: string; text: string }> {
  return request.messages.map((message) => ({
    role: message.role,
    text: messageText(message.content),
  }));
}

describe("pi-agent chat turn synchronization", () => {
  test("normal follow-up keeps visible conversation context", async () => {
    const provider = await createProvider((index, res) => {
      sendSseReply(res, index === 0 ? "第一轮回答" : "第二轮回答");
    });
    const sidecar = startSidecar();

    const first = await sidecar.request(
      "chat-1",
      "chat",
      chatParams("normal-session", "第一轮问题", provider.baseUrl),
    );
    expect(first.ok).toBe(true);
    expect(first.result.text).toBe("第一轮回答");

    const second = await sidecar.request(
      "chat-2",
      "chat",
      chatParams("normal-session", "第二轮追问", provider.baseUrl),
    );
    expect(second.ok).toBe(true);
    expect(second.result.text).toBe("第二轮回答");

    expect(provider.requests).toHaveLength(2);
    const messages = messageSummaries(provider.requests[1]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
      "assistant",
      "user",
    ]);
    expect(messages[1].text).toContain("第一轮问题");
    expect(messages[2].text).toBe("第一轮回答");
    expect(messages[3].text).toContain("第二轮追问");
  });

  test("cancel after late reply rolls back before retry", async () => {
    const provider = await createProvider((index, res) => {
      sendSseReply(res, index === 0 ? "迟到的回答" : "重试回答");
    });
    const sidecar = startSidecar();

    const late = await sidecar.request(
      "late-1",
      "chat",
      chatParams("late-session", "同一个问题", provider.baseUrl),
    );
    expect(late.ok).toBe(true);
    expect(late.result.text).toBe("迟到的回答");

    const cancel = await sidecar.request("cancel-1", "cancel_chat", {
      sessionKey: "late-session",
      requestId: "late-1",
    });
    expect(cancel.ok).toBe(true);

    const retry = await sidecar.request(
      "late-2",
      "chat",
      chatParams("late-session", "同一个问题", provider.baseUrl),
    );
    expect(retry.ok).toBe(true);
    expect(retry.result.text).toBe("重试回答");

    expect(provider.requests).toHaveLength(2);
    const messages = messageSummaries(provider.requests[1]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
    ]);
    expect(messages[1].text).toContain("同一个问题");
    expect(
      messages.some((message) => message.text.includes("迟到的回答")),
    ).toBe(false);
  });

  test("cancel while model still runs discards late reply before retry", async () => {
    const provider = await createProvider((index, res) => {
      if (index === 0) {
        setTimeout(() => sendSseReply(res, "迟到的回答"), 600);
        return;
      }
      sendSseReply(res, "重试回答");
    });
    const sidecar = startSidecar();

    const running = sidecar.request(
      "run-1",
      "chat",
      chatParams("run-session", "同一个问题", provider.baseUrl),
    );
    await sidecar.waitFor(() => provider.requests.length === 1);

    const cancel = await sidecar.request("cancel-1", "cancel_chat", {
      sessionKey: "run-session",
      requestId: "run-1",
    });
    expect(cancel.ok).toBe(true);

    const retry = await sidecar.request(
      "run-2",
      "chat",
      chatParams("run-session", "同一个问题", provider.baseUrl),
    );
    expect(retry.ok).toBe(true);
    expect(retry.result.text).toBe("重试回答");

    const first = await running;
    expect(first.ok).not.toBe(true);

    expect(provider.requests).toHaveLength(2);
    const messages = messageSummaries(provider.requests[1]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
    ]);
    expect(messages[1].text).toContain("同一个问题");
    expect(
      messages.some((message) => message.text.includes("迟到的回答")),
    ).toBe(false);
  });

  test("cancel unblocks retry when service never returns", async () => {
    const provider = await createProvider((index, res) => {
      if (index === 0) return;
      sendSseReply(res, "重试回答");
    });
    const sidecar = startSidecar();

    const hanging = sidecar.request(
      "hang-1",
      "chat",
      chatParams("hang-session", "同一个问题", provider.baseUrl),
    );
    await sidecar.waitFor(() => provider.requests.length === 1);

    const cancel = await sidecar.request("cancel-1", "cancel_chat", {
      sessionKey: "hang-session",
      requestId: "hang-1",
    });
    expect(cancel.ok).toBe(true);

    const retry = await sidecar.request(
      "hang-2",
      "chat",
      chatParams("hang-session", "同一个问题", provider.baseUrl),
    );
    expect(retry.ok).toBe(true);
    expect(retry.result.text).toBe("重试回答");

    const first = await hanging;
    expect(first.ok).not.toBe(true);

    expect(provider.requests).toHaveLength(2);
    const messages = messageSummaries(provider.requests[1]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
    ]);
    expect(messages[1].text).toContain("同一个问题");
  });

  test("cancelling a queued chat skips execution and preserves history", async () => {
    const firstResponses: ServerResponse[] = [];
    const provider = await createProvider((index, res) => {
      if (index === 0) {
        firstResponses.push(res);
        return;
      }
      sendSseReply(res, "后续回答");
    });
    const sidecar = startSidecar();

    const first = sidecar.request(
      "queue-1",
      "chat",
      chatParams("queue-session", "第一轮问题", provider.baseUrl),
    );
    await sidecar.waitFor(() => provider.requests.length === 1);

    const queued = sidecar.request(
      "queue-2",
      "chat",
      chatParams("queue-session", "排队的问题", provider.baseUrl),
    );
    const cancel = await sidecar.request("cancel-queued", "cancel_chat", {
      sessionKey: "queue-session",
      requestId: "queue-2",
    });
    expect(cancel.ok).toBe(true);
    expect(cancel.result.cancelled).toBe(true);

    expect(firstResponses).toHaveLength(1);
    sendSseReply(firstResponses[0], "第一轮回答");
    const firstReply = await first;
    expect(firstReply.ok).toBe(true);
    expect(firstReply.result.text).toBe("第一轮回答");

    const queuedReply = await queued;
    expect(queuedReply.ok).toBe(false);
    expect(queuedReply.error).toBe("请求已取消");

    const third = await sidecar.request(
      "queue-3",
      "chat",
      chatParams("queue-session", "第三轮问题", provider.baseUrl),
    );
    expect(third.ok).toBe(true);
    expect(third.result.text).toBe("后续回答");

    expect(provider.requests).toHaveLength(2);
    const messages = messageSummaries(provider.requests[1]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
      "assistant",
      "user",
    ]);
    expect(messages[1].text).toContain("第一轮问题");
    expect(messages[2].text).toBe("第一轮回答");
    expect(messages[3].text).toContain("第三轮问题");
    expect(
      messages.some((message) => message.text.includes("排队的问题")),
    ).toBe(false);
  });

  test("reset_session aborts active chat and waits for lock before disposing", async () => {
    const provider = await createProvider((index, res) => {
      if (index === 0) return;
      sendSseReply(res, "重置后回答");
    });
    const sidecar = startSidecar();

    const running = sidecar.request(
      "reset-chat-1",
      "chat",
      chatParams("reset-session", "旧会话问题", provider.baseUrl),
    );
    await sidecar.waitFor(() => provider.requests.length === 1);

    const reset = await sidecar.request("reset-1", "reset_session", {
      sessionKey: "reset-session",
    });
    expect(reset.ok).toBe(true);
    expect(reset.result.reset).toBe(true);

    const aborted = await running;
    expect(aborted.ok).not.toBe(true);

    const next = await sidecar.request(
      "reset-chat-2",
      "chat",
      chatParams("reset-session", "新会话问题", provider.baseUrl),
    );
    expect(next.ok).toBe(true);
    expect(next.result.text).toBe("重置后回答");

    expect(provider.requests).toHaveLength(2);
    const messages = messageSummaries(provider.requests[1]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
    ]);
    expect(messages[1].text).toContain("新会话问题");
    expect(messages[1].text).not.toContain("旧会话问题");
  });

  test("chats arriving during reset_session wait for a fresh session", async () => {
    const provider = await createProvider((index, res) => {
      if (index === 0) {
        sendSseReply(res, "历史回答");
      } else if (index === 2) {
        sendSseReply(res, "新会话回答");
      }
    });
    const sidecar = startSidecar();

    const history = await sidecar.request(
      "reset-race-1",
      "chat",
      chatParams("reset-race-session", "历史问题", provider.baseUrl),
    );
    expect(history.ok).toBe(true);
    expect(history.result.text).toBe("历史回答");

    const oldChat = sidecar.request(
      "reset-race-2",
      "chat",
      chatParams("reset-race-session", "旧会话问题", provider.baseUrl),
    );
    await sidecar.waitFor(() => provider.requests.length === 2);

    const reset = sidecar.request("reset-race-reset", "reset_session", {
      sessionKey: "reset-race-session",
    });
    const afterReset = sidecar.request(
      "reset-race-3",
      "chat",
      chatParams("reset-race-session", "重置后的问题", provider.baseUrl),
    );

    const resetReply = await reset;
    expect(resetReply.ok).toBe(true);
    expect(resetReply.result.reset).toBe(true);

    const oldReply = await oldChat;
    expect(oldReply.ok).not.toBe(true);

    const afterResetReply = await afterReset;
    expect(afterResetReply.ok).toBe(true);
    expect(afterResetReply.result.text).toBe("新会话回答");

    expect(provider.requests).toHaveLength(3);
    const messages = messageSummaries(provider.requests[2]);
    expect(messages.map((message) => message.role)).toEqual([
      "system",
      "user",
    ]);
    expect(messages[1].text).toContain("重置后的问题");
    expect(
      messages.some(
        (message) =>
          message.text.includes("历史问题") ||
          message.text.includes("历史回答") ||
          message.text.includes("旧会话问题"),
      ),
    ).toBe(false);
  });
});
