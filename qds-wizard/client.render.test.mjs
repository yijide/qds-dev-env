// 渲染冒烟 + 文案覆盖测试（P2-11 的最小可用版）。
//
// 不引入 jsdom，也不引入真实 React：用一个只实现本面板用到的 5 个 API 的假 React，
// 把组件渲染成 { type, props, children } 树，再对树和文案做断言。
// 目的不是替代浏览器验收，而是把「纯函数测试测不到的那一层」里可自动化的部分钉住：
//   - 渲染不崩、不出现 undefined / [object Object]；
//   - 英文界面不出现中文；
//   - catalog 的每个组件/方向/分类都有两种语言的文案（历史上英文界面漏出中文 label）；
//   - 窄屏与键盘相关的样式、属性还在，且 client.js 是重新构建过的。

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { zh, en } from './ui-text.mjs';
import { createClient } from './client-source.js';

const CJK = /[\u3400-\u9fff\u3000-\u303f]/;

function makeReact() {
  const Fragment = Symbol('Fragment');
  return {
    Fragment,
    createElement(type, props, ...children) {
      const flat = [];
      const push = value => {
        if (value === null || value === undefined || value === false || value === true) return;
        if (Array.isArray(value)) { value.forEach(push); return; }
        flat.push(value);
      };
      children.forEach(push);
      return { type, props: props || {}, children: flat };
    },
    useState(initial) { return [initial, () => {}]; },
    useRef(initial) { return { current: initial }; },
    useEffect() {},
    useSyncExternalStore() { return {}; },
  };
}

function mountWith(locale) {
  const React = makeReact();
  const client = createClient(React, { zh, en });
  const t = key => {
    const dict = locale === 'en' ? en : zh;
    return Object.prototype.hasOwnProperty.call(dict, key) ? dict[key] : key;
  };
  let view = null;
  const ctx = {
    effect: fn => { const disposer = fn(); return typeof disposer === 'function' ? disposer : () => {}; },
    locale: { register: () => () => {}, bind: () => t, subscribe: () => () => {}, getSnapshot: () => ({}) },
    slots: { inject: (_n, fn) => fn(), register: (_m, component) => { view = component; return () => {}; } },
    sessions: {
      binding: () => ({
        ctx: { remote: { commands: { execute: async () => ({ ok: true, value: { result: { kind: 'success', text: '{"catalog":{"directions":[],"components":[]}}' } } }) } } },
        session: { prompt: async () => ({ ok: true }) },
      }),
    },
  };
  client.apply(ctx);
  assert.ok(view, '客户端应注册 conversation.view');
  // 宿主注册的是 Wizard 包装器，它返回 WizardBody 元素；这里把函数组件逐层展开成树。
  let element = view({ sessionId: 'test-session', openView: () => {} });
  let guard = 0;
  while (element && typeof element.type === 'function' && guard++ < 10) element = element.type(element.props);
  return element;
}

function collectText(node, out) {
  if (node === null || node === undefined) return;
  if (typeof node === 'string' || typeof node === 'number') { out.push(String(node)); return; }
  if (Array.isArray(node)) { node.forEach(child => collectText(child, out)); return; }
  if (typeof node === 'object' && node.children) node.children.forEach(child => collectText(child, out));
}

function walk(node, visit) {
  if (!node || typeof node !== 'object') return;
  if (Array.isArray(node)) { node.forEach(n => walk(n, visit)); return; }
  visit(node);
  (node.children || []).forEach(child => walk(child, visit));
}

test('中文界面渲染出骨架，且没有 undefined 泄漏', () => {
  const tree = mountWith('zh');
  assert.equal(tree.type, 'main');
  assert.equal(tree.props['aria-label'], zh.title);
  assert.equal(tree.props.tabIndex, -1, '面板需要可编程聚焦，作为步骤切换后的焦点落点');

  const texts = [];
  collectText(tree, texts);
  const joined = texts.join('\n');
  assert.ok(joined.includes(zh.title));
  assert.ok(joined.includes(zh.intro));
  assert.ok(!joined.includes('undefined'), '渲染结果里出现 undefined');
  assert.ok(!joined.includes('[object Object]'));

  let steps = 0;
  walk(tree, node => { if (node.props && typeof node.props.className === 'string' && node.props.className.split(' ').includes('qds-step')) steps++; });
  assert.equal(steps, 4, '四个步骤按钮应始终存在');
});

test('英文界面不出现中文', () => {
  const tree = mountWith('en');
  const texts = [];
  collectText(tree, texts);
  const joined = texts.join('\n');
  assert.ok(joined.includes(en.title));
  const leaks = texts.filter(text => CJK.test(text));
  assert.deepEqual(leaks, [], '英文界面出现了中文：' + leaks.join(' | '));
});

test('catalog 里每个组件、方向、分类都有中英文案', async () => {
  const mod = await import('./catalog.mjs');
  const catalog = mod.CATALOG || mod.default || mod;
  const components = catalog.components.map(row => row.id);
  const directions = catalog.directions.map(row => row.id);
  const categories = [...new Set(catalog.components.map(row => row.category))];
  assert.equal(components.length, 45, '组件目录应为 45 项（30 基础 + 15 中间件与微服务）');

  for (const key of [...components, ...directions]) {
    assert.ok(Object.prototype.hasOwnProperty.call(zh, key), 'zh 缺少文案：' + key);
    assert.ok(Object.prototype.hasOwnProperty.call(en, key), 'en 缺少文案：' + key);
    assert.ok(!CJK.test(en[key]), 'en 文案仍是中文：' + key + ' = ' + en[key]);
  }
  for (const category of categories) {
    const key = 'cat' + category.charAt(0).toUpperCase() + category.slice(1);
    assert.ok(Object.prototype.hasOwnProperty.call(zh, key), 'zh 缺少分类文案：' + key);
    assert.ok(Object.prototype.hasOwnProperty.call(en, key), 'en 缺少分类文案：' + key);
  }
});

test('窄屏与键盘相关的样式、属性没有被改掉，且 client.js 已重建', async () => {
  const source = await readFile(new URL('./client-source.js', import.meta.url), 'utf8');
  const built = await readFile(new URL('./client.js', import.meta.url), 'utf8');
  const markers = [
    'minmax(min(230px,100%),1fr)', // 容器比 230px 还窄时不再横向溢出
    ':focus-visible',
    'tabIndex: -1, ref: stepRef',
    'node.focus()',
  ];
  for (const marker of markers) {
    assert.ok(source.includes(marker), 'client-source.js 缺少：' + marker);
    assert.ok(built.includes(marker), 'client.js 未重建，缺少：' + marker);
  }
  assert.ok(built.startsWith('// Generated by build.mjs'), 'client.js 必须由 build.mjs 生成');
});

test('每个宿主设计令牌都有兜底色，宿主改名时不至于白屏', async () => {
  const source = await readFile(new URL('./client-source.js', import.meta.url), 'utf8');
  const css = source.match(/const CSS = `([\s\S]*?)`;/)[1];
  // 不允许出现没有 fallback 的令牌引用
  assert.doesNotMatch(css, /var\(\s*--dsw-alias-[a-z0-9-]+\s*\)/, '令牌缺少兜底值');
  assert.match(css, /var\(--dsw-alias-bg-base, #ffffff\)/);
  assert.match(css, /var\(--dsw-alias-label-primary, #1f2328\)/);
});

test('package.json 声明了宿主依赖面（P2-12）', async () => {
  const pkg = JSON.parse(await readFile(new URL('./package.json', import.meta.url), 'utf8'));
  assert.ok(pkg.dsh && pkg.dsh.compat, '缺少 dsh.compat 声明');
  for (const api of ['slots', 'locale', 'sessions']) assert.ok(pkg.dsh.compat.hostApi.includes(api), 'compat 未列出 ' + api);
  assert.ok(pkg.dsh.compat.cssTokens.length >= 10);
  assert.ok(String(pkg.dsh.compat.degradation || '').length > 10);
});

test('宿主缺少依赖时报出缺哪一项，而不是白屏', () => {
  const client = createClient(makeReact(), { zh, en });
  assert.throws(() => client.apply({ locale: {}, sessions: {} }), /宿主缺少面板依赖：slots/);
});

test('亮暗主题只跟随宿主令牌，不写死颜色', async () => {
  const source = await readFile(new URL('./client-source.js', import.meta.url), 'utf8');
  const match = source.match(/const CSS = `([\s\S]*?)`;/);
  assert.ok(match, '没找到 CSS 常量');
  const css = match[1];
  assert.ok(css.includes('var(--dsw-alias-'), '颜色应来自宿主令牌');
  // 十六进制只允许作为 var() 的兜底值出现，不允许直接写死颜色。
  for (const hex of css.matchAll(/#[0-9a-fA-F]{3,8}\b/g)) {
    const before = css.slice(Math.max(0, hex.index - 90), hex.index);
    assert.ok(/var\([^)]*$/.test(before) || /,\s*$/.test(css.slice(hex.index - 2, hex.index)), '十六进制颜色不在 var() 兜底位置：' + hex[0]);
  }

  // 每一条颜色/背景声明都必须走 var()，否则暗色主题下会留下亮色块。
  const decls = css.match(/(?:^|[{;])\s*(?:color|background|background-color|border-color|outline-color)\s*:\s*([^;}]+)/g) || [];
  assert.ok(decls.length > 0, '应能解析出颜色声明');
  for (const decl of decls) {
    const value = decl.split(':').slice(1).join(':').trim();
    const ok = value.startsWith('var(') || /^(transparent|inherit|currentColor|none)$/.test(value);
    assert.ok(ok, '颜色没有走宿主令牌：' + decl.trim());
  }
});
