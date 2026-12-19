function isYouTubePage(url) {
  try {
    const parsed = new URL(url);
    return parsed.protocol === "https:"
      && (parsed.hostname === "youtube.com"
        || parsed.hostname === "www.youtube.com"
        || parsed.hostname === "music.youtube.com");
  } catch {
    return false;
  }
}

function cleanPlaylistId(value) {
  return typeof value === "string" && /^[A-Za-z0-9_-]{3,100}$/.test(value) ? value : "";
}

function cleanRequestId(value) {
  return typeof value === "string" && value.length <= 32 ? value : "";
}

// Snapshots are rare (one per video change), so a one-shot native message is enough.
function sendSnapshot(message, sendResponse) {
  chrome.runtime.sendNativeMessage("hat.media.youtube_queue", message, response => {
    if (chrome.runtime.lastError) {
      sendResponse({ ok: false });
      return;
    }
    sendResponse(response || { ok: false });
  });
}

// Play requests need the host to wait for a click. Keep one native port open so
// the host process stays alive and does not spawn on every poll.
let pollPort = null;
const pendingPolls = new Map();

function settlePoll(requestId, response) {
  const pending = pendingPolls.get(requestId);
  if (!pending) return;
  pendingPolls.delete(requestId);
  clearTimeout(pending.timer);
  try {
    pending.sendResponse(response || { ok: false, command: null });
  } catch {
    // The requesting page closed.
  }
}

function failAllPolls() {
  for (const requestId of [...pendingPolls.keys()]) {
    settlePoll(requestId, { ok: false, command: null });
  }
}

function ensurePollPort() {
  if (pollPort) return pollPort;
  try {
    pollPort = chrome.runtime.connectNative("hat.media.youtube_queue");
  } catch {
    pollPort = null;
    return null;
  }
  pollPort.onMessage.addListener(response => {
    if (!response || typeof response !== "object") return;
    if (response.requestId) settlePoll(response.requestId, response);
  });
  pollPort.onDisconnect.addListener(() => {
    pollPort = null;
    failAllPolls();
  });
  return pollPort;
}

function startPoll(message, sendResponse) {
  const requestId = cleanRequestId(message.requestId);
  if (!requestId || pendingPolls.has(requestId)) {
    sendResponse({ ok: false, command: null });
    return;
  }
  const port = ensurePollPort();
  if (!port) {
    sendResponse({ ok: false, command: null });
    return;
  }
  const timer = setTimeout(() => {
    settlePoll(requestId, { ok: false, command: null });
  }, 12000);
  pendingPolls.set(requestId, { sendResponse, timer });
  try {
    port.postMessage({
      type: "youtube-queue-poll",
      playlistId: cleanPlaylistId(message.playlistId),
      requestId
    });
  } catch {
    settlePoll(requestId, { ok: false, command: null });
  }
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!message || !sender.url || !isYouTubePage(sender.url)) {
    return false;
  }
  if (message.type === "youtube-queue") {
    sendSnapshot(message, sendResponse);
    return true;
  }
  if (message.type === "youtube-queue-poll") {
    startPoll(message, sendResponse);
    return true;
  }
  return false;
});
