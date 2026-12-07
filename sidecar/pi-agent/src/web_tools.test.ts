import { afterEach, beforeEach, expect, test } from "bun:test";
import { runWebSearch } from "./web_tools";

const savedSearchUrl = process.env.N0VEL_WEB_SEARCH_URL;

beforeEach(() => {
  delete process.env.N0VEL_WEB_SEARCH_URL;
});

afterEach(() => {
  if (savedSearchUrl === undefined) delete process.env.N0VEL_WEB_SEARCH_URL;
  else process.env.N0VEL_WEB_SEARCH_URL = savedSearchUrl;
});

function wikipediaResponse(...search: { title: string; snippet: string }[]): Response {
  return Response.json({ query: { search } });
}

test("starts both Wikipedia searches and ranks Chinese first for CJK queries", async () => {
  const hosts: string[] = [];
  const query = "唐代长安宵禁";
  const pending = runWebSearch(query, 2, async (url, init) => {
    hosts.push(url.host);
    expect(url.pathname).toBe("/w/api.php");
    expect(Object.fromEntries(url.searchParams)).toEqual({
      action: "query", list: "search", srsearch: query, utf8: "1", format: "json", srlimit: "2",
    });
    expect(new Headers(init.headers).get("User-Agent")).toContain("n0vel-research/2.0");
    expect(init.signal).toBeInstanceOf(AbortSignal);
    if (url.host === "zh.wikipedia.org") {
      return wikipediaResponse(
        { title: "唐 长安", snippet: '<span class="searchmatch">唐代</span>长安&nbsp;&amp;&#x5BB5;&#31105;' },
        { title: "唐 长安", snippet: "重复条目" },
      );
    }
    return wikipediaResponse(
      { title: "Chang'an", snippet: "Tang capital" },
      { title: "Curfew", snippet: "Night restrictions" },
    );
  });
  expect(hosts).toEqual(["zh.wikipedia.org", "en.wikipedia.org"]);
  expect(await pending).toEqual([
    { title: "唐 长安", url: `https://zh.wikipedia.org/wiki/${encodeURIComponent("唐 长安")}`, snippet: "唐代长安 &宵禁" },
    { title: "Chang'an", url: "https://en.wikipedia.org/wiki/Chang'an", snippet: "Tang capital" },
  ]);
});

test("ranks English first for queries without CJK characters", async () => {
  const results = await runWebSearch("capital", 1, async (url) =>
    wikipediaResponse({ title: "Capital", snippet: url.host }),
  );
  expect(results.map((result) => result.snippet)).toEqual(["en.wikipedia.org"]);
});

test("returns an empty list when Wikipedia has no matches", async () => {
  expect(await runWebSearch("n0vel-e2e-synthetic-quartz-petal-783016", 5, async () => wikipediaResponse())).toEqual([]);
});

test("uses the configured SearXNG endpoint first and deduplicates results", async () => {
  process.env.N0VEL_WEB_SEARCH_URL = "https://search.example/?language=zh";
  const results = await runWebSearch("长安", 2, async (url) => {
    expect(url.href).toBe(`https://search.example/search?language=zh&q=${encodeURIComponent("长安")}&format=json`);
    return Response.json({ results: [
      { title: "长安", url: "https://example.com/changan", content: "<b>唐代</b>首都" },
      { title: "重复结果", url: "https://example.com/changan", snippet: "重复" },
      { title: "历史", url: "https://example.com/history", snippet: "城市史" },
      { title: "地理", url: "https://example.com/geography", snippet: "城市地理" },
    ] });
  });
  expect(results).toEqual([
    { title: "长安", url: "https://example.com/changan", snippet: "唐代首都" },
    { title: "历史", url: "https://example.com/history", snippet: "城市史" },
  ]);
});

test("accepts a flat array from a custom path and returns the supported maximum", async () => {
  process.env.N0VEL_WEB_SEARCH_URL = "http://localhost:9898/api/results";
  const hits = Array.from({ length: 9 }, (_, index) => ({
    title: `Result ${index}`,
    url: `https://example.com/${index}`,
    snippet: "Summary",
  }));
  const results = await runWebSearch("query", 8, async (url) => {
    expect(url.href).toBe("http://localhost:9898/api/results?q=query&format=json");
    return Response.json(hits);
  });
  expect(results).toEqual(hits.slice(0, 8));
});

test("uses Wikipedia when the configured endpoint is unreachable", async () => {
  process.env.N0VEL_WEB_SEARCH_URL = "https://search.example/search";
  const hosts: string[] = [];
  const results = await runWebSearch("query", 5, async (url) => {
    hosts.push(url.host);
    if (url.host === "search.example") throw new TypeError("Connection refused");
    if (url.host === "en.wikipedia.org") return wikipediaResponse({ title: "Query", snippet: "Answer" });
    return wikipediaResponse();
  });
  expect(hosts).toEqual(["search.example", "en.wikipedia.org", "zh.wikipedia.org"]);
  expect(results).toEqual([{ title: "Query", url: "https://en.wikipedia.org/wiki/Query", snippet: "Answer" }]);
});

test("returns the working locale when the preferred locale rejects the request", async () => {
  const results = await runWebSearch("长安", 5, async (url) => {
    if (url.host === "zh.wikipedia.org") return new Response(null, { status: 503 });
    return wikipediaResponse({ title: "Chang'an", snippet: "Tang capital" });
  });
  expect(results).toEqual([{ title: "Chang'an", url: "https://en.wikipedia.org/wiki/Chang'an", snippet: "Tang capital" }]);
});

test("keeps a valid empty response even when both Wikipedia requests fail", async () => {
  process.env.N0VEL_WEB_SEARCH_URL = "https://search.example/search";
  const hosts: string[] = [];
  const results = await runWebSearch("query", 5, async (url) => {
    hosts.push(url.host);
    if (url.host === "search.example") return Response.json({ results: [] });
    return new Response(null, { status: 503 });
  });
  expect(hosts).toEqual(["search.example", "en.wikipedia.org", "zh.wikipedia.org"]);
  expect(results).toEqual([]);
});

test("reports failure in Chinese when every attempted source fails", async () => {
  process.env.N0VEL_WEB_SEARCH_URL = "https://search.example/search";
  const pending = runWebSearch("query", 5, async (url) => {
    if (url.host === "search.example") return Response.json({ error: "invalid" });
    if (url.host === "en.wikipedia.org") return new Response("<html>");
    return Response.json({ query: { search: [] } }, { status: 202 });
  });
  await expect(pending).rejects.toThrow("联网搜索失败：所有搜索来源均不可用。");
});
