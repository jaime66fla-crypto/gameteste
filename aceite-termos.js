/*
 * Faixa de aceite dos Termos de Uso e da Política de Privacidade.
 *
 * Uso: <script src="aceite-termos.js" data-termos="termos.html"
 *        data-privacidade="privacidade.html" data-versao="2026-12" defer></script>
 *
 * - Aparece no rodapé da tela na primeira visita, sem bloquear o site.
 * - "Aceitar" grava o aceite (com a versão e a data) só no navegador (localStorage).
 * - Mudou os termos? Troque data-versao e a faixa volta a aparecer para todos.
 */
(() => {
  const script = document.currentScript;
  const termos = script?.dataset.termos || 'termos.html';
  const privacidade = script?.dataset.privacidade || 'privacidade.html';
  const versao = script?.dataset.versao || '1';
  const CHAVE = 'aceite-termos';

  try {
    const salvo = JSON.parse(localStorage.getItem(CHAVE) || 'null');
    if (salvo && salvo.versao === versao) return;
  } catch { /* localStorage indisponível: mostra a faixa */ }

  const css = `
.aceite-termos{position:fixed;left:12px;right:12px;bottom:12px;z-index:2147483000;max-width:760px;margin:0 auto;
  display:flex;align-items:center;gap:14px 18px;flex-wrap:wrap;padding:14px 16px;border-radius:12px;
  background:#16181d;color:#f1f2f4;box-shadow:0 10px 30px rgba(0,0,0,.35);
  font:14px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
.aceite-termos p{margin:0;flex:1 1 300px;color:#f1f2f4}
.aceite-termos a{color:#fff;font-weight:700;text-decoration:underline}
.aceite-termos button{flex:0 0 auto;min-height:44px;padding:10px 22px;border:0;border-radius:8px;cursor:pointer;
  background:#fff;color:#16181d;font:700 14px/1 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
.aceite-termos button:hover{background:#e3e5e8}
.aceite-termos a:focus-visible,.aceite-termos button:focus-visible{outline:3px solid #8ab4ff;outline-offset:2px}
@media (max-width:480px){.aceite-termos button{width:100%}}
@media print{.aceite-termos{display:none}}`;

  function montar() {
    const estilo = document.createElement('style');
    estilo.textContent = css;
    document.head.appendChild(estilo);

    const faixa = document.createElement('section');
    faixa.className = 'aceite-termos';
    faixa.setAttribute('role', 'region');
    faixa.setAttribute('aria-label', 'Termos de uso e privacidade');
    faixa.innerHTML =
      '<p>Ao usar este site, você concorda com os <a></a> e a <a></a>.</p>' +
      '<button type="button">Aceitar</button>';
    const [linkTermos, linkPriv] = faixa.querySelectorAll('a');
    linkTermos.href = termos;
    linkTermos.textContent = 'Termos de Uso';
    linkPriv.href = privacidade;
    linkPriv.textContent = 'Política de Privacidade';

    faixa.querySelector('button').addEventListener('click', () => {
      try { localStorage.setItem(CHAVE, JSON.stringify({ versao, em: new Date().toISOString() })); } catch { /* sem armazenamento: só esconde */ }
      faixa.remove();
    });
    document.body.appendChild(faixa);
  }

  if (document.body) montar();
  else document.addEventListener('DOMContentLoaded', montar);
})();
