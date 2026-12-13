// ==UserScript==
// @name         FlashWiFi GitHub 加速 (手机版)
// @namespace    https://github.com/thepgl114514/FlashWiFi
// @version      1.1.0
// @description  手机端油猴脚本: GitHub 资源下载自动走镜像中转 — Release 附件 / raw 文件 / 源码包 / gist raw, 多镜像可切换, 悬浮状态指示。适配安卓 Tampermonkey / Violentmonkey (Kiwi、Via、Firefox 等均可)。
// @author       thepgl114514
// @license      MIT
// @match        https://github.com/*
// @match        https://raw.githubusercontent.com/*
// @match        https://gist.github.com/*
// @match        https://gist.githubusercontent.com/*
// @icon         https://github.githubassets.com/favicons/favicon.png
// @grant        GM_registerMenuCommand
// @grant        GM_getValue
// @grant        GM_setValue
// @run-at       document-start
// ==/UserScript==

(function () {
  'use strict';

  // 镜像列表: 前缀拼接原地址。可自行增删。
  const MIRRORS = {
    '直连 (不加速)': '',
    'ghfast.top': 'https://ghfast.top/',
    'gh-proxy.com': 'https://gh-proxy.com/',
    'ghproxy.net': 'https://ghproxy.net/',
    'mirror.ghproxy.com': 'https://mirror.ghproxy.com/',
    'gh.llkk.cc': 'https://gh.llkk.cc/',
    '自定义...': 'CUSTOM'
  };

  let enabled = GM_getValue('fw_enabled', true);
  let mirrorKey = GM_getValue('fw_mirror', 'ghfast.top');
  let customPrefix = GM_getValue('fw_custom', '');

  function currentPrefix() {
    if (!enabled) return '';
    if (mirrorKey === '自定义...') return customPrefix;
    return MIRRORS[mirrorKey] !== undefined ? MIRRORS[mirrorKey] : '';
  }

  // 哪些 URL 值得走中转: 大文件/静态资源路径
  function rewrites(url) {
    if (!url || !enabled) return url;
    const pre = currentPrefix();
    if (!pre) return url;
    try {
      const u = new URL(url);
      const p = u.pathname;
      const hit =
        (u.hostname === 'github.com' && /\/(releases\/download|archive)\//.test(p)) ||
        u.hostname === 'raw.githubusercontent.com' ||
        u.hostname === 'codeload.github.com' ||
        (u.hostname === 'gist.githubusercontent.com' && /\/raw/.test(p));
      if (!hit) return url;
      return pre + u.href;
    } catch (e) { return url; }
  }

  // 1) 拦截点击: 把下载/跳转链接换成镜像地址
  document.addEventListener('click', function (e) {
    const a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    if (!a) return;
    const n = rewrites(a.href);
    if (n !== a.href) a.href = n;
  }, true);

  // 2) 批量重写页面里已有的下载链接 (Release 页 / 源码包按钮)
  function rewriteDom() {
    if (!enabled) return;
    document.querySelectorAll('a[href]').forEach(function (a) {
      const n = rewrites(a.href);
      if (n !== a.href) a.href = n;
    });
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', rewriteDom);
  } else {
    rewriteDom();
  }
  const mo = new MutationObserver(rewriteDom);
  try { mo.observe(document.documentElement, { childList: true, subtree: true }); } catch (e) {}

  // 3) 悬浮状态球: 显示当前模式, 点击快速开关 (移动端友好)
  function buildBadge() {
    if (!document.body || document.getElementById('fw-badge')) return;
    const b = document.createElement('div');
    b.id = 'fw-badge';
    b.textContent = enabled ? 'FW' : 'fw';
    b.title = 'FlashWiFi 镜像加速';
    b.style.cssText =
      'position:fixed;right:10px;bottom:16px;z-index:2147483647;width:38px;height:38px;' +
      'border-radius:50%;display:flex;align-items:center;justify-content:center;' +
      'font:700 13px/1 system-ui;color:#fff;cursor:pointer;user-select:none;opacity:.9;' +
      'background:' + (enabled ? '#123456' : '#999');
    b.addEventListener('click', function () {
      enabled = !enabled;
      GM_setValue('fw_enabled', enabled);
      b.textContent = enabled ? 'FW' : 'fw';
      b.style.background = enabled ? '#123456' : '#999';
    });
    document.body.appendChild(b);
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', buildBadge);
  } else {
    buildBadge();
  }

  // 4) 菜单: 选镜像 / 开关
  if (typeof GM_registerMenuCommand === 'function') {
    Object.keys(MIRRORS).forEach(function (k) {
      GM_registerMenuCommand('切换镜像: ' + k, function () {
        if (k === '自定义...') {
          const v = prompt('输入自定义镜像前缀 (含末尾/, 例: https://my.proxy/):', customPrefix) || '';
          customPrefix = v;
          GM_setValue('fw_custom', v);
          mirrorKey = k;
        } else {
          mirrorKey = k;
        }
        GM_setValue('fw_mirror', mirrorKey);
        location.reload();
      });
    });
    GM_registerMenuCommand(enabled ? '关闭加速' : '开启加速', function () {
      enabled = !enabled;
      GM_setValue('fw_enabled', enabled);
      location.reload();
    });
  }
})();
