const assert = require("node:assert/strict")
const fs = require("node:fs")
const vm = require("node:vm")

let listener
let nativeMessage
let pollPortHost
const postedMessages = []
const portMessageListeners = []
const portDisconnectListeners = []

const context = {
  URL,
  setTimeout,
  clearTimeout,
  chrome: {
    runtime: {
      lastError: null,
      onMessage: {
        addListener(callback) {
          listener = callback
        }
      },
      sendNativeMessage(host, message, callback) {
        nativeMessage = { host, message }
        callback({ ok: true })
      },
      connectNative(host) {
        pollPortHost = host
        return {
          onMessage: { addListener(callback) { portMessageListeners.push(callback) } },
          onDisconnect: { addListener(callback) { portDisconnectListeners.push(callback) } },
          postMessage(message) { postedMessages.push(message) },
          disconnect() {}
        }
      }
    }
  }
}

vm.runInNewContext(
  fs.readFileSync(require.resolve("../assets/youtube-extension/service_worker.js"), "utf8"),
  context
)

const queueMessage = { type: "youtube-queue", currentVideoId: "abcdefghijk" }
let response
assert.equal(listener(queueMessage, { url: "https://youtube.com/watch?v=abcdefghijk" },
  value => { response = value }), true)
assert.equal(nativeMessage.host, "hat.media.youtube_queue")
assert.equal(nativeMessage.message, queueMessage)
assert.deepEqual(response, { ok: true })

assert.equal(listener(queueMessage, { url: "https://www.youtube.com/watch?v=abcdefghijk" },
  () => {}), true)
assert.equal(listener(queueMessage, { url: "https://music.youtube.com/watch?v=abcdefghijk&list=PL1234567890" },
  () => {}), true)
assert.equal(listener(queueMessage, { url: "https://youtube.com.evil.example/" },
  () => {}), false)
assert.equal(listener(queueMessage, { url: "http://youtube.com/" },
  () => {}), false)

// Play request polling uses one persistent native port and routes the reply by id.
const pollMessage = { type: "youtube-queue-poll", playlistId: "PL1234567890", requestId: "req-1" }
let pollResponse = null
assert.equal(listener(pollMessage, { url: "https://www.youtube.com/watch?v=abcdefghijk&list=PL1234567890" },
  value => { pollResponse = value }), true)
assert.equal(pollPortHost, "hat.media.youtube_queue")
assert.equal(postedMessages.length, 1)
assert.equal(postedMessages[0].type, "youtube-queue-poll")
assert.equal(postedMessages[0].playlistId, "PL1234567890")
assert.equal(postedMessages[0].requestId, "req-1")

const command = { videoId: "lmnopqrstuv", playlistId: "PL1234567890", playlistIndex: 7 }
for (const callback of portMessageListeners) {
  callback({ ok: true, requestId: "req-1", command })
}
assert.equal(JSON.stringify(pollResponse), JSON.stringify({ ok: true, requestId: "req-1", command }))

// An unknown or missing requestId is not settled by an unrelated response.
let secondResponse = "pending"
assert.equal(listener(
  { type: "youtube-queue-poll", playlistId: "PL1234567890", requestId: "req-2" },
  { url: "https://www.youtube.com/watch?v=abcdefghijk&list=PL1234567890" },
  value => { secondResponse = value }
), true)
for (const callback of portMessageListeners) {
  callback({ ok: true, requestId: "other", command: null })
}
assert.equal(secondResponse, "pending")

// A port disconnect fails pending polls and creates a new port on the next poll.
for (const callback of portDisconnectListeners) callback()
assert.equal(JSON.stringify(secondResponse), JSON.stringify({ ok: false, command: null }))

let thirdResponse = null
assert.equal(listener(
  { type: "youtube-queue-poll", playlistId: "PL1234567890", requestId: "req-3" },
  { url: "https://www.youtube.com/watch?v=abcdefghijk&list=PL1234567890" },
  value => { thirdResponse = value }
), true)
assert.equal(postedMessages.length, 3)
assert.equal(postedMessages[2].requestId, "req-3")
for (const callback of portMessageListeners) {
  callback({ ok: true, requestId: "req-3", command: null })
}
assert.equal(JSON.stringify(thirdResponse), JSON.stringify({ ok: true, requestId: "req-3", command: null }))

// Requests from other sites are ignored.
assert.equal(listener(pollMessage, { url: "https://example.com/" }, () => {}), false)
