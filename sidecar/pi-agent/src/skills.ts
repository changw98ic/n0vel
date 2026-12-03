import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

import editorIdentityMd from "../skills/editor-identity/SKILL.md" with { type: "text" };
import writingCraftMd from "../skills/writing-craft/SKILL.md" with { type: "text" };
import batchRevisionMd from "../skills/batch-revision/SKILL.md" with { type: "text" };
import learningLoopMd from "../skills/learning-loop/SKILL.md" with { type: "text" };

export interface BuiltInSkill {
  name: string;
  label: string;
  content: string;
}

const DEFAULT_SKILLS: BuiltInSkill[] = [
  { name: "editor-identity", label: "编辑搭档身份", content: editorIdentityMd },
  { name: "writing-craft", label: "中文写作规范", content: writingCraftMd },
  { name: "batch-revision", label: "标注批量修改", content: batchRevisionMd },
  { name: "learning-loop", label: "自循环学习复盘", content: learningLoopMd },
];

export function userConfigRoot(): string {
  return process.env.N0VEL_HOME?.trim() || join(homedir(), ".n0vel");
}

export function loadActiveSkills(): BuiltInSkill[] {
  const customDir = join(userConfigRoot(), "skills");
  return DEFAULT_SKILLS.map((skill) => {
    const overridePath = join(customDir, skill.name, "SKILL.md");
    if (existsSync(overridePath)) {
      return {
        ...skill,
        content: readFileSync(overridePath, "utf8"),
      };
    }
    return skill;
  });
}

export function learnedMemoryPath(projectId?: string): string {
  const memoryDir = join(userConfigRoot(), "memory");
  mkdirSync(memoryDir, { recursive: true });
  const safeProject = (projectId || "global").replace(/[^a-zA-Z0-9_-]/g, "_");
  return join(memoryDir, `${safeProject}-learned-preferences.md`);
}

export function readLearnedRules(projectId?: string): string[] {
  const path = learnedMemoryPath(projectId);
  if (!existsSync(path)) return [];
  const raw = readFileSync(path, "utf8");
  return raw
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.startsWith("- "))
    .map((line) => line.slice(2).trim())
    .filter(Boolean);
}

export function writeLearnedRules(rules: string[], projectId?: string): string[] {
  const cleaned = Array.from(
    new Set(rules.map((r) => r.trim()).filter(Boolean)),
  ).slice(0, 15);
  const path = learnedMemoryPath(projectId);
  const body = [
    "# 作者写作偏好（自循环学习沉淀）",
    "",
    ...cleaned.map((rule) => `- ${rule}`),
    "",
  ].join("\n");
  writeFileSync(path, body, "utf8");
  return cleaned;
}

export function composeEditorialSystemPrompt(
  skills: BuiltInSkill[],
  learnedRules: string[],
  mode: "chat" | "batch_revise" | "learn_loop",
): string {
  const selected = skills.filter((s) => {
    if (mode === "learn_loop") return s.name === "learning-loop";
    if (mode === "batch_revise") {
      return s.name === "writing-craft" || s.name === "batch-revision";
    }
    return s.name === "editor-identity" || s.name === "writing-craft";
  });

  const sections = selected.map((s) => s.content.trim());
  if (learnedRules.length > 0 && mode !== "learn_loop") {
    sections.push(
      [
        "# 本作品已学习的作者偏好（优先遵守）",
        ...learnedRules.map((rule) => `- ${rule}`),
      ].join("\n"),
    );
  }
  return sections.join("\n\n---\n\n");
}
