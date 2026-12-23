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

  let colorCtx = null;
  const parseRgbToHex = (colorStr) => {
    if (!colorStr || colorStr === 'transparent' || colorStr === 'rgba(0, 0, 0, 0)') {
      return null;
    }
    const raw = String(colorStr).trim();
    if (!raw) return null;

    // Fast pure-JS hex parse (zero DOM manipulation or layout reflow!)
    if (raw[0] === '#') {
      const hex = raw.slice(1);
      if (hex.length === 3) {
        return `#${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}`.toLowerCase();
      }
      if (hex.length === 6) {
        return `#${hex}`.toLowerCase();
      }
      if (hex.length === 8) {
        const a = parseInt(hex.slice(6, 8), 16) / 255;
        return a < 0.35 ? null : `#${hex.slice(0, 6)}`.toLowerCase();
      }
    }

    // Fast pure-JS rgb()/rgba() parse
    const match = raw.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([0-9.]+))?\s*\)$/i);
    if (match) {
      const alpha = match[4] !== undefined ? parseFloat(match[4]) : 1;
      if (alpha < 0.35) return null;
      const toHex = (n) => Math.max(0, Math.min(255, parseInt(n, 10))).toString(16).padStart(2, '0');
      return `#${toHex(match[1])}${toHex(match[2])}${toHex(match[3])}`;
    }

    // Off-DOM canvas fallback for named/hsl/oklch colors (still zero layout reflow!)
    try {
      if (!colorCtx) {
        colorCtx = document.createElement('canvas').getContext('2d');
      }
      if (!colorCtx) return null;
      colorCtx.fillStyle = 'rgba(0, 0, 0, 0)';
      colorCtx.fillStyle = raw;
      const normalized = colorCtx.fillStyle;
      if (!normalized || normalized === 'rgba(0, 0, 0, 0)') return null;
      if (normalized[0] === '#' && normalized.length === 7) return normalized.toLowerCase();
      const m2 = normalized.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([0-9.]+))?\s*\)$/i);
      if (!m2) return null;
      const alpha = m2[4] !== undefined ? parseFloat(m2[4]) : 1;
      if (alpha < 0.35) return null;
      const toHex = (n) => Math.max(0, Math.min(255, parseInt(n, 10))).toString(16).padStart(2, '0');
      return `#${toHex(m2[1])}${toHex(m2[2])}${toHex(m2[3])}`;
    } catch (_) {
      return null;
    }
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

  const findOpaqueBackground = (startEl) => {
    let el = startEl;
    let depth = 0;
    while (el && depth < 14) {
      if (el.nodeType === 1) {
        const bg = getComputedStyle(el).backgroundColor;
        const hex = parseRgbToHex(bg);
        if (hex) return hex;
      }
      el = el.parentElement;
      depth++;
    }
    return null;
  };

  const extractBottomColor = () => {
    try {
      const vw = window.innerWidth || 0;
      const vh = window.innerHeight || 0;
      if (vw > 0 && vh > 0) {
        const sampleXs = [vw * 0.5, vw * 0.22, vw * 0.78];
        for (const x of sampleXs) {
          const hit = document.elementFromPoint(x, Math.max(0, vh - 6));
          const hex = findOpaqueBackground(hit);
          if (hex) return hex;
        }
      }
    } catch (_) {}

    const bodyHex = findOpaqueBackground(document.body);
    if (bodyHex) return bodyHex;
    const htmlHex = findOpaqueBackground(document.documentElement);
    if (htmlHex) return htmlHex;
    return extractThemeColor();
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

  const extractReadableText = (maxChars = 16000) => {
    try {
      const mainCandidate =
        document.querySelector('article') ||
        document.querySelector('main') ||
        document.querySelector('[role="main"]');
      const source =
        mainCandidate && (mainCandidate.innerText || '').trim().length > 260
          ? mainCandidate
          : document.body;
      if (!source) return '';
      const clone = source.cloneNode(true);
      clone
        .querySelectorAll(
          'script, style, noscript, svg, iframe, [aria-hidden="true"], nav, footer'
        )
        .forEach((n) => n.remove());
      return (clone.innerText || clone.textContent || '')
        .replace(/\n{3,}/g, '\n\n')
        .replace(/[ \t]{2,}/g, ' ')
        .trim()
        .slice(0, maxChars);
    } catch (_) {
      return (document.body?.innerText || '')
        .replace(/\s+/g, ' ')
        .trim()
        .slice(0, maxChars);
    }
  };

  const showClickRipple = (x, y) => {
    try {
      const ring = document.createElement('div');
      ring.style.cssText = `
        position: fixed;
        left: ${x - 18}px;
        top: ${y - 18}px;
        width: 36px;
        height: 36px;
        border-radius: 999px;
        border: 3px solid #4F6BFF;
        background: rgba(79, 107, 255, 0.22);
        pointer-events: none;
        z-index: 2147483647;
        transform: scale(0.5);
        opacity: 1;
        transition: transform 340ms cubic-bezier(0.22, 1, 0.36, 1), opacity 340ms ease-out;
      `;
      document.documentElement.appendChild(ring);
      requestAnimationFrame(() => {
        ring.style.transform = 'scale(1.45)';
        ring.style.opacity = '0';
      });
      setTimeout(() => ring.remove(), 380);
    } catch (_) {}
  };

  let lastEmittedTheme = null;
  let lastEmittedBottom = null;
  let lastEmittedTitle = null;
  let lastEmittedUrl = null;
  let lastEmittedFavicon = null;
  const emitPageSignals = () => {
    const themeColor = extractThemeColor();
    const bottomColor = extractBottomColor();
    if (themeColor !== lastEmittedTheme || bottomColor !== lastEmittedBottom) {
      lastEmittedTheme = themeColor;
      lastEmittedBottom = bottomColor;
      post('themeColor', { hex: themeColor, bottomHex: bottomColor });
    }
    const nextTitle = document.title || '';
    const nextUrl = location.href;
    const nextFav = extractFavicon();
    if (
      nextTitle !== lastEmittedTitle ||
      nextUrl !== lastEmittedUrl ||
      nextFav !== lastEmittedFavicon
    ) {
      lastEmittedTitle = nextTitle;
      lastEmittedUrl = nextUrl;
      lastEmittedFavicon = nextFav;
      post('metadata', {
        title: nextTitle,
        url: nextUrl,
        faviconUrl: nextFav,
      });
    }
  };

  // Scroll tracking ONLY when iPad Safari chrome minimization is active.
  // Emits ONLY coarse state transitions (minimized <-> expanded), never per-pixel IPC!
  let lastScrollY = window.scrollY || 0;
  let lastChromeMinimized = null;
  let scrollThrottle = null;
  if (window.__marvEnableScrollChrome === true) {
    window.addEventListener(
      'scroll',
      () => {
        if (scrollThrottle) return;
        scrollThrottle = setTimeout(() => {
          scrollThrottle = null;
          const currentY = window.scrollY || 0;
          const delta = currentY - lastScrollY;
          lastScrollY = currentY;
          const atTop = currentY <= 12;
          let nextMin = lastChromeMinimized;
          if (atTop || delta < -16) {
            nextMin = false;
          } else if (currentY > 56 && delta > 14) {
            nextMin = true;
          }
          if (nextMin !== null && nextMin !== lastChromeMinimized) {
            lastChromeMinimized = nextMin;
            post('scroll', {
              y: currentY,
              delta,
              atTop,
              minimize: nextMin,
            });
          }
        }, 120);
      },
      { passive: true }
    );
  }

  // Selection change reporting (powers instant "Ask Marvin" selection pill)
  let selTimer = null;
  let lastSelection = '';
  document.addEventListener('selectionchange', () => {
    clearTimeout(selTimer);
    selTimer = setTimeout(() => {
      const text = (window.getSelection()?.toString() || '').trim().slice(0, 2000);
      if (text !== lastSelection) {
        lastSelection = text;
        post('selection', { text });
      }
    }, 220);
  });

  // Debounced MutationObserver on <head> theme/title updates only (no reflow storms on SPAs)
  let headTimer = null;
  const scheduleSignals = () => {
    if (headTimer) return;
    headTimer = setTimeout(() => {
      headTimer = null;
      emitPageSignals();
    }, 350);
  };
  const observer = new MutationObserver(scheduleSignals);
  if (document.head) {
    observer.observe(document.head, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ['content', 'media'],
    });
  }
  if (window.matchMedia) {
    try {
      window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', scheduleSignals);
    } catch (_) {}
  }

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
      return {
        url: location.href,
        title: document.title || '',
        canonicalUrl: canonical,
        description: desc,
        faviconUrl: extractFavicon(),
        themeColorHex: extractThemeColor(),
        selection: (window.getSelection()?.toString() || '').trim(),
        textExcerpt: extractReadableText(maxChars),
      };
    },

    detectPageGuards() {
      const iframes = Array.from(document.querySelectorAll('iframe'));
      const hasCaptchaIframe = iframes.some((f) => {
        const src = (f.src || '').toLowerCase();
        return (
          src.includes('recaptcha') ||
          src.includes('hcaptcha') ||
          src.includes('challenges.cloudflare.com') ||
          src.includes('turnstile')
        );
      });
      const bodyText = (document.body?.innerText || '').toLowerCase().slice(0, 3000);
      const hasCaptchaText =
        bodyText.includes('verify you are human') ||
        bodyText.includes('i am not a robot') ||
        bodyText.includes('security check to access');
      const visiblePassword = Array.from(
        document.querySelectorAll('input[type="password"]')
      ).some((el) => {
        const r = el.getBoundingClientRect();
        return r.width > 10 && r.height > 10;
      });
      return {
        hasCaptcha: hasCaptchaIframe || hasCaptchaText,
        hasVisiblePasswordField: visiblePassword,
      };
    },

    getInteractiveElements(maxElements = 90) {
      elementRegistry = new Map();
      const dpr = window.devicePixelRatio || 1;
      const vw = window.innerWidth;
      const vh = window.innerHeight;
      const selector =
        'a[href], button, input, textarea, select, [role="button"], [role="link"], [role="textbox"], [role="combobox"], [role="checkbox"], [role="tab"], [contenteditable="true"]';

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
        if (rect.width < 6 || rect.height < 6) continue;
        if (rect.bottom < 0 || rect.top > vh || rect.right < 0 || rect.left > vw) continue;

        const style = getComputedStyle(el);
        if (
          style.visibility === 'hidden' ||
          style.display === 'none' ||
          parseFloat(style.opacity) === 0
        ) {
          continue;
        }

        const cx = Math.min(Math.max(rect.left + rect.width / 2, 0), vw - 1);
        const cy = Math.min(Math.max(rect.top + rect.height / 2, 0), vh - 1);
        const topEl = document.elementFromPoint(cx, cy);
        if (topEl && topEl !== el && !el.contains(topEl) && !topEl.contains(el)) {
          continue;
        }

        const inputType = (el.getAttribute('type') || '').toLowerCase();
        const autocomplete = (el.getAttribute('autocomplete') || '').toLowerCase();
        const nameAttr = (el.getAttribute('name') || '').toLowerCase();
        const isSensitive =
          inputType === 'password' ||
          autocomplete.includes('password') ||
          autocomplete.includes('cc-') ||
          nameAttr.includes('card') ||
          nameAttr.includes('cvv') ||
          nameAttr.includes('cvc');

        let options = null;
        if (el.tagName.toLowerCase() === 'select' && el.options) {
          options = Array.from(el.options)
            .slice(0, 20)
            .map((o) => o.text.trim())
            .filter(Boolean);
        }

        const id = nextId++;
        elementRegistry.set(id, el);
        results.push({
          id,
          tag: el.tagName.toLowerCase(),
          role: el.getAttribute('role') || inputType || el.tagName.toLowerCase(),
          inputType,
          isSensitive,
          value: isSensitive
            ? '***'
            : ('value' in el && el.value ? String(el.value).slice(0, 80) : ''),
          options,
          label: (
            el.getAttribute('aria-label') ||
            el.getAttribute('placeholder') ||
            el.innerText ||
            el.getAttribute('title') ||
            el.getAttribute('alt') ||
            ''
          )
            .replace(/\s+/g, ' ')
            .trim()
            .slice(0, 120),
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

    performAction(action) {
      if (!action || !action.kind) return { ok: false, error: 'Missing action kind' };

      const dispatchClickAt = (x, y) => {
        showClickRipple(x, y);
        const target = document.elementFromPoint(x, y);
        if (!target) return { ok: false, error: 'No element at coordinates' };
        const opts = { bubbles: true, cancelable: true, clientX: x, clientY: y, view: window };
        target.dispatchEvent(new PointerEvent('pointerdown', opts));
        target.dispatchEvent(new MouseEvent('mousedown', opts));
        target.focus?.();
        target.dispatchEvent(new PointerEvent('pointerup', opts));
        target.dispatchEvent(new MouseEvent('mouseup', opts));
        target.click?.();
        return {
          ok: true,
          tag: target.tagName.toLowerCase(),
          text: (target.innerText || target.getAttribute?.('aria-label') || '').trim().slice(0, 80),
        };
      };

      if (action.kind === 'clickAt') {
        return dispatchClickAt(action.x, action.y);
      }

      if (action.kind === 'clickElement') {
        const el = elementRegistry.get(action.elementId);
        if (!el) return { ok: false, error: 'Element not found in current observation. Call observe_page first.' };
        el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
        const rect = el.getBoundingClientRect();
        return dispatchClickAt(rect.left + rect.width / 2, rect.top + rect.height / 2);
      }

      if (action.kind === 'typeText') {
        const el = action.elementId ? elementRegistry.get(action.elementId) : document.activeElement;
        if (!el) return { ok: false, error: 'No target input element' };
        el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
        const rect = el.getBoundingClientRect();
        showClickRipple(rect.left + rect.width / 2, rect.top + rect.height / 2);
        el.focus();

        const incoming = String(action.text ?? '');
        const clearFirst = action.clearFirst !== false;
        if ('value' in el) {
          const nextValue = clearFirst ? incoming : `${el.value || ''}${incoming}`;
          const proto = el.tagName === 'TEXTAREA'
            ? window.HTMLTextAreaElement.prototype
            : window.HTMLInputElement.prototype;
          const setter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
          if (setter) {
            setter.call(el, nextValue);
          } else {
            el.value = nextValue;
          }
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        } else if (el.isContentEditable) {
          el.textContent = clearFirst ? incoming : `${el.textContent || ''}${incoming}`;
          el.dispatchEvent(new Event('input', { bubbles: true }));
        }
        if (action.submit) {
          el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, bubbles: true }));
          el.dispatchEvent(new KeyboardEvent('keypress', { key: 'Enter', code: 'Enter', keyCode: 13, bubbles: true }));
          el.dispatchEvent(new KeyboardEvent('keyup', { key: 'Enter', code: 'Enter', keyCode: 13, bubbles: true }));
          el.form?.requestSubmit?.();
        }
        return { ok: true };
      }

      if (action.kind === 'selectOption') {
        const el = elementRegistry.get(action.elementId);
        if (!el || el.tagName.toLowerCase() !== 'select') {
          return { ok: false, error: 'Target is not a <select> element' };
        }
        const needle = String(action.valueOrLabel || '').toLowerCase();
        const opt = Array.from(el.options).find(
          (o) =>
            o.value.toLowerCase() === needle ||
            o.text.trim().toLowerCase() === needle ||
            o.text.trim().toLowerCase().includes(needle)
        );
        if (!opt) return { ok: false, error: `Option "${action.valueOrLabel}" not found` };
        el.value = opt.value;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
        return { ok: true, selected: opt.text.trim() };
      }

      if (action.kind === 'pressKey') {
        const target = document.activeElement || document.body;
        const key = String(action.key || 'Enter');
        target.dispatchEvent(new KeyboardEvent('keydown', { key, code: key, bubbles: true }));
        target.dispatchEvent(new KeyboardEvent('keyup', { key, code: key, bubbles: true }));
        if (key === 'Enter' && target.form) {
          target.form.requestSubmit?.();
        }
        return { ok: true, key };
      }

      if (action.kind === 'scrollDirection') {
        const vh = window.innerHeight || 700;
        const amount = action.amount ? Number(action.amount) : Math.round(vh * 0.72);
        const dir = String(action.direction || 'down').toLowerCase();
        if (action.elementId) {
          const el = elementRegistry.get(action.elementId);
          if (el) {
            el.scrollIntoView({ block: 'center', behavior: 'smooth' });
            return { ok: true, scrollY: window.scrollY };
          }
        }
        if (dir === 'top') {
          window.scrollTo({ top: 0, behavior: 'smooth' });
        } else if (dir === 'bottom') {
          window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'smooth' });
        } else if (dir === 'up') {
          window.scrollBy({ top: -amount, behavior: 'smooth' });
        } else {
          window.scrollBy({ top: amount, behavior: 'smooth' });
        }
        return { ok: true, scrollY: window.scrollY };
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
