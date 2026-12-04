/* 一键启动/暂停 悬浮按钮 —— 挂在 Zashboard 面板右下角 */
(function () {
  'use strict';

  var API = '/api';
  var busy = false;
  var running = null;

  var btn = document.createElement('button');
  btn.id = 'mg-toggle';
  btn.type = 'button';
  btn.textContent = '…';

  btn.style.cssText = [
    'position:fixed',
    'right:24px',
    'bottom:24px',
    'z-index:2147483647',
    'min-width:132px',
    'padding:14px 22px',
    'font:600 15px/1 "Microsoft YaHei UI","Segoe UI",system-ui,sans-serif',
    'color:#fff',
    'background:#7b8794',
    'border:none',
    'border-radius:999px',
    'box-shadow:0 6px 20px rgba(0,0,0,.35)',
    'cursor:pointer',
    'transition:background .15s, transform .1s',
    'letter-spacing:.5px'
  ].join(';');

  btn.addEventListener('mouseenter', function () { if (!busy) btn.style.transform = 'translateY(-1px)'; });
  btn.addEventListener('mouseleave', function () { btn.style.transform = 'none'; });

  function paint() {
    if (busy) {
      btn.disabled = true;
      btn.textContent = '处理中…';
      btn.style.background = '#7b8794';
      btn.style.cursor = 'wait';
      return;
    }
    btn.disabled = false;
    btn.style.cursor = 'pointer';
    if (running === true) {
      btn.textContent = '⏸  暂停';
      btn.style.background = '#c9463d';
      btn.title = '点击停止内核，网络恢复直连';
    } else if (running === false) {
      btn.textContent = '▶  启动';
      btn.style.background = '#22a06b';
      btn.title = '点击启动内核，开始分流';
    } else {
      btn.textContent = '服务未响应';
      btn.style.background = '#7b8794';
    }
  }

  function refresh() {
    fetch(API + '/groups', { cache: 'no-store' })
      .then(function (r) { return r.json(); })
      .then(function (d) { running = !!d.running; })
      .catch(function () { running = null; })
      .then(paint);
  }

  btn.addEventListener('click', function () {
    if (busy) return;
    busy = true;
    paint();
    fetch(API + '/toggle', { method: 'POST', cache: 'no-store' })
      .catch(function () {})
      .then(function () {
        return new Promise(function (res) { setTimeout(res, 3500); });
      })
      .then(function () {
        busy = false;
        return refresh();
      });
  });

  function mount() {
    document.body.appendChild(btn);
    paint();
    refresh();
    setInterval(refresh, 4000);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', mount);
  } else {
    mount();
  }
})();
