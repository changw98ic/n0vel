type TextToolCall =
  | { name: "web_search"; query: string; limit?: number }
  | { name: "fetch_webpage"; url: string };

const markupStarts = [
  "<tool_call",
  "<｜DSML｜function_calls",
  "<|DSML|function_calls",
];
const markupStart = /<tool_call|<(?:｜DSML｜|\|DSML\|)function_calls/;
const toolCallBlocks =
  /<tool_call\s*>([\s\S]*?)(?:<\/tool_call\s*>|(?=<tool_call|<(?:｜DSML｜|\|DSML\|)function_calls)|$)|<(?:｜DSML｜|\|DSML\|)function_calls\s*>([\s\S]*?)(?:<\/(?:｜DSML｜|\|DSML\|)function_calls\s*>|$)/g;
const xmlFunction =
  /^<function\s*=\s*(\w+)\s*>([\s\S]*?)(?:<\/function\s*>|$)/;
const xmlParameters = /<parameter\s*=\s*(\w+)\s*>([\s\S]*?)<\/parameter\s*>/g;
const dsmlInvocations =
  /<(?:｜DSML｜|\|DSML\|)invoke\s+name="(\w+)"\s*>([\s\S]*?)<\/(?:｜DSML｜|\|DSML\|)invoke\s*>/g;
const dsmlParameters =
  /<(?:｜DSML｜|\|DSML\|)parameter\s+name="(\w+)"[^>]*>([\s\S]*?)<\/(?:｜DSML｜|\|DSML\|)parameter\s*>/g;
const xmlEntities: Record<string, string> = {
  "&amp;": "&",
  "&lt;": "<",
  "&gt;": ">",
  "&quot;": '"',
  "&apos;": "'",
};

export function containsTextToolCallMarkup(text: string): boolean {
  return markupStart.test(text);
}

export function textBeforeToolCallMarkup(text: string): string {
  const start = text.search(markupStart);
  if (start !== -1) return text.slice(0, start);

  const lastAngle = text.lastIndexOf("<");
  if (lastAngle !== -1 && markupStarts.some((marker) => marker.startsWith(text.slice(lastAngle)))) {
    return text.slice(0, lastAngle);
  }
  return text;
}

export function stripTextToolCallMarkup(text: string): string {
  const prose = text
    .replace(toolCallBlocks, "")
    .replace(/<tool_call[\s\S]*$|<(?:｜DSML｜|\|DSML\|)function_calls[\s\S]*$/, "")
    .trim();
  return /^```(?:xml|json)?\s*```$/i.test(prose) ? "" : prose;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function parseCall(name: unknown, args: unknown): TextToolCall | undefined {
  if (!isRecord(args)) return;
  if (name === "fetch_webpage" && typeof args.url === "string" && args.url.trim()) {
    return { name, url: args.url.trim() };
  }
  if (name === "web_search" && typeof args.query === "string" && args.query.trim()) {
    const query = args.query.trim();
    if (args.limit === undefined) return { name, query };
    const limit = typeof args.limit === "string" && args.limit.trim()
      ? Number(args.limit)
      : args.limit;
    if (typeof limit === "number" && Number.isFinite(limit)) {
      return { name, query, limit };
    }
  }
}

function parseParameters(body: string, pattern: RegExp): Record<string, string> {
  return Object.fromEntries(
    Array.from(body.matchAll(pattern), ([, name, value]) => [
      name,
      value.replace(/&(?:amp|lt|gt|quot|apos);/g, (entity) => xmlEntities[entity]),
    ]),
  );
}

export function parseTextToolCalls(text: string): TextToolCall[] {
  const calls: TextToolCall[] = [];
  for (const [, toolCall, dsmlBlock] of text.matchAll(toolCallBlocks)) {
    if (toolCall === undefined) {
      for (const [, name, body] of dsmlBlock.matchAll(dsmlInvocations)) {
        const call = parseCall(name, parseParameters(body, dsmlParameters));
        if (call) calls.push(call);
      }
      continue;
    }
    const body = toolCall.trim();
    const xml = body.match(xmlFunction);
    if (xml) {
      const call = parseCall(xml[1], parseParameters(xml[2], xmlParameters));
      if (call) calls.push(call);
    } else if (body.startsWith("{") && body.endsWith("}")) {
      const payload: unknown = JSON.parse(body);
      if (!isRecord(payload)) continue;
      const args = payload.arguments ?? payload.parameters;
      const call = parseCall(payload.name, typeof args === "string" ? JSON.parse(args) : args);
      if (call) calls.push(call);
    }
  }
  return calls;
}
