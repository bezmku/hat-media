chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!message || message.type !== "youtube-queue"
      || !sender.url || !sender.url.startsWith("https://www.youtube.com/")) {
    return false;
  }

  chrome.runtime.sendNativeMessage("hat.media.youtube_queue", message, response => {
    if (chrome.runtime.lastError) {
      sendResponse({ ok: false });
      return;
    }
    sendResponse(response || { ok: false });
  });
  return true;
});
