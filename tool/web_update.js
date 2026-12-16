// Loaded in the head before Flutter can accept edits.
(() => {
  const current = document.querySelector('meta[name="fam-release"]').content;
  const valid = value => typeof value === 'string' && /^[0-9a-f]{40}$/.test(value);
  const url = new URL(location.href);
  const attempted = url.searchParams.get('_fam_update');
  if (valid(attempted)) {
    url.searchParams.delete('_fam_update');
    history.replaceState(history.state, '', url.href);
    // An edge may still serve stale HTML during publication. Never bounce.
    if (attempted !== current) return;
  }
  const safe = () => !location.search && (!location.hash || location.hash === '#/') &&
    !/\/(auth|callback|reset-password)(\/|$)/i.test(location.pathname);
  if (!valid(current) || !safe()) return;

  // Flutter draws controls on canvas. DOM focus alone cannot detect drafts,
  // selected attachments, or an in-flight operation. Once touched, defer.
  let touched = false, busy = false, notified = false, next = 0;
  const mark = () => { touched = true; };
  for (const event of ['pointerdown','keydown','beforeinput','input','change',
                       'paste','drop','compositionstart','click']) {
    window.addEventListener(event, mark, {capture: true, once: true, passive: true});
  }
  window.addEventListener('pageshow', e => { if (e.persisted) mark(); });

  function navigate(commit) {
    if (!safe() || navigator.onLine === false) return;
    const target = new URL(location.href);
    target.searchParams.set('_fam_update', commit);
    location.replace(target.href);
  }

  function offer(commit) {
    const box = document.createElement('div');
    box.setAttribute('role', 'status');
    box.style.cssText = 'position:fixed;top:max(12px,env(safe-area-inset-top));left:50%;transform:translateX(-50%);z-index:2147483647;background:#103c34;color:white;display:flex;gap:10px;align-items:center;padding:10px 14px;border-radius:12px;box-shadow:0 4px 18px #0003;font:14px/1.35 system-ui;width:max-content;max-width:88vw;box-sizing:border-box';
    box.textContent = 'Versi baru tersedia';
    function button(label, action) {
      const b = document.createElement('button');
      b.type = 'button';
      b.style.cssText = 'font:inherit;font-weight:600;color:#ffe298;background:transparent;border:0;padding:8px 2px;cursor:pointer';
      b.textContent = label;
      b.onclick = action;
      box.appendChild(b);
    }
    button('Perbarui', () => {
      if (window.confirm('Muat ulang FAMEDIA? Draf yang belum disimpan akan hilang. Pastikan unggahan sudah selesai.')) navigate(commit);
    });
    button('Nanti', () => box.remove());
    document.body.appendChild(box);
  }

  async function check() {
    if (busy || notified || document.hidden || navigator.onLine === false ||
        !safe() || Date.now() < next) return;
    next = Date.now() + 30 * 60 * 1000;
    busy = true;
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 8000);
    try {
      const response = await fetch('/release.json', {
        cache: 'no-cache', credentials: 'omit', redirect: 'error',
        referrerPolicy: 'no-referrer', signal: controller.signal
      });
      if (!response.ok) return;
      const {commit} = await response.json();
      if (!valid(commit) || commit === current || !safe() || navigator.onLine === false) return;
      if (document.hidden) { next = 0; return; }
      notified = true;
      if (!touched && document.hasFocus()) navigate(commit);
      else offer(commit);
    } catch (_) {
      // Offline or incomplete releases must never block the app.
    } finally {
      clearTimeout(timeout);
      busy = false;
    }
  }
  document.addEventListener('DOMContentLoaded', check, {once: true});
  document.addEventListener('visibilitychange', check);
  window.addEventListener('online', check);
  setInterval(check, 60 * 60 * 1000);
})();
