import { describe, expect, test } from "bun:test";
import { resolve } from "node:path";

const mainEntry = resolve(import.meta.dir, "../src/main.ts");

async function runProtocolExchange(lines: string[]): Promise<{
  responses: Array<Record<string, unknown>>;
  exitCode: number;
}> {
  const proc = Bun.spawn(["bun", "run", mainEntry], {
    stdin: "pipe",
    stdout: "pipe",
    stderr: "pipe",
  });

  for (const line of lines) {
    proc.stdin.write(`${line}\n`);
  }
  await proc.stdin.end();

  const stdoutText = await new Response(proc.stdout).text();
  const exitCode = await proc.exited;
  const responses = stdoutText
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0)
    .map((line) => JSON.parse(line) as Record<string, unknown>);

  return { responses, exitCode };
}

describe("pi-agent JSON-RPC protocol", () => {
  test("handles health, malformed JSON, unknown method, and clean EOF exit", async () => {
    const { responses, exitCode } = await runProtocolExchange([
      JSON.stringify({ id: "req-1", method: "health", params: {} }),
      "{not-valid-json",
      JSON.stringify({ id: "req-2", method: "unknown_method", params: {} }),
    ]);

    expect(exitCode).toBe(0);
    expect(responses).toHaveLength(3);

    const health = responses.find((item) => item.id === "req-1");
    expect(health?.ok).toBe(true);
    expect((health?.result as Record<string, unknown>)?.engine).toBe("pi-sdk");
    expect(typeof (health?.result as Record<string, unknown>)?.pid).toBe("number");

    const invalid = responses.find((item) => item.id === "");
    expect(invalid?.ok).toBe(false);
    expect(String(invalid?.error)).toContain("Invalid JSON");

    const unknown = responses.find((item) => item.id === "req-2");
    expect(unknown?.ok).toBe(false);
    expect(String(unknown?.error)).toContain("Unknown method");
  });
});
