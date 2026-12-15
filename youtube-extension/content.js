(() => {
  const rowSelector = "ytd-playlist-panel-renderer ytd-playlist-panel-video-renderer";
  let lastPublishedVideoId = "";
  let updateTimer = 0;

  function rowVideoId(row) {
    const link = row.querySelector("a#thumbnail, a#video-title");
    if (!link) return "";
    try {
      return new URL(link.href, location.origin).searchParams.get("v") || "";
    } catch {
      return "";
    }
  }

  function textFrom(element) {
    return (element?.getAttribute("title") || element?.textContent || "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 256);
  }

  function publishQueue() {
    const rows = [...document.querySelectorAll(rowSelector)].slice(0, 200);
    const pageUrl = new URL(location.href);
    let currentVideoId = pageUrl.searchParams.get("v") || "";
    let playlistId = pageUrl.searchParams.get("list") || "";
    const currentIndex = rows.findIndex(row =>
      row.hasAttribute("selected")
        || row.getAttribute("aria-current") === "true"
        || (currentVideoId && rowVideoId(row) === currentVideoId)
    );
    const currentRow = currentIndex >= 0 ? rows[currentIndex] : null;
    if (!currentVideoId && currentRow) currentVideoId = rowVideoId(currentRow);
    if (!playlistId && currentRow) {
      const currentLink = currentRow.querySelector("a#thumbnail, a#video-title");
      if (currentLink) {
        try {
          playlistId = new URL(currentLink.href, location.origin).searchParams.get("list") || "";
        } catch {
          playlistId = "";
        }
      }
    }
    if (!currentRow || !/^[A-Za-z0-9_-]{11}$/.test(currentVideoId)
        || !/^[A-Za-z0-9_-]{3,100}$/.test(playlistId)
        || currentVideoId === lastPublishedVideoId) return;

    const currentTitle = currentRow
      ? textFrom(currentRow.querySelector("#video-title"))
      : "";
    const tracks = currentRow
      ? rows.slice(currentIndex + 1, currentIndex + 4).map((row, offset) => ({
          title: textFrom(row.querySelector("#video-title")),
          artist: textFrom(row.querySelector("#byline-container")),
          videoId: rowVideoId(row),
          playlistIndex: currentIndex + offset + 2
        })).filter(track => track.title)
      : [];
    if (!currentTitle) return;
    chrome.runtime.sendMessage(
      { type: "youtube-queue", currentTitle, currentVideoId, playlistId, tracks },
      response => {
        if (chrome.runtime.lastError || !response?.ok) {
          setTimeout(scheduleUpdate, 3000);
          return;
        }
        lastPublishedVideoId = currentVideoId;
      }
    );
  }

  function scheduleUpdate() {
    if (updateTimer) return;
    updateTimer = setTimeout(() => {
      updateTimer = 0;
      publishQueue();
    }, 500);
  }

  new MutationObserver(scheduleUpdate).observe(document.documentElement, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ["selected"]
  });

  window.addEventListener("yt-navigate-finish", scheduleUpdate);
  scheduleUpdate();
})();
