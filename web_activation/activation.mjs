// Public project URL and publishable key; no privileged key is used by this page.
const AUTH_URL = 'https://wkcqdolvkggokbpiyelc.supabase.co/auth/v1';
const PUBLIC_KEY = 'sb_publishable_FK6YYlRkh-B6uuOHnEGgLA_fjpKLbjs';

export function readActivation(fragment) {
  const params = new URLSearchParams(fragment.replace(/^#/, ''));
  const token = params.get('token_hash');
  const type = params.get('type');
  if (params.getAll('token_hash').length !== 1 || params.getAll('type').length !== 1 ||
      !token || !/^[A-Za-z0-9_-]{32,256}$/.test(token) || !['invite','recovery'].includes(type)) return null;
  return {token_hash: token, type};
}
// A PKCE callback which Android did not dispatch automatically can be
// retried on an explicit user gesture. Only the official package receives
// the one-time code; the browser fallback is always credential-free.
export function nativeActivationIntent(search, fragment, userAgent) {
  if (fragment || !userAgent.includes('Android')) return null;
  const params = new URLSearchParams(search);
  const code = params.get('code');
  if ([...params].length !== 1 || !code || !/^[A-Za-z0-9_-]{16,256}$/.test(code)) return null;
  return 'intent://famedia.web.id/aktivasi/?code=' + code +
    '#Intent;scheme=https;package=id.alumniconnect.alumni_connect;S.browser_fallback_url=' +
    encodeURIComponent('https://famedia.web.id/aktivasi/') + ';end';
}
export function passwordValid(password, confirmation) {
  return password.length >= 10 && password === confirmation;
}
export function createActivationClient(fetcher = globalThis.fetch) {
  let access;
  async function request(path, method, body, token) {
    const headers = {'apikey': PUBLIC_KEY, 'Content-Type': 'application/json'};
    if (token) headers.Authorization = 'Bearer ' + token;
    const response = await fetcher(AUTH_URL + path, {
      method, headers, body: body === undefined ? undefined : JSON.stringify(body),
      cache: 'no-store', credentials: 'omit', redirect: 'error', referrerPolicy: 'no-referrer',
    });
    if (!response.ok) throw new Error('auth-request-failed');
    return response.status === 204 ? null : response.json().catch(() => null);
  }
  return {
    async activate(activation, password, confirmation) {
      if (!passwordValid(password, confirmation)) throw new Error('invalid-password');
      if (!access) {
        if (!activation) throw new Error('invalid-link');
        const result = await request('/verify', 'POST', activation);
        if (!result || typeof result.access_token !== 'string' || !result.access_token) throw new Error('invalid-link');
        access = result.access_token;
      }
      await request('/user', 'PUT', {password}, access);
      const localAccess = access;
      access = undefined;
      // Close only the session created by this confirmation, not other devices.
      try { await request('/logout?scope=local', 'POST', undefined, localAccess); } catch (_) {}
    },
    async requestRecovery(email) {
      await request('/recover?redirect_to=' + encodeURIComponent('https://famedia.web.id/'), 'POST', {email});
    },
    clear() { access = undefined; },
  };
}

function setupPage() {
  // The token belongs in the fragment, never in a server URL, log or storage.
  let activation = readActivation(location.hash);
  const hadFragment = Boolean(location.hash);
  const hasCode = new URLSearchParams(location.search).has('code');
  let nativeIntent = nativeActivationIntent(location.search, location.hash, navigator.userAgent);
  history.replaceState(null, '', location.pathname);
  const client = createActivationClient();
  const $ = id => document.getElementById(id);
  const status = (message, error = false) => {
    $('status').textContent = message;
    $('status').dataset.error = String(error);
  };
  const showRecovery = () => {
    activation = null;
    client.clear();
    $('password').value = '';
    $('confirmation').value = '';
    $('password-form').hidden = true;
    $('request-new').hidden = true;
    $('recovery-form').hidden = false;
    $('title').textContent = 'Buat atau atur ulang password';
    $('description').textContent = 'Masukkan email akun FAMEDIA untuk menerima tautan pribadi.';
  };
  if (activation) {
    $('password-form').hidden = false;
    $('request-new').hidden = false;
    if (activation.type === 'recovery') {
      $('title').textContent = 'Atur ulang password';
      $('description').textContent = 'Buat password baru untuk akun FAMEDIA Anda.';
      $('save').textContent = 'Simpan password baru';
    }
  } else {
    showRecovery();
    if (hadFragment) status('Tautan tidak valid. Silakan minta tautan baru.', true);
    else if (hasCode) {
      if (nativeIntent) {
        $('open-native').hidden = false;
        status('Buka tautan aktivasi di aplikasi FAMEDIA pada perangkat yang sama. Jika aplikasi tidak dapat dibuka, minta tautan baru.');
      } else {
        status('Buka kembali email terbaru di perangkat tempat Anda memulai pendaftaran atau reset password. Jika tidak berhasil, minta tautan baru.');
      }
    }
  }
  $('open-native').addEventListener('click', () => {
    if (nativeIntent) location.assign(nativeIntent);
  });
  $('show').addEventListener('change', () => {
    const type = $('show').checked ? 'text' : 'password';
    $('password').type = type;
    $('confirmation').type = type;
  });
  $('request-new').addEventListener('click', () => { showRecovery(); status(''); });
  $('password-form').addEventListener('submit', async event => {
    event.preventDefault();
    if ($('save').disabled) return;
    const password = $('password').value;
    const confirmation = $('confirmation').value;
    if (!passwordValid(password, confirmation)) {
      status('Password harus minimal 10 karakter dan kedua isian harus sama.', true);
      return;
    }
    $('save').disabled = true;
    $('request-new').disabled = true;
    status('Menyimpan password…');
    try {
      // Only an explicit form submission verifies the link; GET requests by mail scanners do not.
      await client.activate(activation, password, confirmation);
      activation = null;
      $('password').value = '';
      $('confirmation').value = '';
      $('password-form').hidden = true;
      $('request-new').hidden = true;
      $('title').textContent = 'Password berhasil disimpan';
      $('description').textContent = 'Masuk ke FAMEDIA menggunakan email dan password baru Anda.';
      status('Silakan kembali ke FAMEDIA dan masuk.');
    } catch (_) {
      status('Password belum berhasil disimpan. Periksa koneksi, coba lagi, atau minta tautan baru jika tautan kedaluwarsa.', true);
    } finally {
      $('save').disabled = false;
      $('request-new').disabled = false;
    }
  });
  $('recovery-form').addEventListener('submit', async event => {
    event.preventDefault();
    if ($('send').disabled) return;
    nativeIntent = null;
    $('open-native').hidden = true;
    $('send').disabled = true;
    status('Mengirim tautan…');
    try {
      await client.requestRecovery($('email').value.trim());
      status('Jika email tersebut terdaftar, tautan pembuatan password akan dikirim. Periksa kotak masuk dan spam.');
    } catch (_) {
      status('Permintaan belum dapat diproses. Tunggu beberapa saat dan coba lagi.', true);
    } finally { $('send').disabled = false; }
  });
  // Never persist a recovery session or the password to browser storage.
  addEventListener('pagehide', () => { client.clear(); activation = null; nativeIntent = null; $('open-native').hidden = true; });
}
if (typeof document !== 'undefined') setupPage();
