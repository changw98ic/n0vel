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

type WebSearchResult = { title: string; url: string; snippet: string };
type SearchFetch = (url: URL, init: RequestInit) => Promise<Response>;
type CustomSearchHit = {
  title?: unknown;
  url?: unknown;
  snippet?: unknown;
  content?: unknown;
};

const searchUserAgent = "n0vel-research/2.0 (https://github.com/changw98ic/n0vel)";
const searchRequestTimeoutMs = 10_000;
const snippetEntities = new Map([
  ["amp", "&"],
  ["apos", "'"],
  ["gt", ">"],
  ["lt", "<"],
  ["nbsp", " "],
  ["quot", '"'],
]);

function cleanSearchSnippet(html: string): string {
  return html
    .replace(/<[^>]+>/g, "")
    .replace(/&(#x[\da-f]+|#\d+|[a-z]+);/gi, (entity, name: string) => {
      if (!name.startsWith("#")) return snippetEntities.get(name) ?? entity;
      const codePoint = Number(name.slice(1).replace(/^x/i, "0x"));
      return codePoint <= 0x10ffff ? String.fromCodePoint(codePoint) : "\uFFFD";
    })
    .replace(/\s+/g, " ")
    .trim();
}

async function fetchSearchJson(url: URL, fetchImpl: SearchFetch): Promise<unknown> {
  const response = await fetchImpl(url, {
    headers: { "User-Agent": searchUserAgent },
    signal: AbortSignal.timeout(searchRequestTimeoutMs),
  });
  if (response.status !== 200) {
    throw new Error(`HTTP ${response.status}`);
  }
  return response.json();
}

async function searchWikipedia(
  locale: string,
  query: string,
  limit: number,
  fetchImpl: SearchFetch,
): Promise<WebSearchResult[]> {
  const url = new URL(`https://${locale}.wikipedia.org/w/api.php`);
  url.search = new URLSearchParams({
    action: "query",
    list: "search",
    srsearch: query,
    utf8: "1",
    format: "json",
    srlimit: String(limit),
  }).toString();
  const data = (await fetchSearchJson(url, fetchImpl)) as {
    query?: { search?: Array<{ title?: unknown; snippet?: unknown }> };
  } | null;
  const hits = data?.query?.search;
  if (!Array.isArray(hits)) throw new Error("维基百科响应缺少搜索结果列表。");
  return hits.map((hit) => {
    if (
      typeof hit?.title !== "string" ||
      !hit.title.trim() ||
      typeof hit.snippet !== "string"
    ) {
      throw new Error("维基百科搜索结果缺少有效的标题或摘要。");
    }
    return {
      title: hit.title,
      url: `${url.origin}/wiki/${encodeURIComponent(hit.title)}`,
      snippet: cleanSearchSnippet(hit.snippet),
    };
  });
}

async function searchCustomEndpoint(
  url: URL,
  query: string,
  fetchImpl: SearchFetch,
): Promise<WebSearchResult[]> {
  if (url.pathname === "/") url.pathname = "/search";
  url.searchParams.set("q", query);
  url.searchParams.set("format", "json");
  const data = await fetchSearchJson(url, fetchImpl);
  const hits: unknown = Array.isArray(data)
    ? data
    : (data as { results?: unknown } | null)?.results;
  if (!Array.isArray(hits)) throw new Error("自定义搜索响应缺少搜索结果列表。");
  return hits.map((hit: CustomSearchHit | null) => {
    const snippet = hit?.snippet ?? hit?.content ?? "";
    const resultUrl = typeof hit?.url === "string" ? URL.parse(hit.url) : null;
    if (
      typeof hit?.title !== "string" ||
      !hit.title.trim() ||
      (resultUrl?.protocol !== "https:" && resultUrl?.protocol !== "http:") ||
      typeof snippet !== "string"
    ) {
      throw new Error("自定义搜索结果缺少有效的标题、链接或摘要。");
    }
    return {
      title: hit.title.trim(),
      url: resultUrl.href,
      snippet: cleanSearchSnippet(snippet),
    };
  });
}

function uniqueSearchResults(results: WebSearchResult[], limit: number): WebSearchResult[] {
  const unique = new Map<string, WebSearchResult>();
  for (const result of results) {
    if (!unique.has(result.url)) unique.set(result.url, result);
    if (unique.size === limit) break;
  }
  return [...unique.values()];
}

export async function runWebSearch(
  query: string,
  limit = 5,
  fetchImpl: SearchFetch = fetch,
): Promise<WebSearchResult[]> {
  if (Number.isNaN(limit)) throw new Error("搜索条数必须是数字。");
  const bounded = Math.max(1, Math.min(8, Math.floor(limit)));
  const customUrl = URL.parse(process.env.N0VEL_WEB_SEARCH_URL?.trim() ?? "");
  const failures: unknown[] = [];
  let hadSuccessfulSource = false;
  if (customUrl?.protocol === "https:" || customUrl?.protocol === "http:") {
    try {
      const results = await searchCustomEndpoint(customUrl, query, fetchImpl);
      if (results.length) return uniqueSearchResults(results, bounded);
      hadSuccessfulSource = true;
    } catch (error) {
      failures.push(error);
    }
  }

  const hasCjk =
    /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(query);
  const locales = hasCjk ? ["zh", "en"] : ["en", "zh"];
  const responses = await Promise.allSettled(
    locales.map((locale) => searchWikipedia(locale, query, bounded, fetchImpl)),
  );
  const results: WebSearchResult[] = [];
  for (const response of responses) {
    if (response.status === "fulfilled") {
      hadSuccessfulSource = true;
      results.push(...response.value);
    } else {
      failures.push(response.reason);
    }
  }
  if (!hadSuccessfulSource) {
    throw new Error("联网搜索失败：所有搜索来源均不可用。", {
      cause: new AggregateError(failures),
    });
  }
  return uniqueSearchResults(results, bounded);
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
