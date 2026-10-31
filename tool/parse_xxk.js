#!/usr/bin/env node
/**
 * 选修课分类表解析器（零依赖）。
 *
 * 输入：教务处「通识教育选修课分类汇总」页面（浏览器 Ctrl+S 保存的 HTML），
 *       或把表格复制成的纯文本（每行：课程号 <TAB 或空白> 课程名 <TAB> 分类）。
 * 输出：可直接提交到 NJUST-JWC-Enhance 的 JSON。
 *
 * 用法：
 *   node tool/parse_xxk.js 2026 tool/xxk_raw/2026.html
 *   node tool/parse_xxk.js 2022 tool/xxk_raw/2022.txt out/2022.json
 */

'use strict';

const fs = require('fs');
const path = require('path');

/** 分类名归一化：教务表格里偶有笔误，统一到规范写法。 */
const CATEGORY_ALIASES = {
  自然技术类: '自然科技类',
  经济技术类: '经济社会类',
};

/** 已知分类，用来发现「既不是别名也不是规范名」的脏数据。 */
const KNOWN_CATEGORIES = new Set([
  '人文素养类',
  '艺术审美类',
  '自然科技类',
  '经济社会类',
  '经济社会类（四史）',
]);

const [, , versionArg, inputArg, outputArg] = process.argv;
if (!versionArg || !inputArg) {
  console.error('用法: node tool/parse_xxk.js <version> <input.html|txt> [out.json]');
  process.exit(1);
}
if (!fs.existsSync(inputArg)) {
  console.error(`找不到输入文件: ${inputArg}`);
  process.exit(1);
}

const raw = fs.readFileSync(inputArg, 'utf8');

/** 去掉标签、反转义、压缩空白。 */
function cleanText(value) {
  return value
    .replace(/<[^>]*>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/\s+/g, ' ')
    .trim();
}

/** 从 HTML 表格里取每一行的单元格。没有 table 时返回空数组。 */
function rowsFromHtml(html) {
  const rows = [];
  const tableMatches = html.match(/<table[\s\S]*?<\/table>/gi) || [];
  for (const table of tableMatches) {
    const trMatches = table.match(/<tr[\s\S]*?<\/tr>/gi) || [];
    for (const tr of trMatches) {
      const cells = (tr.match(/<t[dh][\s\S]*?<\/t[dh]>/gi) || []).map(cleanText);
      if (cells.length >= 3) rows.push(cells);
    }
  }
  return rows;
}

/** 纯文本兜底：每行用制表符或多个空格分隔。 */
function rowsFromText(text) {
  return text
    .split(/\r?\n/)
    .map((line) => line.split(/\t+|\s{2,}/).map((cell) => cell.trim()))
    .filter((cells) => cells.length >= 3);
}

const rawRows = raw.includes('<table') ? rowsFromHtml(raw) : rowsFromText(raw);

/** 课程号：数字为主，也允许 00W00086 / HX000001 这类字母混合。 */
const CODE_PATTERN = /^[0-9A-Za-z]{6,12}$/;

const courses = [];
const skipped = [];
const aliased = [];
const conflicts = new Map(); // code -> { name, categories:Set }
const unknownCategories = new Set();
const seenCode = new Map(); // code -> category（用于发现同号不同类）

for (const cells of rawRows) {
  const code = cells[0].replace(/\s+/g, '');
  const name = cells[1];
  const rawCategory = cells[2].replace(/\s+/g, '');

  // 表头行：课程号 / 课程名 / 分类。
  if (code === '课程号' || name === '课程名') continue;
  if (!CODE_PATTERN.test(code) || !name) {
    skipped.push(cells.join(' | '));
    continue;
  }

  let category = rawCategory;
  if (CATEGORY_ALIASES[category]) {
    aliased.push(`${code} ${name}: ${category} → ${CATEGORY_ALIASES[category]}`);
    category = CATEGORY_ALIASES[category];
  }
  if (!KNOWN_CATEGORIES.has(category)) {
    unknownCategories.add(category);
  }

  courses.push({ code, name, category });

  if (seenCode.has(code) && seenCode.get(code) !== category) {
    const item = conflicts.get(code) || {
      code,
      name,
      categories: new Set([seenCode.get(code)]),
    };
    item.categories.add(category);
    conflicts.set(code, item);
  } else {
    seenCode.set(code, category);
  }
}

// 同名不同号：按课程名兜底匹配时会有歧义，列出来让人确认。
const byName = new Map();
for (const course of courses) {
  byName.set(course.name, [...(byName.get(course.name) || []), course.code]);
}
const sameNameDifferentCode = [...byName.entries()]
  .filter(([, codes]) => new Set(codes).size > 1)
  .map(([name, codes]) => ({ name, codes: [...new Set(codes)] }));

const output = {
  version: versionArg,
  updatedAt: new Date().toISOString().slice(0, 10),
  categoryAliases: CATEGORY_ALIASES,
  conflicts: [...conflicts.values()].map((item) => ({
    code: item.code,
    name: item.name,
    categories: [...item.categories],
  })),
  sameNameDifferentCode,
  courses,
};

const outPath = outputArg || path.join('tool', `xxk_${versionArg}.json`);
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, `${JSON.stringify(output, null, 2)}\n`, 'utf8');

console.log(`版本 ${versionArg}: ${courses.length} 门课 → ${outPath}`);
if (aliased.length) {
  console.log(`\n分类名已归一化 ${aliased.length} 条：`);
  aliased.forEach((line) => console.log(`  ${line}`));
}
if (unknownCategories.size) {
  console.log('\n未识别的分类（请人工确认）：');
  [...unknownCategories].forEach((item) => console.log(`  ${item}`));
}
if (output.conflicts.length) {
  console.log('\n同课程号不同分类（必须人工定夺）：');
  output.conflicts.forEach((item) =>
    console.log(`  ${item.code} ${item.name}: ${item.categories.join(' / ')}`),
  );
}
if (sameNameDifferentCode.length) {
  console.log(`\n同名不同号 ${sameNameDifferentCode.length} 组（不影响按课程号匹配）：`);
  sameNameDifferentCode
    .slice(0, 10)
    .forEach((item) => console.log(`  ${item.name}: ${item.codes.join(' ')}`));
}
if (skipped.length) {
  console.log(`\n跳过 ${skipped.length} 行（无法识别）：`);
  skipped.slice(0, 10).forEach((line) => console.log(`  ${line}`));
}
