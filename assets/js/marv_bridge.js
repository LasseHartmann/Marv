(() => {
  if (window.__marvBridgeInitialized) return;
  window.__marvBridgeInitialized = true;

  const post = (type, payload) => {
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('marvBridge', { type, payload });
      }
    } catch (_) {
      // Ignore bridge errors on detached frames
    }
  };

  const parseRgbToHex = (colorStr) => {
    if (!colorStr || colorStr === 'transparent' || colorStr === 'rgba(0, 0, 0, 0)') {
      return null;
    }
    const probe = document.createElement('div');
    probe.style.color = colorStr;
    probe.style.display = 'none';
    document.documentElement.appendChild(probe);
    const computed = getComputedStyle(probe).color;
    probe.remove();

    const match = computed.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([0-9.]+))?\)/);
    if (!match) return null;
    const alpha = match[4] !== undefined ? parseFloat(match[4]) : 1;
    if (alpha < 0.35) return null;

    const toHex = (n) => parseInt(n, 10).toString(16).padStart(2, '0');
    return `#${toHex(match[1])}${toHex(match[2])}${toHex(match[3])}`;
  };

  const extractThemeColor = () => {
    const metas = Array.from(document.querySelectorAll('meta[name="theme-color"]'));
    for (const meta of metas) {
      const media = meta.getAttribute('media');
      if (!media || (window.matchMedia && window.matchMedia(media).matches)) {
        const hex = parseRgbToHex(meta.getAttribute('content'));
        if (hex) return hex;
      }
    }

    // Fallback: sample top header/nav/body background
    const candidates = [
      document.querySelector('header'),
      document.querySelector('nav'),
      document.body,
      document.documentElement,
    ];
    for (const el of candidates) {
      if (!el) continue;
      const bg = getComputedStyle(el).backgroundColor;
      const hex = parseRgbToHex(bg);
      if (hex) return hex;
    }
    return null;
  };

  const extractFavicon = () => {
    const selectors = [
      'link[rel="apple-touch-icon"]',
      'link[rel="icon"][sizes="192x192"]',
      'link[rel="icon"][sizes="128x128"]',
      'link[rel="icon"]',
      'link[rel="shortcut icon"]',
    ];
    for (const sel of selectors) {
      const el = document.querySelector(sel);
      if (el && el.href) return el.href;
    }
    try {
      return `${location.origin}/favicon.ico`;
    } catch (_) {
      return null;
    }
  };

  let lastEmittedTheme = null;
  const emitPageSignals = () => {
    const themeColor = extractThemeColor();
    if (themeColor !== lastEmittedTheme) {
      lastEmittedTheme = themeColor;
      post('themeColor', { hex: themeColor });
    }
    post('metadata', {
      title: document.title || '',
      url: location.href,
      faviconUrl: extractFavicon(),
    });
  };

  // Scroll tracking for phone bottom-pill collapse
  let lastScrollY = window.scrollY || 0;
  let ticking = false;
  window.addEventListener(
    'scroll',
    () => {
      if (ticking) return;
      ticking = true;
      requestAnimationFrame(() => {
        const currentY = window.scrollY || 0;
        const delta = currentY - lastScrollY;
        if (Math.abs(delta) > 6 || currentY <= 4) {
          post('scroll', {
            y: currentY,
            delta,
            atTop: currentY <= 8,
          });
          lastScrollY = currentY;
        }
        ticking = false;
      });
    },
    { passive: true }
  );

  // Selection change reporting (useful for quick actions & Phase 2 AI)
  let selTimer = null;
  document.addEventListener('selectionchange', () => {
    clearTimeout(selTimer);
    selTimer = setTimeout(() => {
      const text = (window.getSelection()?.toString() || '').trim();
      post('selection', { text: text.slice(0, 2000) });
    }, 180);
  });

  // Watch head/theme changes in SPAs
  const observer = new MutationObserver(() => emitPageSignals());
  if (document.head) {
    observer.observe(document.head, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ['content', 'media', 'class', 'style'],
    });
  }
  if (window.matchMedia) {
    try {
      window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', emitPageSignals);
    } catch (_) {}
  }

  // Phase 1 + Phase 2 Vision & Controllability Bridge API
  let elementRegistry = new Map();

  window.__marvBridge = {
    getViewportMetrics() {
      const vv = window.visualViewport;
      return {
        cssWidth: window.innerWidth,
        cssHeight: window.innerHeight,
        devicePixelRatio: window.devicePixelRatio || 1,
        scrollX: window.scrollX || 0,
        scrollY: window.scrollY || 0,
        docWidth: document.documentElement.scrollWidth || 0,
        docHeight: document.documentElement.scrollHeight || 0,
        visualViewportScale: vv ? vv.scale : 1,
        visualViewportOffsetLeft: vv ? vv.offsetLeft : 0,
        visualViewportOffsetTop: vv ? vv.offsetTop : 0,
      };
    },

    getPageContext(maxChars = 16000) {
      const canonical = document.querySelector('link[rel="canonical"]')?.href || null;
      const desc =
        document.querySelector('meta[name="description"]')?.getAttribute('content') ||
        document.querySelector('meta[property="og:description"]')?.getAttribute('content') ||
        '';
      const rawText = (document.body?.innerText || '').replace(/\s+/g, ' ').trim();
      return {
        url: location.href,
        title: document.title || '',
        canonicalUrl: canonical,
        description: desc,
        faviconUrl: extractFavicon(),
        themeColorHex: extractThemeColor(),
        selection: (window.getSelection()?.toString() || '').trim(),
        textExcerpt: rawText.slice(0, maxChars),
      };
    },

    /**
     * Phase 2 Vision / Set-of-Mark Seam:
     * Indexes visible, non-occluded interactive elements with CSS & screenshot pixel bounds.
     */
    getInteractiveElements(maxElements = 120) {
      elementRegistry = new Map();
      const dpr = window.devicePixelRatio || 1;
      const vw = window.innerWidth;
      const vh = window.innerHeight;
      const selector =
        'a[href], button, input, textarea, select, [role="button"], [role="link"], [role="textbox"], [role="tab"], [contenteditable="true"]';

      const nodes = [];
      const collect = (root) => {
        for (const el of root.querySelectorAll(selector)) {
          nodes.push(el);
        }
        for (const el of root.querySelectorAll('*')) {
          if (el.shadowRoot) collect(el.shadowRoot);
        }
      };
      collect(document);

      const results = [];
      let nextId = 1;
      for (const el of nodes) {
        if (results.length >= maxElements) break;
        const rect = el.getBoundingClientRect();
        if (rect.width < 4 || rect.height < 4) continue;
        if (rect.bottom < 0 || rect.top > vh || rect.right < 0 || rect.left > vw) continue;

        const style = getComputedStyle(el);
        if (style.visibility === 'hidden' || style.display === 'none' || parseFloat(style.opacity) === 0) {
          continue;
        }

        const cx = Math.min(Math.max(rect.left + rect.width / 2, 0), vw - 1);
        const cy = Math.min(Math.max(rect.top + rect.height / 2, 0), vh - 1);
        const topEl = document.elementFromPoint(cx, cy);
        if (topEl && topEl !== el && !el.contains(topEl) && !topEl.contains(el)) {
          continue;
        }

        const id = nextId++;
        elementRegistry.set(id, el);
        results.push({
          id,
          tag: el.tagName.toLowerCase(),
          role: el.getAttribute('role') || el.type || el.tagName.toLowerCase(),
          label: (
            el.getAttribute('aria-label') ||
            el.getAttribute('placeholder') ||
            el.innerText ||
            el.value ||
            el.getAttribute('title') ||
            ''
          )
            .replace(/\s+/g, ' ')
            .trim()
            .slice(0, 140),
          href: el.href || null,
          cssRect: { x: rect.left, y: rect.top, width: rect.width, height: rect.height },
          pixelRect: {
            x: Math.round(rect.left * dpr),
            y: Math.round(rect.top * dpr),
            width: Math.round(rect.width * dpr),
            height: Math.round(rect.height * dpr),
          },
        });
      }
      return { metrics: this.getViewportMetrics(), elements: results };
    },

    /**
     * Phase 2 Human-like Page Controllability Seam:
     * Executes pointer/input/scroll actions safely on modern SPA frameworks.
     */
    performAction(action) {
      if (!action || !action.kind) return { ok: false, error: 'Missing action kind' };

      const dispatchClickAt = (x, y) => {
        const target = document.elementFromPoint(x, y);
        if (!target) return { ok: false, error: 'No element at coordinates' };
        const opts = { bubbles: true, cancelable: true, clientX: x, clientY: y, view: window };
        target.dispatchEvent(new PointerEvent('pointerdown', opts));
        target.dispatchEvent(new MouseEvent('mousedown', opts));
        target.focus?.();
        target.dispatchEvent(new PointerEvent('pointerup', opts));
        target.dispatchEvent(new MouseEvent('mouseup', opts));
        target.click?.();
        return { ok: true, tag: target.tagName.toLowerCase() };
      };

      if (action.kind === 'clickAt') {
        return dispatchClickAt(action.x, action.y);
      }

      if (action.kind === 'clickElement') {
        const el = elementRegistry.get(action.elementId);
        if (!el) return { ok: false, error: 'Element not found in registry' };
        el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
        const rect = el.getBoundingClientRect();
        return dispatchClickAt(rect.left + rect.width / 2, rect.top + rect.height / 2);
      }

      if (action.kind === 'typeText') {
        const el = action.elementId ? elementRegistry.get(action.elementId) : document.activeElement;
        if (!el) return { ok: false, error: 'No target input element' };
        el.focus();
        const value = String(action.text ?? '');
        if ('value' in el) {
          const proto = el.tagName === 'TEXTAREA'
            ? window.HTMLTextAreaElement.prototype
            : window.HTMLInputElement.prototype;
          const setter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
          if (setter) {
            setter.call(el, value);
          } else {
            el.value = value;
          }
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        } else if (el.isContentEditable) {
          el.textContent = value;
          el.dispatchEvent(new Event('input', { bubbles: true }));
        }
        if (action.submit) {
          el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', bubbles: true }));
          el.dispatchEvent(new KeyboardEvent('keyup', { key: 'Enter', code: 'Enter', bubbles: true }));
          el.form?.requestSubmit?.();
        }
        return { ok: true };
      }

      if (action.kind === 'scrollBy') {
        window.scrollBy({
          left: action.dx || 0,
          top: action.dy || 0,
          behavior: action.smooth ? 'smooth' : 'instant',
        });
        return { ok: true, scrollY: window.scrollY };
      }

      return { ok: false, error: `Unknown action kind: ${action.kind}` };
    },
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', emitPageSignals, { once: true });
  } else {
    emitPageSignals();
  }
  window.addEventListener('load', emitPageSignals, { once: true });
})();
