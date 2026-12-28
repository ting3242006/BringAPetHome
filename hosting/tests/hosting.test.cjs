const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const root = path.resolve(__dirname, '../..');
const read = relative => fs.readFileSync(path.join(root, relative), 'utf8');

test('Hosting serves the hand-authored AASA and animal fallback', () => {
  const { hosting } = JSON.parse(read('firebase.json'));
  assert.equal(hosting.site, 'bringapethome');
  assert.equal(hosting.public, 'hosting/public');
  assert.equal(hosting.appAssociation, 'NONE');
  assert.equal(hosting.redirects?.length ?? 0, 0);
  assert.ok(!hosting.ignore.includes('**/.*'), '.well-known must be deployed');
  const header = hosting.headers.find(rule => rule.source === '/.well-known/apple-app-site-association');
  assert.ok(header.headers.some(item => item.key === 'Content-Type' && item.value === 'application/json'));
  assert.ok(hosting.rewrites.some(rule => rule.source === '/animal/**' && rule.destination === '/index.html'));
  const aasa = JSON.parse(read('hosting/public/.well-known/apple-app-site-association'));
  assert.deepEqual(aasa.applinks.details[0].appIDs, ['J3XG5W7SR9.com.YiTing.BringAPetHome']);
  assert.deepEqual(aasa.applinks.details[0].components, [{ '/': '/animal/*' }]);
});

test('fallback has a real App Store link without requiring JavaScript', () => {
  const html = read('hosting/public/index.html');
  assert.match(html, /lang="zh-Hant"/);
  assert.match(html, /href="https:\/\/apps\.apple\.com\/app\/id1630655937"/);
  assert.match(html, /<h1>讓浪回家<\/h1>/);
});

const bannerId = 'app-id=1630655937';
const bannerFor = id => bannerId + ', app-argument=https://bringapethome.web.app/animal/' + id;

test('the head provides one native banner and loads a fresh script before parsing the body', () => {
  const html = read('hosting/public/index.html');
  const head = html.split('</head>')[0];
  assert.equal(html.match(/<meta\b[^>]*name="apple-itunes-app"/gi)?.length, 1);
  assert.match(head, /<meta name="apple-itunes-app" content="app-id=1630655937">/);
  assert.match(head, /<script src="\/animal-link\.js\?v=[\w.-]+"><\/script>/);
  assert.ok(head.indexOf('apple-itunes-app') < head.indexOf('/animal-link.js'));
});

test('no custom scheme, obsolete prompt or automatic app navigation remains', () => {
  const html = read('hosting/public/index.html');
  const js = read('hosting/public/animal-link.js');
  assert.doesNotMatch(html + js, /bringapethome:|open-app|在 App 中查看|已安裝卻無法開啟|http-equiv="refresh"/i);
  assert.doesNotMatch(js, /window\.open\(|location\.(?:replace|assign)\(|location(?:\.href)?\s*=|\.click\(/);
  assert.match(html, /<a [^>]*href="https:\/\/apps\.apple\.com\/app\/id1630655937">前往 App Store 下載<\/a>/);
});

function page(pathname, fetch, { now, legacy, parsing = false } = {}) {
  const elements = {};
  const focus = [];
  const html = read('hosting/public/index.html');
  const banner = { content: html.match(/name="apple-itunes-app" content="([^"]+)"/)[1] };
  for (const [, tag, id] of html.matchAll(/(<[^>]*\bid="([^"]+)"[^>]*>)/g)) {
    elements[id] = { hidden: /\shidden\b/.test(tag), textContent: '', focus: () => focus.push(id) };
  }
  let timeout, onParsed;
  const context = {
    location: Object.freeze({ pathname, origin: 'https://untrusted.example',
      search: '?openExternalBrowser=1&snapshot=private&next=https://untrusted.example', hash: '#fragment' }),
    document: {
      readyState: parsing ? 'loading' : 'interactive',
      querySelector: selector => selector === 'meta[name="apple-itunes-app"]' ? banner : null,
      getElementById: id => elements[id],
      addEventListener: (event, callback) => {
        assert.equal(event, 'DOMContentLoaded');
        onParsed = callback;
      }
    },
    fetch, URL, AbortController,
    setTimeout: callback => { timeout = callback; },
    clearTimeout: () => { timeout = undefined; }
  };
  if (now) context.Date = class extends Date {
    constructor(...args) { super(...(args.length ? args : [now])); }
  };
  vm.createContext(context);
  if (legacy) vm.runInContext('delete Object.hasOwn; delete String.prototype.replaceAll;', context);
  const ready = vm.runInContext(read('hosting/public/animal-link.js'), context);
  return { elements, ready, focus, banner, onParsed, expire: () => timeout() };
}

test('banner context is a canonical HTTPS URL before the body and API, with no untrusted input', async () => {
  for (const id of ['443673', '1', '9223372036854775807']) {
    let requests = 0;
    const view = page('/animal/' + id, async () => {
      requests++;
      return response([]);
    }, { parsing: true });
    assert.equal(view.banner.content, bannerFor(id));
    assert.equal(requests, 0);
    await view.onParsed();
    assert.equal(requests, 1);
    assert.equal(view.elements['animal-reference'].textContent, '動物編號 ' + id);
    assert.equal(view.banner.content, bannerFor(id));
  }
});

test('invalid or overflowing animal paths leave only the static banner ID', () => {
  const invalid = ['/', '/animal/0', '/animal/-1', '/animal/+1', '/animal/123/', '/animal/123/extra',
    '/animal/%31%32%33', '/animal/999999999999999999999999999', '/animal/<script>', '/animal/01',
    '/animal/9223372036854775808', '/animal/1,app-id=999'];
  for (const pathname of invalid) {
    const view = page(pathname, async () => response([]), { parsing: true });
    assert.equal(view.banner.content, bannerId, pathname);
    assert.equal(view.elements['open-app'], undefined, pathname);
  }
});

const animal = {
  animal_id: 443673, animal_subid: 'A123', animal_kind: '狗', animal_Variety: '柴犬   ',
  animal_sex: 'M', animal_bodytype: 'MEDIUM', animal_colour: '黃白色', animal_age: 'ADULT',
  animal_sterilization: 'T', animal_bacterin: 'F', animal_opendate: '2024-12-23',
  animal_remark: '', album_file: 'https://www.pet.gov.tw/upload/photo.png',
  shelter_name: '動物之家', shelter_address: '台北市 A&B #1', shelter_tel: '02-87913254'
};
const response = rows => ({ ok: true, json: async () => rows });
async function details(fields = {}, options) {
  const view = page('/animal/443673', async () => response([{ ...animal, ...fields }]), options);
  await view.ready;
  assert.equal(view.elements.profile?.hidden, false, 'expected a visible animal profile');
  return view.elements;
}

test('requests only this ID, shows loading first and selects the matching record', async () => {
  let requested;
  const view = page('/animal/443673', async url => {
    requested = url;
    return response([{ animal_id: 123 }, animal]);
  });
  assert.equal(requested, 'https://data.moa.gov.tw/Service/OpenData/TransService.aspx?UnitId=QcbUEzN6E6DL&animal_id=443673');
  const el = view.elements;
  assert.equal(el.loading.hidden, false);
  assert.equal(el.actions?.hidden, true);
  await view.ready;
  assert.equal(el.loading.hidden, true);
  assert.equal(el.actions.hidden, false);
  for (const [key, value] of Object.entries({
    kind: '狗', variety: '柴犬', sex: '男', age: '成年', size: '中型', colour: '黃白色',
    sterilization: '已絕育', vaccine: '請向收容所確認', date: '2024 年 12 月 23 日',
    shelter: '動物之家', subid: 'A123', address: animal.shelter_address
  })) assert.equal(el[key].textContent, value, key);
  assert.equal(new URL(el.address.href).searchParams.get('query'), animal.shelter_address);
  assert.equal(el.notes.hidden, true);
  assert.equal(el.year.textContent, new Intl.DateTimeFormat('en', {
    year: 'numeric', timeZone: 'Asia/Taipei'
  }).format(new Date()));
});

test('renders codes and phone numbers without modern property and string helpers', async () => {
  const el = await details({}, { legacy: true });
  assert.equal(el.sex.textContent, '男');
  assert.equal(el.call.href, 'tel:0287913254');
});

test('only a T vaccination code confirms a shot, regardless of remarks', async () => {
  for (const animal_bacterin of ['T', 'F', 'N', '', null, undefined]) {
    const el = await details({ animal_bacterin, animal_remark: '114.05.12狂犬疫苗' });
    assert.equal(el.vaccine.textContent, animal_bacterin === 'T' ? '已施打' : '請向收容所確認');
  }
});

test('photo loading text disappears on success, failure and absent URL', async () => {
  for (const event of ['onload', 'onerror']) {
    const el = await details();
    assert.equal(el.photoLoading?.hidden, false);
    assert.equal(el.placeholder.hidden, true);
    assert.equal(el.photo.hidden, true);
    el.photo[event]();
    assert.equal(el.photoLoading.hidden, true);
    assert.equal(el.placeholder.hidden, event === 'onload');
    assert.equal(el.photo.hidden, event === 'onerror');
  }
  assert.equal((await details({ album_file: '' })).photoLoading.hidden, true);
  assert.match(read('hosting/public/index.html'), /id="photoLoading"[^>]*>照片載入中</);
});

test('shows allowed photos with alt text and falls back if loading fails', async () => {
  for (const host of ['www.pet.gov.tw', 'asms.coa.gov.tw']) {
    const url = 'https://' + host + '/animal.jpg';
    const { photo, placeholder } = await details({ album_file: url });
    assert.equal(photo.src, url);
    assert.match(photo.alt, /柴犬/);
    photo.onload();
    assert.equal(photo.hidden, false);
    assert.equal(placeholder.hidden, true);
    photo.onerror();
    assert.equal(photo.hidden, true);
    assert.equal(placeholder.hidden, false);
  }
});

test('missing, insecure and untrusted photos never reach the image source', async () => {
  for (const album_file of [null, '', 'http://www.pet.gov.tw/image', 'javascript:alert(1)',
    'https://www.pet.gov.tw.example.org/a', 'https://www.pet.gov.tw@evil.test/a', 'broken']) {
    const { photo, placeholder } = await details({ album_file });
    assert.equal(photo.src, undefined);
    assert.equal(photo.hidden, true);
    assert.equal(placeholder.hidden, false);
  }
});

test('remarks remain literal text including markup, spaces and newlines', async () => {
  const animal_remark = ' <img src=x onerror=alert(1)>\n<script>alert(2)</script> ';
  const el = await details({ animal_remark });
  assert.equal(el.notes.hidden, false);
  assert.equal(el.remark.textContent, animal_remark);
  assert.equal(el.remark.innerHTML, undefined);
  assert.equal((await details({ animal_remark: '  ' })).notes.hidden, true);
});

test('future opening date is explicit and past dates do not show the notice', async () => {
  const future = await details({ animal_opendate: '2099-03-07' });
  assert.match(future.availability.textContent, /3 月 7 日起可以認養/);
  assert.equal((await details()).availability.textContent, '開放認養');
});

test('missing, unrecognized and impossible dates require confirmation', async () => {
  for (const animal_opendate of [null, '', '115-12-31', '2026/12/31', '2026-02-29', '2025-13-01', '2025-00-00']) {
    const el = await details({ animal_opendate, animal_remark: '開放認養' });
    assert.equal(el.availability.textContent, '請先向收容所確認能否認養');
    assert.equal(el.date.textContent, animal_opendate || '未提供');
  }
});

test('opening date and source year change at midnight in Taiwan', async () => {
  const fields = { animal_opendate: '2027-01-01', animal_remark: '通知飼主領回中' };
  const before = await details(fields, { now: '2026-12-31T15:59:59.999Z' });
  assert.equal(before.availability.textContent, '1 月 1 日起可以認養');
  assert.equal(before.year.textContent, '2026');
  const after = await details(fields, { now: '2026-12-31T16:00:00.000Z' });
  assert.equal(after.availability.textContent, '開放認養');
  assert.equal(after.year.textContent, '2027');
});

for (const [input, number, extra] of [
  ['039602350分機620', '039602350', '分機620'],
  ['03-4861760桃園市動物', '034861760'],
  ['03-4861760桃園市動物保護教育園區', '034861760', '桃園市動物保護教育園區'],
  ['03-4861760（上班時間）', '034861760', '（上班時間）'],
  ['03-4861760轉23', null],
  ['7221090 0910-959768', '0910959768', '7221090'],
  ['預計115年7月10日開始', null],
  ['02-87913254', '0287913254'], ['037-558228', '037558228'],
  ['0972-821052', '0972821052'], ['09-0049-3311', '0900493311'],
  ['7221090', null], ['02-87913254 或 03-4861760', null]
]) {
  test('dials only a complete, identifiable number in ' + input, async () => {
    const el = await details({ shelter_tel: input });
    assert.equal(el.call.hidden, !number);
    assert.equal(el.call.href, number ? 'tel:' + number : undefined);
    if (number) assert.equal(el.phone.textContent.replaceAll('-', ''), number);
    if (!number || extra) {
      assert.equal(el.phoneNote.hidden, false);
      assert.ok(el.phoneNote.textContent.includes(extra || input));
    }
  });
}

test('empty or nonmatching results do not imply the animal was adopted', async () => {
  for (const rows of [[], [{ animal_id: 42 }]]) {
    const { elements, ready } = page('/animal/443673', async () => response(rows));
    await ready;
    assert.equal(elements.message?.textContent, '已不在開放認養清單');
    assert.match(elements.reason.textContent, /可能.*認養.*轉移.*更新/);
    assert.equal(elements.retry.hidden, true);
    assert.equal(elements.profile.hidden, true);
  }
});

test('a matching record with a non-OPEN status is not listed', async () => {
  const { elements, ready } = page('/animal/443673', async () => response([{ ...animal, animal_status: 'CLOSE' }]));
  await ready;
  assert.equal(elements.profile.hidden, true);
  assert.equal(elements.message.textContent, '已不在開放認養清單');
});

test('HTTP failure overrides a valid JSON animal response', async () => {
  const { elements, ready } = page('/animal/443673', async () => ({ ...response([animal]), ok: false, status: 503 }));
  await ready;
  assert.equal(elements.profile.hidden, true);
  assert.equal(elements.retry.hidden, false);
  assert.equal(elements.message.textContent, '暫時無法載入動物資料');
});

test('first load announces success without taking focus', async () => {
  const view = page('/animal/443673', async () => response([animal]));
  await view.ready;
  assert.deepEqual(view.focus, []);
  assert.match(view.elements.loaded?.textContent || '', /已載入.*柴犬/);
  assert.equal(view.elements.loaded.hidden, false);
  assert.match(read('hosting/public/index.html'), /role="status"[^>]*>\s*<span id="loaded"/);
});

test('only retries move focus to the newly visible heading', async () => {
  for (const result of [response([animal]), response([]), { ok: false }]) {
    let count = 0;
    const view = page('/animal/443673', async () => count++ ? result : { ok: false });
    await view.ready;
    assert.deepEqual(view.focus, []);
    await view.elements.retry.onclick();
    const heading = view.elements.profile.hidden ? 'message' : 'variety';
    assert.deepEqual(view.focus, [heading]);
    assert.ok(read('hosting/public/index.html').includes('<h2 id="' + heading + '" tabindex="-1">'));
  }
});

test('network, HTTP and invalid payload failures allow retry without changing the banner', async () => {
  for (const failure of [() => { throw Error('offline'); }, () => ({ ok: false }), () => response({})]) {
    let count = 0;
    const { elements, ready, banner } = page('/animal/443673', async () => count++ ? response([animal]) : failure());
    await ready;
    assert.equal(elements.retry?.hidden, false);
    assert.equal(elements.actions.hidden, false);
    assert.equal(banner.content, bannerFor(443673));
    await elements.retry.onclick();
    assert.equal(elements.profile.hidden, false);
    assert.equal(elements.retry.hidden, true);
    assert.equal(banner.content, bannerFor(443673));
  }
});

test('unknown API codes cannot select inherited properties', async () => {
  const el = await details({ animal_sex: 'constructor', animal_bacterin: '__proto__', animal_age: 'toString' });
  assert.equal(el.sex.textContent, '未輸入');
  assert.equal(el.vaccine.textContent, '請向收容所確認');
  assert.equal(el.age.textContent, '不詳');
});

test('timeout aborts the request and offers retry', async () => {
  const view = page('/animal/443673', (_, { signal }) => new Promise((resolve, reject) => {
    signal.onabort = () => reject(signal.reason);
  }));
  assert.equal(view.elements.loading?.hidden, false);
  view.expire();
  await view.ready;
  assert.match(view.elements.reason.textContent, /逾時/);
  assert.equal(view.elements.retry.hidden, false);
});

test('invalid URLs never fetch animal data or expose the profile', async () => {
  let requests = 0;
  for (const path of ['/animal/01', '/animal/9223372036854775808', '/animal/1/2', '/']) {
    const view = page(path, () => requests++);
    await view.ready;
    assert.equal(view.elements.profile?.hidden, true);
    assert.equal(view.banner.content, bannerId);
    assert.equal(view.elements.fallback.hidden, false);
  }
  assert.equal(requests, 0);
});
