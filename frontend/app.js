/* ============================================================
   Gravity Poem Generator — Frontend App
   ============================================================
   Replace API_ENDPOINT with your deployed API Gateway URL.
   ============================================================ */

const API_ENDPOINT = 'YOUR_API_GATEWAY_URL_HERE'; // e.g. https://abc123.execute-api.us-east-1.amazonaws.com/prod/poem

// ── DOM refs ──────────────────────────────────────────────
const topicInput    = document.getElementById('topic-input');
const generateBtn   = document.getElementById('generate-btn');
const loadingState  = document.getElementById('loading-state');
const poemSection   = document.getElementById('poem-section');
const poemTopicTag  = document.getElementById('poem-topic-tag');
const poemLines     = document.getElementById('poem-lines');
const spinBtn       = document.getElementById('spin-btn');
const copyBtn       = document.getElementById('copy-btn');
const shareBtn      = document.getElementById('share-btn');
const errorState    = document.getElementById('error-state');
const errorMessage  = document.getElementById('error-message');
const retryBtn      = document.getElementById('retry-btn');
const historySection = document.getElementById('history-section');
const historyGrid   = document.getElementById('history-grid');
const canvas        = document.getElementById('particle-canvas');
const emojiLayer    = document.getElementById('emoji-layer');

// ── App state ────────────────────────────────────────────
let currentTopic = '';
let poemHistory  = JSON.parse(localStorage.getItem('poemHistory') || '[]');
let particleInterval = null;

// ── Emojis used for floating effects ────────────────────
const POEM_EMOJIS   = ['✨', '🌟', '💫', '🌙', '⭐', '🪐', '🚀', '🌈', '🦋', '🌸', '🍃', '🎈', '🌊', '🔮', '💜'];
const MOOD_EMOJI_MAP = {
  sunset:    ['🌅', '🌄', '☀️', '🌇', '🔆'],
  dog:       ['🐶', '🐾', '🦴', '🐕', '❤️'],
  happiness: ['😊', '🎉', '🌈', '💛', '✨'],
  ocean:     ['🌊', '🐚', '⛵', '🐠', '💙'],
  rain:      ['🌧️', '☔', '💧', '🌂', '🌈'],
  star:      ['⭐', '🌟', '💫', '🔭', '🌌'],
  moon:      ['🌙', '🌕', '✨', '🦉', '💜'],
  love:      ['❤️', '💕', '🌹', '💌', '✨'],
  forest:    ['🌲', '🍃', '🦊', '🌿', '🍄'],
  sky:       ['🌤️', '☁️', '🪂', '🌈', '🦅'],
};

// ── Particle System ─────────────────────────────────────
const ctx = canvas.getContext('2d');
let particles = [];

function resizeCanvas() {
  canvas.width  = window.innerWidth;
  canvas.height = window.innerHeight;
}

class Particle {
  constructor() { this.reset(true); }

  reset(initial = false) {
    this.x     = Math.random() * canvas.width;
    this.y     = initial ? Math.random() * canvas.height : canvas.height + 10;
    this.r     = Math.random() * 2 + 0.5;
    this.speed = Math.random() * 0.6 + 0.2;
    this.dx    = (Math.random() - 0.5) * 0.4;
    this.alpha = Math.random() * 0.6 + 0.2;
    this.hue   = Math.floor(Math.random() * 60) + 250; // purples/blues
  }

  update() {
    this.y    -= this.speed;
    this.x    += this.dx;
    this.alpha -= 0.0008;
    if (this.y < -10 || this.alpha <= 0) this.reset();
  }

  draw() {
    ctx.beginPath();
    ctx.arc(this.x, this.y, this.r, 0, Math.PI * 2);
    ctx.fillStyle = `hsla(${this.hue}, 90%, 75%, ${this.alpha})`;
    ctx.fill();
  }
}

function initParticles(count = 120) {
  particles = Array.from({ length: count }, () => new Particle());
}

function animateParticles() {
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  particles.forEach(p => { p.update(); p.draw(); });
  requestAnimationFrame(animateParticles);
}

// ── Floating Emoji Bursts ────────────────────────────────
function getEmojisForTopic(topic) {
  const lower = topic.toLowerCase();
  for (const [key, emojis] of Object.entries(MOOD_EMOJI_MAP)) {
    if (lower.includes(key)) return emojis;
  }
  return POEM_EMOJIS;
}

function launchEmojiParticles(topic, count = 18) {
  const pool = getEmojisForTopic(topic);
  for (let i = 0; i < count; i++) {
    setTimeout(() => {
      const el = document.createElement('span');
      el.className = 'floating-emoji';
      el.textContent = pool[Math.floor(Math.random() * pool.length)];
      el.style.left   = `${Math.random() * 95}vw`;
      el.style.bottom = `${Math.random() * 15}vh`;
      const dur = (Math.random() * 4 + 3).toFixed(2);
      el.style.animationDuration = `${dur}s`;
      el.style.fontSize = `${Math.random() * 1.4 + 1}rem`;
      emojiLayer.appendChild(el);
      setTimeout(() => el.remove(), parseFloat(dur) * 1000 + 100);
    }, i * 100);
  }
}

// ── Show / hide helpers ──────────────────────────────────
function showEl(el)  { el.hidden = false; }
function hideEl(el)  { el.hidden = true; }

function setLoading(on) {
  if (on) {
    showEl(loadingState);
    hideEl(poemSection);
    hideEl(errorState);
    generateBtn.disabled = true;
    spinBtn.disabled     = true;
  } else {
    hideEl(loadingState);
    generateBtn.disabled = false;
    spinBtn.disabled     = false;
  }
}

function showError(msg) {
  hideEl(loadingState);
  hideEl(poemSection);
  showEl(errorState);
  errorMessage.textContent = msg || 'Something went sideways. Give it another spin.';
  generateBtn.disabled = false;
  spinBtn.disabled     = false;
}

// ── Render poem ──────────────────────────────────────────
function renderPoem(topic, lines) {
  // Clear previous lines
  poemLines.innerHTML = '';
  poemTopicTag.textContent = `✨ ${topic}`;

  lines.forEach(line => {
    const div = document.createElement('div');
    div.className = 'poem-line';
    div.textContent = line;
    poemLines.appendChild(div);
  });

  hideEl(loadingState);
  hideEl(errorState);
  showEl(poemSection);

  // Trigger emoji burst
  launchEmojiParticles(topic);

  // Spin the button icon briefly
  spinBtn.classList.add('spinning');
  setTimeout(() => spinBtn.classList.remove('spinning'), 700);
}

// ── API call ─────────────────────────────────────────────
async function generatePoem(topic) {
  if (!topic.trim()) {
    topicInput.focus();
    topicInput.classList.add('shake');
    setTimeout(() => topicInput.classList.remove('shake'), 500);
    return;
  }

  currentTopic = topic.trim();
  setLoading(true);

  try {
    const response = await fetch(API_ENDPOINT, {
      method:  'POST',
      headers: { 'Content-Type': 'application/json' },
      body:    JSON.stringify({ topic: currentTopic }),
    });

    if (!response.ok) {
      const errData = await response.json().catch(() => ({}));
      throw new Error(errData.error || `Server error: ${response.status}`);
    }

    const data = await response.json();

    // Expect { poem: "line1\nline2\nline3\nline4" } or { lines: [...] }
    let lines;
    if (Array.isArray(data.lines)) {
      lines = data.lines;
    } else if (typeof data.poem === 'string') {
      lines = data.poem.split('\n').filter(l => l.trim()).slice(0, 4);
    } else {
      throw new Error('Unexpected response format from server.');
    }

    if (lines.length < 2) {
      throw new Error('The muse is on a break. Try a different word!');
    }

    setLoading(false);
    renderPoem(currentTopic, lines);
    saveToHistory(currentTopic, lines);

  } catch (err) {
    console.error('Poem generation error:', err);
    setLoading(false);
    showError(err.message);
  }
}

// ── History ──────────────────────────────────────────────
function saveToHistory(topic, lines) {
  const entry = { topic, lines, timestamp: Date.now() };
  poemHistory.unshift(entry);
  if (poemHistory.length > 6) poemHistory = poemHistory.slice(0, 6);
  localStorage.setItem('poemHistory', JSON.stringify(poemHistory));
  renderHistory();
}

function renderHistory() {
  if (poemHistory.length === 0) { hideEl(historySection); return; }
  showEl(historySection);
  historyGrid.innerHTML = '';

  poemHistory.forEach(entry => {
    const card = document.createElement('div');
    card.className = 'history-card';
    card.setAttribute('role', 'button');
    card.setAttribute('tabindex', '0');
    card.setAttribute('aria-label', `Reload poem for: ${entry.topic}`);

    card.innerHTML = `
      <div class="history-card-tag">✨ ${entry.topic}</div>
      <div class="history-card-preview">${entry.lines.slice(0, 2).join('<br>')}&hellip;</div>
    `;

    const reload = () => {
      topicInput.value = entry.topic;
      renderPoem(entry.topic, entry.lines);
      window.scrollTo({ top: 0, behavior: 'smooth' });
    };
    card.addEventListener('click', reload);
    card.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') reload(); });

    historyGrid.appendChild(card);
  });
}

// ── Copy to clipboard ────────────────────────────────────
async function copyPoem() {
  const lines = Array.from(poemLines.querySelectorAll('.poem-line'))
    .map(l => l.textContent)
    .join('\n');

  const text = `✨ ${currentTopic}\n\n${lines}\n\n— Generated by Gravity Poem Generator`;

  try {
    await navigator.clipboard.writeText(text);
    copyBtn.classList.add('copied');
    const origText = copyBtn.querySelector('.btn-text').textContent;
    copyBtn.querySelector('.btn-text').textContent = 'Copied!';
    setTimeout(() => {
      copyBtn.classList.remove('copied');
      copyBtn.querySelector('.btn-text').textContent = origText;
    }, 2000);
  } catch {
    // Fallback for older browsers
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity  = '0';
    document.body.appendChild(ta);
    ta.select();
    document.execCommand('copy');
    document.body.removeChild(ta);
    copyBtn.querySelector('.btn-text').textContent = 'Copied!';
    setTimeout(() => { copyBtn.querySelector('.btn-text').textContent = 'Copy'; }, 2000);
  }
}

// ── Share (Web Share API / fallback) ─────────────────────
async function sharePoem() {
  const lines = Array.from(poemLines.querySelectorAll('.poem-line'))
    .map(l => l.textContent)
    .join('\n');

  const shareData = {
    title: `A poem about: ${currentTopic}`,
    text:  `✨ ${currentTopic}\n\n${lines}\n\n— Gravity Poem Generator`,
    url:   window.location.href,
  };

  if (navigator.share && navigator.canShare?.(shareData)) {
    try {
      await navigator.share(shareData);
    } catch { /* user cancelled */ }
  } else {
    // Fallback: copy and notify
    await copyPoem();
    shareBtn.querySelector('.btn-text').textContent = 'Link copied!';
    setTimeout(() => { shareBtn.querySelector('.btn-text').textContent = 'Share'; }, 2000);
  }
}

// ── Event listeners ──────────────────────────────────────
generateBtn.addEventListener('click', () => generatePoem(topicInput.value));

topicInput.addEventListener('keydown', e => {
  if (e.key === 'Enter') generatePoem(topicInput.value);
});

spinBtn.addEventListener('click', () => generatePoem(currentTopic || topicInput.value));

copyBtn.addEventListener('click', copyPoem);
shareBtn.addEventListener('click', sharePoem);

retryBtn.addEventListener('click', () => {
  hideEl(errorState);
  generatePoem(currentTopic || topicInput.value);
});

window.addEventListener('resize', resizeCanvas);

// ── Shake animation (CSS not defined — inject dynamically) ─
const shakeStyle = document.createElement('style');
shakeStyle.textContent = `
  @keyframes shake {
    0%,100%{ transform: translateX(0); }
    20%{ transform: translateX(-8px); }
    40%{ transform: translateX(8px); }
    60%{ transform: translateX(-5px); }
    80%{ transform: translateX(5px); }
  }
  .shake { animation: shake 0.4s ease; border-color: #f87171 !important; }
`;
document.head.appendChild(shakeStyle);

// ── Init ─────────────────────────────────────────────────
resizeCanvas();
initParticles();
animateParticles();
renderHistory();
topicInput.focus();
