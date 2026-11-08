// Preload FlutterFire modules from an external script to keep strict CSP:
// FlutterFire's default loader creates inline scripts, which CSP rejects.
(() => {
  window.addEventListener('flutter-first-frame', () => {
    document.getElementById('startup-status')?.remove();
  }, { once: true });
  let started = false;
  const startFlutter = () => {
    if (started) return;
    started = true;
    const script = document.createElement('script');
    script.src = 'flutter_bootstrap.js';
    document.body.appendChild(script);
  };
  // An unavailable identity provider must not prevent password sign-in.
  const timeout = setTimeout(startFlutter, 10000);
  (async () => {
    try {
      window.firebase_core = await import('https://www.gstatic.com/firebasejs/13.1.0/firebase-app.js');
      window.firebase_auth = await import('https://www.gstatic.com/firebasejs/13.1.0/firebase-auth.js');
    } catch (error) {
      console.error('Google sign-in modules could not be loaded.', error);
    } finally {
      clearTimeout(timeout);
      startFlutter();
    }
  })();
})();
