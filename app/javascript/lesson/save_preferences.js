// The student's choices (theme, size, view, reduced motion, «Più lento») go to the server, which keeps them for every computer.
export async function savePreferences(url, change) {
  try {
    const body = new URLSearchParams()
    for (const [k, v] of Object.entries(change)) body.set(k, String(v))
    await fetch(url, {
      method: "POST", redirect: "manual", credentials: "same-origin",
      headers: { Accept: "application/json", "Content-Type": "application/x-www-form-urlencoded", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content || "" },
      body
    })
  } catch (_error) { /* the choice stays on this page */ }
}
