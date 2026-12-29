// Exercise the shipped wrapper with a simulated YouTube IFrame API.
// No live playback, external URLs or network access in this test.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const id = 'aB1_2-34567';
const origin = 'https://dev.nathaniel3890.asteru.stable';
const page = fs.readFileSync('android/app/src/main/assets/asteru_trailer.html', 'utf8')
  .replaceAll('__VIDEO_ID__', id).replaceAll('__ORIGIN__', origin)
  .replaceAll('__TITLE__', 'Example · PV 1');
const src = new URL(page.match(/<iframe[^>]+src="([^"]+)"/)[1].replaceAll('&amp;', '&'));
assert.equal(src.origin, 'https://www.youtube.com');
assert.equal(src.pathname, '/embed/' + id);
assert.equal(src.searchParams.get('origin'), origin);
for (const key of ['controls','fs','playsinline','enablejsapi','autoplay']) {
  assert.equal(src.searchParams.get(key), '1');
}
assert.match(page, /allowfullscreen/);
assert.ok(page.includes('href="https://www.youtube.com/watch?v=' + id + '"'));
let expanded = false, pauses = 0, events, visibility;
const elements = {
  stage: {requestFullscreen: () => { expanded = true; }},
  notice: {textContent: ''},
  expand: {},
};
const document = {
  hidden: false,
  getElementById: name => elements[name],
  addEventListener(name, action) { assert.equal(name, 'visibilitychange'); visibility = action; }
};
const window = {};
const YT = { Player: function(element, options) {
  assert.equal(element, 'player');
  events = options.events;
  this.pauseVideo = () => pauses++;
}};
vm.runInNewContext(page.match(/<script>([\s\S]*?)<\/script>/)[1], {document, window, YT});
window.onYouTubeIframeAPIReady();
elements.expand.onclick();
assert.equal(expanded, true);
events.onAutoplayBlocked();
assert.match(elements.notice.textContent, /Tap Play/);
events.onStateChange({data: 1});
assert.equal(elements.notice.textContent, '');
document.hidden = true;
visibility();
assert.equal(pauses, 1);
for (const code of [101,150]) {
  events.onError({data: code});
  assert.match(elements.notice.textContent, /disabled embedded playback/);
}
events.onError({data: 100});
assert.match(elements.notice.textContent, /private/);
events.onError({data: 153});
assert.match(elements.notice.textContent, /153/);
console.log('Trailer embed, fullscreen request, pause and player errors passed');
