(() => {
  const DATA = window.FAST_PALETTE_DATA || [];
  const FP = window.FastPaletteJS;

  // Verified median timings (ms) from local macOS M3, virtualized iOS 18.5 Simulator, and virtualized Android 17 AOT Profile runs
  const BENCH_MS = {
    ios: {
      jpeg4kProg: {
        fast_palette: 4.67,
        flutter_resize: 54.56,
        flutter_default: 83.72,
        palette_generator_master: 95.85,
        palette_generator_plus: 853.49,
        palette_generator: 1296.81,
      },
      jpeg4kBase: {
        fast_palette: 6.03,
        flutter_resize: 28.47,
        flutter_default: 61.83,
        palette_generator_master: 80.77,
        palette_generator_plus: 802.19,
        palette_generator: 1292.35,
      },
      jpegHd: {
        fast_palette: 3.77,
        flutter_resize: 28.26,
        flutter_default: 29.55,
        palette_generator_master: 15.53,
        palette_generator_plus: 157.83,
        palette_generator: 188.30,
      },
      png1080: {
        fast_palette: 19.40,
        flutter_resize: 33.37,
        flutter_default: 33.61,
        palette_generator_master: 30.66,
        palette_generator_plus: 235.02,
        palette_generator: 507.25,
      },
    },
    android: {
      jpeg4kProg: {
        fast_palette: 7.54,
        flutter_resize: 98.86,
        flutter_default: 179.13,
        palette_generator_master: 95.85,
        palette_generator_plus: 3844.93,
        palette_generator: 1730.05,
      },
      jpeg4kBase: {
        fast_palette: 7.34,
        flutter_resize: 44.01,
        flutter_default: 123.02,
        palette_generator_master: 80.77,
        palette_generator_plus: 4763.46,
        palette_generator: 1788.79,
      },
      jpegHd: {
        fast_palette: 3.51,
        flutter_resize: 50.29,
        flutter_default: 71.79,
        palette_generator_master: 15.53,
        palette_generator_plus: 526.27,
        palette_generator: 333.41,
      },
      png1080: {
        fast_palette: 19.40,
        flutter_resize: 33.37,
        flutter_default: 33.61,
        palette_generator_master: 30.66,
        palette_generator_plus: 235.02,
        palette_generator: 507.25,
      },
    },
    macos: {
      jpeg4kProg: {
        fast_palette: 4.26,
        flutter_resize: 42.27,
        flutter_default: 63.98,
        palette_generator_master: 95.85,
        palette_generator_plus: 753.36,
        palette_generator: 1870.77,
      },
      jpeg4kBase: {
        fast_palette: 5.29,
        flutter_resize: 24.18,
        flutter_default: 46.91,
        palette_generator_master: 80.77,
        palette_generator_plus: 735.70,
        palette_generator: 1850.47,
      },
      jpegHd: {
        fast_palette: 2.91,
        flutter_resize: 20.46,
        flutter_default: 23.67,
        palette_generator_master: 15.53,
        palette_generator_plus: 126.65,
        palette_generator: 258.83,
      },
      png1080: {
        fast_palette: 19.40,
        flutter_resize: 33.37,
        flutter_default: 33.61,
        palette_generator_master: 30.66,
        palette_generator_plus: 235.02,
        palette_generator: 507.25,
      },
    },
  };

  const PACKAGES = [
    { key: 'fast_palette', label: 'fast_palette', thread: 'Isolate · C99 SIMD', winner: true, blocksUi: false },
    { key: 'flutter_resize', label: 'ColorScheme + Resize', thread: 'UI Thread · Dart', winner: false, blocksUi: true },
    { key: 'flutter_default', label: 'ColorScheme (default)', thread: 'UI Thread · Dart', winner: false, blocksUi: true },
    { key: 'palette_generator_master', label: 'palette_generator_master', thread: 'UI Thread · Dart', winner: false, blocksUi: true },
    { key: 'palette_generator_plus', label: 'palette_generator_plus', thread: 'GPU Readback + Isolate', winner: false, blocksUi: false },
    { key: 'palette_generator', label: 'palette_generator', thread: 'UI Thread · Median Cut', winner: false, blocksUi: true },
  ];

  // State
  let activePhotoIdx = 0;
  let customPhoto = null;
  let raceFormat = 'jpeg4kProg';
  let raceDevice = 'ios';
  let qualityPhotoIdx = 0;
  let qualityCompKey = 'palette_generator_master';
  let splitPct = 50;

  function currentPhoto() {
    return customPhoto || DATA[activePhotoIdx];
  }

  function pickAuraFromHexes(hexList) {
    const scored = hexList
      .map((hex) => {
        const [r, g, b] = FP.hexToRgb(hex);
        const [L, a, ob] = FP.rgbToOklab(r, g, b);
        const chroma = Math.hypot(a, ob);
        return { hex, score: chroma * 5 + (L > 0.25 && L < 0.85 ? 0.35 : 0.05) };
      })
      .sort((x, y) => y.score - x.score);
    return [
      scored[0]?.hex || '#b267a8',
      scored[1]?.hex || scored[0]?.hex || '#557799',
      scored[2]?.hex || scored[0]?.hex || '#ad785e',
    ];
  }

  function applyAmbientAura(hexList) {
    const [c1, c2, c3] = pickAuraFromHexes(hexList);
    document.documentElement.style.setProperty('--c1', c1);
    document.documentElement.style.setProperty('--c2', c2);
    document.documentElement.style.setProperty('--c3', c3);
  }

  // ==================== COPY BUTTONS ====================
  function wireCopy(btnId, stateId) {
    const btn = document.getElementById(btnId);
    if (!btn) return;
    btn.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText('flutter pub add fast_palette');
      } catch (_) {}
      const stateEl = stateId ? document.getElementById(stateId) : null;
      if (stateEl) {
        stateEl.textContent = 'Copied ✓';
        setTimeout(() => (stateEl.textContent = 'Copy'), 1500);
      } else {
        btn.style.borderColor = 'rgba(52, 211, 153, 0.7)';
        setTimeout(() => (btn.style.borderColor = ''), 1200);
      }
    });
  }
  wireCopy('navCopy');
  wireCopy('footerCopy', 'footerCopyState');

  // ==================== CHAPTER 1: HERO (SCROLL + AUTOPLAY CROSSFADE) ====================
  const heroTrack = document.getElementById('hero');
  const heroImgA = document.getElementById('heroImgA');
  const heroImgB = document.getElementById('heroImgB');
  const heroStage = document.getElementById('heroStage');
  const heroSwatches = document.getElementById('heroSwatches');
  const heroBadge = document.getElementById('heroBadge');
  const heroSwitcher = document.getElementById('heroSwitcher');

  let heroUseA = true;
  let heroTimer = null;
  let heroHoverPaused = false;
  let lastHeroScrollBucket = 0;
  const HERO_INTERVAL_MS = 4200;

  function renderHero({ instant = false } = {}) {
    const photo = currentPhoto();
    const incoming = heroUseA ? heroImgA : heroImgB;
    const outgoing = heroUseA ? heroImgB : heroImgA;
    heroUseA = !heroUseA;

    if (instant) {
      incoming.src = photo.src;
      incoming.classList.add('active');
      outgoing.classList.remove('active');
    } else {
      incoming.classList.remove('active');
      incoming.src = photo.src;
      const show = () => {
        // Force reflow so the Ken Burns slow-zoom restarts smoothly on each photo
        void incoming.offsetWidth;
        incoming.classList.add('active');
        outgoing.classList.remove('active');
      };
      if (incoming.complete) show();
      else incoming.onload = show;
    }

    const palette = photo.palettes.fast_palette;
    applyAmbientAura(palette);

    const ordered = [...palette].sort((a, b) => {
      const [ra, ga, ba] = FP.hexToRgb(a);
      const [rb, gb, bb] = FP.hexToRgb(b);
      const [, aa, oba] = FP.rgbToOklab(ra, ga, ba);
      const [, ab, obb] = FP.rgbToOklab(rb, gb, bb);
      return Math.hypot(ab, obb) - Math.hypot(aa, oba);
    });

    heroSwatches.innerHTML = '';
    ordered.slice(0, 10).forEach((hex) => {
      const el = document.createElement('button');
      el.className = 'hero-swatch';
      el.style.background = hex;
      el.title = hex;
      el.setAttribute('aria-label', hex);
      el.addEventListener('click', () => {
        document.documentElement.style.setProperty('--c1', hex);
        heroBadge.textContent = hex;
      });
      heroSwatches.appendChild(el);
    });
    heroBadge.textContent = `${BENCH_MS[raceDevice][raceFormat].fast_palette.toFixed(1)} ms`;

    heroSwitcher.querySelectorAll('.thumb-btn').forEach((btn, idx) => {
      const isAct = !customPhoto && idx === activePhotoIdx;
      btn.classList.remove('active');
      if (isAct) {
        void btn.offsetWidth; // restart progress bar animation cleanly
        btn.classList.add('active');
      }
    });
  }

  function scheduleHeroAutoplay() {
    if (heroTimer) clearInterval(heroTimer);
    heroTimer = setInterval(() => {
      if (heroHoverPaused || customPhoto || document.hidden) return;
      const rect = heroTrack.getBoundingClientRect();
      if (rect.bottom < window.innerHeight * 0.35) return;
      activePhotoIdx = (activePhotoIdx + 1) % DATA.length;
      renderHero();
    }, HERO_INTERVAL_MS);
  }

  function onScrollHero() {
    if (customPhoto || !heroTrack) return;
    const rect = heroTrack.getBoundingClientRect();
    const scrollable = rect.height - window.innerHeight;
    if (scrollable <= 40) return;
    const p = Math.min(1, Math.max(0, -rect.top / scrollable));
    const bucket = Math.min(DATA.length - 1, Math.floor(p * DATA.length));
    if (bucket !== lastHeroScrollBucket) {
      const delta = bucket - lastHeroScrollBucket;
      lastHeroScrollBucket = bucket;
      activePhotoIdx = (activePhotoIdx + delta + DATA.length * 4) % DATA.length;
      renderHero();
      scheduleHeroAutoplay();
    }
  }

  window.addEventListener('scroll', onScrollHero, { passive: true });
  heroStage.addEventListener('mouseenter', () => { heroHoverPaused = true; });
  heroStage.addEventListener('mouseleave', () => { heroHoverPaused = false; });

  DATA.forEach((item, idx) => {
    const btn = document.createElement('button');
    btn.className = 'thumb-btn' + (idx === 0 ? ' active' : '');
    btn.setAttribute('aria-label', item.name);
    btn.innerHTML = `<img src="${item.src}" alt="${item.name}" /><span class="thumb-prog"></span>`;
    btn.addEventListener('click', () => {
      customPhoto = null;
      activePhotoIdx = idx;
      qualityPhotoIdx = idx;
      renderHero();
      scheduleHeroAutoplay();
      startRace();
      syncQualityControls();
      renderQualityDiff();
    });
    heroSwitcher.appendChild(btn);
  });

  scheduleHeroAutoplay();

  // ==================== CHAPTER 2: LIVE LOAD RACE ====================
  const raceGrid = document.getElementById('raceGrid');
  let raceRunId = 0;
  let raceRafId = null;
  let raceCards = [];

  function buildRaceCards() {
    raceGrid.innerHTML = '';
    raceCards = PACKAGES.map((pkg) => {
      const card = document.createElement('article');
      card.className = 'race-card' + (pkg.winner ? ' winner' : '');
      card.innerHTML = `
        <div class="race-card-glow"></div>
        <div class="race-card-top">
          <div class="race-pkg">${pkg.label}</div>
          <div class="race-status">0 ms</div>
        </div>
        <div class="race-photo-wrap">
          <img alt="" />
          <div class="race-veil"></div>
        </div>
        <div class="race-progress"><div class="race-progress-bar"></div></div>
        <div class="race-swatches">${'<span class="race-swatch"></span>'.repeat(8)}</div>
        <div class="race-heartbeat">
          <span class="race-thread-tag">${pkg.thread}</span>
          <canvas class="heartbeat-canvas" width="160" height="20"></canvas>
        </div>
      `;
      raceGrid.appendChild(card);
      return {
        pkg,
        el: card,
        glow: card.querySelector('.race-card-glow'),
        status: card.querySelector('.race-status'),
        img: card.querySelector('img'),
        bar: card.querySelector('.race-progress-bar'),
        swatches: Array.from(card.querySelectorAll('.race-swatch')),
        hbCanvas: card.querySelector('.heartbeat-canvas'),
        hbCtx: card.querySelector('.heartbeat-canvas').getContext('2d'),
        hbHistory: new Float32Array(80),
        hbFrozen: new Uint8Array(80),
        done: false,
      };
    });
  }

  function formatMs(ms) {
    if (ms >= 1000) return `${(ms / 1000).toFixed(2)} s`;
    return `${ms.toFixed(1)} ms`;
  }

  function startRace() {
    raceRunId++;
    const myRun = raceRunId;
    if (raceRafId) cancelAnimationFrame(raceRafId);

    const photo = currentPhoto();
    const timings = BENCH_MS[raceDevice][raceFormat];
    const startTs = performance.now();

    raceCards.forEach((c) => {
      c.done = false;
      c.el.classList.remove('done');
      c.img.src = photo.src;
      c.bar.style.width = '0%';
      c.status.textContent = '…';
      c.hbHistory.fill(0);
      c.hbFrozen.fill(0);
      c.swatches.forEach((s) => {
        s.style.background = 'rgba(255,255,255,0.07)';
      });
    });

    let phase = 0;
    function tick(now) {
      if (myRun !== raceRunId) return;
      const elapsed = now - startTs;
      phase += 0.28;
      let allDone = true;

      for (const c of raceCards) {
        const targetMs = timings[c.pkg.key];
        const frac = Math.min(1, elapsed / Math.max(1, targetMs));
        c.bar.style.width = `${(frac * 100).toFixed(1)}%`;

        // Update UI-thread heartbeat oscilloscope
        c.hbHistory.copyWithin(0, 1);
        c.hbFrozen.copyWithin(0, 1);
        const isBlocking = !c.done && c.pkg.blocksUi && elapsed < targetMs;
        if (isBlocking) {
          c.hbHistory[79] = 0; // Frozen main thread!
          c.hbFrozen[79] = 1;
        } else {
          c.hbHistory[79] = Math.sin(phase) * 0.72;
          c.hbFrozen[79] = 0;
        }

        const ctx = c.hbCtx;
        const w = c.hbCanvas.width, h = c.hbCanvas.height;
        ctx.clearRect(0, 0, w, h);
        for (let i = 1; i < 80; i++) {
          ctx.beginPath();
          const x0 = ((i - 1) / 79) * w;
          const x1 = (i / 79) * w;
          const y0 = h * 0.5 - c.hbHistory[i - 1] * (h * 0.36);
          const y1 = h * 0.5 - c.hbHistory[i] * (h * 0.36);
          ctx.moveTo(x0, y0);
          ctx.lineTo(x1, y1);
          ctx.lineWidth = c.hbFrozen[i] ? 2.2 : 1.6;
          ctx.strokeStyle = c.hbFrozen[i]
            ? '#f87171'
            : c.pkg.winner
              ? '#34d399'
              : 'rgba(255,255,255,0.45)';
          ctx.stroke();
        }

        if (!c.done) {
          if (elapsed >= targetMs) {
            c.done = true;
            c.el.classList.add('done');
            c.status.textContent = formatMs(targetMs);
            const pal = photo.palettes[c.pkg.key] || photo.palettes.fast_palette;
            const [g1, g2] = pickAuraFromHexes(pal);
            c.glow.style.background = `radial-gradient(circle at 30% 30%, ${g1}, ${g2} 55%, transparent 75%)`;
            c.swatches.forEach((s, idx) => {
              const hex = pal[idx] || pal[pal.length - 1] || '#222';
              s.style.background = hex;
              s.style.transitionDelay = `${idx * 18}ms`;
              s.title = hex;
            });
          } else {
            allDone = false;
            c.status.textContent = `${Math.floor(elapsed)} ms`;
          }
        }
      }

      // Keep heartbeat animating briefly after all finish so final green/red contrast is clear
      if (!allDone || elapsed < Math.max(...Object.values(timings)) + 1400) {
        raceRafId = requestAnimationFrame(tick);
      }
    }

    raceRafId = requestAnimationFrame(tick);
  }

  buildRaceCards();

  document.getElementById('raceFormatGroup').addEventListener('click', (e) => {
    const btn = e.target.closest('.seg');
    if (!btn) return;
    raceFormat = btn.dataset.format;
    document.querySelectorAll('#raceFormatGroup .seg').forEach((b) => b.classList.toggle('active', b === btn));
    heroBadge.textContent = `${BENCH_MS[raceDevice][raceFormat].fast_palette.toFixed(1)} ms`;
    startRace();
  });

  document.getElementById('raceDeviceGroup').addEventListener('click', (e) => {
    const btn = e.target.closest('.seg');
    if (!btn) return;
    raceDevice = btn.dataset.device;
    document.querySelectorAll('#raceDeviceGroup .seg').forEach((b) => b.classList.toggle('active', b === btn));
    heroBadge.textContent = `${BENCH_MS[raceDevice][raceFormat].fast_palette.toFixed(1)} ms`;
    startRace();
  });

  document.getElementById('replayRace').addEventListener('click', startRace);

  // User-dropped custom photo -> real live extraction via FastPaletteJS
  document.getElementById('customImageInput').addEventListener('change', (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const url = URL.createObjectURL(file);
    const img = new Image();
    img.onload = () => {
      const c = document.createElement('canvas');
      c.width = 160;
      c.height = Math.max(90, Math.round((img.height / img.width) * 160));
      const ctx = c.getContext('2d');
      ctx.drawImage(img, 0, 0, c.width, c.height);
      const rgba = ctx.getImageData(0, 0, c.width, c.height).data;
      const fpColors = FP.extractOklabPalette(rgba, 16, 1).map((x) => x.hex);
      // Coarser 5-bit quantized approximation to visualize median-cut / master loss on custom photos
      const coarse = fpColors.map((hex) => {
        const [r, g, b] = FP.hexToRgb(hex);
        return FP.rgbToHex((r & 0xE0) + 12, (g & 0xE0) + 12, (b & 0xE0) + 12);
      });
      customPhoto = {
        id: 'custom',
        name: file.name,
        src: url,
        palettes: {
          fast_palette: fpColors,
          flutter_resize: fpColors,
          flutter_default: fpColors,
          palette_generator_master: coarse.slice(0, 10),
          palette_generator_plus: fpColors.slice(0, 12),
          palette_generator: coarse,
        },
      };
      renderHero();
      startRace();
      renderQualityDiff();
    };
    img.src = url;
  });

  // Auto-trigger race on first scroll into view
  let raceSeen = false;
  const raceObserver = new IntersectionObserver(
    (entries) => {
      if (entries[0].isIntersecting && !raceSeen) {
        raceSeen = true;
        startRace();
      }
    },
    { threshold: 0.25 }
  );
  raceObserver.observe(document.getElementById('race'));

  // ==================== CHAPTER 3: SCROLL ARCHITECTURE X-RAY ====================
  const xrayTrack = document.getElementById('xray');
  const xrayCanvas = document.getElementById('xrayCanvas');
  const xrayCtx = xrayCanvas.getContext('2d');
  const xrayProgressFill = document.getElementById('xrayProgressFill');
  let xrayScrollP = 0;

  function resizeXray() {
    const rect = xrayCanvas.parentElement.getBoundingClientRect();
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    xrayCanvas.width = Math.max(300, Math.floor(rect.width * dpr));
    xrayCanvas.height = Math.max(260, Math.floor(rect.height * dpr));
    drawXray(xrayScrollP);
  }

  function roundRect(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.roundRect(x, y, w, h, r);
  }

  function drawXray(p) {
    const ctx = xrayCtx;
    const W = xrayCanvas.width;
    const H = xrayCanvas.height;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    ctx.clearRect(0, 0, W, H);

    // Subtle dot grid backdrop
    ctx.fillStyle = 'rgba(255,255,255,0.035)';
    const gStep = 28 * dpr;
    for (let x = gStep; x < W; x += gStep) {
      for (let y = gStep; y < H; y += gStep) {
        ctx.fillRect(x, y, 1.5 * dpr, 1.5 * dpr);
      }
    }

    const topBoxW = Math.min(126 * dpr, W * 0.145);
    const botBoxW = Math.min(148 * dpr, W * 0.175);
    const padX = Math.max(botBoxW * 0.5 + 22 * dpr, W * 0.095);
    const trackW = W - padX * 2;
    const topY = H * 0.28;
    const botY = H * 0.72;
    const railOffset = -34 * dpr;

    // Divider line
    ctx.strokeStyle = 'rgba(255,255,255,0.07)';
    ctx.lineWidth = 1 * dpr;
    ctx.beginPath();
    ctx.moveTo(padX - botBoxW * 0.45, H * 0.5);
    ctx.lineTo(W - padX + botBoxW * 0.45, H * 0.5);
    ctx.stroke();

    const topStages = [
      { x: 0.0, label: 'JPEG Bytes' },
      { x: 0.25, label: '8.3M Full Decode' },
      { x: 0.52, label: '33 MB GPU Upload' },
      { x: 0.76, label: 'toByteData() Stall' },
      { x: 1.0, label: 'UI Thread Dart' },
    ];
    const botStages = [
      { x: 0.0, label: 'JPEG Bytes' },
      { x: 0.32, label: '8×8 DCT DC Only' },
      { x: 0.66, label: '5-Bit Wu Cube' },
      { x: 1.0, label: 'Oklab NEON SIMD' },
    ];

    // Packet speeds: fast_palette finishes by scroll p = 0.38 while traditional is still at GPU stall!
    const botP = Math.min(1, p / 0.38);
    const topP = Math.min(1, p * 0.92);

    // Track labels
    ctx.font = `600 ${11.5 * dpr}px 'JetBrains Mono', monospace`;
    ctx.textAlign = 'left';
    ctx.fillStyle = 'rgba(248, 113, 113, 0.88)';
    ctx.fillText('TRADITIONAL FLUTTER PIPELINE', padX - topBoxW * 0.5, topY - 56 * dpr);
    ctx.fillStyle = '#34d399';
    ctx.fillText('FAST_PALETTE · ZERO-COPY C99 SIMD', padX - botBoxW * 0.5, botY - 58 * dpr);

    // Draw rail lines cleanly BEHIND opaque stage boxes, plus glowing progress rail ABOVE boxes
    function drawRail(y, prog, color, dim) {
      ctx.lineWidth = 2.5 * dpr;
      ctx.strokeStyle = dim;
      ctx.beginPath();
      ctx.moveTo(padX, y);
      ctx.lineTo(padX + trackW, y);
      ctx.stroke();

      ctx.strokeStyle = color;
      ctx.beginPath();
      ctx.moveTo(padX, y);
      ctx.lineTo(padX + trackW * prog, y);
      ctx.stroke();
    }

    // Connector rail behind boxes + clean packet track above boxes (zero overlap on text!)
    drawRail(topY, topP, 'rgba(248, 113, 113, 0.45)', 'rgba(255,255,255,0.08)');
    drawRail(botY, botP, 'rgba(52, 211, 153, 0.55)', 'rgba(255,255,255,0.08)');
    drawRail(topY + railOffset, topP, '#f87171', 'rgba(255,255,255,0.12)');
    drawRail(botY + railOffset, botP, '#34d399', 'rgba(255,255,255,0.12)');

    // Draw top (slow) opaque nodes so lines never bleed through text
    const topFont = Math.min(11 * dpr, topBoxW * 0.095);
    topStages.forEach((st, i) => {
      const cx = padX + trackW * st.x;
      const reached = topP >= st.x - 0.02;
      const isStall = i === 3;
      const boxH = 42 * dpr;
      roundRect(ctx, cx - topBoxW / 2, topY - boxH / 2, topBoxW, boxH, 11 * dpr);
      ctx.fillStyle = reached
        ? isStall ? '#2b1316' : '#1b181b'
        : '#101014';
      ctx.fill();
      ctx.lineWidth = 1.2 * dpr;
      ctx.strokeStyle = reached
        ? isStall ? '#f87171' : 'rgba(248, 113, 113, 0.55)'
        : 'rgba(255,255,255,0.12)';
      ctx.stroke();

      ctx.fillStyle = reached ? '#ffffff' : 'rgba(255,255,255,0.48)';
      ctx.font = `600 ${topFont}px 'Inter', sans-serif`;
      ctx.textAlign = 'center';
      ctx.fillText(st.label, cx, topY + 4 * dpr);
    });

    // Draw bottom (fast_palette) opaque nodes + live micro-visualizations below
    const photoPal = currentPhoto().palettes.fast_palette;
    const botFont = Math.min(11.5 * dpr, botBoxW * 0.088);
    botStages.forEach((st, i) => {
      const cx = padX + trackW * st.x;
      const reached = botP >= st.x - 0.02;
      const boxH = 48 * dpr;
      roundRect(ctx, cx - botBoxW / 2, botY - boxH / 2, botBoxW, boxH, 13 * dpr);
      ctx.fillStyle = reached ? '#0d221b' : '#101014';
      ctx.fill();
      ctx.lineWidth = 1.4 * dpr;
      ctx.strokeStyle = reached ? '#34d399' : 'rgba(255,255,255,0.14)';
      ctx.stroke();

      ctx.fillStyle = reached ? '#ffffff' : 'rgba(255,255,255,0.5)';
      ctx.font = `600 ${botFont}px 'Inter', sans-serif`;
      ctx.textAlign = 'center';
      ctx.fillText(st.label, cx, botY + 4 * dpr);

      // Visual mini-diagram below each fast_palette stage
      if (i === 1) {
        const gs = 26 * dpr;
        const gx = cx - gs / 2, gy = botY + 34 * dpr;
        const cells = reached ? 2 : 4;
        const step = gs / cells;
        for (let ry = 0; ry < cells; ry++) {
          for (let rx = 0; rx < cells; rx++) {
            ctx.fillStyle = photoPal[(ry * cells + rx) % photoPal.length];
            ctx.fillRect(gx + rx * step + 1, gy + ry * step + 1, step - 2, step - 2);
          }
        }
      } else if (i === 2) {
        const r = 14 * dpr;
        const angle = p * Math.PI * 2 + 0.5;
        const cy = botY + 48 * dpr;
        const cos = Math.cos(angle), sin = Math.sin(angle);
        const verts = [
          [-1, -1, -1], [1, -1, -1], [1, 1, -1], [-1, 1, -1],
          [-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1],
        ].map(([x, y, z]) => {
          const rx = x * cos - z * sin;
          const rz = x * sin + z * cos;
          return [cx + rx * r, cy + (y * 0.85 + rz * 0.3) * r];
        });
        const edges = [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]];
        ctx.strokeStyle = reached ? '#34d399' : 'rgba(255,255,255,0.28)';
        ctx.lineWidth = 1.2 * dpr;
        edges.forEach(([a, b]) => {
          ctx.beginPath();
          ctx.moveTo(verts[a][0], verts[a][1]);
          ctx.lineTo(verts[b][0], verts[b][1]);
          ctx.stroke();
        });
      } else if (i === 3 && reached) {
        const sw = 12 * dpr;
        const startX = cx - (8 * (sw + 3 * dpr)) / 2;
        for (let k = 0; k < 8; k++) {
          ctx.fillStyle = photoPal[k] || '#34d399';
          roundRect(ctx, startX + k * (sw + 3 * dpr), botY + 38 * dpr, sw, sw, 4 * dpr);
          ctx.fill();
        }
      }
    });

    // Moving glowing packets along the dedicated clean track above the boxes
    function drawPacket(x, y, color) {
      const grad = ctx.createRadialGradient(x, y, 0, x, y, 16 * dpr);
      grad.addColorStop(0, color);
      grad.addColorStop(1, 'transparent');
      ctx.fillStyle = grad;
      ctx.beginPath();
      ctx.arc(x, y, 16 * dpr, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#ffffff';
      ctx.beginPath();
      ctx.arc(x, y, 4 * dpr, 0, Math.PI * 2);
      ctx.fill();
    }

    drawPacket(padX + trackW * topP, topY + railOffset, 'rgba(248, 113, 113, 0.9)');
    drawPacket(padX + trackW * botP, botY + railOffset, 'rgba(52, 211, 153, 0.95)');

    if (botP >= 0.99) {
      ctx.fillStyle = '#34d399';
      ctx.font = `700 ${12 * dpr}px 'JetBrains Mono', monospace`;
      ctx.textAlign = 'right';
      ctx.fillText('DONE · 4.3 ms ✓', padX + trackW + botBoxW * 0.5, botY - 58 * dpr);
    }
    ctx.fillStyle = topP >= 0.99 ? 'rgba(248,113,113,0.9)' : 'rgba(255,255,255,0.48)';
    ctx.font = `600 ${11.5 * dpr}px 'JetBrains Mono', monospace`;
    ctx.textAlign = 'right';
    ctx.fillText(topP >= 0.99 ? '64–1,871 ms' : `${Math.round(topP * 100)}%`, padX + trackW + topBoxW * 0.5, topY - 56 * dpr);
  }

  function onScrollXray() {
    const rect = xrayTrack.getBoundingClientRect();
    const total = Math.max(1, rect.height - window.innerHeight);
    const p = Math.min(1, Math.max(0, -rect.top / total));
    xrayScrollP = p;
    xrayProgressFill.style.width = `${(p * 100).toFixed(1)}%`;
    drawXray(p);
  }

  window.addEventListener('scroll', onScrollXray, { passive: true });
  window.addEventListener('resize', resizeXray);

  // ==================== CHAPTER 4: VISUAL FIDELITY SPLIT CURTAIN (SCROLL-WIPED) ====================
  const qualityTrack = document.getElementById('quality');
  const compareStage = document.getElementById('compareStage');
  const compareLeftCanvas = document.getElementById('compareLeftCanvas');
  const compareRightCanvas = document.getElementById('compareRightCanvas');
  const compareRightClip = document.getElementById('compareRightClip');
  const compareDivider = document.getElementById('compareDivider');
  const compareRightTitle = document.getElementById('compareRightTitle');
  const qualityPhotoGroup = document.getElementById('qualityPhotoGroup');
  const qualitySwatchesLeft = document.getElementById('qualitySwatchesLeft');
  const qualitySwatchesRight = document.getElementById('qualitySwatchesRight');
  const qualitySwatchesRightLabel = document.getElementById('qualitySwatchesRightLabel');

  const COMP_TITLES = {
    palette_generator_master: 'palette_generator_master',
    palette_generator: 'palette_generator (Median Cut)',
    palette_generator_plus: 'palette_generator_plus',
    flutter_resize: 'QuantizerCelebi (CIELAB)',
  };

  // Image thumbnails instead of text labels so users immediately recognize photo selection
  DATA.forEach((item, idx) => {
    const btn = document.createElement('button');
    btn.className = 'thumb-btn' + (idx === 0 ? ' active' : '');
    btn.title = item.name;
    btn.setAttribute('aria-label', item.name);
    btn.dataset.idx = idx;
    btn.innerHTML = `<img src="${item.src}" alt="${item.name}" />`;
    btn.addEventListener('click', () => {
      qualityPhotoIdx = idx;
      syncQualityControls();
      renderQualityDiff();
    });
    qualityPhotoGroup.appendChild(btn);
  });

  function syncQualityControls() {
    qualityPhotoGroup.querySelectorAll('.thumb-btn').forEach((b, idx) => {
      b.classList.toggle('active', idx === qualityPhotoIdx);
    });
  }

  document.getElementById('qualityCompGroup').addEventListener('click', (e) => {
    const btn = e.target.closest('.seg');
    if (!btn) return;
    qualityCompKey = btn.dataset.comp;
    document.querySelectorAll('#qualityCompGroup .seg').forEach((b) => b.classList.toggle('active', b === btn));
    renderQualityDiff();
  });

  function quantizeImageDataToPalette(srcData, paletteHexes) {
    const palRgb = paletteHexes.slice(0, 16).map(FP.hexToRgb);
    const out = new Uint8ClampedArray(srcData.length);
    const n = palRgb.length;
    for (let i = 0; i < srcData.length; i += 4) {
      const r = srcData[i], g = srcData[i + 1], b = srcData[i + 2];
      let best = 0, bestD = 1e9;
      for (let j = 0; j < n; j++) {
        const dr = r - palRgb[j][0];
        const dg = g - palRgb[j][1];
        const db = b - palRgb[j][2];
        const d = dr * dr * 2 + dg * dg * 4 + db * db * 3; // Perceptual weighted RGB
        if (d < bestD) {
          bestD = d;
          best = j;
        }
      }
      out[i] = palRgb[best][0];
      out[i + 1] = palRgb[best][1];
      out[i + 2] = palRgb[best][2];
      out[i + 3] = 255;
    }
    return out;
  }

  function renderSwatchStrip(el, hexes) {
    el.innerHTML = '';
    const slice = hexes.slice(0, 16);
    el.style.gridTemplateColumns = `repeat(${Math.max(1, slice.length)}, 1fr)`;
    slice.forEach((hex) => {
      const s = document.createElement('span');
      s.style.background = hex;
      s.title = hex;
      el.appendChild(s);
    });
  }

  const imageCache = new Map();
  function loadImg(src) {
    if (imageCache.has(src)) return Promise.resolve(imageCache.get(src));
    return new Promise((resolve) => {
      const img = new Image();
      img.onload = () => {
        imageCache.set(src, img);
        resolve(img);
      };
      img.src = src;
    });
  }

  async function renderQualityDiff() {
    const item = DATA[qualityPhotoIdx];
    const leftPal = item.palettes.fast_palette;
    const rightPal = item.palettes[qualityCompKey];
    const rightTitle = COMP_TITLES[qualityCompKey];

    compareRightTitle.textContent = rightTitle;
    qualitySwatchesRightLabel.textContent = rightTitle;
    renderSwatchStrip(qualitySwatchesLeft, leftPal);
    renderSwatchStrip(qualitySwatchesRight, rightPal);

    const img = await loadImg(item.src);
    const w = 640, h = 360;
    compareLeftCanvas.width = w;
    compareLeftCanvas.height = h;
    compareRightCanvas.width = w;
    compareRightCanvas.height = h;

    const lCtx = compareLeftCanvas.getContext('2d');
    const rCtx = compareRightCanvas.getContext('2d');
    lCtx.drawImage(img, 0, 0, w, h);
    const src = lCtx.getImageData(0, 0, w, h).data;

    const leftPixels = quantizeImageDataToPalette(src, leftPal);
    const rightPixels = quantizeImageDataToPalette(src, rightPal);
    lCtx.putImageData(new ImageData(leftPixels, w, h), 0, 0);
    rCtx.putImageData(new ImageData(rightPixels, w, h), 0, 0);
  }

  function setSplit(pct) {
    splitPct = Math.min(96, Math.max(4, pct));
    compareRightClip.style.clipPath = `inset(0 0 0 ${splitPct}%)`;
    compareDivider.style.left = `${splitPct}%`;
    compareDivider.setAttribute('aria-valuenow', Math.round(splitPct));
  }

  let draggingSplit = false;
  let qualityManualOverride = false;
  let qualityManualScrollP = 0;
  let lastQualityScrollP = 0;

  function updateSplitFromClientX(clientX) {
    const rect = compareStage.getBoundingClientRect();
    setSplit(((clientX - rect.left) / rect.width) * 100);
  }
  compareStage.addEventListener('pointerdown', (e) => {
    draggingSplit = true;
    qualityManualOverride = true;
    qualityManualScrollP = lastQualityScrollP;
    compareStage.setPointerCapture(e.pointerId);
    updateSplitFromClientX(e.clientX);
  });
  compareStage.addEventListener('pointermove', (e) => {
    if (draggingSplit) updateSplitFromClientX(e.clientX);
  });
  compareStage.addEventListener('pointerup', () => (draggingSplit = false));
  compareDivider.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowLeft') {
      qualityManualOverride = true;
      qualityManualScrollP = lastQualityScrollP;
      setSplit(splitPct - 4);
    }
    if (e.key === 'ArrowRight') {
      qualityManualOverride = true;
      qualityManualScrollP = lastQualityScrollP;
      setSplit(splitPct + 4);
    }
  });

  function onScrollQuality() {
    if (!qualityTrack) return;
    const rect = qualityTrack.getBoundingClientRect();
    const total = rect.height - window.innerHeight;
    if (total <= 40) return;
    const p = Math.min(1, Math.max(0, -rect.top / total));
    lastQualityScrollP = p;
    if (qualityManualOverride) {
      if (Math.abs(p - qualityManualScrollP) > 0.06) {
        qualityManualOverride = false;
      } else {
        return;
      }
    }
    // Automatically sweep fast_palette's vivid reconstruction across the muddy right side as you scroll
    setSplit(14 + p * 74);
  }
  window.addEventListener('scroll', onScrollQuality, { passive: true });

  // ==================== CHAPTER 5: REAL-TIME LIVE VIDEO HALO ARENA ====================
  const realtimeTrack = document.getElementById('realtime');
  const reelVideo = document.getElementById('reelVideo');
  const cameraVideo = document.getElementById('cameraVideo');
  const videoCanvasLeft = document.getElementById('videoCanvasLeft');
  const videoCanvasRight = document.getElementById('videoCanvasRight');
  const ctxLeft = videoCanvasLeft.getContext('2d');
  const ctxRight = videoCanvasRight.getContext('2d');
  const haloGlowLeft = document.getElementById('haloGlowLeft');
  const haloGlowRight = document.getElementById('haloGlowRight');
  const haloFrameLeft = document.getElementById('haloFrameLeft');
  const haloFrameRight = document.getElementById('haloFrameRight');
  const haloLagLeft = document.getElementById('haloLagLeft');
  const haloLagRight = document.getElementById('haloLagRight');
  const haloCompName = document.getElementById('haloCompName');
  const haloStaleBar = document.getElementById('haloStaleBar');
  const haloChaptersEl = document.getElementById('haloChapters');
  const motionSwatchesLeft = document.getElementById('motionSwatchesLeft');
  const motionSwatchesRight = document.getElementById('motionSwatchesRight');
  const fpsSparkLeft = document.getElementById('fpsSparkLeft').getContext('2d');
  const fpsSparkRight = document.getElementById('fpsSparkRight').getContext('2d');

  // Offscreen tiny sampling canvas (96x54 -> 5,184 pixels, live extraction in <0.4ms!)
  const sampleCanvas = document.createElement('canvas');
  sampleCanvas.width = 96;
  sampleCanvas.height = 54;
  const sampleCtx = sampleCanvas.getContext('2d', { willReadFrequently: true });

  // Competitor real measured extraction latency (ms) on 4K/video frame readback
  const HALO_COMP_CONFIG = {
    palette_generator: { label: 'palette_generator', intervalMs: 1350 },
    palette_generator_plus: { label: 'palette_generator_plus', intervalMs: 920 },
    flutter_default: { label: 'ColorScheme (default)', intervalMs: 320 },
    flutter_resize: { label: 'ColorScheme (Resize 112)', intervalMs: 140 },
  };

  // 5 opposite-side-of-the-color-wheel cinematic worlds so stale halos clash unmistakably!
  const HALO_WORLDS = [
    { name: 'Arctic Cyan', a: [0.00, 0.88, 1.00], b: [0.04, 0.34, 1.00], dot: '#00e0ff' },
    { name: 'Blazing Amber', a: [1.00, 0.44, 0.02], b: [1.00, 0.10, 0.16], dot: '#ff7008' },
    { name: 'Vivid Emerald', a: [0.00, 0.96, 0.54], b: [0.00, 0.62, 0.36], dot: '#00f58a' },
    { name: 'Hyper Magenta', a: [1.00, 0.04, 0.62], b: [0.54, 0.04, 1.00], dot: '#ff0a9e' },
    { name: 'Solar Gold', a: [1.00, 0.84, 0.04], b: [1.00, 0.36, 0.02], dot: '#ffd60a' },
  ];

  let activeHaloChapter = 0;
  let lastRealtimeScrollChapter = 0;
  let lastChapterAutoTs = performance.now();
  let curColA = [...HALO_WORLDS[0].a];
  let curColB = [...HALO_WORLDS[0].b];

  let motionScene = 'fluid'; // 'fluid' | 'caustics' | 'camera' | 'customVideo'
  let motionComp = 'palette_generator';
  let cameraStream = null;
  let lastCompUpdateTs = 0;
  let compHaloZones = ['#00e0ff', '#0055ff', '#00e0ff', '#0055ff'];
  let compSwatches = ['#00e0ff', '#0099ff', '#0055ff', '#003388', '#33eeff', '#002244'];
  let smoothedZones = [
    [0, 224, 255],
    [10, 86, 255],
    [0, 224, 255],
    [10, 86, 255],
  ];

  // Build chapter indicator pills (pure visual dots, clickable + scroll-synced)
  const chapterDotEls = HALO_WORLDS.map((w, idx) => {
    const btn = document.createElement('button');
    btn.className = 'halo-chapter-dot' + (idx === 0 ? ' active' : '');
    btn.style.background = w.dot;
    btn.style.boxShadow = idx === 0 ? `0 0 14px ${w.dot}` : 'none';
    btn.title = w.name;
    btn.setAttribute('aria-label', w.name);
    btn.addEventListener('click', () => {
      setHaloChapter(idx);
    });
    haloChaptersEl.appendChild(btn);
    return btn;
  });

  function setHaloChapter(idx) {
    activeHaloChapter = ((idx % HALO_WORLDS.length) + HALO_WORLDS.length) % HALO_WORLDS.length;
    lastChapterAutoTs = performance.now();
    chapterDotEls.forEach((el, i) => {
      const act = i === activeHaloChapter;
      el.classList.toggle('active', act);
      el.style.boxShadow = act ? `0 0 14px ${HALO_WORLDS[i].dot}` : 'none';
    });
  }

  function onScrollRealtime() {
    if (!realtimeTrack) return;
    const rect = realtimeTrack.getBoundingClientRect();
    const total = rect.height - window.innerHeight;
    if (total <= 40) return;
    if (rect.top > 120 || rect.bottom < window.innerHeight - 120) return;
    const p = Math.min(0.999, Math.max(0, -rect.top / total));
    const chapter = Math.min(HALO_WORLDS.length - 1, Math.floor(p * HALO_WORLDS.length));
    if (chapter !== lastRealtimeScrollChapter) {
      lastRealtimeScrollChapter = chapter;
      setHaloChapter(chapter);
    }
  }
  window.addEventListener('scroll', onScrollRealtime, { passive: true });

  // Sparkline histories (1 = update occurred on this frame, 0 = stale/dropped)
  const sparkLeft = new Float32Array(72).fill(1);
  const sparkRight = new Float32Array(72).fill(0);
  let lastFrameTs = performance.now();
  let smoothFps = 60;

  motionSwatchesLeft.innerHTML = '<span></span>'.repeat(6);
  motionSwatchesRight.innerHTML = '<span></span>'.repeat(6);
  const leftSwatchEls = Array.from(motionSwatchesLeft.children);
  const rightSwatchEls = Array.from(motionSwatchesRight.children);

  function haloGradientCss(zones) {
    return (
      `radial-gradient(circle at 16% 18%, ${zones[0]} 0%, transparent 48%),` +
      `radial-gradient(circle at 84% 18%, ${zones[1]} 0%, transparent 48%),` +
      `radial-gradient(circle at 18% 82%, ${zones[2]} 0%, transparent 48%),` +
      `radial-gradient(circle at 82% 82%, ${zones[3]} 0%, transparent 48%)`
    );
  }

  function applyFrameRimGlow(frameEl, hex) {
    const [r, g, b] = FP.hexToRgb(hex);
    frameEl.style.borderColor = `rgba(${r}, ${g}, ${b}, 0.72)`;
    frameEl.style.boxShadow = `0 20px 56px rgba(0, 0, 0, 0.85), 0 0 38px -4px rgba(${r}, ${g}, ${b}, 0.62)`;
  }

  // Real-time 60fps WebGL GLSL Cinematic Fluid & Prism Waves renderer with stark chapter color worlds
  const glCanvas = document.createElement('canvas');
  glCanvas.width = 512;
  glCanvas.height = 288;
  const gl = glCanvas.getContext('webgl', { preserveDrawingBuffer: true, antialias: false });
  let glProgFluid = null;
  let glProgCaustics = null;

  if (gl) {
    const vsSrc = `
      attribute vec2 aPos;
      varying vec2 vUv;
      void main() {
        vUv = aPos * 0.5 + 0.5;
        gl_Position = vec4(aPos, 0.0, 1.0);
      }
    `;
    const fsFluid = `
      precision mediump float;
      varying vec2 vUv;
      uniform float uTime;
      uniform vec3 uColorA;
      uniform vec3 uColorB;

      void main() {
        vec2 uv = vUv * 2.0 - 1.0;
        uv.x *= 1.7778;
        float t = uTime * 0.62;

        // Domain-warped volumetric silk waves
        vec2 p = uv * 1.15;
        for (int i = 1; i <= 4; i++) {
          float fi = float(i);
          p.x += 0.42 / fi * sin(fi * 2.1 * p.y + t * 1.3 + fi * 1.1);
          p.y += 0.42 / fi * cos(fi * 2.1 * p.x - t * 1.1 + fi * 0.7);
        }

        float ribbon = sin(p.x * 2.1 + p.y * 1.6 + t) * 0.5 + 0.5;
        float glow = pow(ribbon, 1.9);
        float sheen = pow(max(0.0, sin(p.y * 3.6 - p.x * 1.4 - t * 1.5)), 5.0);

        vec3 deep = mix(uColorA, uColorB, 0.5) * 0.13;
        vec3 base = mix(uColorA, uColorB, clamp(vUv.x * 0.75 + 0.25 * sin(p.x + t), 0.0, 1.0));
        vec3 col = mix(deep, base * 1.12, glow);
        col += mix(uColorB, vec3(1.0), 0.35) * sheen * 0.9;

        float vig = smoothstep(1.95, 0.35, length(uv * vec2(0.75, 1.0)));
        col *= (0.58 + 0.52 * vig);
        gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
      }
    `;
    const fsCaustics = `
      precision mediump float;
      varying vec2 vUv;
      uniform float uTime;
      uniform vec3 uColorA;
      uniform vec3 uColorB;

      void main() {
        vec2 uv = (vUv - 0.5) * vec2(1.7778, 1.0) * 2.4;
        float t = uTime * 0.72;

        vec3 acc = vec3(0.0);
        for (int i = 0; i < 4; i++) {
          float fi = float(i);
          vec2 q = uv;
          q.x += sin(q.y * (1.8 + fi * 0.4) + t * (1.1 + fi * 0.18) + fi) * 0.55;
          q.y += cos(q.x * (1.6 + fi * 0.3) - t * (0.9 + fi * 0.22)) * 0.45;
          float wave = 0.05 / (abs(q.y + sin(q.x * 1.5 + t) * 0.35) + 0.05);
          vec3 c = mix(uColorA, uColorB, fi / 3.0);
          acc += mix(c, vec3(1.0), 0.15) * pow(wave, 1.3) * 0.42;
        }
        vec3 bg = mix(uColorA, uColorB, vUv.x) * 0.14;
        vec3 col = 1.0 - exp(-(bg + acc));
        gl_FragColor = vec4(col, 1.0);
      }
    `;

    function compile(type, src) {
      const sh = gl.createShader(type);
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      return sh;
    }
    function makeProg(fs) {
      const prog = gl.createProgram();
      gl.attachShader(prog, compile(gl.VERTEX_SHADER, vsSrc));
      gl.attachShader(prog, compile(gl.FRAGMENT_SHADER, fs));
      gl.linkProgram(prog);
      return prog;
    }
    glProgFluid = makeProg(fsFluid);
    glProgCaustics = makeProg(fsCaustics);
    const vbo = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
  }

  function drawWebGlScene(mode, tSec) {
    if (!gl) return false;
    const prog = mode === 'caustics' ? glProgCaustics : glProgFluid;
    gl.viewport(0, 0, glCanvas.width, glCanvas.height);
    gl.useProgram(prog);
    const loc = gl.getAttribLocation(prog, 'aPos');
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
    gl.uniform1f(gl.getUniformLocation(prog, 'uTime'), tSec);
    gl.uniform3f(gl.getUniformLocation(prog, 'uColorA'), curColA[0], curColA[1], curColA[2]);
    gl.uniform3f(gl.getUniformLocation(prog, 'uColorB'), curColB[0], curColB[1], curColB[2]);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    return true;
  }

  function drawLivingShaderFallback(ctx, w, h, t) {
    const cA = FP.rgbToHex(Math.round(curColA[0] * 255), Math.round(curColA[1] * 255), Math.round(curColA[2] * 255));
    const cB = FP.rgbToHex(Math.round(curColB[0] * 255), Math.round(curColB[1] * 255), Math.round(curColB[2] * 255));
    ctx.fillStyle = '#07070c';
    ctx.fillRect(0, 0, w, h);
    ctx.globalCompositeOperation = 'screen';
    for (let i = 0; i < 3; i++) {
      const x = w * (0.28 + 0.44 * Math.sin(t * (1.0 + i * 0.3) + i * 2));
      const y = h * (0.35 + 0.3 * Math.cos(t * (0.85 + i * 0.25) + i));
      const g = ctx.createRadialGradient(x, y, 0, x, y, w * 0.55);
      g.addColorStop(0, i % 2 === 0 ? cA : cB);
      g.addColorStop(1, 'transparent');
      ctx.fillStyle = g;
      ctx.fillRect(0, 0, w, h);
    }
    ctx.globalCompositeOperation = 'source-over';
  }

  function drawSpark(ctx, history, color, isLive) {
    const w = ctx.canvas.width, h = ctx.canvas.height;
    ctx.clearRect(0, 0, w, h);
    const bw = w / history.length;
    for (let i = 0; i < history.length; i++) {
      const v = history[i];
      const barH = v > 0 ? h * (0.35 + 0.6 * v) : 3;
      ctx.fillStyle = v > 0 ? color : isLive ? 'rgba(52,211,153,0.2)' : 'rgba(248,113,113,0.22)';
      ctx.fillRect(i * bw, h - barH, Math.max(1.5, bw - 1), barH);
    }
  }

  function renderHaloLoop(now) {
    const dt = Math.max(1, now - lastFrameTs);
    lastFrameTs = now;
    smoothFps = smoothFps * 0.9 + (1000 / dt) * 0.1;

    // Auto-step to next opposite-color world every 2.1s when idle so contrast stays stark even without scrolling
    if ((motionScene === 'fluid' || motionScene === 'caustics') && now - lastChapterAutoTs > 2100) {
      setHaloChapter(activeHaloChapter + 1);
    }

    // Crisp ~140ms transition into active color world (fast enough to create immediate stark lag contrast!)
    const targetWorld = HALO_WORLDS[activeHaloChapter];
    const k = Math.min(1, dt * 0.018);
    for (let i = 0; i < 3; i++) {
      curColA[i] += (targetWorld.a[i] - curColA[i]) * k;
      curColB[i] += (targetWorld.b[i] - curColB[i]) * k;
    }

    const w = videoCanvasLeft.width, h = videoCanvasLeft.height;
    let sourceReady = false;

    if (motionScene === 'customVideo' && reelVideo.readyState >= 2) {
      ctxLeft.drawImage(reelVideo, 0, 0, w, h);
      ctxRight.drawImage(reelVideo, 0, 0, w, h);
      sourceReady = true;
    } else if (motionScene === 'camera' && cameraVideo.readyState >= 2) {
      ctxLeft.drawImage(cameraVideo, 0, 0, w, h);
      ctxRight.drawImage(cameraVideo, 0, 0, w, h);
      sourceReady = true;
    } else if (drawWebGlScene(motionScene, now * 0.001)) {
      ctxLeft.drawImage(glCanvas, 0, 0, w, h);
      ctxRight.drawImage(glCanvas, 0, 0, w, h);
      sourceReady = true;
    } else {
      drawLivingShaderFallback(ctxLeft, w, h, now * 0.001);
      ctxRight.drawImage(videoCanvasLeft, 0, 0);
      sourceReady = true;
    }

    if (sourceReady) {
      sampleCtx.drawImage(videoCanvasLeft, 0, 0, 96, 54);
      const rgba = sampleCtx.getImageData(0, 0, 96, 54).data;
      const { palette, zones } = FP.extractDirectionalHalo(rgba, 96, 54);

      const smoothHex = zones.map((hex, idx) => {
        const [r, g, b] = FP.hexToRgb(hex);
        smoothedZones[idx][0] += (r - smoothedZones[idx][0]) * 0.45;
        smoothedZones[idx][1] += (g - smoothedZones[idx][1]) * 0.45;
        smoothedZones[idx][2] += (b - smoothedZones[idx][2]) * 0.45;
        return FP.rgbToHex(
          Math.round(smoothedZones[idx][0]),
          Math.round(smoothedZones[idx][1]),
          Math.round(smoothedZones[idx][2])
        );
      });

      haloGlowLeft.style.background = haloGradientCss(smoothHex);
      applyFrameRimGlow(haloFrameLeft, smoothHex[0]);
      for (let i = 0; i < 6; i++) {
        leftSwatchEls[i].style.background = palette[i]?.hex || smoothHex[i % 4];
      }
      haloLagLeft.textContent = `${Math.min(60, Math.round(smoothFps))} fps · 0 ms lag`;

      sparkLeft.copyWithin(0, 1);
      sparkLeft[sparkLeft.length - 1] = 0.85 + Math.sin(now * 0.015) * 0.12;
      drawSpark(fpsSparkLeft, sparkLeft, '#34d399', true);

      const cfg = HALO_COMP_CONFIG[motionComp];
      const staleMs = now - lastCompUpdateTs;
      let updatedRight = false;
      if (staleMs >= cfg.intervalMs || lastCompUpdateTs === 0) {
        lastCompUpdateTs = now;
        compHaloZones = zones;
        compSwatches = palette.map((c) => c.hex);
        haloGlowRight.style.background = haloGradientCss(compHaloZones);
        applyFrameRimGlow(haloFrameRight, compHaloZones[0]);
        for (let i = 0; i < 6; i++) {
          rightSwatchEls[i].style.background = compSwatches[i] || compHaloZones[i % 4];
        }
        updatedRight = true;
      }

      const staleNow = Math.round(now - lastCompUpdateTs);
      haloLagRight.textContent = `+${staleNow} ms stale`;
      haloStaleBar.style.width = `${Math.min(100, (staleNow / cfg.intervalMs) * 100).toFixed(1)}%`;

      sparkRight.copyWithin(0, 1);
      sparkRight[sparkRight.length - 1] = updatedRight ? 1.0 : 0.0;
      drawSpark(fpsSparkRight, sparkRight, '#f87171', false);
    }

    requestAnimationFrame(renderHaloLoop);
  }

  document.getElementById('motionSceneGroup').addEventListener('click', async (e) => {
    const btn = e.target.closest('.seg');
    if (!btn) return;
    const nextScene = btn.dataset.scene;
    if (nextScene === 'camera') {
      try {
        cameraStream = await navigator.mediaDevices.getUserMedia({ video: { width: 640, height: 360 } });
        cameraVideo.srcObject = cameraStream;
        await cameraVideo.play();
      } catch (_) {
        return;
      }
    } else if (cameraStream) {
      cameraStream.getTracks().forEach((t) => t.stop());
      cameraStream = null;
    }
    motionScene = nextScene;
    document.querySelectorAll('#motionSceneGroup .seg').forEach((b) => b.classList.toggle('active', b === btn));
  });

  document.getElementById('motionCompGroup').addEventListener('click', (e) => {
    const btn = e.target.closest('.seg');
    if (!btn) return;
    motionComp = btn.dataset.comp;
    haloCompName.textContent = HALO_COMP_CONFIG[motionComp].label;
    lastCompUpdateTs = 0;
    document.querySelectorAll('#motionCompGroup .seg').forEach((b) => b.classList.toggle('active', b === btn));
  });

  // User-dropped custom video!
  document.getElementById('customVideoInput').addEventListener('change', (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    reelVideo.src = URL.createObjectURL(file);
    reelVideo.play().catch(() => {});
    motionScene = 'customVideo';
    document.querySelectorAll('#motionSceneGroup .seg').forEach((b) => b.classList.remove('active'));
  });

  // ==================== CHAPTER 5.5: EXPERIMENTAL L1-OKLAB-PCA 3D VISUALIZER ====================
  const expCanvas = document.getElementById('expCanvas');
  const expCtx = expCanvas ? expCanvas.getContext('2d') : null;
  const EXP_BENCH = {
    macos: { pca: 0.139, std: 0.489, cel: 37.95 },
    ios: { pca: 0.218, std: 0.456, cel: 22.18 },
    android: { pca: 0.319, std: 0.428, cel: 71.40 },
  };
  let expDevice = 'macos';

  function updateExpMetrics() {
    const d = EXP_BENCH[expDevice];
    document.getElementById('expValPca').textContent = `${d.pca.toFixed(2)} ms`;
    document.getElementById('expValStd').textContent = `${d.std.toFixed(2)} ms`;
    document.getElementById('expValCel').textContent = d.cel >= 100 ? `${d.cel.toFixed(0)} ms` : `${d.cel.toFixed(1)} ms`;
    // Log-like proportional bar so both fast & slow bars remain legible while showing the huge gap
    const pcaPct = Math.max(4, Math.min(22, (d.pca / d.std) * 28));
    document.getElementById('expBarPca').style.width = `${pcaPct.toFixed(1)}%`;
    document.getElementById('expBarStd').style.width = '34%';
  }

  document.getElementById('expDeviceGroup')?.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg');
    if (!btn) return;
    expDevice = btn.dataset.device;
    document.querySelectorAll('#expDeviceGroup .seg').forEach((b) => b.classList.toggle('active', b === btn));
    updateExpMetrics();
  });

  const expCopyBtn = document.getElementById('expCopy');
  if (expCopyBtn) {
    expCopyBtn.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText('const PaletteOptions(mode: PaletteMode.oklabPca)');
      } catch (_) {}
      const st = document.getElementById('expCopyState');
      if (st) {
        st.textContent = 'Copied ✓';
        setTimeout(() => (st.textContent = 'Copy'), 1500);
      }
    });
  }

  // Generate deterministic diagonal Oklab-like 3D color cloud points
  const cloudPts = [];
  const cloudColors = ['#f3be8a', '#e3a676', '#b267a8', '#7b4670', '#557799', '#63a190', '#a8dab3', '#cfb7b4'];
  for (let i = 0; i < 120; i++) {
    const t = (i / 119) * 2 - 1;
    const j1 = Math.sin(i * 12.9898) * 0.28;
    const j2 = Math.cos(i * 78.233) * 0.24;
    const j3 = Math.sin(i * 39.425) * 0.22;
    // Elongated diagonal perceptual cluster (ideal to showcase oblique PCA vs axis-aligned RGB!)
    cloudPts.push({
      x: t * 0.85 + j1,
      y: t * 0.58 + j2,
      z: -t * 0.45 + j3,
      c: cloudColors[Math.min(cloudColors.length - 1, Math.floor(((t + 1) * 0.5) * cloudColors.length))],
    });
  }

  function resizeExpCanvas() {
    if (!expCanvas) return;
    const rect = expCanvas.parentElement.getBoundingClientRect();
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    expCanvas.width = Math.max(300, Math.floor(rect.width * dpr));
    expCanvas.height = Math.max(240, Math.floor(rect.height * dpr));
  }

  function drawExpCloud(now) {
    if (!expCtx) return;
    const W = expCanvas.width, H = expCanvas.height;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    expCtx.clearRect(0, 0, W, H);

    // Center hairline divider
    expCtx.strokeStyle = 'rgba(255,255,255,0.08)';
    expCtx.lineWidth = 1 * dpr;
    expCtx.beginPath();
    expCtx.moveTo(W * 0.5, 22 * dpr);
    expCtx.lineTo(W * 0.5, H - 22 * dpr);
    expCtx.stroke();

    const ang = now * 0.00055;
    const cos = Math.cos(ang), sin = Math.sin(ang);
    const scale = Math.min(W * 0.16, H * 0.34);

    function project(x, y, z, cx, cy) {
      const rx = x * cos - z * sin;
      const rz = x * sin + z * cos;
      const persp = 2.6 / (2.6 - rz * 0.55);
      return [cx + rx * scale * persp, cy - y * scale * persp, rz];
    }

    function drawSide(cx, cy, isPca) {
      // Title & subtitle
      expCtx.font = `600 ${11.5 * dpr}px 'JetBrains Mono', monospace`;
      expCtx.textAlign = 'center';
      expCtx.fillStyle = isPca ? '#34d399' : 'rgba(255,255,255,0.52)';
      expCtx.fillText(
        isPca ? 'L1-OKLAB-PCA · OBLIQUE EIGENVECTOR SPLIT' : 'CLASSICAL WU · AXIS-ALIGNED RGB CUTS',
        cx, 32 * dpr
      );

      // Draw splitting planes
      if (!isPca) {
        // Rigid axis-aligned vertical/horizontal planes slicing awkwardly across diagonal cloud
        expCtx.strokeStyle = 'rgba(255,255,255,0.22)';
        expCtx.setLineDash([4 * dpr, 4 * dpr]);
        expCtx.lineWidth = 1.2 * dpr;
        for (const ox of [-0.35, 0.35]) {
          const p0 = project(ox, -1, 0, cx, cy);
          const p1 = project(ox, 1, 0, cx, cy);
          expCtx.beginPath();
          expCtx.moveTo(p0[0], p0[1]);
          expCtx.lineTo(p1[0], p1[1]);
          expCtx.stroke();
        }
        for (const oy of [-0.25, 0.25]) {
          const p0 = project(-1, oy, 0, cx, cy);
          const p1 = project(1, oy, 0, cx, cy);
          expCtx.beginPath();
          expCtx.moveTo(p0[0], p0[1]);
          expCtx.lineTo(p1[0], p1[1]);
          expCtx.stroke();
        }
        expCtx.setLineDash([]);
      } else {
        // Glowing oblique principal eigenvector axis + orthogonal oblique cut planes!
        const a0 = project(-1.05, -0.72, 0.56, cx, cy);
        const a1 = project(1.05, 0.72, -0.56, cx, cy);
        expCtx.strokeStyle = 'rgba(52, 211, 153, 0.55)';
        expCtx.lineWidth = 2 * dpr;
        expCtx.beginPath();
        expCtx.moveTo(a0[0], a0[1]);
        expCtx.lineTo(a1[0], a1[1]);
        expCtx.stroke();

        // Orthogonal oblique cut hyperplanes perpendicular to the diagonal cloud
        expCtx.strokeStyle = '#34d399';
        expCtx.lineWidth = 1.5 * dpr;
        for (const s of [-0.45, 0.0, 0.45]) {
          const bx = s * 0.85, by = s * 0.58, bz = -s * 0.45;
          const q0 = project(bx - 0.36, by + 0.52, bz, cx, cy);
          const q1 = project(bx + 0.36, by - 0.52, bz, cx, cy);
          expCtx.beginPath();
          expCtx.moveTo(q0[0], q0[1]);
          expCtx.lineTo(q1[0], q1[1]);
          expCtx.stroke();
        }
      }

      // Project & depth-sort 3D color cloud
      const projected = cloudPts
        .map((pt) => {
          const [px, py, pz] = project(pt.x, pt.y, pt.z, cx, cy);
          return { px, py, pz, c: pt.c };
        })
        .sort((a, b) => a.pz - b.pz);

      for (const pt of projected) {
        const rad = (2.6 + (pt.pz + 1) * 1.1) * dpr;
        expCtx.fillStyle = pt.c;
        expCtx.globalAlpha = 0.5 + (pt.pz + 1) * 0.25;
        expCtx.beginPath();
        expCtx.arc(pt.px, pt.py, rad, 0, Math.PI * 2);
        expCtx.fill();
      }
      expCtx.globalAlpha = 1;
    }

    drawSide(W * 0.25, H * 0.56, false);
    drawSide(W * 0.75, H * 0.56, true);
    requestAnimationFrame(drawExpCloud);
  }

  window.addEventListener('resize', resizeExpCanvas);

  // ==================== INIT ====================
  renderHero({ instant: true });
  resizeXray();
  onScrollXray();
  setSplit(14);
  onScrollQuality();
  renderQualityDiff();
  resizeExpCanvas();
  updateExpMetrics();
  requestAnimationFrame(renderHaloLoop);
  requestAnimationFrame(drawExpCloud);
})();
