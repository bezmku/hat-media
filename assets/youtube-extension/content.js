(() => {
  const youtubeRowSelector = "ytd-playlist-panel-renderer ytd-playlist-panel-video-renderer";
  const musicRowSelector = "ytmusic-player-queue ytmusic-player-queue-item";
  const videoIdPattern = /^[A-Za-z0-9_-]{11}$/;
  const playlistIdPattern = /^[A-Za-z0-9_-]{3,100}$/;
  let updateTimer = 0;
  let lastPublishedSignature = "";
  let pollTimer = 0;
  let pollRequestSerial = 0;

  function isMusicSite() {
    return location.hostname === "music.youtube.com";
  }

  function activeRowSelector() {
    return isMusicSite() ? musicRowSelector : youtubeRowSelector;
  }

  function rowLink(row) {
    return row.querySelector("a#thumbnail, a#video-title, a[href*='watch?']");
  }

  function videoIdFromImage(row) {
    const img = row.querySelector("img[src*='/vi/']");
    if (!img) return "";
    const match = /\/vi\/([A-Za-z0-9_-]{11})\//.exec(img.getAttribute("src") || "");
    return match ? match[1] : "";
  }

  function rowVideoId(row) {
    const link = rowLink(row);
    if (link) {
      try {
        const id = new URL(link.href, location.origin).searchParams.get("v") || "";
        if (videoIdPattern.test(id)) return id;
      } catch {
        // Fall through to thumbnail image URL check.
      }
    }
    return videoIdFromImage(row);
  }

  function rowPlaylistIndex(row) {
    const link = rowLink(row);
    if (!link) return 0;
    try {
      const value = Number(new URL(link.href, location.origin).searchParams.get("index"));
      return Number.isInteger(value) && value >= 1 && value <= 10000 ? value : 0;
    } catch {
      return 0;
    }
  }

  function textFrom(element) {
    return (element?.getAttribute("title") || element?.textContent || "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 256);
  }

  function rowTitle(row) {
    return textFrom(row.querySelector("#video-title, .song-title"));
  }

  function rowArtist(row) {
    const raw = textFrom(row.querySelector("#byline-container, .byline"));
    if (!isMusicSite()) return raw;
    return raw.split(/\s*[•·]\s*/)[0].trim().slice(0, 256);
  }

  function currentPlaylistId() {
    try {
      const list = new URL(location.href).searchParams.get("list") || "";
      if (playlistIdPattern.test(list)) return list;
    } catch {
      // Ignore malformed location.
    }
    if (isMusicSite()) {
      const link = document.querySelector("ytmusic-player-bar a[href*='list='], a.ytp-title-link[href*='list=']");
      if (link) {
        try {
          const list = new URL(link.href, location.origin).searchParams.get("list") || "";
          if (playlistIdPattern.test(list)) return list;
        } catch {
          // Ignore malformed link.
        }
      }
    }
    return "";
  }

  function playlistsMatch(left, right) {
    if (typeof left !== "string" || typeof right !== "string" || !left || !right) return false;
    if (left === right) return true;
    // YouTube Mix URLs use both "RD<videoId>" and long "RD...<videoId>" forms
    // for the same radio, so compare their trailing seed video ID.
    return left.startsWith("RD") && right.startsWith("RD")
      && left.length >= 13 && right.length >= 13
      && left.slice(-11) === right.slice(-11);
  }

  function publishQueue() {
    const rows = [...document.querySelectorAll(activeRowSelector())].slice(0, 200);
    const pageUrl = new URL(location.href);
    let currentVideoId = pageUrl.searchParams.get("v") || "";
    let playlistId = currentPlaylistId();
    const currentIndex = rows.findIndex(row =>
      row.hasAttribute("selected")
        || row.getAttribute("aria-current") === "true"
        || (currentVideoId && rowVideoId(row) === currentVideoId)
    );
    const currentRow = currentIndex >= 0 ? rows[currentIndex] : null;
    if (!currentVideoId && currentRow) currentVideoId = rowVideoId(currentRow);
    if (!playlistId && currentRow) {
      const currentLink = rowLink(currentRow);
      if (currentLink) {
        try {
          playlistId = new URL(currentLink.href, location.origin).searchParams.get("list") || "";
        } catch {
          playlistId = "";
        }
      }
    }
    if (!currentRow || !videoIdPattern.test(currentVideoId)
        || !playlistIdPattern.test(playlistId)) return;

    const currentTitle = rowTitle(currentRow);
    if (!currentTitle) return;

    const tracks = rows.slice(currentIndex + 1, currentIndex + 4)
      .map((row, offset) => ({
        title: rowTitle(row),
        artist: rowArtist(row),
        videoId: rowVideoId(row),
        playlistIndex: rowPlaylistIndex(row) || currentIndex + offset + 2
      }))
      .filter(track => track.title);

    // Publish again when the visible queue changes for the same video, so a
    // playlist that finishes loading after playback start still reaches the widget.
    const signature = JSON.stringify([
      currentVideoId,
      playlistId,
      currentTitle,
      tracks.map(track => [track.videoId, track.title, track.playlistIndex])
    ]);
    if (signature === lastPublishedSignature) return;

    chrome.runtime.sendMessage(
      { type: "youtube-queue", currentTitle, currentVideoId, playlistId, tracks },
      response => {
        if (chrome.runtime.lastError || !response?.ok) {
          scheduleUpdate(3000);
          return;
        }
        lastPublishedSignature = signature;
      }
    );
  }

  function scheduleUpdate(delay = 500) {
    if (updateTimer) return;
    updateTimer = setTimeout(() => {
      updateTimer = 0;
      publishQueue();
    }, delay);
  }

  function findRowByVideoId(videoId) {
    return [...document.querySelectorAll(activeRowSelector())].find(row => rowVideoId(row) === videoId) || null;
  }

  function playCommand(command) {
    if (!command || typeof command !== "object") return;
    const playlistId = currentPlaylistId();
    const requestedPlaylistId = String(command.playlistId || "");
    if (!playlistId || !playlistIdPattern.test(playlistId)
        || !playlistIdPattern.test(requestedPlaylistId)
        || !playlistsMatch(requestedPlaylistId, playlistId)) return;
    const videoId = String(command.videoId || "");
    if (!videoIdPattern.test(videoId)) return;

    // Navigate in this same tab. Use the playlist row link when it is present
    // so YouTube keeps its own mix session, but never follow target="_blank"
    // and never fall back to opening a new tab.
    const row = findRowByVideoId(videoId);
    if (isMusicSite() && row) {
      const playTrigger = row.querySelector("ytmusic-play-button-renderer, .left-items, .thumbnail-overlay, .song-title");
      if (playTrigger && typeof playTrigger.click === "function") {
        playTrigger.click();
        return;
      }
    }
    const link = row ? row.querySelector("a#video-title") || rowLink(row) : null;
    if (link && link.href) {
      try {
        const rowUrl = new URL(link.href, location.origin);
        if (rowUrl.origin === location.origin
            && videoIdPattern.test(rowUrl.searchParams.get("v") || "")
            && playlistIdPattern.test(rowUrl.searchParams.get("list") || "")) {
          location.assign(rowUrl.pathname + rowUrl.search + rowUrl.hash);
          return;
        }
      } catch {
        // Fall back to the constructed watch URL below.
      }
    }
    const target = new URL("/watch", location.origin);
    target.searchParams.set("v", videoId);
    target.searchParams.set("list", playlistId);
    const index = Number(command.playlistIndex);
    if (Number.isInteger(index) && index >= 1 && index <= 10000) {
      target.searchParams.set("index", String(index));
    }
    location.assign(target.pathname + target.search);
  }

  function schedulePlayPoll(delay) {
    if (pollTimer) return;
    pollTimer = setTimeout(() => {
      pollTimer = 0;
      pollForPlayCommand();
    }, delay);
  }

  function pollForPlayCommand() {
    const playlistId = currentPlaylistId();
    if (!playlistId || !playlistIdPattern.test(playlistId) || document.hidden) {
      schedulePlayPoll(2000);
      return;
    }
    pollRequestSerial += 1;
    const requestId = String(pollRequestSerial);
    chrome.runtime.sendMessage(
      { type: "youtube-queue-poll", playlistId, requestId },
      response => {
        // The service worker returns ok:false if the native host is unavailable.
        // Back off then, so a missing host does not spin.
        const failed = chrome.runtime.lastError || !response?.ok;
        if (!failed && response.command) playCommand(response.command);
        schedulePlayPoll(failed ? 5000 : 50);
      }
    );
  }

  new MutationObserver(() => scheduleUpdate()).observe(document.documentElement, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ["selected"]
  });

  window.addEventListener("yt-navigate-finish", () => {
    lastPublishedSignature = "";
    scheduleUpdate();
    schedulePlayPoll(50);
  });
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden) schedulePlayPoll(50);
  });
  scheduleUpdate();
  schedulePlayPoll(50);
})();
