import type { ToolDefinition } from "@earendil-works/pi-coding-agent";

function stripHtml(html: string): string {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/\s+/g, " ")
    .trim();
}

function decodeDdgUrl(rawHref: string): string {
  const uddgMatch = rawHref.match(/[?&]uddg=([^&]+)/);
  if (uddgMatch) {
    return decodeURIComponent(uddgMatch[1]);
  }
  return rawHref;
}

export async function runWebSearch(
  query: string,
  limit = 5,
): Promise<Array<{ title: string; url: string; snippet: string }>> {
  const bounded = Math.max(1, Math.min(8, Math.floor(limit)));
  const url = `https://html.duckduckgo.com/html/?q=${encodeURIComponent(query)}`;
  const response = await fetch(url, {
    headers: {
      "User-Agent":
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
      "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
    },
  });
  if (response.status === 202) {
    throw new Error("搜索引擎触发了反爬验证（HTTP 202），请稍后重试或换个关键词。");
  }
  if (!response.ok) {
    throw new Error(`联网搜索失败（HTTP ${response.status}）`);
  }
  const html = await response.text();
  if (
    /anomaly\.js|challenge-form|Unfortunately, bots use DuckDuckGo|Please complete the following challenge/i.test(
      html,
    )
  ) {
    throw new Error("搜索引擎返回了人机验证页，当前无法自动抓取结果，请稍后重试。");
  }
  const results: Array<{ title: string; url: string; snippet: string }> = [];
  const parts = html.split(/<div[^>]*class="[^"]*result__body[^"]*"[^>]*>/i);
  for (let i = 1; i < parts.length && results.length < bounded; i++) {
    const chunk = parts[i];
    const linkMatch = chunk.match(
      /<a[^>]*class="[^"]*result__a[^"]*"[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/i,
    );
    if (!linkMatch) continue;
    const targetUrl = decodeDdgUrl(linkMatch[1]);
    const title = stripHtml(linkMatch[2]);
    const snippetMatch = chunk.match(
      /<(?:a|div|span)[^>]*class="[^"]*result__snippet[^"]*"[^>]*>([\s\S]*?)<\/(?:a|div|span)>/i,
    );
    const snippet = snippetMatch ? stripHtml(snippetMatch[1]) : "";
    if (title && targetUrl.startsWith("http")) {
      results.push({ title, url: targetUrl, snippet });
    }
  }
  return results;
}

export async function runFetchWebpage(rawUrl: string): Promise<string> {
  const parsed = new URL(rawUrl);
  if (parsed.protocol !== "https:") {
    throw new Error("仅支持抓取公开 HTTPS 网页。");
  }
  const response = await fetch(parsed.toString(), {
    headers: {
      "User-Agent": "n0vel-research/1.0",
      "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
    },
  });
  if (!response.ok) {
    throw new Error(`抓取网页失败（HTTP ${response.status}）`);
  }
  const html = await response.text();
  const text = stripHtml(html);
  return text.length > 8000 ? `${text.slice(0, 8000)}…` : text;
}

export function createWebResearchTools(): ToolDefinition<any, any>[] {
  const webSearchTool: ToolDefinition<any, any> = {
    name: "web_search",
    label: "联网搜索资料",
    description:
      "联网检索真实世界的历史、地理、科学、专业术语或背景资料，返回标题、链接和摘要。回答事实性查证问题时请附带来源链接。",
    promptSnippet: "联网搜索真实世界背景资料并返回标题、链接与摘要",
    parameters: {
      type: "object",
      properties: {
        query: { type: "string", description: "检索关键词" },
        limit: { type: "number", description: "返回条数（1-8，默认 5）" },
      },
      required: ["query"],
    },
    async execute(_toolCallId, params) {
      const query = String((params as { query?: unknown }).query ?? "").trim();
      if (!query) throw new Error("搜索关键词不能为空。");
      const limit = Number((params as { limit?: unknown }).limit ?? 5);
      const items = await runWebSearch(query, limit);
      return {
        content: [
          {
            type: "text",
            text:
              items.length === 0
                ? "未检索到相关公开资料。"
                : JSON.stringify(items, null, 2),
          },
        ],
        details: { query, count: items.length },
      };
    },
  };

  const fetchWebpageTool: ToolDefinition<any, any> = {
    name: "fetch_webpage",
    label: "读取公开网页正文",
    description: "读取指定公开 HTTPS 网页的纯文本内容，用于核查详细资料。",
    promptSnippet: "读取公开 HTTPS 网页纯文本内容",
    parameters: {
      type: "object",
      properties: {
        url: { type: "string", description: "公开 HTTPS 网页地址" },
      },
      required: ["url"],
    },
    async execute(_toolCallId, params) {
      const url = String((params as { url?: unknown }).url ?? "").trim();
      const text = await runFetchWebpage(url);
      return {
        content: [{ type: "text", text }],
        details: { url, length: text.length },
      };
    },
  };

  return [webSearchTool, fetchWebpageTool];
}
