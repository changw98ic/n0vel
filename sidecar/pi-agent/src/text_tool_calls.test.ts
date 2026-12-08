import { describe, expect, test } from "bun:test";
import {
  containsTextToolCallMarkup,
  parseTextToolCalls,
  stripTextToolCallMarkup,
  textBeforeToolCallMarkup,
} from "./text_tool_calls";

describe("parseTextToolCalls", () => {
  test("reads JSON arguments, stringified arguments, and parameters in order", () => {
    const text = [
      "先查资料。",
      '<tool_call>{"name":"web_search","arguments":{"query":" 唐朝建立 ","limit":3}}</tool_call>',
      `<tool_call>${JSON.stringify({ name: "web_search", arguments: '{"query":"唐长安"}' })}</tool_call>`,
      '<tool_call>{"name":"fetch_webpage","parameters":{"url":"https://zh.wikipedia.org/wiki/唐朝"}}</tool_call>',
    ].join("\n");
    expect(parseTextToolCalls(text)).toEqual([
      { name: "web_search", query: "唐朝建立", limit: 3 },
      { name: "web_search", query: "唐长安" },
      { name: "fetch_webpage", url: "https://zh.wikipedia.org/wiki/唐朝" },
    ]);
  });

  test("reads XML parameters and unescapes parameter text", () => {
    expect(parseTextToolCalls([
      "<tool_call><function=web_search><parameter=query>唐朝 &amp; 长安</parameter>",
      "<parameter=limit>8</parameter></function></tool_call>",
    ].join("\n"))).toEqual([
      { name: "web_search", query: "唐朝 & 长安", limit: 8 },
    ]);
  });

  test.each(["｜DSML｜", "|DSML|"])("reads multiple %s invocations", (marker) => {
    expect(parseTextToolCalls([
      '<%function_calls><%invoke name="web_search">',
      '<%parameter name="query" string="true">北宋都城</%parameter></%invoke>',
      '<%invoke name="fetch_webpage"><%parameter name="url">https://zh.wikipedia.org/wiki/开封</%parameter>',
      "</%invoke></%function_calls>",
    ].join("\n").replaceAll("%", marker))).toEqual([
      { name: "web_search", query: "北宋都城" },
      { name: "fetch_webpage", url: "https://zh.wikipedia.org/wiki/开封" },
    ]);
  });

  test("reads complete arguments when the closing wrapper is missing", () => {
    expect(parseTextToolCalls(
      '<tool_call>{"name":"web_search","arguments":{"query":"唐朝"}}',
    )).toEqual([{ name: "web_search", query: "唐朝" }]);
    expect(parseTextToolCalls(
      "<tool_call><function=fetch_webpage><parameter=url>https://example.org</parameter>",
    )).toEqual([{ name: "fetch_webpage", url: "https://example.org" }]);
  });

  test("ignores unrecognized tools, incomplete calls, and invalid arguments", () => {
    const text = [
      '<tool_call>{"name":"other","arguments":{"query":"长安"}}</tool_call>',
      '<tool_call>{"name":"fetch_webpage","arguments":{"query":"长安"}}</tool_call>',
      '<tool_call>{"name":"web_search","arguments":{"query":"  "}}</tool_call>',
      '<tool_call>{"name":"web_search","arguments":{"query":"长安","limit":"bad"}}</tool_call>',
      '<tool_call>{"name":"web_search"',
    ].join("\n");
    expect(parseTextToolCalls(text)).toEqual([]);
    expect(parseTextToolCalls('这次只聊天。{"name":"web_search","query":"长安"}')).toEqual([]);
  });
});

describe("text tool-call markup", () => {
  test.each(["<tool_call", "<｜DSML｜function_calls", "<|DSML|function_calls"])(
    "holds each streaming prefix of %s and detects the complete marker",
    (marker) => {
      const prose = "先查资料";
      expect(textBeforeToolCallMarkup(prose)).toBe(prose);
      expect(textBeforeToolCallMarkup("正文使用 <b> 标签")).toBe("正文使用 <b> 标签");
      for (let end = 1; end < marker.length; end++) {
        const partial = prose + marker.slice(0, end);
        expect(textBeforeToolCallMarkup(partial)).toBe(prose);
        expect(containsTextToolCallMarkup(partial)).toBe(false);
      }
      expect(containsTextToolCallMarkup(prose + marker)).toBe(true);
      expect(textBeforeToolCallMarkup(prose + marker + ">剩余工具内容")).toBe(prose);
    },
  );

  test("removes markup while preserving surrounding prose", () => {
    expect(stripTextToolCallMarkup(
      '唐朝建立于618年。<tool_call>{"name":"web_search"}</tool_call>都城是长安。',
    )).toBe("唐朝建立于618年。都城是长安。");
    expect(stripTextToolCallMarkup("<｜DSML｜function_calls>未完成的调用")).toBe("");
    expect(stripTextToolCallMarkup("<tool_call")).toBe("");
  });
});
