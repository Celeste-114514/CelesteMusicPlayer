/* Interactive Artist Avatar Editor (Local Pick / Drag-Drop / Online Search / Circular Crop) */
(() => {
  'use strict';

  const STAGE_SIZE = 280;
  const OUTPUT_SIZE = 512;
  const api = () => window.CelesteApi;
  const shell = () => window.CelesteShell;
  const motion = () => window.CelesteMotion;

  let activeModal = null;

  function notify(msg) {
    if (!msg) return;
    if (document.documentElement.dataset.ui === 'kobo' && window.CelesteKoboCore?.toast) {
      window.CelesteKoboCore.toast(msg);
    } else {
      shell()?.notify?.(msg);
    }
  }

  function svgIcon(href) {
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('aria-hidden', 'true');
    const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
    use.setAttribute('href', href);
    svg.append(use);
    return svg;
  }

  function emitAvatarChanged(name, isAlbumArtist, stamp, hasCustom) {
    api()?.artistAvatar?.bumpStamp?.(name, isAlbumArtist, stamp || String(Date.now()));
    document.dispatchEvent(new CustomEvent('celeste:artistAvatarChanged', {
      detail: { name, isAlbumArtist: !!isAlbumArtist, stamp: stamp || String(Date.now()), hasCustom: !!hasCustom }
    }));
  }

  async function resetAvatar(name, isAlbumArtist = false) {
    if (!api()?.isLive?.()) {
      notify('请在桌面播放器中使用此功能。');
      return false;
    }
    try {
      const res = await api().artistAvatar.reset(name, isAlbumArtist);
      emitAvatarChanged(name, isAlbumArtist, res?.stamp || String(Date.now()), false);
      notify(res?.hadCustom ? `已恢复「${name}」的默认头像` : `「${name}」当前已使用默认头像`);
      return true;
    } catch (err) {
      notify(err?.message || '恢复默认头像失败');
      return false;
    }
  }

  function openEditor({ name, isAlbumArtist = false, initialTab = 'crop', autoPickLocal = false, autoSearch = false, currentUrl = '' } = {}) {
    if (!name) return;
    if (!api()?.isLive?.()) {
      notify('请在桌面播放器中使用编辑艺术家头像功能。');
      return;
    }
    if (activeModal) activeModal.close();

    const returnFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const scrim = document.createElement('div');
    scrim.className = 'aae-scrim';
    scrim.setAttribute('role', 'presentation');

    const dialog = document.createElement('div');
    dialog.className = 'aae-dialog';
    dialog.setAttribute('role', 'dialog');
    dialog.setAttribute('aria-modal', 'true');
    dialog.setAttribute('aria-label', `编辑艺术家头像 · ${name}`);

    // Header
    const head = document.createElement('header');
    head.className = 'aae-head';
    const headCopy = document.createElement('div');
    headCopy.className = 'aae-head-copy';
    const eyebrow = document.createElement('p');
    eyebrow.className = 'aae-eyebrow';
    eyebrow.textContent = isAlbumArtist ? 'ALBUM ARTIST AVATAR · 专辑艺人头像' : 'ARTIST AVATAR · 艺术家头像';
    const title = document.createElement('h2');
    title.className = 'aae-title';
    title.textContent = name;
    headCopy.append(eyebrow, title);

    const closeBtn = document.createElement('button');
    closeBtn.type = 'button';
    closeBtn.className = 'aae-close';
    closeBtn.setAttribute('aria-label', '关闭');
    closeBtn.title = '关闭（Esc）';
    closeBtn.append(svgIcon('#i-close'));
    head.append(headCopy, closeBtn);

    // Mode tabs
    const tabsBar = document.createElement('div');
    tabsBar.className = 'aae-tabs';
    const seg = document.createElement('div');
    seg.className = 'aae-seg';
    seg.setAttribute('role', 'tablist');
    const tabCropBtn = document.createElement('button');
    tabCropBtn.type = 'button';
    tabCropBtn.textContent = '裁剪与预览';
    const tabSearchBtn = document.createElement('button');
    tabSearchBtn.type = 'button';
    tabSearchBtn.textContent = '在线搜索头像';
    seg.append(tabCropBtn, tabSearchBtn);
    tabsBar.append(seg);

    // Body
    const body = document.createElement('div');
    body.className = 'aae-body';

    // Crop panel
    const cropPanel = document.createElement('div');
    cropPanel.className = 'aae-crop-panel';

    const stageWrap = document.createElement('div');
    stageWrap.className = 'aae-stage-wrap';
    const stage = document.createElement('div');
    stage.className = 'aae-stage';
    const stageCanvas = document.createElement('canvas');
    stageCanvas.width = STAGE_SIZE * 2;
    stageCanvas.height = STAGE_SIZE * 2;
    const stageEmpty = document.createElement('div');
    stageEmpty.className = 'aae-stage-empty';
    stageEmpty.append(svgIcon('#i-person'));
    const emptyText = document.createElement('span');
    emptyText.textContent = '选择本地图片、拖拽图片到此处，或切换到「在线搜索头像」';
    stageEmpty.append(emptyText);
    stage.append(stageCanvas, stageEmpty);

    const hint = document.createElement('p');
    hint.className = 'aae-hint';
    hint.textContent = '拖动调整位置 · 滚轮或滑杆缩放 · 支持拖入本地图片';
    stageWrap.append(stage, hint);

    // Side controls
    const side = document.createElement('div');
    side.className = 'aae-side';

    const previewRow = document.createElement('div');
    previewRow.className = 'aae-preview-row';
    const miniBox = document.createElement('div');
    miniBox.className = 'aae-mini-preview';
    const miniCanvas = document.createElement('canvas');
    miniCanvas.width = 104;
    miniCanvas.height = 104;
    miniBox.append(miniCanvas);
    const previewMeta = document.createElement('div');
    previewMeta.className = 'aae-preview-meta';
    const previewName = document.createElement('strong');
    previewName.textContent = name;
    const previewDesc = document.createElement('span');
    previewDesc.textContent = '输出 512 × 512 圆形头像预览';
    previewMeta.append(previewName, previewDesc);
    previewRow.append(previewMeta);
    previewRow.prepend(miniBox);

    const zoomGroup = document.createElement('div');
    zoomGroup.className = 'aae-control-group';
    const zoomHead = document.createElement('div');
    zoomHead.className = 'aae-control-head';
    const zoomLabel = document.createElement('span');
    zoomLabel.textContent = '缩放比例';
    const zoomValue = document.createElement('span');
    zoomValue.textContent = '100%';
    zoomHead.append(zoomLabel, zoomValue);
    const zoomInput = document.createElement('input');
    zoomInput.type = 'range';
    zoomInput.className = 'aae-range';
    zoomInput.min = '1';
    zoomInput.max = '3';
    zoomInput.step = '0.01';
    zoomInput.value = '1';
    zoomInput.disabled = true;
    zoomGroup.append(zoomHead, zoomInput);

    const btnStack = document.createElement('div');
    btnStack.className = 'aae-btn-stack';
    const pickBtn = document.createElement('button');
    pickBtn.type = 'button';
    pickBtn.className = 'aae-btn';
    pickBtn.append(svgIcon('#i-folder'), document.createTextNode('选择本地图片…'));

    const goSearchBtn = document.createElement('button');
    goSearchBtn.type = 'button';
    goSearchBtn.className = 'aae-btn';
    goSearchBtn.append(svgIcon('#i-search'), document.createTextNode('从网络搜索头像…'));

    const recenterBtn = document.createElement('button');
    recenterBtn.type = 'button';
    recenterBtn.className = 'aae-btn';
    recenterBtn.disabled = true;
    recenterBtn.append(svgIcon('#i-refresh'), document.createTextNode('重置裁剪位置'));

    const resetDefaultBtn = document.createElement('button');
    resetDefaultBtn.type = 'button';
    resetDefaultBtn.className = 'aae-btn danger';
    resetDefaultBtn.textContent = '恢复默认头像';

    btnStack.append(pickBtn, goSearchBtn, recenterBtn, resetDefaultBtn);
    side.append(previewRow, zoomGroup, btnStack);
    cropPanel.append(stageWrap, side);

    // Online search panel
    const searchPanel = document.createElement('div');
    searchPanel.className = 'aae-search-panel';
    searchPanel.hidden = true;

    const searchBar = document.createElement('form');
    searchBar.className = 'aae-search-bar';
    const searchInput = document.createElement('input');
    searchInput.type = 'search';
    searchInput.value = name;
    searchInput.placeholder = '输入艺术家名称搜索头像';
    const sourceSelect = document.createElement('select');
    sourceSelect.setAttribute('aria-label', '搜索来源');
    [['All', '全部平台'], ['iTunes', 'Apple Music'], ['MusicBrainz', 'MusicBrainz']].forEach(([v, l]) => {
      sourceSelect.append(new Option(l, v));
    });
    const searchBtn = document.createElement('button');
    searchBtn.type = 'submit';
    searchBtn.className = 'aae-btn primary';
    searchBtn.textContent = '搜索';
    searchBar.append(searchInput, sourceSelect, searchBtn);

    const searchGrid = document.createElement('div');
    searchGrid.className = 'aae-search-grid';
    const searchEmpty = document.createElement('div');
    searchEmpty.className = 'aae-search-empty';
    searchEmpty.textContent = '点击「搜索」查找 Apple Music / MusicBrainz 头像候选，点选任意一张即可进入裁剪。';
    searchGrid.append(searchEmpty);
    searchPanel.append(searchBar, searchGrid);

    body.append(cropPanel, searchPanel);

    // Footer
    const foot = document.createElement('footer');
    foot.className = 'aae-foot';
    const statusEl = document.createElement('p');
    statusEl.className = 'aae-status';
    statusEl.setAttribute('role', 'status');
    statusEl.textContent = '准备就绪';

    const footActions = document.createElement('div');
    footActions.className = 'aae-foot-actions';
    const cancelBtn = document.createElement('button');
    cancelBtn.type = 'button';
    cancelBtn.className = 'aae-btn';
    cancelBtn.textContent = '取消';
    const saveBtn = document.createElement('button');
    saveBtn.type = 'button';
    saveBtn.className = 'aae-btn primary';
    saveBtn.disabled = true;
    saveBtn.textContent = '保存头像';
    footActions.append(cancelBtn, saveBtn);
    foot.append(statusEl, footActions);

    dialog.append(head, tabsBar, body, foot);
    scrim.append(dialog);
    document.body.append(scrim);
    motion()?.popupEnter?.(dialog);

    // State
    let closed = false;
    let busy = false;
    let tab = initialTab === 'search' ? 'search' : 'crop';
    let sourceImg = null;
    let dirtyImage = false;
    let zoom = 1;
    let offsetX = 0;
    let offsetY = 0;
    let baseCoverScale = 1;
    let dragging = false;
    let dragStartX = 0;
    let dragStartY = 0;
    let dragBaseX = 0;
    let dragBaseY = 0;
    let searchDoneOnce = false;

    function setStatus(text, isError = false) {
      statusEl.textContent = text || '';
      statusEl.classList.toggle('is-error', !!isError);
    }

    function setTab(next) {
      tab = next === 'search' ? 'search' : 'crop';
      tabCropBtn.setAttribute('aria-pressed', String(tab === 'crop'));
      tabSearchBtn.setAttribute('aria-pressed', String(tab === 'search'));
      cropPanel.hidden = tab !== 'crop';
      searchPanel.hidden = tab !== 'search';
      if (tab === 'search' && !searchDoneOnce) {
        runSearch();
      }
    }

    function clampOffsets() {
      if (!sourceImg) return;
      const drawW = sourceImg.naturalWidth * baseCoverScale * zoom;
      const drawH = sourceImg.naturalHeight * baseCoverScale * zoom;
      const maxX = Math.max(0, (drawW - STAGE_SIZE) / 2);
      const maxY = Math.max(0, (drawH - STAGE_SIZE) / 2);
      offsetX = Math.max(-maxX, Math.min(maxX, offsetX));
      offsetY = Math.max(-maxY, Math.min(maxY, offsetY));
    }

    function renderCanvases() {
      const sctx = stageCanvas.getContext('2d');
      const mctx = miniCanvas.getContext('2d');
      if (!sctx || !mctx) return;

      sctx.clearRect(0, 0, stageCanvas.width, stageCanvas.height);
      mctx.clearRect(0, 0, miniCanvas.width, miniCanvas.height);

      stageEmpty.hidden = !!sourceImg;
      zoomInput.disabled = !sourceImg;
      recenterBtn.disabled = !sourceImg;
      saveBtn.disabled = !sourceImg || !dirtyImage || busy;

      if (!sourceImg) return;
      clampOffsets();

      const scale = baseCoverScale * zoom;
      const drawW = sourceImg.naturalWidth * scale;
      const drawH = sourceImg.naturalHeight * scale;
      const x = (STAGE_SIZE - drawW) / 2 + offsetX;
      const y = (STAGE_SIZE - drawH) / 2 + offsetY;

      // Stage (2x retina)
      sctx.save();
      sctx.scale(2, 2);
      sctx.imageSmoothingEnabled = true;
      sctx.imageSmoothingQuality = 'high';
      sctx.drawImage(sourceImg, x, y, drawW, drawH);

      // Circular vignette mask
      sctx.fillStyle = 'rgba(0, 0, 0, 0.44)';
      sctx.beginPath();
      sctx.rect(0, 0, STAGE_SIZE, STAGE_SIZE);
      sctx.arc(STAGE_SIZE / 2, STAGE_SIZE / 2, STAGE_SIZE / 2 - 4, 0, Math.PI * 2, true);
      sctx.fill('evenodd');

      // Subtle guide ring
      sctx.strokeStyle = 'rgba(255, 255, 255, 0.85)';
      sctx.lineWidth = 1.5;
      sctx.beginPath();
      sctx.arc(STAGE_SIZE / 2, STAGE_SIZE / 2, STAGE_SIZE / 2 - 4, 0, Math.PI * 2);
      sctx.stroke();
      sctx.restore();

      // Mini circular preview
      const ratio = miniCanvas.width / STAGE_SIZE;
      mctx.save();
      mctx.imageSmoothingEnabled = true;
      mctx.imageSmoothingQuality = 'high';
      mctx.drawImage(sourceImg, x * ratio, y * ratio, drawW * ratio, drawH * ratio);
      mctx.restore();

      zoomValue.textContent = Math.round(zoom * 100) + '%';
      zoomInput.value = zoom.toFixed(2);
    }

    function exportCroppedPng() {
      if (!sourceImg) return '';
      clampOffsets();
      const out = document.createElement('canvas');
      out.width = OUTPUT_SIZE;
      out.height = OUTPUT_SIZE;
      const ctx = out.getContext('2d');
      if (!ctx) return '';

      const scale = baseCoverScale * zoom;
      const drawW = sourceImg.naturalWidth * scale;
      const drawH = sourceImg.naturalHeight * scale;
      const x = (STAGE_SIZE - drawW) / 2 + offsetX;
      const y = (STAGE_SIZE - drawH) / 2 + offsetY;
      const ratio = OUTPUT_SIZE / STAGE_SIZE;

      ctx.imageSmoothingEnabled = true;
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(sourceImg, x * ratio, y * ratio, drawW * ratio, drawH * ratio);
      return out.toDataURL('image/png');
    }

    function loadImageSrc(src, { markDirty = true, label = '' } = {}) {
      return new Promise((resolve, reject) => {
        const img = new Image();
        img.crossOrigin = 'anonymous';
        img.onload = () => {
          if (closed) return resolve(false);
          sourceImg = img;
          baseCoverScale = Math.max(STAGE_SIZE / img.naturalWidth, STAGE_SIZE / img.naturalHeight);
          zoom = 1;
          offsetX = 0;
          offsetY = 0;
          dirtyImage = markDirty;
          renderCanvases();
          if (label) setStatus(label);
          resolve(true);
        };
        img.onerror = () => reject(new Error('无法载入图片预览'));
        img.src = src;
      });
    }

    async function pickLocal() {
      if (busy) return;
      busy = true;
      saveBtn.disabled = true;
      setStatus('正在打开文件选择器…');
      try {
        const res = await api().artistAvatar.pickLocal();
        if (closed) return;
        if (res?.canceled || !res?.dataUrl) {
          setStatus('已取消选择本地图片');
          return;
        }
        setTab('crop');
        await loadImageSrc(res.dataUrl, { markDirty: true, label: `已载入：${res.fileName || '本地图片'}（拖动与缩放调整后保存）` });
      } catch (err) {
        setStatus(err?.message || '读取本地图片失败', true);
      } finally {
        busy = false;
        renderCanvases();
      }
    }

    async function runSearch() {
      const q = searchInput.value.trim();
      if (!q) { setStatus('请输入搜索关键词', true); return; }
      if (busy) return;
      searchDoneOnce = true;
      busy = true;
      searchBtn.disabled = true;
      searchGrid.replaceChildren();
      const loading = document.createElement('div');
      loading.className = 'aae-search-empty';
      loading.textContent = '正在搜索网络头像候选…';
      searchGrid.append(loading);
      setStatus('正在搜索网络头像…');

      try {
        const res = await api().artistAvatar.searchOnline(q, sourceSelect.value);
        if (closed) return;
        const items = Array.isArray(res?.items) ? res.items : [];
        searchGrid.replaceChildren();
        if (!items.length) {
          const empty = document.createElement('div');
          empty.className = 'aae-search-empty';
          empty.textContent = '未找到匹配的候选头像，可换关键词或平台重试，或选择本地图片。';
          searchGrid.append(empty);
          setStatus('未找到网络头像候选');
          return;
        }
        items.forEach(item => {
          const card = document.createElement('button');
          card.type = 'button';
          card.className = 'aae-hit';
          const img = document.createElement('img');
          img.src = item.thumbDataUrl;
          img.alt = '';
          const strong = document.createElement('strong');
          strong.textContent = item.name || q;
          strong.title = item.name || q;
          const small = document.createElement('small');
          small.textContent = item.platform || '';
          card.append(img, strong, small);
          card.addEventListener('click', () => chooseOnlineHit(item));
          searchGrid.append(card);
        });
        setStatus(`找到 ${items.length} 个候选头像，点选一张进入裁剪`);
      } catch (err) {
        if (closed) return;
        searchGrid.replaceChildren();
        const errBox = document.createElement('div');
        errBox.className = 'aae-search-empty';
        errBox.textContent = '搜索失败：' + (err?.message || '请检查网络连接');
        searchGrid.append(errBox);
        setStatus(err?.message || '搜索失败', true);
      } finally {
        busy = false;
        searchBtn.disabled = false;
      }
    }

    async function chooseOnlineHit(item) {
      if (busy || !item?.coverUrl) return;
      busy = true;
      setStatus('正在下载高清图片…');
      try {
        const res = await api().artistAvatar.fetchOnline(item.coverUrl);
        if (closed) return;
        if (!res?.dataUrl) throw new Error('未获取到有效图片');
        setTab('crop');
        await loadImageSrc(res.dataUrl, { markDirty: true, label: `已下载 ${item.platform || '网络'} 候选图，调整裁剪后保存` });
      } catch (err) {
        setStatus(err?.message || '下载网络图片失败', true);
      } finally {
        busy = false;
        renderCanvases();
      }
    }

    async function save() {
      if (busy || !sourceImg) return;
      busy = true;
      saveBtn.disabled = true;
      setStatus('正在保存头像…');
      try {
        const pngDataUrl = exportCroppedPng();
        if (!pngDataUrl) throw new Error('生成裁剪头像失败');
        const res = await api().artistAvatar.save(name, pngDataUrl, isAlbumArtist);
        if (closed) return;
        emitAvatarChanged(name, isAlbumArtist, res?.stamp || String(Date.now()), true);
        notify(`已更新「${name}」的艺术家头像`);
        close();
      } catch (err) {
        setStatus(err?.message || '保存头像失败', true);
        busy = false;
        renderCanvases();
      }
    }

    // Pointer drag & wheel zoom on crop canvas
    stage.addEventListener('pointerdown', e => {
      if (e.button !== 0 || !sourceImg) return;
      e.preventDefault();
      dragging = true;
      dragStartX = e.clientX;
      dragStartY = e.clientY;
      dragBaseX = offsetX;
      dragBaseY = offsetY;
      stage.classList.add('is-dragging');
      stage.setPointerCapture(e.pointerId);
    });
    stage.addEventListener('pointermove', e => {
      if (!dragging) return;
      offsetX = dragBaseX + (e.clientX - dragStartX);
      offsetY = dragBaseY + (e.clientY - dragStartY);
      dirtyImage = true;
      renderCanvases();
    });
    const endDrag = () => {
      if (!dragging) return;
      dragging = false;
      stage.classList.remove('is-dragging');
    };
    stage.addEventListener('pointerup', endDrag);
    stage.addEventListener('pointercancel', endDrag);
    stage.addEventListener('wheel', e => {
      if (!sourceImg) return;
      e.preventDefault();
      const delta = e.deltaY < 0 ? 0.1 : -0.1;
      zoom = Math.max(1, Math.min(3, zoom + delta));
      dirtyImage = true;
      renderCanvases();
    }, { passive: false });

    // Local image drag-and-drop support directly on crop stage
    stage.addEventListener('dragover', e => { e.preventDefault(); stage.classList.add('is-drop-over'); });
    stage.addEventListener('dragleave', () => stage.classList.remove('is-drop-over'));
    stage.addEventListener('drop', e => {
      e.preventDefault();
      stage.classList.remove('is-drop-over');
      const file = e.dataTransfer?.files?.[0];
      if (!file || !file.type.startsWith('image/')) {
        setStatus('请拖入有效的图片文件（JPG / PNG / WebP / BMP）', true);
        return;
      }
      if (file.size > 20 * 1024 * 1024) {
        setStatus('请选择小于 20 MB 的图片', true);
        return;
      }
      const reader = new FileReader();
      reader.onload = () => {
        if (typeof reader.result === 'string') {
          loadImageSrc(reader.result, { markDirty: true, label: `已拖入：${file.name}` })
            .catch(err => setStatus(err?.message || '读取图片失败', true));
        }
      };
      reader.readAsDataURL(file);
    });

    zoomInput.addEventListener('input', () => {
      zoom = Math.max(1, Math.min(3, Number(zoomInput.value) || 1));
      dirtyImage = true;
      renderCanvases();
    });
    recenterBtn.addEventListener('click', () => {
      zoom = 1;
      offsetX = 0;
      offsetY = 0;
      dirtyImage = true;
      renderCanvases();
    });
    pickBtn.addEventListener('click', pickLocal);
    goSearchBtn.addEventListener('click', () => setTab('search'));
    resetDefaultBtn.addEventListener('click', async () => {
      if (busy) return;
      busy = true;
      setStatus('正在恢复默认头像…');
      const ok = await resetAvatar(name, isAlbumArtist);
      busy = false;
      if (ok && !closed) close();
      else if (!closed) renderCanvases();
    });

    tabCropBtn.addEventListener('click', () => setTab('crop'));
    tabSearchBtn.addEventListener('click', () => setTab('search'));
    searchBar.addEventListener('submit', e => { e.preventDefault(); runSearch(); });
    sourceSelect.addEventListener('change', () => { if (searchInput.value.trim()) runSearch(); });

    saveBtn.addEventListener('click', save);
    cancelBtn.addEventListener('click', () => close());
    closeBtn.addEventListener('click', () => close());
    scrim.addEventListener('pointerdown', e => { if (e.target === scrim) close(); });
    scrim.addEventListener('contextmenu', e => e.preventDefault());

    function onKey(e) {
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        close();
      }
    }
    document.addEventListener('keydown', onKey, true);

    function close() {
      if (closed) return;
      closed = true;
      if (activeModal === handle) activeModal = null;
      document.removeEventListener('keydown', onKey, true);
      const cleanup = () => {
        scrim.remove();
        if (returnFocus?.isConnected) {
          try { returnFocus.focus({ preventScroll: true }); } catch {}
        }
      };
      if (motion()?.popupExit) motion().popupExit(scrim, cleanup);
      else cleanup();
    }

    const handle = { close };
    activeModal = handle;

    setTab(tab);

    // Load current avatar into crop canvas if available (as non-dirty initial preview)
    const initialUrl = currentUrl || api()?.artistAvatar?.url?.(name, isAlbumArtist) || '';
    if (initialUrl) {
      loadImageSrc(initialUrl, { markDirty: false }).catch(() => {});
    }

    // Query backend custom status to enable/disable reset button accurately
    api().artistAvatar.status(name, isAlbumArtist).then(st => {
      if (closed || !st) return;
      resetDefaultBtn.disabled = !st.hasCustom;
      if (!sourceImg && st.avatarUrl && (st.hasCustom || st.hasWeb)) {
        loadImageSrc(st.avatarUrl, { markDirty: false }).catch(() => {});
      }
    }).catch(() => {});

    if (autoPickLocal) {
      setTimeout(() => { if (!closed) pickLocal(); }, 60);
    } else if (autoSearch) {
      setTab('search');
    } else {
      pickBtn.focus({ preventScroll: true });
    }
  }

  window.CelesteArtistAvatar = Object.freeze({
    open: opts => openEditor(opts),
    openLocal: opts => openEditor({ ...opts, initialTab: 'crop', autoPickLocal: true }),
    openSearch: opts => openEditor({ ...opts, initialTab: 'search', autoSearch: true }),
    reset: resetAvatar
  });
})();
