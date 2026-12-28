(() => {
  const byId = id => document.getElementById(id);
  const match = /^\/animal\/([1-9][0-9]*)$/.exec(location.pathname);
  const animalId = match && BigInt(match[1]) <= 9223372036854775807n ? match[1] : null;
  if (animalId) {
    const banner = document.querySelector('meta[name="apple-itunes-app"]');
    banner.content += `, app-argument=https://bringapethome.web.app/animal/${animalId}`;
  }

  const text = value => typeof value === 'string' ? value.trim() : '';
  function show(id, value) {
    byId(id).textContent = value || '未提供';
  }

  function label(code, labels, fallback) {
    const key = text(code);
    return Object.prototype.hasOwnProperty.call(labels, key) ? labels[key] : fallback;
  }

  function showPhoto(source, description) {
    const photo = byId('photo');
    const loading = byId('photoLoading');
    const placeholder = byId('placeholder');
    function unavailable() {
      loading.hidden = true;
      photo.hidden = true;
      placeholder.hidden = false;
    }
    let url;
    try {
      url = new URL(text(source));
    } catch {
      return unavailable();
    }
    if (url.protocol !== 'https:' || !['www.pet.gov.tw', 'asms.coa.gov.tw'].includes(url.host)
        || url.username || url.password) return unavailable();

    loading.hidden = false;
    photo.alt = description;
    photo.onload = () => {
      loading.hidden = true;
      placeholder.hidden = true;
      photo.hidden = false;
    };
    photo.onerror = unavailable;
    photo.src = url.href;
  }

  function showPhone(raw) {
    // 只有第二支電話有區碼時，第一支保留原文。
    const parts = /^(?:(\d{7,8})\s+)?(0\d+(?:-\d+)*)(分機\d+|\P{Number}+)?$/u.exec(raw);
    const digits = parts?.[2].replace(/-/g, '');
    if (!digits || !/^0(?:[29]\d{8}|[3-8]\d{7,8})$/.test(digits)) {
      show('phoneNote', raw || '未提供電話');
      byId('phoneNote').hidden = false;
      return;
    }
    show('phone', parts[2]);
    byId('call').href = 'tel:' + digits;
    byId('call').hidden = false;
    const note = parts[1] ? `其他電話：${parts[1]}（未提供區碼）` : parts[3];
    if (note) {
      show('phoneNote', note);
      byId('phoneNote').hidden = false;
    }
  }

  function showDate(value) {
    const parts = new Intl.DateTimeFormat('en', {
      timeZone: 'Asia/Taipei', year: 'numeric', month: '2-digit', day: '2-digit'
    }).formatToParts(new Date());
    const { year, month, day } = Object.fromEntries(parts.map(part => [part.type, part.value]));
    const today = `${year}-${month}-${day}`;
    show('year', year);
    const date = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
    // 比對轉回的日期，避免將 2 月 30 日等無效日期自動進位。
    const parsed = new Date(value + 'T00:00:00Z');
    if (!date || date[1] === '0000' || !Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) {
      show('availability', '請先向收容所確認能否認養');
      return show('date', value);
    }
    const monthDay = `${Number(date[2])} 月 ${Number(date[3])} 日`;
    show('date', `${date[1]} 年 ${monthDay}`);
    show('availability', value > today ? `${monthDay}起可以認養` : '開放認養');
  }

  function render(animal) {
    const kind = text(animal.animal_kind);
    const variety = text(animal.animal_Variety) || kind || '收容動物';
    const colour = text(animal.animal_colour);
    show('variety', variety);
    show('kind', kind);
    show('colour', colour);
    show('sex', label(animal.animal_sex, { M: '男', F: '女' }, '未輸入'));
    show('age', label(animal.animal_age, { CHILD: '幼年', ADULT: '成年' }, '不詳'));
    show('size', label(animal.animal_bodytype, { SMALL: '小型', MEDIUM: '中型', BIG: '大型' }));
    show('sterilization', label(animal.animal_sterilization, { T: '已絕育', F: '未絕育' }, '未確認'));
    show('vaccine', animal.animal_bacterin === 'T' ? '已施打' : '請向收容所確認');
    showDate(text(animal.animal_opendate));
    if (text(animal.animal_remark)) {
      show('remark', animal.animal_remark);
      byId('notes').hidden = false;
    }
    show('shelter', text(animal.shelter_name));
    show('subid', text(animal.animal_subid));
    showPhone(text(animal.shelter_tel));
    const address = text(animal.shelter_address);
    show('address', address || '未提供地址');
    if (address) byId('address').href = 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(address);
    showPhoto(animal.album_file, `${colour}${variety}的照片`);
    byId('profile').hidden = false;
    byId('source').hidden = false;
    show('loaded', `已載入${variety}的認養資料`);
  }

  function notice(message, reason, retry) {
    show('message', message);
    show('reason', reason);
    byId('retry').hidden = !retry;
    byId('notice').hidden = false;
  }

  async function load(isRetry = false) {
    byId('notice').hidden = true;
    byId('retry').hidden = true;
    byId('actions').hidden = true;
    byId('loading').hidden = false;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 20000);
    try {
      const url = 'https://data.moa.gov.tw/Service/OpenData/TransService.aspx?UnitId=QcbUEzN6E6DL&animal_id=' + animalId;
      const response = await fetch(url, { signal: controller.signal, cache: 'no-store' });
      if (!response.ok) throw new Error('HTTP ' + response.status);
      const rows = await response.json();
      if (!Array.isArray(rows)) throw new Error('Invalid response');
      const animal = rows.find(row => String(row?.animal_id) === animalId);
      if (!animal || (animal.animal_status && animal.animal_status !== 'OPEN')) {
        notice('已不在開放認養清單', '牠可能已被認養、轉移到其他收容所，或是資料正在更新。', false);
      } else {
        render(animal);
      }
    } catch {
      notice('暫時無法載入動物資料', controller.signal.aborted
        ? '連線逾時，請稍後再試。' : '無法取得農業部資料，請檢查網路連線或稍後再試。', true);
    } finally {
      clearTimeout(timer);
      byId('loading').hidden = true;
      byId('actions').hidden = false;
      if (isRetry) byId(byId('profile').hidden ? 'message' : 'variety').focus();
    }
  }

  function initialize() {
    const reference = byId('animal-reference');
    if (!animalId) {
      reference.textContent = '請從朋友分享的完整動物連結開啟。';
      return;
    }
    reference.textContent = `動物編號 ${animalId}`;
    byId('fallback').hidden = true;
    byId('retry').onclick = () => load(true);
    return load();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initialize, { once: true });
  } else {
    return initialize();
  }
})();
