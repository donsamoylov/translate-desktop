import WebKit

/// Оформление из меню: «Авто» — как в системе (по умолчанию), или всегда светлое / темное.
enum Theme: String {
    case system, light, dark

    static var current: Theme {
        get { Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "theme") }
    }
}

/// Темная тема — своя у Google Переводчика: в шапке сайта кнопка «светлая/темная», выбор Google помнит
/// сам. Системную тему сайт в WebKit не подхватывает, поэтому, если страница не в той теме, приложение
/// нажимает эту кнопку. Тему страницы узнаем по цвету фона, а не по служебным классам Google.
enum SiteTheme {
    private static let siteIsDark = """
        const darkBackground = el => {
          const c = getComputedStyle(el).backgroundColor.match(/[\\d.]+/g)?.map(Number) ?? [];
          return c.length < 3 || c[3] === 0 ? null : c[0] + c[1] + c[2] < 384;
        };
        const siteIsDark = () => darkBackground(document.body) ?? darkBackground(document.documentElement) ?? false;
        """

    /// Выполняется через callAsyncJavaScript с аргументом `dark`, в своем мире скриптов.
    static let script = """
        window.tdWantDark = dark;
        if (window.tdBusy) return;            // уже идет — подхватит новое значение
        window.tdBusy = true;
        const sleep = ms => new Promise(done => setTimeout(done, ms));
        \(siteIsDark)
        try {
          // Кнопка появляется, когда сайт дорисуется; ждем до 20 секунд.
          for (let i = 0, clicks = 0; i < 80 && clicks < 3; i++) {
            const button = document.body && document.querySelector('[jsname=jerT5]');
            if (!button) { await sleep(250); continue; }
            if (siteIsDark() === window.tdWantDark) return;
            button.click();
            clicks++;
            for (let j = 0; j < 20 && siteIsDark() !== window.tdWantDark; j++) await sleep(100);
          }
        } finally {
          window.tdBusy = false;
        }
        """

    /// Тени в темной теме. У части элементов Google оставил тени светлой темы: цвет текста (в темной теме
    /// он светлый) или серый rgb(60, 64, 67) — на темном фоне это светлый ореол, например у кнопки «Copy
    /// text» под выделенным текстом и у списка языков. Пока сайт в темной теме, такие тени переписываются
    /// на черные с той же прозрачностью: те же селекторы, свой стиль с !important. Новые стили Google
    /// подгружает в <head> — их тоже просматриваем.
    static let shadows = WKUserScript(source: """
        if (/^translate\\.google\\./.test(location.hostname)) {
          \(siteIsDark)
          const light = /var\\(--gm3-sys-color-on-surface(?:,[^()]*)?\\)|rgba\\(\\s*(?:60,\\s*64,\\s*67|38,\\s*60,\\s*64)\\s*,/;
          const darken = v => v.replace(new RegExp(light, 'g'), m => m.startsWith('var') ? '#000' : 'rgba(0, 0, 0,');
          const style = document.createElement('style');
          const seen = new WeakSet();
          // Правило внутри @media, @supports, @container переносится с теми же условиями.
          const collect = (rules, wraps, out) => {
            for (const r of rules) {
              if (r instanceof CSSStyleRule) {
                const shadow = r.style.getPropertyValue('box-shadow');
                if (!light.test(shadow)) continue;
                const rule = `${r.selectorText} { box-shadow: ${darken(shadow)} !important; }`;
                out.push(wraps.map(w => w + ' { ').join('') + rule + ' }'.repeat(wraps.length));
              } else if (r.cssRules) {
                collect(r.cssRules, [...wraps, r.cssText.slice(0, r.cssText.indexOf('{')).trim()], out);
              }
            }
          };
          const scan = () => {
            const out = [];
            for (const sheet of document.styleSheets) {
              if (sheet.ownerNode === style || seen.has(sheet)) continue;
              try { collect(sheet.cssRules, [], out); seen.add(sheet); } catch (e) {}
            }
            if (out.length) style.textContent += out.join('\\n') + '\\n';
          };
          const follow = () => { style.media = siteIsDark() ? 'all' : 'not all'; };
          document.head.appendChild(style);
          scan();
          follow();
          new MutationObserver(scan).observe(document.head, { childList: true });
          new MutationObserver(follow).observe(document.body, { attributes: true, attributeFilter: ['class'] });
          addEventListener('load', () => { scan(); follow(); });
        }
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)
}
